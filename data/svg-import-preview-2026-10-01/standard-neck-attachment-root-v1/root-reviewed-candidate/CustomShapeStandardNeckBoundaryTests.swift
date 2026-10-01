import XCTest
import BalloonCore
@testable import BalloonSpace

/// Prepared tests. Root must compile and execute these against real production cut preparation.
final class CustomShapeStandardNeckBoundaryTests: XCTestCase {
    private let rectangle = #"<svg viewBox="0 0 200 50"><path d="M0 0 L200 0 L200 50 L0 50 Z"/></svg>"#
    private let identity = CustomShapeID(uuid: UUID(uuidString: "ab7288e1-8314-4fb8-a0d4-76aec6b34c13")!)
    private func cut(_ svg: String, base: CustomShapePoint = .init(x: 0.5, y: 1), dx: Double = 0, dy: Double = 1, depth: Double = 10, multiplier: Double = 1) throws -> CustomShapeNeckCutGeometry {
        let bytes = Data(svg.utf8)
        let f = try CustomShapeImportPreviewDocument.read(data: bytes).frame
        let options = try CustomShapeImportOptions(neckSelection: .nozzle(base: base, directionX: dx, directionY: dy), neckLengthMultiplier: multiplier, previewFrame: f)
        let input = try CustomShapeGeometryInput.prepare(id: identity, sourceSVG: bytes, expectedSourceSHA256: CustomShapeDigest.sha256(bytes), options: options)
        return try .prepare(input: input, cutDepthMeters: depth * input.conversionRecipe.metersPerSVGUnit, boundaryToleranceMeters: 1e-9)
    }
    private func recipe(height: Double = 0.02, segments: Int = 12, sha: String = "719c32043bfbc8c777c28e6caf27145a50c3c11e05dc4f760e5e48ed895c9eb3") -> CustomShapeStandardNeckBoundary.Recipe {
        .init(referenceRecipeID: "frozen-round-final-standard-vertical-tube-v1-2026-10-01", referenceSHA256: sha, transitionHeightMeters: height, transitionSegments: segments)
    }
    private func prepare(_ c: CustomShapeNeckCutGeometry) throws -> CustomShapeStandardNeckBoundary { try .prepare(cut: c, recipe: recipe()) }
    private func id(_ role: CustomShapeStandardNeckBoundary.Role, _ b: CustomShapeStandardNeckBoundary) -> Int { b.semantics.orderedMarks.first { $0.role == role }!.vertexID }
    private func local(_ p: Vector2, _ b: CustomShapeStandardNeckBoundary) -> Vector2 {
        let delta = p - b.cut.frame.cutCenter
        return Vector2(x: delta.dot(b.cut.frame.rightAxis), y: delta.dot(b.cut.frame.outwardAxis * -1))
    }
    private func point(_ actual: Vector2, _ expected: Vector2, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(actual.x, expected.x, accuracy: 1e-12, file: file, line: line)
        XCTAssertEqual(actual.y, expected.y, accuracy: 1e-12, file: file, line: line)
    }
    private func expect(_ e: CustomShapeStandardNeckBoundary.PreparationError, _ body: () throws -> Void, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try body(), file: file, line: line) { XCTAssertEqual($0 as? CustomShapeStandardNeckBoundary.PreparationError, e, file: file, line: line) }
    }
    func testFrozenSemanticCoordinatesUseActualFinalStandardNotDesignWidths() throws {
        let b = try prepare(cut(rectangle))
        // Independently read coordinates from frozen mesh SHA719c..., centered at tube top midpoint.
        point(local(b.outer[id(.rightLip, b)], b), Vector2(x: 0.0019737177138655633, y: -0.04729399908899914))
        point(local(b.outer[id(.leftLip, b)], b), Vector2(x: -0.0019398005775465021, y: -0.04729399908899914))
        let lips = b.semantics.lips.map { b.outer[$0] }, knots = b.semantics.knot.map { b.outer[$0] }
        XCTAssertEqual(hypot(lips[0].x - lips[1].x, lips[0].y - lips[1].y), 0.003913518291412066, accuracy: 1e-12)
        XCTAssertEqual(hypot(knots[0].x - knots[1].x, knots[0].y - knots[1].y), 0.011687219716268674, accuracy: 1e-12)
        XCTAssertEqual(b.stage, .standardBoundaryPrepared)
        XCTAssertEqual(b.semantics.nozzleVertices.count, 6)
        XCTAssertEqual(b.semantics.nozzleRoots, [b.semantics.nozzleVertices.first!, b.semantics.nozzleVertices.last!])
    }
    func testActualCutEndpointsAndBodyVertexOrderAndOriginalEdgesSurvive() throws {
        let c = try cut(rectangle), b = try prepare(c)
        XCTAssertEqual(b.outer[id(.leftBodyJoin, b)], c.frame.left.point)
        XCTAssertEqual(b.outer[id(.rightBodyJoin, b)], c.frame.right.point)
        XCTAssertEqual(Array(b.outer.prefix(c.remainingOuter.count)), c.remainingOuter)
        let kept = b.vertexSources.compactMap { source -> Int? in if case .originalOuterVertex(let index) = source { return index }; return nil }
        XCTAssertEqual(kept, c.retainedOriginalVertexIndices)
        for (i, source) in b.vertexSources.enumerated() { if case .originalOuterVertex(let index) = source { XCTAssertEqual(b.outer[i], c.input.outer[index]) } }
        XCTAssertEqual(b.edgeSources.count, b.outer.count)
        for i in 0..<(c.remainingOuter.count - 1) {
            guard case .originalOuterEdge(let e, let f0, let f1) = b.edgeSources[i] else { return XCTFail("missing source edge") }
            let a = c.input.outer[e], delta = c.input.outer[(e + 1) % c.input.outer.count] - a
            point(b.outer[i], a + delta * f0)
            point(b.outer[i + 1], a + delta * f1)
        }
    }
    func testUnaffectedHolePointsWindingAndIndicesAreExact() throws {
        let svg = #"<svg viewBox="0 0 100 100"><path fill-rule="evenodd" d="M0 0 L100 0 L100 100 L0 100 Z M40 20 L60 20 L60 40 L40 40 Z M10 30 L20 30 L20 40 L10 40 Z"/></svg>"#
        let c = try cut(svg), b = try prepare(c)
        XCTAssertEqual(b.holes, c.input.holes)
        XCTAssertEqual(b.holeOriginalVertexIndices, c.input.holes.map { Array($0.indices) })
        XCTAssertEqual(b.holeOriginalEdgeIndices, c.input.holes.map { Array($0.indices) })
    }
    func testAsymmetricCutRetainsSelectedAxisAndActualMidpointOffset() throws {
        let svg = #"<svg viewBox="0 0 100 100"><path d="M0 0 L100 0 L70 100 Z"/></svg>"#
        let c = try cut(svg, base: .init(x: 0.7, y: 1), depth: 25)
        let b = try CustomShapeStandardNeckBoundary.prepare(cut: c, recipe: recipe(height: 0.01))
        let s = c.input.conversionRecipe.metersPerSVGUnit
        XCTAssertEqual(b.cutMidpointLateralOffsetMeters, -5 * s, accuracy: 1e-12)
        XCTAssertEqual(b.cut.frame, c.frame)
        XCTAssertEqual(b.actualCutMidpoint, (c.frame.left.point + c.frame.right.point) / 2)
        XCTAssertNotEqual(b.actualCutMidpoint, c.frame.cutCenter)
        XCTAssertLessThan(local(b.outer[id(.leftBodyJoin, b)], b).x, -0.00725)
        XCTAssertGreaterThan(local(b.outer[id(.rightBodyJoin, b)], b).x, 0.00725)
    }
    func testLengthMultiplierOnlyChangesTubeAxialLengthAndBottomRigidTranslation() throws {
        let low = try prepare(cut(rectangle, multiplier: 0.6)), high = try prepare(cut(rectangle, multiplier: 1.5))
        XCTAssertEqual(low.cut.remainingOuter, high.cut.remainingOuter)
        XCTAssertEqual(low.cut.holes, high.cut.holes)
        let pairs: [(CustomShapeStandardNeckBoundary.Role, CustomShapeStandardNeckBoundary.Role)] = [(.leftTubeTop, .leftTubeBottom), (.rightTubeTop, .rightTubeBottom)]
        for side in pairs {
            let ltop = local(low.outer[id(side.0, low)], low), htop = local(high.outer[id(side.0, high)], high)
            let lbottom = local(low.outer[id(side.1, low)], low), hbottom = local(high.outer[id(side.1, high)], high)
            XCTAssertEqual(ltop.x, htop.x, accuracy: 1e-12)
            XCTAssertEqual((htop.y - hbottom.y) / (ltop.y - lbottom.y), 1.5 / 0.6, accuracy: 1e-12)
            XCTAssertEqual(lbottom.x, hbottom.x, accuracy: 1e-12)
        }
        let lowTopMidpoint = (local(low.outer[id(.leftTubeTop, low)], low) + local(low.outer[id(.rightTubeTop, low)], low)) / 2
        let highTopMidpoint = (local(high.outer[id(.leftTubeTop, high)], high) + local(high.outer[id(.rightTubeTop, high)], high)) / 2
        point(lowTopMidpoint, highTopMidpoint)
        // All reference vertices before each tube bottom have identical pairwise differences.
        for roles in [[CustomShapeStandardNeckBoundary.Role.leftLip, .leftKnot, .leftRoot, .leftTubeBottom], [.rightLip, .rightKnot, .rightRoot, .rightTubeBottom]] {
            let first = roles[0]
            for role in roles.dropFirst() {
                point(local(low.outer[id(role, low)] - low.outer[id(first, low)] + low.cut.frame.cutCenter, low), local(high.outer[id(role, high)] - high.outer[id(first, high)] + high.cut.frame.cutCenter, high))
            }
        }
        XCTAssertEqual(low.semantics.orderedMarks, high.semantics.orderedMarks)
    }
    func testAllClosingAndMouthVerticesAcrossBothSidesHaveOneCommonRigidTranslation() throws {
        let low = try prepare(cut(rectangle, multiplier: 0.6)), high = try prepare(cut(rectangle, multiplier: 1.5))
        // Reference IDs0...8 and165...157 include both tube-bottom endpoints; explicit frozen identity, not output IDs.
        let referenceIDs = Set(Array(0...8) + Array(157...165))
        func referenceMap(_ b: CustomShapeStandardNeckBoundary) -> [Int: Vector2] {
            var result: [Int: Vector2] = [:]
            for (i, source) in b.vertexSources.enumerated() {
                if case .frozenStandardVertex(let referenceID) = source, referenceIDs.contains(referenceID) { result[referenceID] = local(b.outer[i], b) }
            }
            return result
        }
        let l = referenceMap(low), h = referenceMap(high)
        XCTAssertEqual(Set(l.keys), referenceIDs)
        XCTAssertEqual(Set(h.keys), referenceIDs)
        // Independently measured mean tube axial length from frozen points(8,21)and(157,144).
        let expectedShift = -0.9 * 0.014277966389620922
        for referenceID in referenceIDs { point(h[referenceID]! - l[referenceID]!, Vector2(x: 0, y: expectedShift)) }
        for a in referenceIDs { for b in referenceIDs { point(h[a]! - h[b]!, l[a]! - l[b]!) } }
    }
    func testReferenceLeftRightAxialOffsetsRemainDistinct() throws {
        let b = try prepare(cut(rectangle))
        let left = local(b.outer[id(.leftTubeTop, b)], b), right = local(b.outer[id(.rightTubeTop, b)], b)
        XCTAssertEqual(left.y - right.y, -0.00007286058751987312, accuracy: 1e-12)
        XCTAssertEqual(left.x, -0.0072500000000000064, accuracy: 1e-12)
        XCTAssertEqual(right.x, 0.0072500000000000064, accuracy: 1e-12)
    }
    func testBoundaryWindingAndOrderedSemanticPathFollowBothSourceWindings() throws {
        let reverse = #"<svg viewBox="0 0 200 50"><path d="M0 50 L200 50 L200 0 L0 0 Z"/></svg>"#
        for svg in [rectangle, reverse] {
            let b = try prepare(cut(svg))
            XCTAssertEqual(Array(b.outer.prefix(b.cut.remainingOuter.count)), b.cut.remainingOuter)
            XCTAssertEqual(b.semantics.orderedMarks.map(\.vertexID), b.semantics.orderedMarks.map(\.vertexID).sorted())
            let n = b.outer.count, ids = b.semantics.nozzleVertices
            for i in 0..<(ids.count - 1) { XCTAssertEqual((ids[i] + 1) % n, ids[i + 1]) }
        }
    }
    func testRecipeAndResourceRejectionsKeepSpecificFailures() throws {
        let c = try cut(rectangle)
        for h in [Double.nan, .infinity, 0, -1, Double.greatestFiniteMagnitude] { expect(.invalidRecipe) { _ = try CustomShapeStandardNeckBoundary.prepare(cut: c, recipe: self.recipe(height: h)) } }
        expect(.invalidRecipe) { _ = try CustomShapeStandardNeckBoundary.prepare(cut: c, recipe: recipe(segments: 1)) }
        expect(.resourceLimit) { _ = try CustomShapeStandardNeckBoundary.prepare(cut: c, recipe: recipe(segments: Int.max)) }
        expect(.referenceDrift) { _ = try CustomShapeStandardNeckBoundary.prepare(cut: c, recipe: recipe(sha: "wrong")) }
    }
    func testTooNarrowCutDoesNotResizeReferenceOrBody() throws {
        let svg = #"<svg viewBox="0 0 100 100"><path d="M0 0 L100 0 L70 100 Z"/></svg>"#
        let c = try cut(svg, base: .init(x: 0.7, y: 1), depth: 0.01)
        expect(.cutTooNarrow) { _ = try prepare(c) }
    }
    func testBodyEdgeTurningBackTowardAxisIsRejectedWithoutClamp() throws {
        let svg = #"<svg viewBox="0 0 100 100"><path d="M10 0 L90 0 L100 100 L0 100 Z"/></svg>"#
        let c = try cut(svg)
        expect(.unsupportedBodyTangent) { _ = try prepare(c) }
    }
    func testExcessTransitionHeightIsRejectedWhenCubicCannotStayMonotone() throws {
        let svg = #"<svg viewBox="0 0 100 100"><path d="M0 0 L100 0 L70 100 Z"/></svg>"#
        let c = try cut(svg, base: .init(x: 0.7, y: 1), depth: 25)
        expect(.transitionNotMonotone) { _ = try CustomShapeStandardNeckBoundary.prepare(cut: c, recipe: recipe(height: 100)) }
    }
    func testCutReconstructionTamperIsRejected() throws {
        let c = try cut(rectangle)
        let bad = CustomShapeNeckCutGeometry(input: c.input, requestedSelection: c.requestedSelection, projection: c.projection, frame: c.frame, cutDepthMeters: c.cutDepthMeters, boundaryToleranceMeters: c.boundaryToleranceMeters, arithmeticGuardMeters: c.arithmeticGuardMeters, remainingOuter: Array(c.remainingOuter.reversed()), removedCap: c.removedCap, retainedOriginalVertexIndices: c.retainedOriginalVertexIndices, removedOriginalVertexIndices: c.removedOriginalVertexIndices, holes: c.holes)
        expect(.cutDrift) { _ = try prepare(bad) }
    }
    func testRigidQuarterTurnUsesProperFrameAndSameReferenceAndBodyIndices() throws {
        let rotated = #"<svg viewBox="0 0 50 200"><g transform="translate(50 0) rotate(90)"><path d="M0 0 L200 0 L200 50 L0 50 Z"/></g></svg>"#
        let a = try prepare(cut(rectangle)), b = try prepare(cut(rotated, base: .init(x: 0, y: 0.5), dx: -1, dy: 0))
        XCTAssertEqual(a.outer.count, b.outer.count)
        // SVG quarter-turn uses floating-point trigonometry; identities are exact, interpolated fractions are approximate.
        XCTAssertEqual(a.vertexSources.count, b.vertexSources.count)
        for (lhs, rhs) in zip(a.vertexSources, b.vertexSources) {
            switch (lhs, rhs) {
            case let (.originalOuterVertex(x), .originalOuterVertex(y)): XCTAssertEqual(x, y)
            case let (.originalOuterEdge(e, f), .originalOuterEdge(ee, ff)):
                XCTAssertEqual(e, ee); XCTAssertEqual(f, ff, accuracy: 1e-12)
            case let (.frozenStandardVertex(x), .frozenStandardVertex(y)): XCTAssertEqual(x, y)
            case let (.generatedWaist(side, sample), .generatedWaist(otherSide, otherSample)):
                XCTAssertEqual(side, otherSide); XCTAssertEqual(sample, otherSample)
            default: XCTFail("vertex provenance role changed under rotation")
            }
        }
        XCTAssertEqual(a.edgeSources.count, b.edgeSources.count)
        for (lhs, rhs) in zip(a.edgeSources, b.edgeSources) {
            switch (lhs, rhs) {
            case let (.originalOuterEdge(e, f, t), .originalOuterEdge(ee, ff, tt)):
                XCTAssertEqual(e, ee); XCTAssertEqual(f, ff, accuracy: 1e-12); XCTAssertEqual(t, tt, accuracy: 1e-12)
            case (.generatedAttachment, .generatedAttachment): break
            default: XCTFail("edge provenance role changed under rotation")
            }
        }
        XCTAssertEqual(a.semantics.orderedMarks, b.semantics.orderedMarks)
        for i in a.outer.indices { point(b.outer[i], Vector2(x: a.outer[i].y, y: -a.outer[i].x)) }
        let x = b.cut.frame.rightAxis, y = b.cut.frame.outwardAxis * -1
        XCTAssertEqual(x.x * y.y - x.y * y.x, 1, accuracy: 1e-12)
    }
}
