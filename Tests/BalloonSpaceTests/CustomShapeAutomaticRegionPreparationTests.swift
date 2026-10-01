import XCTest
import BalloonCore
import BalloonMeshKit
@testable import BalloonSpace

final class CustomShapeAutomaticRegionPreparationTests: XCTestCase {
    typealias B = CustomShapeStandardMeshBuilder
    typealias A = CustomShapeAutomaticRegionPreparation
    private let rectangle = #"<svg viewBox="0 0 200 50"><path d="M0 0 L200 0 L200 50 L0 50 Z"/></svg>"#
    private var limits: B.Limits { .init(boundaryVertices: 4096, regions: 64, regionEdges: 16384, latticeCandidates: 10000, totalVertices: 12000, triangles: 24000, denseWeightCells: 10000000, quadraticPairs: 100000000, recoveryScanProxy: 1000000000000000000) }
    private var accuracy: B.Accuracy { .init(positionMeters: 1e-9, relativeArea: 1e-8, weightSum: 1e-8) }
    private var material: B.Material { .init(lambdaMax: 5.805714285714285, nozzleLambdaStd: 1.15, nozzleThicknessScale: 1, nozzleTipThickening: [2, 4], nozzleMaxStretchRatio: 2, nozzleTransitionLengthMeters: 0.01842420974433299) }
    private var regionMaterial: A.RegionMaterial { .init(lambdaStd: 4.354285714285713, thicknessScale: 1, maxLambdaFraction: 0.985) }
    private func boundary(_ svg: String, x: Double = 0.5, y: Double = 1, segments: Int = 12) throws -> CustomShapeStandardNeckBoundary {
        let bytes = Data(svg.utf8), frame = try CustomShapeImportPreviewDocument.read(data: bytes).frame
        let importOptions = try CustomShapeImportOptions(neckSelection: .nozzle(base: .init(x: x, y: y), directionX: 0, directionY: 1), neckLengthMultiplier: 1, previewFrame: frame)
        let input = try CustomShapeGeometryInput.prepare(id: .init(uuid: UUID(uuidString: "1fda5401-fd60-4d1f-bf4d-a58f6d314521")!), sourceSVG: bytes, expectedSourceSHA256: CustomShapeDigest.sha256(bytes), options: importOptions)
        let cut = try CustomShapeNeckCutGeometry.prepare(input: input, cutDepthMeters: 10 * input.conversionRecipe.metersPerSVGUnit, boundaryToleranceMeters: 1e-9)
        return try .prepare(cut: cut, recipe: .init(referenceRecipeID: FrozenRoundStandardNeckProfile.recipeID, referenceSHA256: FrozenRoundStandardNeckProfile.sourceSHA256, transitionHeightMeters: 0.02, transitionSegments: segments))
    }
    private func options(_ b: CustomShapeStandardNeckBoundary, visibility: Int = 10000000, windowSVGUnits: Double = 100, sectors: Int = 4, regions: Int = 64) -> PreservingPartitioner.Options {
        .init(defaultLambdaStd: regionMaterial.lambdaStd, nozzleLambdaStd: material.nozzleLambdaStd, throatRatio: 0.55, minThroatEdges: 3, throatWindowMeters: windowSVGUnits * b.cut.input.conversionRecipe.metersPerSVGUnit, widthSmoothingRadiusMeters: 2 * b.cut.input.conversionRecipe.metersPerSVGUnit, ringHoleVisibility: 0.6, sectorCount: sectors, geometryToleranceMeters: 1e-9, maximumVertices: 4096, maximumQuadraticPairs: 100000000, maximumRegions: regions, maximumRegionEdges: 16384, maximumVisibilityChecks: visibility)
    }
    private func prepare(_ b: CustomShapeStandardNeckBoundary, visibility: Int = 10000000, windowSVGUnits: Double = 100) throws -> A.Prepared {
        var t = Triangulator.Options(); t.steinerSpacingFactor = 2; t.boundaryClearance = 0.25
        return try A.prepare(boundary: b, partitionOptions: options(b, visibility: visibility, windowSVGUnits: windowSVGUnits), regionMaterial: regionMaterial, material: material, triangulation: t, accuracy: accuracy, limits: limits)
    }
    private func verify(_ b: CustomShapeStandardNeckBoundary, _ result: A.Prepared, file: StaticString = #filePath, line: UInt = #line) throws {
        let old = b.outer + b.holes.flatMap { $0 }, mesh = result.mesh, p = result.partition
        XCTAssertEqual(old.count, p.plan.positions.count, file: file, line: line)
        XCTAssertEqual(Set(p.newToOld), Set(old.indices), file: file, line: line)
        for oldID in old.indices {
            XCTAssertEqual(p.plan.positions[p.oldToNew[oldID]], old[oldID], file: file, line: line)
            XCTAssertEqual(mesh.plan.positions[mesh.mapping.oldToNew[oldID]], old[oldID], file: file, line: line)
        }
        XCTAssertEqual(mesh.mapping.frozenStandardIDs.count, 44, file: file, line: line)
        XCTAssertEqual(mesh.boundary.vertexSources, b.vertexSources, file: file, line: line)
        XCTAssertEqual(mesh.boundary.edgeSources, b.edgeSources, file: file, line: line)
        XCTAssertEqual(mesh.boundary.holeOriginalVertexIndices, b.holeOriginalVertexIndices, file: file, line: line)
        try B.validateRegions(mesh.plan, accuracy: accuracy, limits: limits)
        try B.validateInterior(mesh.interior, plan: mesh.plan, accuracy: accuracy, limits: limits)
        let nozzle = try XCTUnwrap(mesh.plan.throats.first(where: \.isNozzle))
        XCTAssertEqual(nozzle.neighbors.count, 1, file: file, line: line)
        XCTAssertTrue(mesh.plan.chambers.contains { $0.name == nozzle.neighbors[0] && $0.adjacentThroats.contains("nozzle") }, file: file, line: line)
        for throat in mesh.plan.throats where !throat.isNozzle {
            XCTAssertEqual(throat.sideRanges.count, 2, file: file, line: line)
            XCTAssertTrue(throat.sideRanges.allSatisfy { $0.count - 1 >= 3 }, file: file, line: line)
        }
    }
    func testRealRectangleBothWindingsAndDifferentWaistPointDensities() throws {
        let reverse = #"<svg viewBox="0 0 200 50"><path d="M0 50 L200 50 L200 0 L0 0 Z"/></svg>"#
        for svg in [rectangle, reverse] { for segments in [4, 12, 24] {
            let b = try boundary(svg, segments: segments), p = try prepare(b)
            try verify(b, p)
            XCTAssertEqual(p.mesh.plan.chambers.count, 1)
            XCTAssertEqual(p.mesh.plan.throats.filter { !$0.isNozzle }.count, 0)
            XCTAssertEqual(p.mesh.plan.nozzle.lips, [p.mesh.mapping.roleIDs[.leftLip]!, p.mesh.mapping.roleIDs[.rightLip]!])
        } }
    }
    func testRealSmallHoleUsesVisibleKeyholeBridgeAndKeepsEveryHolePoint() throws {
        let svg = #"<svg viewBox="0 0 200 50"><path fill-rule="evenodd" d="M0 0 L200 0 L200 50 L0 50 Z M70 5 L90 5 L90 15 L70 15 Z"/></svg>"#
        let b = try boundary(svg), p = try prepare(b)
        try verify(b, p)
        XCTAssertEqual(p.mesh.plan.chambers.count, 1)
        XCTAssertGreaterThan(p.mesh.plan.chambers[0].vertexIDs.count, Set(p.mesh.plan.chambers[0].vertexIDs).count)
        XCTAssertThrowsError(try prepare(b, visibility: 1))
    }
    private func polygon(_ points: [(Double, Double)], segmentsPerEdge: Int) -> String {
        var sampled: [(Double, Double)] = []
        for i in points.indices {
            let a = points[i], b = points[(i + 1) % points.count]
            for k in 0..<segmentsPerEdge {
                let t = Double(k) / Double(segmentsPerEdge)
                sampled.append((a.0 + (b.0 - a.0) * t, a.1 + (b.1 - a.1) * t))
            }
        }
        return sampled.enumerated().map { "\($0.offset == 0 ? "M" : "L")\($0.element.0) \($0.element.1)" }.joined(separator: " ") + " Z"
    }
    func testActualDumbbellBoundaryAutomaticallyProducesTwoChambersAndARealThroat() throws {
        // Right lobe ends at80 so the real cut at90 has exactly two intersections.
        let points: [(Double, Double)] = [(0,0),(80,0),(80,30),(140,30),(140,0),(220,0),(220,80),(140,80),(140,50),(80,50),(80,100),(0,100)]
        let svg = "<svg viewBox=\"0 0 220 100\"><path d=\"\(polygon(points, segmentsPerEdge: 12))\"/></svg>"
        let b = try boundary(svg, x: 40.0 / 220), p = try prepare(b, windowSVGUnits: 100)
        try verify(b, p)
        XCTAssertGreaterThanOrEqual(p.mesh.plan.chambers.count, 2)
        XCTAssertGreaterThanOrEqual(p.mesh.plan.throats.filter { !$0.isNozzle }.count, 1)
        XCTAssertTrue(p.mesh.plan.throats.filter { !$0.isNozzle }.contains { $0.neighbors.count == 2 })
    }
    func testActualAnnulusBoundaryPreservesAllPointsAndUsesFourRingSectors() throws {
        func ring(_ radius: Double, _ count: Int) -> [(Double, Double)] {
            (0..<count).map { i in let a = 2 * Double.pi * Double(i) / Double(count); return (100 + radius * cos(a), 100 + radius * sin(a)) }
        }
        let svg = "<svg viewBox=\"0 0 200 200\"><path fill-rule=\"evenodd\" d=\"\(polygon(ring(90, 64), segmentsPerEdge: 1)) \(polygon(ring(40, 32), segmentsPerEdge: 1))\"/></svg>"
        // viewBox200 contains an outer radius90; the actual bottom point is190, not200.
        let b = try boundary(svg, y: 0.95), p = try prepare(b)
        try verify(b, p)
        XCTAssertEqual(p.mesh.plan.chambers.count, 4)
        XCTAssertTrue(p.mesh.plan.chambers.allSatisfy { $0.kind == .ringSector })
    }
    func testSemanticPathAndPointBudgetRejectWithoutResamplingFallback() throws {
        let b = try boundary(rectangle), o = options(b)
        XCTAssertThrowsError(try PreservingPartitioner.partition(outer: b.outer, holes: b.holes, nozzlePath: [0, 2, 1, 3, 4, 5], excludedOuterIDs: [], outwardAxis: b.semantics.outwardAxis, options: o))
        // A consecutive path is geometric input, while the App adapter only accepts real semantic marks.
        let tiny = PreservingPartitioner.Options(defaultLambdaStd: o.defaultLambdaStd, nozzleLambdaStd: o.nozzleLambdaStd, throatRatio: o.throatRatio, minThroatEdges: o.minThroatEdges, throatWindowMeters: o.throatWindowMeters, widthSmoothingRadiusMeters: o.widthSmoothingRadiusMeters, ringHoleVisibility: o.ringHoleVisibility, sectorCount: o.sectorCount, geometryToleranceMeters: o.geometryToleranceMeters, maximumVertices: 6, maximumQuadraticPairs: 36, maximumRegions: 8, maximumRegionEdges: 32, maximumVisibilityChecks: 32)
        XCTAssertThrowsError(try PreservingPartitioner.partition(outer: b.outer, holes: b.holes, nozzlePath: b.semantics.nozzleVertices, excludedOuterIDs: [], outwardAxis: b.semantics.outwardAxis, options: tiny))
    }

