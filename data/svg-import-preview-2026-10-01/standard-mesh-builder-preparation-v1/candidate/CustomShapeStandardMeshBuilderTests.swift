import XCTest
import BalloonCore
import BalloonMeshKit
@testable import BalloonSpace

/// Preparation candidate; Root compiles/runs, this agent performs static review only.
final class CustomShapeStandardMeshBuilderTests: XCTestCase {
    typealias Builder = CustomShapeStandardMeshBuilder
    private let rectangle = #"<svg viewBox="0 0 200 50"><path d="M0 0 L200 0 L200 50 L0 50 Z"/></svg>"#
    private var limits: Builder.Limits {
        .init(boundaryVertices: 4096, regions: 32, regionEdges: 16384, latticeCandidates: 10000,
              totalVertices: 12000, triangles: 24000, denseWeightCells: 10000000,
              quadraticPairs: 100000000, recoveryScanProxy: 100000000000000)
    }
    private var accuracy: Builder.Accuracy { .init(positionMeters: 1e-9, relativeArea: 1e-8, weightSum: 1e-8) }
    private var material: Builder.Material {
        .init(lambdaMax: 5.805714285714285, nozzleLambdaStd: 1.15, nozzleThicknessScale: 1,
              nozzleTipThickening: [2, 4], nozzleMaxStretchRatio: 2, nozzleTransitionLengthMeters: 0.01842420974433299)
    }
    private var triangulation: Triangulator.Options {
        var o = Triangulator.Options(); o.steinerSpacingFactor = 1; o.boundaryClearance = 0.25; return o
    }
    private func boundary(_ svg: String? = nil, multiplier: Double = 1) throws -> CustomShapeStandardNeckBoundary {
        let bytes = Data((svg ?? rectangle).utf8)
        let frame = try CustomShapeImportPreviewDocument.read(data: bytes).frame
        let options = try CustomShapeImportOptions(neckSelection: .nozzle(base: .init(x: 0.5, y: 1), directionX: 0, directionY: 1), neckLengthMultiplier: multiplier, previewFrame: frame)
        let input = try CustomShapeGeometryInput.prepare(id: .init(uuid: UUID(uuidString: "ae5adf51-8c83-4cc8-b2d1-b0017393cb5c")!), sourceSVG: bytes,
                                                        expectedSourceSHA256: CustomShapeDigest.sha256(bytes), options: options)
        let cut = try CustomShapeNeckCutGeometry.prepare(input: input, cutDepthMeters: 10 * input.conversionRecipe.metersPerSVGUnit, boundaryToleranceMeters: 1e-9)
        return try .prepare(cut: cut, recipe: .init(referenceRecipeID: FrozenRoundStandardNeckProfile.recipeID, referenceSHA256: FrozenRoundStandardNeckProfile.sourceSHA256, transitionHeightMeters: 0.02, transitionSegments: 12))
    }
    /// Test fixture only: a real single-region complement of the six-point nozzle.
    /// This is not an arbitrary-SVG automatic partition policy.
    private func specification(_ b: CustomShapeStandardNeckBoundary) -> Builder.RegionSpecification {
        let n = b.outer.count, nozzle = b.semantics.nozzleVertices
        var ids = [nozzle.last!], v = nozzle.last!
        repeat { v = (v + 1) % n; ids.append(v) } while v != nozzle.first!
        let flattened = b.outer + b.holes.flatMap { $0 }
        var start = n
        for hole in b.holes {
            var holeIDs = Array(start..<(start + hole.count))
            // A chamber's outer walk and hole walk have opposite orientation.
            if (PolygonMath.signedArea(of: flattened, indices: ids) > 0) == (PolygonMath.signedArea(hole) > 0) { holeIDs.reverse() }
            var best = Double.infinity, oi = 0, hi = 0
            for i in ids.indices { for j in holeIDs.indices {
                let d = flattened[ids[i]].distance(to: flattened[holeIDs[j]])
                if d < best { best = d; oi = i; hi = j }
            } }
            let ring = Array(holeIDs[hi...]) + Array(holeIDs[..<hi])
            ids.insert(contentsOf: ring + [ring[0], ids[oi]], at: oi + 1)
            start += hole.count
        }
        var c = PlannedChamber(name: "body", kind: .blob, vertexIDs: ids, lambdaStd: 4.354285714285713, adjacentThroats: ["nozzle"], adjacentChambers: [])
        c.lambdaStdExplicit = true; c.thicknessScale = 1; c.maxLambdaFraction = 0.985
        return .init(chambers: [c], nonNozzleThroats: [], nozzleNeighbor: "body")
    }
    private func prepare(_ b: CustomShapeStandardNeckBoundary, specification s: Builder.RegionSpecification? = nil, options: Triangulator.Options? = nil) throws -> Builder.Prepared {
        try Builder.prepare(boundary: b, regions: s ?? specification(b), material: material,
                            triangulation: options ?? triangulation, accuracy: accuracy, limits: limits)
    }
    private func rejected(_ error: Builder.PreparationError, _ run: () throws -> Void, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try run(), file: file, line: line) { XCTAssertEqual($0 as? Builder.PreparationError, error, file: file, line: line) }
    }
    func testRealBoundaryProducesOnlyPreparedStageAndPreservesAllFortyFourPoints() throws {
        let b = try boundary(), p = try prepare(b)
        XCTAssertEqual(p.stage, .standardMeshPrepared)
        XCTAssertEqual(p.mapping.frozenStandardIDs.count, 44)
        XCTAssertEqual(p.plan.positions.count, b.outer.count)
        for oldID in b.outer.indices { XCTAssertEqual(p.plan.positions[p.mapping.oldToNew[oldID]], b.outer[oldID]) }
        for (newID, oldID) in p.mapping.newToOld.enumerated() { XCTAssertEqual(p.mapping.oldToNew[oldID], newID) }
        XCTAssertFalse(p.interior.interiorPoints.isEmpty)
        rejected(.incompleteDerivedFields) { _ = try p.standardSSFInputBytes() }
    }
    func testRolesUseActualMarksAndNozzleRootEndpoints() throws {
        let b = try boundary(), p = try prepare(b)
        for mark in b.semantics.orderedMarks { XCTAssertEqual(p.mapping.roleIDs[mark.role], p.mapping.oldToNew[mark.vertexID]) }
        XCTAssertEqual(p.plan.nozzle.lips, [p.mapping.roleIDs[.leftLip]!, p.mapping.roleIDs[.rightLip]!])
        XCTAssertEqual(p.plan.nozzle.knot, [p.mapping.roleIDs[.leftKnot]!, p.mapping.roleIDs[.rightKnot]!])
        let throat = try XCTUnwrap(p.plan.throats.first(where: \.isNozzle))
        XCTAssertEqual(Set([throat.vertexIDs.first!, throat.vertexIDs.last!]), Set([p.mapping.roleIDs[.leftRoot]!, p.mapping.roleIDs[.rightRoot]!]))
        XCTAssertEqual(throat.vertexIDs, p.plan.nozzle.vertices)
        XCTAssertNotEqual(p.plan.nozzle.lips, [p.plan.loops[0].count - 1, 0])
    }
    func testBothSourceWindingsNormalizeWithoutMovingAnyPointOrChangingEdges() throws {
        let reverse = #"<svg viewBox="0 0 200 50"><path d="M0 50 L200 50 L200 0 L0 0 Z"/></svg>"#
        for svg in [rectangle, reverse] {
            let b = try boundary(svg), p = try prepare(b)
            XCTAssertGreaterThan(PolygonMath.signedArea(p.plan.positions), 0)
            for edge in p.mapping.edges {
                let a = b.outer[edge.oldStartID], bb = b.outer[(edge.oldStartID + 1) % b.outer.count]
                let x = p.plan.positions[edge.newStartID], y = p.plan.positions[(edge.newStartID + 1) % p.plan.positions.count]
                XCTAssertEqual(x, edge.reversed ? bb : a); XCTAssertEqual(y, edge.reversed ? a : bb)
            }
        }
    }
    func testHoleWindingCoordinatesAndConstraintEdgesSurvive() throws {
        let svg = #"<svg viewBox="0 0 200 50"><path fill-rule="evenodd" d="M0 0 L200 0 L200 50 L0 50 Z M70 5 L90 5 L90 15 L70 15 Z"/></svg>"#
        let b = try boundary(svg), p = try prepare(b)
        let old = b.outer + b.holes.flatMap { $0 }
        XCTAssertEqual(p.plan.loops.count, 2)
        for loop in p.plan.loops.dropFirst() { XCTAssertLessThan(PolygonMath.signedArea(of: p.plan.positions, indices: Array(loop.start..<(loop.start + loop.count))), 0) }
        for i in old.indices { XCTAssertEqual(p.plan.positions[p.mapping.oldToNew[i]], old[i]) }
        // Production validator checks constraints, planarity, directed edge coverage,
        // positive triangles and whole net area, not only material centroids.
        try Builder.validateInterior(p.interior, plan: p.plan, accuracy: accuracy, limits: limits)
        // A positive-area triangle can have a material centroid while its edge crosses a hole.
        let bodyCorner = try XCTUnwrap(b.vertexSources.firstIndex { if case .originalOuterVertex(0) = $0 { return true }; return false })
        var triangle = [p.mapping.roleIDs[.leftBodyJoin]!, p.mapping.roleIDs[.rightBodyJoin]!, p.mapping.oldToNew[bodyCorner]]
        if PolygonMath.signedArea(of: p.plan.positions, indices: triangle) < 0 { triangle.reverse() }
        let centroid = triangle.reduce(Vector2.zero) { $0 + p.plan.positions[$1] } / 3
        XCTAssertTrue(Triangulator.insideMaterial(centroid, p.plan.positions, loops: p.plan.loops))
        var bad = p.interior; bad.triangles.append(triangle)
        rejected(.invalidInterior) { try Builder.validateInterior(bad, plan: p.plan, accuracy: accuracy, limits: limits) }
    }
    func testExtremeSpacingAndFloatingStepStagnationRejectBeforeTriangulation() throws {
        let positions = [Vector2(x: 0, y: 0), Vector2(x: 1, y: 0), Vector2(x: 1, y: 1), Vector2(x: 0, y: 1)]
        let loops = [LoopInfo(kind: .outer, start: 0, count: 4)]
        var o = triangulation; o.steinerSpacingFactor = 1e-300
        rejected(.invalidParameters) { _ = try Builder.preflight(positions: positions, loops: loops, options: o, limits: limits) }
        o.steinerSpacingFactor = 1e-8
        rejected(.resourceLimit) { _ = try Builder.preflight(positions: positions, loops: loops, options: o, limits: limits) }
    }
    func testNegativeNaNInfiniteAndZeroOptionsReject() throws {
        let b = try boundary()
        for invalid in [Double.nan, .infinity, 0, -1] {
            var o = triangulation; o.steinerSpacingFactor = invalid
            rejected(.invalidParameters) { _ = try prepare(b, options: o) }
        }
        var o = triangulation; o.boundaryClearance = -1
        rejected(.invalidParameters) { _ = try prepare(b, options: o) }
    }
    func testMissingRegionsAndMissingMaterialFieldsReject() throws {
        let b = try boundary()
        rejected(.invalidRegions) { _ = try prepare(b, specification: .init(chambers: [], nonNozzleThroats: [], nozzleNeighbor: "body")) }
        var c = specification(b).chambers[0]; c.thicknessScale = nil
        rejected(.invalidRegions) { _ = try prepare(b, specification: .init(chambers: [c], nonNozzleThroats: [], nozzleNeighbor: "body")) }
    }
    func testNozzleInChamberAndAdjacencyTamperingReject() throws {
        let b = try boundary()
        var c = specification(b).chambers[0]; c.vertexIDs = Array(b.outer.indices)
        rejected(.invalidRegions) { _ = try prepare(b, specification: .init(chambers: [c], nonNozzleThroats: [], nozzleNeighbor: "body")) }
        c = specification(b).chambers[0]; c.adjacentThroats = []
        rejected(.invalidRegions) { _ = try prepare(b, specification: .init(chambers: [c], nonNozzleThroats: [], nozzleNeighbor: "body")) }
    }
    func testEmptyMeshReversedTriangleAndBadMVCReject() throws {
        let p = try prepare(boundary())
        var m = p.interior; m.triangles = []
        rejected(.invalidInterior) { try Builder.validateInterior(m, plan: p.plan, accuracy: accuracy, limits: limits) }
        m = p.interior; m.triangles[0].reverse()
        rejected(.invalidInterior) { try Builder.validateInterior(m, plan: p.plan, accuracy: accuracy, limits: limits) }
        m = p.interior; m.meanValueWeights[0].weights[0] += 0.1
        rejected(.invalidInterior) { try Builder.validateInterior(m, plan: p.plan, accuracy: accuracy, limits: limits) }
    }
    func testMissingConstraintAndDuplicateTriangleReject() throws {
        let p = try prepare(boundary())
        var m = p.interior; m.triangles.removeLast()
        rejected(.invalidInterior) { try Builder.validateInterior(m, plan: p.plan, accuracy: accuracy, limits: limits) }
        m = p.interior; m.triangles.append(m.triangles[0])
        rejected(.invalidInterior) { try Builder.validateInterior(m, plan: p.plan, accuracy: accuracy, limits: limits) }
    }
    func testResourceAndRegionIDBoundsReject() throws {
        let b = try boundary(), tiny = Builder.Limits(boundaryVertices: 1, regions: 1, regionEdges: 1, latticeCandidates: 1, totalVertices: 1, triangles: 1, denseWeightCells: 1, quadraticPairs: 1, recoveryScanProxy: 1)
        rejected(.resourceLimit) { _ = try Builder.prepare(boundary: b, regions: specification(b), material: material, triangulation: triangulation, accuracy: accuracy, limits: tiny) }
        var c = specification(b).chambers[0]; c.vertexIDs[0] = Int.max
        rejected(.invalidRegions) { _ = try prepare(b, specification: .init(chambers: [c], nonNozzleThroats: [], nozzleNeighbor: "body")) }
    }
    func testTubeMultiplierPreservesMappedFrozenIdentities() throws {
        for multiplier in [0.6, 1.5] {
            let b = try boundary(multiplier: multiplier), p = try prepare(b)
            XCTAssertEqual(p.mapping.frozenStandardIDs.count, 44)
            XCTAssertEqual(p.boundary.appliedTubeLengthMultiplier, multiplier)
            for (i, source) in b.vertexSources.enumerated() {
                if case .frozenStandardVertex(let id) = source { XCTAssertEqual(p.plan.positions[p.mapping.frozenStandardIDs[id]!], b.outer[i]) }
            }
        }
    }
}
