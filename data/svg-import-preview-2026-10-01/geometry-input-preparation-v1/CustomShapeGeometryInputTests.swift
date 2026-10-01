import XCTest
import CoreGraphics
import BalloonCore
@testable import BalloonSpace

final class CustomShapeGeometryInputTests: XCTestCase {
    // Synthetic inputs exercise conversion only; they are never certified shapes.
    private let rectangle = Data(#"<svg viewBox="0 0 200 50"><path fill="red" d="M0 0 L200 0 L200 50 L0 50 Z"/></svg>"#.utf8)
    private let identity = CustomShapeID(uuid: UUID(uuidString: "0b0e2e76-09e9-4dbe-9c44-579c6936aa7e")!)
    private var targetArea: Double { Double.pi * pow(0.1524, 2) }

    private func prepare(_ bytes: Data, options: CustomShapeImportOptions) throws -> CustomShapeGeometryInput {
        try .prepare(id: identity, sourceSVG: bytes, expectedSourceSHA256: CustomShapeDigest.sha256(bytes), options: options)
    }
    private func frame(_ bytes: Data) throws -> CustomShapePreviewFrame {
        try CustomShapeImportPreviewDocument.read(data: bytes).frame
    }
    private func nozzle(_ bytes: Data, base: CustomShapePoint, dx: Double, dy: Double) throws -> CustomShapeImportOptions {
        try CustomShapeImportOptions(neckSelection: .nozzle(base: base, directionX: dx, directionY: dy), previewFrame: frame(bytes))
    }
    private func assertPoint(_ actual: Vector2, _ expected: Vector2, accuracy: Double = 1e-12, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(actual.x, expected.x, accuracy: accuracy, file: file, line: line)
        XCTAssertEqual(actual.y, expected.y, accuracy: accuracy, file: file, line: line)
    }
    private func request(_ input: CustomShapeGeometryInput, file: StaticString = #filePath, line: UInt = #line) throws -> CustomShapeGeometryInput.NozzleSuggestion {
        guard case .nozzle(let value) = input.selection else { XCTFail("Expected converted user nozzle request", file: file, line: line); throw CustomShapeError.invalidInput("test selection") }
        return value
    }
    private func decodedNonFiniteOptions(_ valid: CustomShapeImportOptions, field: String, value: String) throws -> CustomShapeImportOptions {
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: CustomShapeDigest.encode(valid)) as? [String: Any])
        object[field] = value
        let decoder = JSONDecoder()
        decoder.nonConformingFloatDecodingStrategy = .convertFromString(positiveInfinity: "Infinity", negativeInfinity: "-Infinity", nan: "NaN")
        return try decoder.decode(CustomShapeImportOptions.self, from: JSONSerialization.data(withJSONObject: object))
    }

    func testNonSquareFrameDirectionUsesActualSVGAngle() throws {
        let options = try nozzle(rectangle, base: .init(x: 0.5, y: 1), dx: 0.25, dy: 0.25)
        let input = try prepare(rectangle, options: options)
        let nozzle = try request(input)
        // Equal normalized deltas correspond to (50, 12.5) SVG units, not a 45-degree angle.
        assertPoint(nozzle.direction, Vector2(x: 4 / sqrt(17), y: -1 / sqrt(17)))
        XCTAssertGreaterThan(nozzle.direction.x, 0.95)
        XCTAssertLessThan(abs(nozzle.direction.y), 0.25)
        assertPoint(nozzle.base, Vector2(x: 0, y: -25 * sqrt(targetArea / 10_000)))
    }

    func testNonzeroViewBoxUsesBodyBoundsCenterRatherThanViewportCenter() throws {
        let bytes = Data(#"<svg viewBox="100 40 240 80"><path d="M110 50 L150 50 L150 90 L110 90 Z"/></svg>"#.utf8)
        let input = try prepare(bytes, options: nozzle(bytes, base: .init(x: 0.25, y: 0.75), dx: 0, dy: 1))
        assertPoint(input.conversionRecipe.originSVG, Vector2(x: 130, y: 70))
        XCTAssertEqual(input.conversionRecipe.netMaterialAreaSVG, 1600)
        let s = sqrt(targetArea / 1600)
        assertPoint(try request(input).base, Vector2(x: 30 * s, y: -30 * s))
        XCTAssertTrue(input.outer.contains { abs($0.x + 20 * s) < 1e-12 && abs($0.y - 20 * s) < 1e-12 })
    }

    func testResolvedDrawingBoundsFrameIncludesDecorationButBodyOriginDoesNot() throws {
        let bytes = Data(#"<svg><path d="M20 30 L110 30 L110 90 L20 90 Z"/><path d="M140 110 L142 110 L142 112 L140 112 Z"/></svg>"#.utf8)
        let input = try prepare(bytes, options: CustomShapeImportOptions())
        XCTAssertEqual(input.conversionRecipe.frame, CustomShapePreviewFrame(basis: .resolvedDrawingBounds, minX: 20, minY: 30, width: 122, height: 82))
        assertPoint(input.conversionRecipe.originSVG, Vector2(x: 65, y: 60))
        XCTAssertEqual(input.conversionRecipe.netMaterialAreaSVG, 5400)
        XCTAssertEqual(input.conversionRecipe.bodyBoundsSVG, BoardRect(x: 20, y: 30, width: 90, height: 60))
    }

    func testGroupScaleRotateIsAppliedOnceBeforeMeterConversion() throws {
        let bytes = Data(#"<svg viewBox="-30 60 100 60"><g transform="translate(40 70) rotate(90) scale(2 3)"><path d="M0 0 L10 0 L10 20 L0 20 Z"/></g></svg>"#.utf8)
        let input = try prepare(bytes, options: nozzle(bytes, base: .init(x: 0.4, y: 1.0 / 3), dx: 0, dy: 0.5))
        // Independent affine calculation: (x,y) -> (40-3y,70+2x), bounds [-20,40] x [70,90].
        assertPoint(input.conversionRecipe.originSVG, Vector2(x: 10, y: 80))
        XCTAssertEqual(input.conversionRecipe.netMaterialAreaSVG, 1200, accuracy: 1e-10)
        let s = sqrt(targetArea / 1200)
        XCTAssertEqual(input.outer.map(\.x).min()!, -30 * s, accuracy: 1e-12)
        XCTAssertEqual(input.outer.map(\.x).max()!, 30 * s, accuracy: 1e-12)
        XCTAssertEqual(input.outer.map(\.y).min()!, -10 * s, accuracy: 1e-12)
        XCTAssertEqual(input.outer.map(\.y).max()!, 10 * s, accuracy: 1e-12)
        assertPoint(try request(input).base, .zero)
        assertPoint(try request(input).direction, Vector2(x: 0, y: -1))
    }

    func testPreviewRefitsAndJSONRestorationDoNotChangePreparedInput() throws {
        let document = try CustomShapeImportPreviewDocument.read(data: rectangle)
        var session = try CustomShapeImportPreviewSession(document: document)
        let base = CustomShapePoint(x: 0.25, y: 0.75)
        try session.setNozzle(base: base, end: .init(x: 0.5, y: 1.1))
        let options = try session.options()
        let initial = try prepare(rectangle, options: options)
        let decoded = try JSONDecoder().decode(CustomShapeImportOptions.self, from: CustomShapeDigest.encode(options))
        for viewport in [CGRect(x: 0, y: 0, width: 960, height: 240), CGRect(x: 0, y: 0, width: 240, height: 960)] {
            let layout = try CustomShapeImportPreviewLayout(frame: document.frame, viewport: viewport)
            let recovered = try XCTUnwrap(layout.normalizedPoint(layout.screenPoint(base)))
            XCTAssertEqual(recovered.x, base.x, accuracy: 1e-12)
            XCTAssertEqual(recovered.y, base.y, accuracy: 1e-12)
            let restoredSession = try CustomShapeImportPreviewSession(document: document, restoredOptions: decoded)
            XCTAssertEqual(try prepare(rectangle, options: restoredSession.options()), initial)
        }
        XCTAssertEqual(initial.id, identity)
        XCTAssertEqual(initial.sourceSVG, rectangle)
        XCTAssertEqual(initial.requestedOptions, options)
    }

    func testSourceSHARejectsChangedBytesEvenWithIdenticalParsedGeometry() throws {
        let options = try CustomShapeImportOptions()
        XCTAssertThrowsError(try CustomShapeGeometryInput.prepare(id: identity, sourceSVG: rectangle, expectedSourceSHA256: String(repeating: "0", count: 64), options: options)) {
            XCTAssertEqual($0 as? CustomShapeGeometryInput.PreparationError, .sourceHashMismatch)
        }
        let changed = rectangle + Data("\n".utf8)
        XCTAssertThrowsError(try CustomShapeGeometryInput.prepare(id: identity, sourceSVG: changed, expectedSourceSHA256: CustomShapeDigest.sha256(rectangle), options: options)) {
            XCTAssertEqual($0 as? CustomShapeGeometryInput.PreparationError, .sourceHashMismatch)
        }
    }

    func testSavedFrameOrBasisDriftIsRejectedForManualAndAutomaticRequests() throws {
        let original = try frame(rectangle)
        let mismatches = [CustomShapePreviewFrame(basis: .svgViewBox, minX: 1, minY: 0, width: 200, height: 50), CustomShapePreviewFrame(basis: .svgViewBox, minX: 0, minY: 0, width: 200.000001, height: 50), CustomShapePreviewFrame(basis: .resolvedDrawingBounds, minX: 0, minY: 0, width: 200, height: 50)]
        for savedFrame in mismatches {
            XCTAssertNotEqual(savedFrame, original)
            for selection in [CustomShapeNeckSelection.automaticStandard, .nozzle(base: .init(x: 0.5, y: 0.5), directionX: 0, directionY: 1)] {
                let options = try CustomShapeImportOptions(neckSelection: selection, previewFrame: savedFrame)
                XCTAssertThrowsError(try prepare(rectangle, options: options)) {
                    XCTAssertEqual($0 as? CustomShapeGeometryInput.PreparationError, .frameMismatch)
                }
            }
        }
    }

    func testHoleIsPreservedAndScaleUsesNetMaterialBeforeAnyNeckInsertion() throws {
        let bytes = Data(#"<svg viewBox="0 0 100 80"><path fill-rule="evenodd" d="M0 0 L100 0 L100 80 L0 80 Z M40 30 L60 30 L60 50 L40 50 Z"/></svg>"#.utf8)
        let input = try prepare(bytes, options: CustomShapeImportOptions())
        XCTAssertEqual(input.holes.count, 1)
        XCTAssertEqual(input.conversionRecipe.netMaterialAreaSVG, 7600)
        let s = sqrt(targetArea / 7600)
        XCTAssertEqual(input.conversionRecipe.metersPerSVGUnit, s, accuracy: 1e-15)
        let holeArea = abs(PolygonMath.signedArea(input.holes[0]))
        XCTAssertEqual(holeArea, 400 * targetArea / 7600, accuracy: 1e-14)
        XCTAssertEqual(abs(PolygonMath.signedArea(input.outer)) - holeArea, targetArea, accuracy: 1e-14)
        XCTAssertTrue(input.holes[0].contains { abs($0.x + 10 * s) < 1e-12 && abs($0.y - 10 * s) < 1e-12 })
    }

    func testAutomaticWithoutSavedFrameUsesReaderSuggestionOnly() throws {
        let bytes = Data(#"<svg viewBox="0 0 100 100"><path d="M0 0 L100 0 L70 90 Z"/></svg>"#.utf8)
        let input = try prepare(bytes, options: CustomShapeImportOptions())
        XCTAssertNil(input.requestedOptions.previewFrame)
        XCTAssertEqual(input.conversionRecipe.frame, try frame(bytes))
        guard case .automaticStandard(let suggestion) = input.selection else { return XCTFail("Expected automatic suggestion") }
        let s = sqrt(targetArea / 4500)
        // Unique lowest source boundary vertex (70,90), with outer bounds centered at (50,45).
        assertPoint(suggestion.base, Vector2(x: 20 * s, y: -45 * s))
        assertPoint(suggestion.direction, Vector2(x: 0, y: -1))
        XCTAssertEqual(input.stage, .coordinatesPrepared)
    }

    func testNeckMultiplierIsRecordedWithoutChangingAnyPreparedGeometry() throws {
        var results: [CustomShapeGeometryInput] = []
        for multiplier in [0.6, 1.0, 1.5] {
            let input = try prepare(rectangle, options: CustomShapeImportOptions(neckLengthMultiplier: multiplier))
            XCTAssertEqual(input.conversionRecipe.neckLengthMultiplier, multiplier)
            XCTAssertEqual(input.requestedOptions.neckLengthMultiplier, multiplier)
            XCTAssertEqual(input.conversionRecipe.sizePolicyRevision, CustomShapeGeometryInput.sizePolicyRevision)
            results.append(input)
        }
        for input in results.dropFirst() {
            XCTAssertEqual(input.outer, results[0].outer)
            XCTAssertEqual(input.holes, results[0].holes)
            XCTAssertEqual(input.selection, results[0].selection)
            XCTAssertEqual(input.conversionRecipe.metersPerSVGUnit, results[0].conversionRecipe.metersPerSVGUnit)
        }
    }

    func testPreservedRegionIsConvertedAndRetainsItsRequestedSelection() throws {
        let points = [CustomShapePoint(x: 0.25, y: 0.5), .init(x: 0.75, y: 0.5), .init(x: 0.5, y: 0.9)]
        let options = try CustomShapeImportOptions(neckSelection: .preserveSVGNeck(region: points), previewFrame: frame(rectangle))
        let input = try prepare(rectangle, options: options)
        guard case .preserveSVGNeck(let region) = input.selection else { return XCTFail("Expected converted region request") }
        let s = sqrt(targetArea / 10_000)
        XCTAssertEqual(region.count, 3)
        assertPoint(region[0], Vector2(x: -50 * s, y: 0))
        assertPoint(region[1], Vector2(x: 50 * s, y: 0))
        assertPoint(region[2], Vector2(x: 0, y: -20 * s))
        XCTAssertEqual(input.requestedOptions.neckSelection, .preserveSVGNeck(region: points))
        XCTAssertEqual(input.stage, .coordinatesPrepared)
    }

    func testNonFiniteDecodedOptionsAndFiniteIntermediateOverflowAreRejected() throws {
        let valid = try CustomShapeImportOptions()
        for value in ["NaN", "Infinity", "-Infinity"] {
            let decoded = try decodedNonFiniteOptions(valid, field: "neckLengthMultiplier", value: value)
            XCTAssertThrowsError(try prepare(rectangle, options: decoded))
        }
        // Valid finite saved direction overflows only when de-normalized by the 200-unit frame.
        let overflow = try nozzle(rectangle, base: .init(x: 0.5, y: 0.5), dx: Double.greatestFiniteMagnitude / 100, dy: 0)
        XCTAssertThrowsError(try prepare(rectangle, options: overflow)) {
            XCTAssertEqual($0 as? CustomShapeGeometryInput.PreparationError, .invalidGeometry("Direction conversion overflow"))
        }
        // A huge saved viewport can produce finite region points but overflowing polygon area.
        let hugeFrameSource = Data(#"<svg viewBox="0 0 2e200 2e200"><path d="M0 0 L200 0 L200 50 L0 50 Z"/></svg>"#.utf8)
        let hugeRegion = try CustomShapeImportOptions(neckSelection: .preserveSVGNeck(region: [.init(x: 0.25, y: 0.25), .init(x: 0.75, y: 0.25), .init(x: 0.5, y: 0.75)]), previewFrame: frame(hugeFrameSource))
        XCTAssertThrowsError(try prepare(hugeFrameSource, options: hugeRegion)) {
            XCTAssertEqual($0 as? CustomShapeGeometryInput.PreparationError, .invalidGeometry("Converted region area overflow or degeneration"))
        }
        // Source area is positive but target/source exceeds the finite Double range; do not clamp it.
        let tiny = Data(#"<svg viewBox="0 0 1e-160 1e-160"><path d="M0 0 L1e-160 0 L1e-160 1e-160 L0 1e-160 Z"/></svg>"#.utf8)
        XCTAssertThrowsError(try prepare(tiny, options: valid))
        let zero = Data(#"<svg viewBox="0 0 20 20"><path d="M0 0 L10 0 L20 0 Z"/></svg>"#.utf8)
        XCTAssertThrowsError(try prepare(zero, options: valid))
    }
}
