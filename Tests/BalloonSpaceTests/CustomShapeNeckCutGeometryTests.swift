import XCTest
import BalloonCore
@testable import BalloonSpace

final class CustomShapeNeckCutGeometryTests: XCTestCase {
    private let rectangle = #"<svg viewBox="0 0 200 50"><path d="M0 0 L200 0 L200 50 L0 50 Z"/></svg>"#
    private let identity = CustomShapeID(uuid: UUID(uuidString: "b47269fa-0890-499d-b83a-a656844af924")!)
    private func input(_ svg: String, base: CustomShapePoint = .init(x: 0.5, y: 1), dx: Double = 0, dy: Double = 1, multiplier: Double = 1) throws -> CustomShapeGeometryInput {
        let bytes = Data(svg.utf8)
        let frame = try CustomShapeImportPreviewDocument.read(data: bytes).frame
        let options = try CustomShapeImportOptions(neckSelection: .nozzle(base: base, directionX: dx, directionY: dy), neckLengthMultiplier: multiplier, previewFrame: frame)
        return try .prepare(id: identity, sourceSVG: bytes, expectedSourceSHA256: CustomShapeDigest.sha256(bytes), options: options)
    }
    private func cut(_ input: CustomShapeGeometryInput, sourceDepth: Double = 10) throws -> CustomShapeNeckCutGeometry {
        try .prepare(input: input, cutDepthMeters: sourceDepth * input.conversionRecipe.metersPerSVGUnit, boundaryToleranceMeters: 1e-9)
    }
    private func point(_ actual: Vector2, _ expected: Vector2, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(actual.x, expected.x, accuracy: 1e-12, file: file, line: line)
        XCTAssertEqual(actual.y, expected.y, accuracy: 1e-12, file: file, line: line)
    }
    private func area(_ p: [Vector2]) -> Double {
        abs(p.indices.reduce(0) { $0 + p[$1].x * p[($1 + 1) % p.count].y - p[($1 + 1) % p.count].x * p[$1].y }) / 2
    }
    private func expect(_ error: CustomShapeNeckCutGeometry.PreparationError, _ body: () throws -> Void, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try body(), file: file, line: line) { XCTAssertEqual($0 as? CustomShapeNeckCutGeometry.PreparationError, error, file: file, line: line) }
    }
    private func changed(_ value: CustomShapeGeometryInput, source: Data? = nil, options: CustomShapeImportOptions? = nil, outer: [Vector2]? = nil, holes: [[Vector2]]? = nil, selection: CustomShapeGeometryInput.Selection? = nil, recipe: CustomShapeGeometryInput.ConversionRecipe? = nil) -> CustomShapeGeometryInput {
        .init(id: value.id, sourceSVG: source ?? value.sourceSVG, sourceSHA256: value.sourceSHA256, requestedOptions: options ?? value.requestedOptions, conversionRecipe: recipe ?? value.conversionRecipe, outer: outer ?? value.outer, holes: holes ?? value.holes, selection: selection ?? value.selection)
    }

    func testRectangleHasActualIntersectionsOriginalIndicesAndAreaConservation() throws {
        let value = try input(rectangle), result = try cut(value), s = value.conversionRecipe.metersPerSVGUnit
        point(result.frame.anchor, Vector2(x: 0, y: -25 * s))
        point(result.frame.cutCenter, Vector2(x: 0, y: -15 * s))
        point(result.frame.outwardAxis, Vector2(x: 0, y: -1))
        point(result.frame.rightAxis, Vector2(x: 1, y: 0))
        point(result.frame.left.point, Vector2(x: -100 * s, y: -15 * s))
        point(result.frame.right.point, Vector2(x: 100 * s, y: -15 * s))
        XCTAssertEqual(result.frame.left.originalEdgeIndex, 3)
        XCTAssertEqual(result.frame.left.fractionAlongOriginalEdge, 0.2, accuracy: 1e-12)
        XCTAssertEqual(result.frame.right.originalEdgeIndex, 1)
        XCTAssertEqual(result.frame.right.fractionAlongOriginalEdge, 0.8, accuracy: 1e-12)
        XCTAssertEqual(result.removedOriginalVertexIndices, [2, 3])
        XCTAssertEqual(result.retainedOriginalVertexIndices, [0, 1])
        XCTAssertEqual(result.remainingOuter.count, 4)
        XCTAssertEqual(result.removedCap.count, 4)
        XCTAssertEqual(area(result.remainingOuter), 8000 * s * s, accuracy: 1e-12)
        XCTAssertEqual(area(result.removedCap), 2000 * s * s, accuracy: 1e-12)
        XCTAssertEqual(area(result.remainingOuter) + area(result.removedCap), area(value.outer), accuracy: 1e-12)
        for (offset, index) in result.retainedOriginalVertexIndices.enumerated() { XCTAssertEqual(result.remainingOuter[offset + 1], value.outer[index]) }
        for (offset, index) in result.removedOriginalVertexIndices.enumerated() { XCTAssertEqual(result.removedCap[offset + 1], value.outer[index]) }
        XCTAssertEqual(result.requestedSelection, value.selection)
        XCTAssertEqual(result.input, value)
        XCTAssertEqual(result.stage, .cutPrepared)
    }

    func testRotatedNonSquareSourceUsesResolvedGeometry() throws {
        let svg = #"<svg viewBox="-30 60 100 60"><g transform="translate(40 70) rotate(90) scale(2 3)"><path d="M0 0 L10 0 L10 20 L0 20 Z"/></g></svg>"#
        let value = try input(svg, base: .init(x: 0.4, y: 0.5)), result = try cut(value, sourceDepth: 4), s = value.conversionRecipe.metersPerSVGUnit
        point(result.frame.anchor, Vector2(x: 0, y: -10 * s))
        point(result.frame.left.point, Vector2(x: -30 * s, y: -6 * s))
        point(result.frame.right.point, Vector2(x: 30 * s, y: -6 * s))
        XCTAssertEqual(area(result.removedCap), 240 * s * s, accuracy: 1e-12)
    }

    func testManualDiagonalCornerUsesActualNonSquareDirectionAndTriangularCap() throws {
        // Frame deltas (0.25,1) are (50,50) SVG units, hence the actual 45-degree outward axis.
        let value = try input(rectangle, base: .init(x: 1, y: 1), dx: 0.25, dy: 1)
        let s = value.conversionRecipe.metersPerSVGUnit
        let result = try cut(value, sourceDepth: 10 * sqrt(2))
        point(result.frame.outwardAxis, Vector2(x: 1 / sqrt(2), y: -1 / sqrt(2)))
        point(result.frame.cutCenter, Vector2(x: 90 * s, y: -15 * s))
        point(result.frame.left.point, Vector2(x: 80 * s, y: -25 * s))
        point(result.frame.right.point, Vector2(x: 100 * s, y: -5 * s))
        XCTAssertEqual(result.removedOriginalVertexIndices, [2])
        XCTAssertEqual(result.remainingOuter.count, 5)
        XCTAssertEqual(result.removedCap.count, 3)
        XCTAssertEqual(area(result.removedCap), 200 * s * s, accuracy: 1e-12)
        XCTAssertEqual(area(result.remainingOuter) + area(result.removedCap), area(value.outer), accuracy: 1e-12)
    }

    func testReferenceFrameIsProperRigidRotationForDownwardAndDiagonalAxes() throws {
        let downward = try cut(input(rectangle))
        let diagonal = try cut(input(rectangle, base: .init(x: 1, y: 1), dx: 0.25, dy: 1), sourceDepth: 10 * sqrt(2))
        point(downward.frame.rightAxis, Vector2(x: 1, y: 0))
        point(diagonal.frame.rightAxis, Vector2(x: 1 / sqrt(2), y: 1 / sqrt(2)))
        for result in [downward, diagonal] {
            let u = result.frame.rightAxis
            let v = result.frame.outwardAxis * -1
            // Independent determinant and orthonormality checks, not computed by the cut implementation.
            XCTAssertEqual(u.x * v.y - u.y * v.x, 1, accuracy: 1e-12)
            XCTAssertEqual(u.dot(v), 0, accuracy: 1e-12)
            XCTAssertEqual(u.dot(u), 1, accuracy: 1e-12)
            XCTAssertEqual(v.dot(v), 1, accuracy: 1e-12)
            XCTAssertLessThan((result.frame.left.point - result.frame.cutCenter).dot(u), 0)
            XCTAssertGreaterThan((result.frame.right.point - result.frame.cutCenter).dot(u), 0)
        }
    }

    func testAutomaticUniqueTriangleCornerValidatesSameReaderSuggestion() throws {
        let bytes = Data(#"<svg viewBox="0 0 100 100"><path d="M0 0 L100 0 L70 90 Z"/></svg>"#.utf8)
        let value = try CustomShapeGeometryInput.prepare(id: identity, sourceSVG: bytes, expectedSourceSHA256: CustomShapeDigest.sha256(bytes), options: CustomShapeImportOptions())
        let result = try cut(value, sourceDepth: 9), s = value.conversionRecipe.metersPerSVGUnit
        guard case .automaticStandard(let suggestion) = value.selection else { return XCTFail("automatic") }
        XCTAssertEqual(result.frame.anchor, suggestion.base)
        XCTAssertEqual(result.frame.outwardAxis, suggestion.direction)
        XCTAssertEqual(Set(result.projection.originalEdgeIndices), Set([1, 2]))
        point(result.frame.left.point, Vector2(x: 13 * s, y: -36 * s))
        point(result.frame.right.point, Vector2(x: 23 * s, y: -36 * s))
        XCTAssertEqual(area(result.removedCap), 45 * s * s, accuracy: 1e-12)
        XCTAssertEqual(area(result.remainingOuter) + area(result.removedCap), area(value.outer), accuracy: 1e-12)
    }

    func testAutomaticRectangleCornerIsRejectedWithoutMovingSuggestion() throws {
        let bytes = Data(rectangle.utf8)
        let value = try CustomShapeGeometryInput.prepare(id: identity, sourceSVG: bytes, expectedSourceSHA256: CustomShapeDigest.sha256(bytes), options: CustomShapeImportOptions())
        expect(.axisNotOutward) { _ = try cut(value) }
    }

    func testBoundaryProjectionReportsRequestAppliedAndDistance() throws {
        let value = try input(rectangle, base: .init(x: 0.5, y: 1 - 1e-8))
        let s = value.conversionRecipe.metersPerSVGUnit
        let result = try CustomShapeNeckCutGeometry.prepare(input: value, cutDepthMeters: 10 * s, boundaryToleranceMeters: 1e-8)
        guard case .nozzle(let request) = value.selection else { return XCTFail("manual") }
        XCTAssertEqual(result.projection.requestedPoint, request.base)
        point(result.projection.appliedPoint, Vector2(x: 0, y: -25 * s))
        XCTAssertEqual(result.projection.distanceMeters, 50e-8 * s, accuracy: 1e-12)
        XCTAssertEqual(result.requestedSelection, value.selection)
        XCTAssertEqual(result.input.requestedOptions, value.requestedOptions)
        expect(.baseOffOuterBoundary) { _ = try CustomShapeNeckCutGeometry.prepare(input: value, cutDepthMeters: 10 * s, boundaryToleranceMeters: 1e-12) }
    }

    func testInteriorAndViewBoxWhitespaceAreRejected() throws {
        expect(.baseOffOuterBoundary) { _ = try cut(input(rectangle, base: .init(x: 0.5, y: 0.5))) }
        let svg = #"<svg viewBox="0 0 200 200"><path d="M50 50 L150 50 L150 150 L50 150 Z"/></svg>"#
        expect(.baseOffOuterBoundary) { _ = try cut(input(svg, base: .init(x: 0.5, y: 1))) }
    }

    func testInwardAndTangentDirectionsAreRejected() throws {
        expect(.axisNotOutward) { _ = try cut(input(rectangle, dy: -1)) }
        expect(.axisNotOutward) { _ = try cut(input(rectangle, dx: 1, dy: 0)) }
    }

    func testConcaveFourCrossingsAreRejected() throws {
        let svg = #"<svg viewBox="0 0 100 100"><path d="M0 0 L30 0 L30 80 L70 80 L70 0 L100 0 L100 100 L0 100 Z"/></svg>"#
        expect(.ambiguousCut) { _ = try cut(input(svg, base: .init(x: 0.2, y: 1)), sourceDepth: 50) }
    }

    func testCutThroughVertexIsRejectedWithoutPerturbingDepth() throws {
        let svg = #"<svg viewBox="0 0 100 100"><path d="M0 0 L100 0 L100 70 L90 100 L0 100 Z"/></svg>"#
        expect(.ambiguousCut) { _ = try cut(input(svg), sourceDepth: 30) }
    }

    func testUnaffectedHolesRetainEveryOriginalPointAndWinding() throws {
        let svg = #"<svg viewBox="0 0 100 100"><path fill-rule="evenodd" d="M0 0 L100 0 L100 100 L0 100 Z M40 30 L60 30 L60 50 L40 50 Z M10 20 L20 20 L20 30 L10 30 Z"/></svg>"#
        let value = try input(svg), result = try cut(value)
        XCTAssertEqual(value.holes.count, 2)
        XCTAssertEqual(result.holes, value.holes)
        XCTAssertEqual(area(result.remainingOuter) + area(result.removedCap), area(value.outer), accuracy: 1e-12)
        for h in value.holes.indices { for p in value.holes[h].indices { XCTAssertEqual(result.holes[h][p], value.holes[h][p]) } }
    }

    func testHoleCrossingOrTouchingCutAndHoleEntirelyInCapAreRejected() throws {
        for path in ["M40 85 L60 85 L60 95 L40 95 Z", "M40 80 L60 80 L60 90 L40 90 Z", "M40 92 L60 92 L60 98 L40 98 Z"] {
            let svg = "<svg viewBox=\"0 0 100 100\"><path fill-rule=\"evenodd\" d=\"M0 0 L100 0 L100 100 L0 100 Z \(path)\"/></svg>"
            expect(.holeAffected) { _ = try cut(input(svg)) }
        }
    }

    func testBaseOnHoleBoundaryIsRejected() throws {
        let svg = #"<svg viewBox="0 0 100 100"><path fill-rule="evenodd" d="M0 0 L100 0 L100 100 L0 100 Z M40 30 L60 30 L60 50 L40 50 Z"/></svg>"#
        expect(.baseOffOuterBoundary) { _ = try cut(input(svg, base: .init(x: 0.5, y: 0.5))) }
    }

    func testSelfIntersectingNonzeroAreaOuterIsRejected() throws {
        let svg = #"<svg viewBox="0 0 100 100"><path d="M0 0 L100 100 L0 100 L100 0 L100 50 Z"/></svg>"#
        expect(.invalidTopology) { _ = try cut(input(svg)) }
    }

    func testDepthAndToleranceAreExplicitFinitePositiveAndBounded() throws {
        let value = try input(rectangle), s = value.conversionRecipe.metersPerSVGUnit
        for depth in [Double.nan, .infinity, -.infinity, 0, -1, 50 * s, 51 * s, 1e-20] {
            expect(.invalidParameters) { _ = try CustomShapeNeckCutGeometry.prepare(input: value, cutDepthMeters: depth, boundaryToleranceMeters: 1e-9) }
        }
        for tolerance in [Double.nan, .infinity, -.infinity, 0, -1, s, 10 * s / 15] {
            expect(.invalidParameters) { _ = try CustomShapeNeckCutGeometry.prepare(input: value, cutDepthMeters: 10 * s, boundaryToleranceMeters: tolerance) }
        }
    }

    func testGeometrySelectionHoleAndRecipeTamperAreRejectedAfterReparse() throws {
        let value = try input(rectangle)
        var outer = value.outer; outer[0].x += 0.0001
        let c = value.conversionRecipe
        let recipe = CustomShapeGeometryInput.ConversionRecipe(sizePolicyRevision: c.sizePolicyRevision + "changed", frame: c.frame, bodyBoundsSVG: c.bodyBoundsSVG, originSVG: c.originSVG, metersPerSVGUnit: c.metersPerSVGUnit, netMaterialAreaSVG: c.netMaterialAreaSVG, targetNetMaterialAreaSquareMeters: c.targetNetMaterialAreaSquareMeters, neckLengthMultiplier: c.neckLengthMultiplier)
        let selection = CustomShapeGeometryInput.Selection.nozzle(request: .init(base: .zero, direction: Vector2(x: 0, y: -1)))
        for tampered in [changed(value, outer: outer), changed(value, holes: [[.zero, Vector2(x: 1, y: 0), Vector2(x: 0, y: 1)]]), changed(value, selection: selection), changed(value, recipe: recipe)] {
            expect(.inputDrift) { _ = try cut(tampered) }
        }
    }

    func testSourceAndFrameTamperKeepOriginalFailure() throws {
        let value = try input(rectangle)
        XCTAssertThrowsError(try cut(changed(value, source: value.sourceSVG + Data("\n".utf8)))) {
            XCTAssertEqual($0 as? CustomShapeGeometryInput.PreparationError, .sourceHashMismatch)
        }
        let f = value.conversionRecipe.frame
        let wrongFrame = CustomShapePreviewFrame(basis: f.basis, minX: f.minX + 1, minY: f.minY, width: f.width, height: f.height)
        let options = try CustomShapeImportOptions(neckSelection: value.requestedOptions.neckSelection, previewFrame: wrongFrame)
        XCTAssertThrowsError(try cut(changed(value, options: options))) {
            XCTAssertEqual($0 as? CustomShapeGeometryInput.PreparationError, .frameMismatch)
        }
    }

    func testMultiplierIsRecordedWithoutStretchingCutOrChangingRequests() throws {
        let a = try cut(input(rectangle, multiplier: 0.6)), b = try cut(input(rectangle, multiplier: 1.5))
        XCTAssertEqual(a.frame, b.frame)
        XCTAssertEqual(a.remainingOuter, b.remainingOuter)
        XCTAssertEqual(a.removedCap, b.removedCap)
        XCTAssertEqual(a.input.conversionRecipe.neckLengthMultiplier, 0.6)
        XCTAssertEqual(b.input.conversionRecipe.neckLengthMultiplier, 1.5)
    }

    func testResourceLimitRejectsRealPreparedSourceBeforeQuadraticGeometryChecks() throws {
        let count = CustomShapeNeckCutGeometry.maximumTotalLoopVertices + 1
        let vertices = (0..<count).map { i -> String in
            let angle = 2 * Double.pi * Double(i) / Double(count)
            return "\(i == 0 ? "M" : "L")\(50 + 40 * cos(angle)) \(50 + 40 * sin(angle))"
        }.joined(separator: " ")
        let svg = "<svg viewBox=\"0 0 100 100\"><path d=\"\(vertices) Z\"/></svg>"
        let bytes = Data(svg.utf8)
        let value = try CustomShapeGeometryInput.prepare(id: identity, sourceSVG: bytes, expectedSourceSHA256: CustomShapeDigest.sha256(bytes), options: CustomShapeImportOptions())
        XCTAssertEqual(value.outer.count, count)
        expect(.resourceLimit) { _ = try cut(value) }
    }

    func testPreserveSelectionNeedsRecognitionAndRetainsRequest() throws {
        let bytes = Data(rectangle.utf8)
        let frame = try CustomShapeImportPreviewDocument.read(data: bytes).frame
        let options = try CustomShapeImportOptions(neckSelection: .preserveSVGNeck(region: [.init(x: 0.4, y: 0.8), .init(x: 0.6, y: 0.8), .init(x: 0.5, y: 1)]), previewFrame: frame)
        let value = try CustomShapeGeometryInput.prepare(id: identity, sourceSVG: bytes, expectedSourceSHA256: CustomShapeDigest.sha256(bytes), options: options)
        expect(.needsRecognition(selection: value.selection)) { _ = try cut(value) }
    }
}