    func testPublicNonfiniteAndFiniteHugeCoordinatesRejectWithoutTrapping() throws {
        let b = try boundary(rectangle)
        for invalid in [Double.nan, .infinity, -Double.infinity] {
            var points = b.outer; points[0].x = invalid
            XCTAssertThrowsError(try PreservingPartitioner.partition(outer: points, holes: [], nozzlePath: b.semantics.nozzleVertices, excludedOuterIDs: [], outwardAxis: b.semantics.outwardAxis, options: options(b)))
        }
        let huge = b.outer.map { $0 * 1e100 }
        XCTAssertThrowsError(try PreservingPartitioner.partition(outer: huge, holes: [], nozzlePath: b.semantics.nozzleVertices, excludedOuterIDs: [], outwardAxis: b.semantics.outwardAxis, options: options(b))) { error in
            XCTAssertEqual(error as? MeshKitError, .partitionFailed("preserving coordinate arithmetic limit"))
        }
        XCTAssertThrowsError(try PreservingPartitioner.partition(outer: b.outer, holes: [], nozzlePath: b.semantics.nozzleVertices, excludedOuterIDs: [], outwardAxis: b.semantics.outwardAxis, options: options(b, sectors: Int.max - 1, regions: Int.max))) { error in
            XCTAssertEqual(error as? MeshKitError, .partitionFailed("preserving sector count exceeds available points"))
        }
    }
    func testPublicOutsideDuplicateAndNestedHolesRejectBeforePartition() throws {
        let svg = #"<svg viewBox="0 0 200 50"><path fill-rule="evenodd" d="M0 0 L200 0 L200 50 L0 50 Z M70 5 L90 5 L90 15 L70 15 Z"/></svg>"#
        let b = try boundary(svg), hole = try XCTUnwrap(b.holes.first)
        let center = hole.reduce(Vector2.zero, +) / Double(hole.count)
        let nested = hole.map { center + ($0 - center) * 0.25 }
        let outside = hole.map { $0 + Vector2(x: 100, y: 0) }
        for holes in [[hole, hole], [hole, nested], [outside]] {
            XCTAssertThrowsError(try PreservingPartitioner.partition(outer: b.outer, holes: holes, nozzlePath: b.semantics.nozzleVertices, excludedOuterIDs: [], outwardAxis: b.semantics.outwardAxis, options: options(b)))
        }
    }
    func testActualTwoSmallHolesUseRealVisibleBridgesAndKeepBothConstraints() throws {
        let svg = #"<svg viewBox="0 0 200 50"><path fill-rule="evenodd" d="M0 0 L200 0 L200 50 L0 50 Z M70 5 L90 5 L90 15 L70 15 Z M120 20 L130 20 L130 30 L120 30 Z"/></svg>"#
        let b = try boundary(svg), p = try prepare(b)
        try verify(b, p)
        XCTAssertEqual(p.mesh.plan.loops.count, 3)
        XCTAssertEqual(p.mesh.plan.chambers.count, 1)
        XCTAssertTrue(p.mesh.plan.chambers.allSatisfy { $0.kind == .blob })
    }
}
