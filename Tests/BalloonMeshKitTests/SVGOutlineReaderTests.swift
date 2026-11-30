import XCTest
import Foundation
import BalloonCore
@testable import BalloonMeshKit

final class SVGOutlineReaderTests: XCTestCase {
    private struct Snapshot: Codable, Equatable {
        let outer: [[UInt64]]
        let holes: [[[UInt64]]]
        let nozzleBase: [UInt64]
        let nozzleDirection: [UInt64]
        let decalFound: Bool
        let bodyAreaPx: UInt64
        let decalWidthPx: UInt64?
        let decalHeightPx: UInt64?
        init(_ outline: SVGExtractedOutline) {
            func bits(_ p: Vector2) -> [UInt64] { [p.x.bitPattern, p.y.bitPattern] }
            outer = outline.outer.map(bits)
            holes = outline.holes.map { $0.map(bits) }
            nozzleBase = bits(outline.nozzleBase)
            nozzleDirection = bits(outline.nozzleDirection)
            decalFound = outline.decalFound
            bodyAreaPx = outline.bodyAreaPx.bitPattern
            decalWidthPx = outline.decalWidthPx?.bitPattern
            decalHeightPx = outline.decalHeightPx?.bitPattern
        }
    }
    private var fixtures: URL { Bundle.module.resourceURL!.appendingPathComponent("Fixtures/SVGOutline") }
    private func svg(_ content: String, attributes: String = "") -> Data { Data("<svg \(attributes)>\(content)</svg>".utf8) }
    private let triangle = "<path d=\"M0 0 L10 0 L0 10 Z\"/>"

