import XCTest
import CoreGraphics
@testable import BalloonSpace

final class CustomShapeImportPreviewTests: XCTestCase {
    // Synthetic outline input for coordinate/draft tests, never a generated or certified asset.
    private let source = Data(#"<svg viewBox="-20 30 100 200"><g transform="translate(-10 40)"><path fill="red" fill-rule="evenodd" d="M0 0 L80 0 L80 160 L0 160 Z M20 30 L40 30 L40 60 L20 60 Z"/></g></svg>"#.utf8)
    private func document() throws -> CustomShapeImportPreviewDocument { try .read(data: source, originalFilename: "形状.svg") }

    func testLetterboxInverseUsesOriginalFrameAndRejectsPadding() throws {
        let document = try document()
        let layout = try CustomShapeImportPreviewLayout(frame: document.frame, viewport: CGRect(x: 0, y: 0, width: 400, height: 400), padding: 20)
        // A 1:2 SVG occupies x=110...290 and y=20...380, not the entire view.
        XCTAssertEqual(layout.drawingRect, CGRect(x: 110, y: 20, width: 180, height: 360))
        let point = try XCTUnwrap(layout.normalizedPoint(CGPoint(x: 155, y: 290)))
        XCTAssertEqual(point.x, 0.25, accuracy: 1e-12)
        XCTAssertEqual(point.y, 0.75, accuracy: 1e-12)
        XCTAssertEqual(layout.svgPoint(CGPoint(x: 5, y: 180)), CGPoint(x: 155, y: 290))
        XCTAssertNil(layout.normalizedPoint(CGPoint(x: 20, y: 200)))
        XCTAssertNil(layout.normalizedPoint(CGPoint(x: CGFloat.nan, y: 200)))
    }
    func testSharedReaderRetainsTransformedBodyHoleAndOriginalBytes() throws {
        let doc = try document()
        XCTAssertEqual(doc.sourceSVG, source)
        XCTAssertEqual(doc.frame, CustomShapePreviewFrame(basis: .svgViewBox, minX: -20, minY: 30, width: 100, height: 200))
        XCTAssertTrue(doc.outer.contains(CGPoint(x: -10, y: 40)))
        XCTAssertEqual(doc.holes.count, 1)
        XCTAssertTrue(doc.holes[0].contains(CGPoint(x: 10, y: 70)))
        if case .nozzle(_, let dx, let dy) = doc.suggestedNozzle { XCTAssertEqual(dx, 0); XCTAssertGreaterThan(dy, 0) } else { XCTFail("Expected a real reader suggestion") }
    }
    func testOutwardNozzleEndpointMayExtendBeyondFrameWithoutMovingBase() throws {
        let doc = try document()
        let layout = try CustomShapeImportPreviewLayout(frame: doc.frame, viewport: CGRect(x: 0, y: 0, width: 400, height: 400), padding: 20)
        let start = CGPoint(x: layout.drawingRect.midX, y: layout.drawingRect.maxY)
        let end = CGPoint(x: start.x, y: start.y + 15)
        let base = try XCTUnwrap(layout.normalizedPoint(start))
        XCTAssertNil(layout.normalizedPoint(end))
        let directionEnd = try XCTUnwrap(layout.normalizedPosition(end))
        var session = try CustomShapeImportPreviewSession(document: doc)
        try session.setNozzle(base: base, end: directionEnd)
        if case .nozzle(let savedBase, let dx, let dy) = try session.options().neckSelection {
            XCTAssertEqual(savedBase, CustomShapePoint(x: 0.5, y: 1))
            XCTAssertEqual(dx, 0)
            XCTAssertEqual(dy, 15 / 360, accuracy: 1e-12)
        } else { XCTFail("Expected the explicit outward direction") }
        XCTAssertNil(layout.normalizedPosition(CGPoint(x: CGFloat.infinity, y: 200)))
    }
    func testPreviewPaddingRemainsInvalidForNozzleBasesAndRegionPoints() throws {
        let doc = try document()
        let layout = try CustomShapeImportPreviewLayout(frame: doc.frame, viewport: CGRect(x: 0, y: 0, width: 400, height: 400), padding: 20)
        let outside = try XCTUnwrap(layout.normalizedPosition(CGPoint(x: 100, y: 200)))
        XCTAssertNil(layout.normalizedPoint(CGPoint(x: 100, y: 200)))
        var session = try CustomShapeImportPreviewSession(document: doc)
        XCTAssertThrowsError(try session.setNozzle(base: outside, end: .init(x: 0.2, y: 0.5)))
        XCTAssertThrowsError(try session.appendRegionPoint(outside))
    }
    func testManualDirectionAndRegionRemainExactAcrossRefitAndModeChanges() throws {
        let doc = try document()
        var session = try CustomShapeImportPreviewSession(document: doc)
        let base = CustomShapePoint(x: 0.25, y: 0.75), end = CustomShapePoint(x: 0.5, y: 0.9)
        try session.setNozzle(base: base, end: end)
        let original = try session.options()
        let wide = try CustomShapeImportPreviewLayout(frame: doc.frame, viewport: CGRect(x: 0, y: 0, width: 900, height: 300))
        let narrow = try CustomShapeImportPreviewLayout(frame: doc.frame, viewport: CGRect(x: 0, y: 0, width: 300, height: 900))
        for layout in [wide, narrow] {
            let restored = try XCTUnwrap(layout.normalizedPoint(layout.screenPoint(base)))
            XCTAssertEqual(restored.x, base.x, accuracy: 1e-12)
            XCTAssertEqual(restored.y, base.y, accuracy: 1e-12)
        }
        session.selectMode(.automatic); session.selectMode(.nozzle)
        XCTAssertEqual(try session.options(), original)
        session.selectMode(.region)
        for point in [CustomShapePoint(x: 0.2, y: 0.7), .init(x: 0.4, y: 0.7), .init(x: 0.4, y: 0.9)] { try session.appendRegionPoint(point) }
        try session.completeRegion()
        let regionOptions = try session.options()
        session.selectMode(.automatic); session.selectMode(.region)
        XCTAssertEqual(try session.options(), regionOptions)
        session.selectMode(.nozzle)
        XCTAssertEqual(try session.options(), original)
    }
    func testUnfinishedSelectionCannotSaveAndInvalidDragDoesNotOverwriteChoice() throws {
        var session = try CustomShapeImportPreviewSession(document: document())
        session.selectMode(.nozzle)
        XCTAssertThrowsError(try session.options())
        try session.setNozzle(base: .init(x: 0.2, y: 0.8), end: .init(x: 0.4, y: 0.9))
        let original = try session.options()
        XCTAssertThrowsError(try session.setNozzle(base: .init(x: 0.3, y: 0.8), end: .init(x: 0.3, y: 0.8)))
        XCTAssertEqual(try session.options(), original)
        session.selectMode(.region)
        try session.appendRegionPoint(.init(x: 0.2, y: 0.8))
        XCTAssertThrowsError(try session.options())
        XCTAssertThrowsError(try session.completeRegion())
        XCTAssertThrowsError(try session.setNeckLength(1.6))
        XCTAssertEqual(session.neckLengthMultiplier, 1)
    }
    func testDraftSaveAndRestoreRetainSourceOptionsAndUncertifiedState() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("CustomShapeImportPreviewTests-" + UUID().uuidString, isDirectory: true)
        let project = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        defer {
            let archive = project.appendingPathComponent("__deprecated/svg-import-preview-2026-10-01/test-temporaries", isDirectory: true)
            try? FileManager.default.createDirectory(at: archive, withIntermediateDirectories: true)
            try? FileManager.default.moveItem(at: root, to: archive.appendingPathComponent(root.lastPathComponent))
        }
        let doc = try document()
        var session = try CustomShapeImportPreviewSession(document: doc)
        try session.setNozzle(base: .init(x: 0.1, y: 0.85), end: .init(x: 0.3, y: 0.95))
        try session.setNeckLength(1.37)
        let record = try session.saveDraft(store: CustomShapeStore(root: root), id: CustomShapeID(), expectedRevision: nil, displayName: "新形状")
        let policy = try CustomShapeCertificationPolicy(revision: "draft-test", requiredGates: ["geometry"])
        let loaded = CustomShapeStore(root: root).inspect(id: record.id, policy: policy, now: Date())
        XCTAssertEqual(loaded.record, record)
        XCTAssertFalse(loaded.isEligibleForRegistration)
        XCTAssertNil(record.assetSHA256)
        XCTAssertNil(record.generation); XCTAssertNil(record.certification)
        let storedSource = root.appendingPathComponent(record.id.uuid.uuidString.lowercased()).appendingPathComponent("revisions").appendingPathComponent(record.revision.uuidString.lowercased()).appendingPathComponent("source.svg")
        let restoredDoc = try CustomShapeImportPreviewDocument.read(fileURL: storedSource)
        XCTAssertEqual(restoredDoc.sourceSVG, source)
        let restored = try CustomShapeImportPreviewSession(document: restoredDoc, restoredOptions: record.options)
        XCTAssertEqual(try restored.options(), try session.options())
        session.selectMode(.region)
        for point in [CustomShapePoint(x: 0.1, y: 0.7), .init(x: 0.5, y: 0.7), .init(x: 0.3, y: 0.9)] { try session.appendRegionPoint(point) }
        try session.completeRegion()
        let regionRecord = try session.saveDraft(store: CustomShapeStore(root: root), id: record.id, expectedRevision: record.revision, displayName: "原颈部形状")
        let restoredRegion = try CustomShapeImportPreviewSession(document: doc, restoredOptions: regionRecord.options)
        XCTAssertEqual(try restoredRegion.options(), try session.options())
        XCTAssertNil(regionRecord.assetSHA256); XCTAssertNil(regionRecord.certification)
        let mismatchedFrame = CustomShapePreviewFrame(basis: .svgViewBox, minX: 0, minY: 0, width: 100, height: 100)
        let incompatible = try CustomShapeImportOptions(neckSelection: record.options.neckSelection, previewFrame: mismatchedFrame)
        XCTAssertThrowsError(try CustomShapeImportPreviewSession(document: restoredDoc, restoredOptions: incompatible))
    }
}
