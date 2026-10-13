import XCTest
import BalloonCore
import BalloonMeshKit
@testable import BalloonSpace

final class CustomShapeStandardMeshSeedExporterTests: XCTestCase {
    typealias Builder = CustomShapeStandardMeshBuilder
    typealias Exporter = CustomShapeStandardMeshSeedExporter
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
    private func prepareBuilder(_ b: CustomShapeStandardNeckBoundary, specification s: Builder.RegionSpecification? = nil, options: Triangulator.Options? = nil) throws -> Builder.Prepared {
        try Builder.prepare(boundary: b, regions: s ?? specification(b), material: material,
                            triangulation: options ?? triangulation, accuracy: accuracy, limits: limits)
    }
    private var exportLimits: Exporter.Limits { .init(sourceBytes: 100000, bindingBytes: 4000000, seedBytes: 8000000, textBytes: 16384, planEntries: 1000000, regionPairWork: 100000) }
    private var context: Exporter.InitializationContext { .init(ringSectorMaxLambdaFraction: 0.9, knotWidthRatio: 0.9, knotTipRatio: 0) }
    private func digest(_ p: Builder.Prepared, context c: Exporter.InitializationContext? = nil, limits l: Exporter.Limits? = nil) throws -> String {
        try Exporter.bindingSHA256(prepared: p, initializationContext: c ?? context, limits: l ?? exportLimits)
    }
    private func exported(_ p: Builder.Prepared, sourceSHA: String? = nil, preparedSHA: String? = nil, law: LatexLaw = .calibrated,
                          context c: Exporter.InitializationContext? = nil, limits l: Exporter.Limits? = nil) throws -> Exporter.Exported {
        try Exporter.export(prepared: p, expectedSourceSHA256: sourceSHA ?? p.boundary.cut.input.sourceSHA256,
                            expectedPreparedSHA256: preparedSHA ?? digest(p, context: c, limits: l), sourceID: "standard-seed-calibration-test",
                            law: law, initializationContext: c ?? context, accuracy: accuracy, meshLimits: limits, limits: l ?? exportLimits)
    }
    private func rejected(_ error: Exporter.ExportError, _ run: () throws -> Void, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try run(), file: file, line: line) { XCTAssertEqual($0 as? Exporter.ExportError, error, file: file, line: line) }
    }
    private func sameBits(_ actual: Double, _ expected: Double, file: StaticString = #filePath, line: UInt = #line) { XCTAssertEqual(actual.bitPattern, expected.bitPattern, file: file, line: line) }
    private func compare(_ p: Builder.Prepared, _ seed: Exporter.StandardMeshSeed, file: StaticString = #filePath, line: UInt = #line) throws {
        let (balloon, _) = try KeyframeGenerator.makeBalloon(plan: p.plan, law: .calibrated)
        XCTAssertEqual(seed.material.calibratedRegions.count, balloon.regions.count, file: file, line: line)
        for (snapshot, r) in zip(seed.material.calibratedRegions, balloon.regions) {
            XCTAssertEqual(snapshot.name, r.name); XCTAssertEqual(snapshot.kind, r.kind); XCTAssertEqual(snapshot.volumeModel, r.volumeModel)
            XCTAssertEqual(snapshot.vertexIDs, r.vertexIDs); XCTAssertEqual(snapshot.edgeIDs, r.edgeIDs); XCTAssertEqual(snapshot.clusterIDs, r.clusterIDs)
            sameBits(snapshot.lambdaStd, r.lambdaStd); sameBits(snapshot.thicknessScale, r.thicknessScale); sameBits(snapshot.maxLambdaFraction, r.maxLambdaFraction)
            sameBits(snapshot.standardArea, r.standardArea); sameBits(snapshot.deflatedArea, r.deflatedArea); sameBits(snapshot.standardVolume, r.standardVolume)
            sameBits(snapshot.volumeCoefficient, r.volumeCoefficient); sameBits(snapshot.perimeter, r.perimeter); sameBits(snapshot.perimeter0, r.perimeter0)
            XCTAssertEqual(snapshot.derivesLambdaStdFromThickness, r.derivesLambdaStdFromThickness)
            XCTAssertEqual(snapshot.derivesThicknessFromChamberPressure, r.derivesThicknessFromChamberPressure)
            XCTAssertEqual(snapshot.lambdaCap?.bitPattern, r.lambdaCap.isFinite ? r.lambdaCap.bitPattern : nil)
            XCTAssertEqual(snapshot.lambdaCapRatio?.bitPattern, r.lambdaCapRatio?.bitPattern); XCTAssertEqual(snapshot.branchLambda?.bitPattern, r.branchLambda?.bitPattern)
            XCTAssertEqual(snapshot.edgeThicknessFactors.map(\.edgeID), r.edgeThicknessFactors.keys.sorted())
            for edge in snapshot.edgeThicknessFactors { sameBits(edge.factor, r.edgeThicknessFactors[edge.edgeID]!) }
        }
        XCTAssertEqual(seed.material.boundaryEdgeOwner, balloon.edgeOwner)
        XCTAssertEqual(seed.compiledRestEdgeLength.map(\.bitPattern), balloon.restEdgeLengths.map(\.bitPattern))
        let nozzle = try XCTUnwrap(balloon.nozzle), snapshot = seed.material.nozzle
        XCTAssertEqual(snapshot.regionIndex, nozzle.regionIndex); XCTAssertEqual(snapshot.chamberIndex, nozzle.chamberIndex)
        XCTAssertEqual(snapshot.roots, [nozzle.rootA, nozzle.rootB]); XCTAssertEqual(snapshot.knot, [nozzle.knotA, nozzle.knotB]); XCTAssertEqual(snapshot.lips, [nozzle.lipA, nozzle.lipB])
        sameBits(snapshot.transitionLength, nozzle.transitionLength); sameBits(snapshot.knotWidthRatio, nozzle.knotWidthRatio)
        sameBits(snapshot.tipWidthRatio, nozzle.tipWidthRatio); sameBits(snapshot.referenceRootWidth, nozzle.referenceRootWidth)
        XCTAssertFalse(seed.material.nozzleTransitionApplied)
        XCTAssertEqual(balloon.positions, p.plan.positions)
        XCTAssertTrue(balloon.velocities.allSatisfy { $0 == .zero })
    }
    func testStaticCalibrationMatchesActualInitializationBitForBit() throws {
        let p = try prepareBuilder(boundary()), output = try exported(p)
        try compare(p, output.seed)
        XCTAssertEqual(output.seed.chambers, p.plan.chambers); XCTAssertEqual(output.seed.throats, p.plan.throats)
        XCTAssertEqual(output.seed.nozzle, p.plan.nozzle); XCTAssertEqual(output.seed.interior, p.interior)
    }
    func testSeedHasDistinctSchemaAndNoFabricatedDerivedFields() throws {
        let output = try exported(prepareBuilder(boundary()))
        let raw = try XCTUnwrap(JSONSerialization.jsonObject(with: output.bytes) as? [String: Any])
        XCTAssertEqual(raw["schema"] as? String, "standardmeshseed/1.0")
        XCTAssertEqual(raw["stage"] as? String, "standardMeshPrepared")
        for field in ["keyframes", "areaTables", "maxNeckDisplacement", "unstretchedEdgeLength", "deflated", "max", "Delta"] { XCTAssertNil(raw[field]) }
        XCTAssertEqual(output.sha256, CustomShapeDigest.sha256(output.bytes))
        XCTAssertEqual(try JSONDecoder().decode(Exporter.StandardMeshSeed.self, from: output.bytes), output.seed)
    }
    func testNozzleFiveRetainedEdgesAndCompleteRestHaveActualOwnership() throws {
        let p = try prepareBuilder(boundary()), seed = try exported(p).seed
        XCTAssertEqual(seed.compiledRestEdgeLength.count, seed.vertexCount)
        XCTAssertEqual(seed.material.retainedNozzleEdges.count, 5)
        let expectedStarts = Set(p.plan.nozzle.vertices.dropLast())
        XCTAssertEqual(Set(seed.material.retainedNozzleEdges.map(\.startID)), expectedStarts)
        for edge in seed.material.retainedNozzleEdges {
            sameBits(edge.compiledMeters, seed.compiledRestEdgeLength[edge.startID])
            XCTAssertEqual(seed.material.boundaryEdgeOwner[edge.startID], seed.material.nozzle.regionIndex)
        }
        let lipStart = p.plan.nozzle.vertices[2]
        XCTAssertTrue(seed.material.retainedNozzleEdges.contains { $0.startID == lipStart && $0.endID == p.plan.nozzle.vertices[3] })
        XCTAssertNotEqual(seed.material.calibratedRegions[seed.material.nozzle.regionIndex].lambdaStd.bitPattern, p.material.nozzleLambdaStd.bitPattern)
    }
    func testHoleCalibrationAndWholeRestMatchWithoutTransition() throws {
        let svg = #"<svg viewBox="0 0 200 50"><path fill-rule="evenodd" d="M0 0 L200 0 L200 50 L0 50 Z M70 5 L90 5 L90 15 L70 15 Z"/></svg>"#
        let p = try prepareBuilder(boundary(svg)), seed = try exported(p).seed
        XCTAssertEqual(seed.loops.count, 2)
        try compare(p, seed)
        for loop in seed.loops.dropFirst() { for id in loop.start..<(loop.start + loop.count) { XCTAssertGreaterThan(seed.compiledRestEdgeLength[id], 0) } }
    }
    func testMultipleRegionsMatchActualCalibrationAndOrder() throws {
        // Real two-region partition: split the retained rectangle body by a chord
        // joining two actual boundary vertices. This is a test fixture, not automatic topology.
        let b = try boundary(), original = specification(b).chambers[0]
        let split = try XCTUnwrap(original.vertexIDs.firstIndex { id in if case .originalOuterVertex(0) = b.vertexSources[id] { return true }; return false })
        // The two upper original vertices are adjacent, so choose rightBodyJoin opposite top-left.
        let join = try XCTUnwrap(original.vertexIDs.firstIndex(of: b.semantics.orderedMarks.first(where: { $0.role == .rightBodyJoin })!.vertexID))
        let lo = min(split, join), hi = max(split, join)
        let sideA = Array(original.vertexIDs[lo...hi])
        let sideB = Array(original.vertexIDs[hi...]) + Array(original.vertexIDs[..<lo]) + [original.vertexIDs[lo]]
        var a = PlannedChamber(name: "bodyA", kind: .blob, vertexIDs: sideA, lambdaStd: 4.354285714285713, adjacentThroats: [], adjacentChambers: ["bodyB"])
        var c = PlannedChamber(name: "bodyB", kind: .blob, vertexIDs: sideB, lambdaStd: 4.354285714285713, adjacentThroats: ["nozzle"], adjacentChambers: ["bodyA"])
        let roots = Set([b.semantics.nozzleVertices.first!, b.semantics.nozzleVertices.last!])
        if roots.isSubset(of: Set(a.vertexIDs)) { a.adjacentThroats = ["nozzle"]; c.adjacentThroats = [] }
        for key in [0, 1] {
            if key == 0 { a.lambdaStdExplicit = true; a.thicknessScale = 1; a.maxLambdaFraction = 0.985 }
            else { c.lambdaStdExplicit = true; c.thicknessScale = 1.2; c.maxLambdaFraction = 0.985 }
        }
        let neighbor = a.adjacentThroats.isEmpty ? "bodyB" : "bodyA"
        let p = try prepareBuilder(b, specification: .init(chambers: [a, c], nonNozzleThroats: [], nozzleNeighbor: neighbor))
        let seed = try exported(p).seed
        XCTAssertEqual(seed.regionOrder, ["bodyA", "bodyB", "nozzle"])
        try compare(p, seed)
    }
    func testLawMismatchRejectsBeforeStaticInitialization() throws {
        let p = try prepareBuilder(boundary()); var law = LatexLaw.calibrated; law.c1 = law.c1.nextUp
        rejected(.materialMismatch) { _ = try exported(p, law: law) }
    }
    func testChamberMaterialMismatchRejects() throws {
        let b = try boundary(); var c = specification(b).chambers[0]; c.lambdaStd = 3
        let p = try prepareBuilder(b, specification: .init(chambers: [c], nonNozzleThroats: [], nozzleNeighbor: "body"))
        rejected(.materialMismatch) { _ = try exported(p) }
    }
    func testSourceAndPreparedDriftReject() throws {
        let p = try prepareBuilder(boundary())
        rejected(.sourceDrift) { _ = try exported(p, sourceSHA: "wrong") }
        rejected(.preparedDrift) { _ = try exported(p, preparedSHA: "wrong") }
    }
    func testInitializationContextDriftRejectsWithoutChangingGlobalSettings() throws {
        let p = try prepareBuilder(boundary()), before = context
        let bad = Exporter.InitializationContext(ringSectorMaxLambdaFraction: 0.9, knotWidthRatio: 0.91, knotTipRatio: 0)
        rejected(.initializationContextDrift) { _ = try exported(p, context: bad) }
        sameBits(MeshInstantiation.ringSectorMaxLambdaFraction, before.ringSectorMaxLambdaFraction)
        sameBits(MeshInstantiation.knotWidthRatio, before.knotWidthRatio); sameBits(MeshInstantiation.knotTipRatio, before.knotTipRatio)
    }
    func testSourceBindingAndOutputResourceLimitsReject() throws {
        let p = try prepareBuilder(boundary())
        for small in [Exporter.Limits(sourceBytes: 1, bindingBytes: 4000000, seedBytes: 8000000, textBytes: 16384, planEntries: 1000000, regionPairWork: 100000),
                      Exporter.Limits(sourceBytes: 100000, bindingBytes: 1, seedBytes: 8000000, textBytes: 16384, planEntries: 1000000, regionPairWork: 100000),
                      Exporter.Limits(sourceBytes: 100000, bindingBytes: 4000000, seedBytes: 1, textBytes: 16384, planEntries: 1000000, regionPairWork: 100000)] {
            rejected(.resourceLimit) { _ = try exported(p, limits: small) }
        }
    }
    func testExportPreservesInputAndBoundDefaults() throws {
        let p = try prepareBuilder(boundary()), before = try digest(p)
        // Hooks stay untouched; static initialization never invokes them.
        let output = try exported(p)
        XCTAssertEqual(before, try digest(p))
        XCTAssertEqual(output.seed.standard, p.plan.positions)
        XCTAssertEqual(output.seed.source.sourceSHA256, p.boundary.cut.input.sourceSHA256)
        XCTAssertEqual(output.seed.source.referenceSHA256, FrozenRoundStandardNeckProfile.sourceSHA256)
        sameBits(MeshInstantiation.knotWidthRatio, context.knotWidthRatio)
    }
    func testExplicitTubeMultipliersArePreservedAndCalibrated() throws {
        for multiplier in [0.6, 1.5] {
            let p = try prepareBuilder(boundary(multiplier: multiplier)), seed = try exported(p).seed
            sameBits(seed.source.neckLengthMultiplier, multiplier)
            try compare(p, seed)
        }
    }
}