    func testNineOriginalInputsMatchFrozenDoubleBitPatterns() throws {
        let names = ["round", "heart", "bunny", "donut", "treble", "notes", "rabbit-cookie", "syn-twohole", "syn-uarm"]
        for name in names {
            let filename = name + "-ice-front.svg"
            let expected = try JSONDecoder().decode(Snapshot.self, from: Data(contentsOf: fixtures.appendingPathComponent(filename + ".json")))
            let result = try SVGOutlineReader.read(data: Data(contentsOf: fixtures.appendingPathComponent(filename)))
            XCTAssertEqual(Snapshot(result.outline), expected, "Old parser baseline: \(filename)")
            XCTAssertEqual(result.preview.basis, .resolvedDrawingBounds)
            for (actual, original) in zip(result.preview.outer, result.outline.outer) {
                XCTAssertEqual(actual.x.bitPattern, original.x.bitPattern)
                XCTAssertEqual(actual.y.bitPattern, (-original.y).bitPattern)
            }
        }
    }
    func testDataAndURLUseIdenticalReaderResults() throws {
        for name in ["round", "heart", "bunny", "donut", "treble", "notes", "rabbit-cookie", "syn-twohole", "syn-uarm"] {
            let url = fixtures.appendingPathComponent(name + "-ice-front.svg")
            XCTAssertEqual(try SVGOutlineReader.read(fileURL: url), try SVGOutlineReader.read(data: Data(contentsOf: url)))
        }
    }
    func testNonzeroViewBoxIsPreservedWithoutRescalingGeometry() throws {
        let result = try SVGOutlineReader.read(data: svg("<path d=\"M-10 40 L10 40 L-10 60 Z\"/>", attributes: "viewBox=\"-20 30 100 200\" width=\"500\" height=\"1000\""))
        XCTAssertEqual(result.preview.basis, .svgViewBox)
        XCTAssertEqual(result.preview.frame, BoardRect(x: -20, y: 30, width: 100, height: 200))
        XCTAssertEqual(result.preview.outer[0], Vector2(x: -10, y: 40))
        XCTAssertEqual(result.outline.outer[0], Vector2(x: -10, y: -40))
        XCTAssertEqual(result.outline.bodyAreaPx, 200)
    }
    func testNoViewBoxUsesTransformedFilledDrawingBoundsIncludingDecal() throws {
        let body = "<path d=\"M0 0 L20 0 L20 10 L0 10 Z\"/><path d=\"M9 11 L10 11 L10 12 Z\"/>"
        let result = try SVGOutlineReader.read(data: svg("<g transform=\"translate(10 20)\">\(body)</g>", attributes: "width=\"1000\" height=\"1400\""))
        XCTAssertEqual(result.preview.basis, .resolvedDrawingBounds)
        XCTAssertEqual(result.preview.frame, BoardRect(x: 10, y: 20, width: 20, height: 12))
        XCTAssertTrue(result.outline.decalFound)
    }
    func testNestedTransformsKeepCompositionOrder() throws {
        let result = try SVGOutlineReader.read(data: svg("<g transform=\"translate(10 20)\"><g transform=\"scale(2 3)\"><path d=\"M1 2 L3 2 L1 4 Z\"/></g></g>"))
        XCTAssertEqual(result.preview.outer, [Vector2(x: 12, y: 26), Vector2(x: 16, y: 26), Vector2(x: 12, y: 32)])
        XCTAssertEqual(result.outline.bodyAreaPx, 12)
    }
    func testAffineMatrixProducesSameOuterAndHoleAsFlattenedCoordinates() throws {
        let transformed = try SVGOutlineReader.read(data: svg("""
            <g transform="translate(10 20) matrix(1 0.5 -0.25 1 3 4)">
                <path fill-rule="evenodd" d="M0 0 L20 0 L20 20 L0 20 Z M4 4 L12 4 L12 12 L4 12 Z"/>
            </g>
            """))
        let flattened = try SVGOutlineReader.read(data: svg("""
            <path fill-rule="evenodd" d="M13 24 L33 34 L28 54 L8 44 Z M16 30 L24 34 L22 42 L14 38 Z"/>
            """))
        XCTAssertEqual(transformed, flattened)
    }
    func testRotateAroundExplicitCentre() throws {
        let result = try SVGOutlineReader.read(data: svg("<g transform=\"rotate(90 10 20)\"><path d=\"M11 20 L12 20 L11 21 Z\"/></g>"))
        XCTAssertEqual(result.preview.outer[0].x, 10, accuracy: 1e-12)
        XCTAssertEqual(result.preview.outer[0].y, 21, accuracy: 1e-12)
        XCTAssertEqual(result.preview.outer[2].x, 9, accuracy: 1e-12)
        XCTAssertEqual(result.preview.outer[2].y, 21, accuracy: 1e-12)
    }
    func testRelativeAndHorizontalVerticalCommandsMatchAbsoluteCoordinates() throws {
        let relative = try SVGOutlineReader.read(data: svg("<path d=\"m1 2 h4 v4 l-4 0 z\"/>"))
        let absolute = try SVGOutlineReader.read(data: svg("<path d=\"M1 2 L5 2 L5 6 L1 6 Z\"/>"))
        XCTAssertEqual(Snapshot(relative.outline), Snapshot(absolute.outline))
    }
    func testAdjacentCommandsAndHoleLoopsAreAccepted() throws {
        let result = try SVGOutlineReader.read(data: svg("<path fill-rule=\"evenodd\" d=\"M0 0L10 0L10 10L0 10ZM3 3L7 3L7 7L3 7Z\"/>"))
        XCTAssertEqual(result.preview.outer.count, 4)
        XCTAssertEqual(result.preview.holes.count, 1)
        XCTAssertEqual(result.preview.holes[0], [Vector2(x: 3, y: 3), Vector2(x: 7, y: 3), Vector2(x: 7, y: 7), Vector2(x: 3, y: 7)])
        XCTAssertEqual(result.outline.bodyAreaPx, 84)
    }
    func testMalformedXMLAndNoBodyAreRejected() {
        XCTAssertThrowsError(try SVGOutlineReader.read(data: Data("<svg><path".utf8)))
        XCTAssertThrowsError(try SVGOutlineReader.read(data: Data()))
        XCTAssertThrowsError(try SVGOutlineReader.read(data: svg("<path fill=\"none\" d=\"M0 0 L10 0 L0 10 Z\"/>")))
        XCTAssertThrowsError(try SVGOutlineReader.read(data: svg("<path d=\"M0 0 L1 1 L2 2 Z\"/>")))
    }
    func testUnsupportedCommandsAndUnexpectedCharactersNeverReturnPartialOutline() {
        for suffix in ["A1 1 0 0 0 2 2", "S1 1 2 2", "T2 2", "?", ";", "M4 4 L5"] {
            XCTAssertThrowsError(try SVGOutlineReader.read(data: svg("<path d=\"M0 0 L10 0 L0 10 Z \(suffix)\"/>")), "Reject entire path: \(suffix)")
        }
        XCTAssertThrowsError(try SVGOutlineReader.read(data: svg("<path d=\"L0 0 L10 0 L0 10 Z\"/>")))
        XCTAssertThrowsError(try SVGOutlineReader.read(data: svg("<path d=\"0 0 10 0 0 10\"/>")))
        XCTAssertThrowsError(try SVGOutlineReader.read(data: svg("<path d=\"M0 0 L10 0 L0 10 Z\"/><path d=\"M0 0 C1 2\"/>")))
    }
    func testMalformedAndUnsupportedTransformsAreRejected() {
        for transform in ["matrix(1 0 0 1 0)", "skewX(30)", "scale()", "translate(1 2 3)", "rotate(1 2)", "translate(1", "scale(2) ?"] {
            XCTAssertThrowsError(try SVGOutlineReader.read(data: svg("<g transform=\"\(transform)\">\(triangle)</g>")), transform)
        }
    }
    func testExtremeAndNonFiniteValuesAreRejectedWithoutIntegerConversionTrap() {
        for path in ["M0 0 L1e309 0 L0 10 Z", "M0 0 L1e308 0 L0 1e308 Z", "M0 0 C1e308 0 0 1e308 1 1 Z", "M0 0 Q1e308 1e308 1 1 Z", "M0 0 l1e308 0 l1e308 10 Z", "MNaN 0 L1 0 L0 1Z"] {
            XCTAssertThrowsError(try SVGOutlineReader.read(data: svg("<path d=\"\(path)\"/>")), path)
        }
        for transform in ["scale(1e308)", "rotate(1e309)", "translate(1e309)", "scale(1e308) scale(1e308)"] {
            XCTAssertThrowsError(try SVGOutlineReader.read(data: svg("<g transform=\"\(transform)\">\(triangle)</g>")), transform)
        }
    }
    func testLargeFiniteBezierLengthIsClampedBeforeIntConversion() throws {
        let result = try SVGOutlineReader.read(data: svg("<path d=\"M0 0 C1e20 0 1e20 1e20 0 1e20 L0 0 Z\"/>"))
        XCTAssertEqual(result.preview.outer.count, 50)
        XCTAssertTrue(result.preview.outer.allSatisfy { $0.x.isFinite && $0.y.isFinite })
        XCTAssertTrue(result.outline.bodyAreaPx.isFinite)
    }
    func testInvalidViewBoxesAreRejectedExplicitly() {
        for viewBox in ["0 0 0 10", "0 0 10 -1", "0 0 10", "0 0 10 10 20", "0 0 1e309 10", "0 0 10 10 ?", "1e308 0 1e308 10"] {
            XCTAssertThrowsError(try SVGOutlineReader.read(data: svg(triangle, attributes: "viewBox=\"\(viewBox)\"")), viewBox) { error in XCTAssertEqual(error as? SVGOutlineError, .invalidViewBox) }
        }
    }
    func testInputPointAndNestingLimitsRejectWholeDocument() {
        XCTAssertThrowsError(try SVGOutlineReader.read(data: Data(repeating: 32, count: SVGOutlineReader.maxSourceBytes + 1))) { error in XCTAssertEqual(error as? SVGOutlineError, .inputTooLarge(limit: SVGOutlineReader.maxSourceBytes)) }
        let excessivePoints = "<path d=\"M0 0 " + String(repeating: "L1 0 L0 1 ", count: SVGOutlineReader.maxFlattenedPoints / 2 + 1) + "Z\"/>"
        XCTAssertThrowsError(try SVGOutlineReader.read(data: svg(excessivePoints))) { error in XCTAssertEqual(error as? SVGOutlineError, .geometryTooLarge(limit: SVGOutlineReader.maxFlattenedPoints)) }
        let groups = SVGOutlineReader.maxNestingDepth + 1
        XCTAssertThrowsError(try SVGOutlineReader.read(data: svg(String(repeating: "<g>", count: groups) + triangle + String(repeating: "</g>", count: groups)))) { error in XCTAssertEqual(error as? SVGOutlineError, .nestingTooDeep(limit: SVGOutlineReader.maxNestingDepth)) }
    }
}
