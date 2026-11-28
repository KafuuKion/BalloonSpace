import Foundation
import BalloonCore
import BalloonMeshKit

/// Pure local initialization and serialization. Not a BalloonMeshAsset or GeneratedUncertified.
enum CustomShapeStandardMeshSeedExporter {
    static let schema = "standardmeshseed/1.0"
    static let revision = "actual-static-calibration-standard-seed-v1-2026-10-01"
    static let historicalLSTD = 4.354285714285713
    static let historicalLMAX = 5.805714285714285
    enum ExportError: Error, Equatable {
        case invalidParameters, resourceLimit, sourceDrift, preparedDrift
        case materialMismatch, initializationContextDrift, invalidCalibration, boundaryDrift
    }
    struct Limits {
        let sourceBytes: Int
        let bindingBytes: Int
        let seedBytes: Int
        let textBytes: Int
        let planEntries: Int
        let regionPairWork: Int
    }
    /// Caller binds all mutable MeshInstantiation defaults observed by this chain.
    /// No global setting is modified. Caller must serialize against concurrent setting changes.
    struct InitializationContext: Equatable, Codable {
        let ringSectorMaxLambdaFraction: Double
        let knotWidthRatio: Double
        let knotTipRatio: Double
    }
    struct LawSnapshot: Equatable, Codable {
        let c1: Double
        let c2: Double
        let t0: Double
        let lambdaMax: Double
        let hardenExponent: Double
        init(_ law: LatexLaw) {
            c1 = law.c1; c2 = law.c2; t0 = law.t0
            lambdaMax = law.lambdaMax; hardenExponent = law.hardenExponent
        }
    }
    struct EdgeThickness: Equatable, Codable { let edgeID: Int; let factor: Double }
    struct RegionCalibration: Equatable, Codable {
        let name: String
        let kind: RegionKind
        let volumeModel: RegionVolumeModel
        let vertexIDs: [Int]
        let edgeIDs: [Int]
        let clusterIDs: [Int]
        let lambdaStd: Double
        let thicknessScale: Double
        let maxLambdaFraction: Double
        /// nil represents an unbounded cap, not a missing finite result.
        let lambdaCap: Double?
        let lambdaCapRatio: Double?
        let branchLambda: Double?
        let edgeThicknessFactors: [EdgeThickness]
        let derivesLambdaStdFromThickness: Bool
        let derivesThicknessFromChamberPressure: Bool
        let standardArea: Double
        let deflatedArea: Double
        let standardVolume: Double
        let volumeCoefficient: Double
        let perimeter: Double
        let perimeter0: Double
    }
    struct NozzleCalibration: Equatable, Codable {
        let regionIndex: Int
        let chamberIndex: Int
        let roots: [Int]
        let knot: [Int]
        let lips: [Int]
        let transitionLength: Double
        let knotWidthRatio: Double
        let tipWidthRatio: Double
        let referenceRootWidth: Double
    }
    struct RetainedNozzleEdge: Equatable, Codable {
        let startID: Int
        let endID: Int
        let compiledMeters: Double
    }
    struct MaterialSnapshot: Equatable, Codable {
        let law: LawSnapshot
        let lambdaMax: Double
        let chamberLambdaStd: Double
        let historicalLSTD: Double
        let historicalLMAX: Double
        let initializationContext: InitializationContext
        let calibratedRegions: [RegionCalibration]
        let nozzle: NozzleCalibration
        /// Matches SoftBalloon.edgeOwner for every boundary edge.
        let boundaryEdgeOwner: [Int]
        let retainedNozzleEdges: [RetainedNozzleEdge]
        let nozzleTransitionApplied: Bool
    }
    struct Source: Equatable, Codable {
        let sourceID: String
        let shapeID: String
        let sourceSHA256: String
        let preparedSHA256: String
        let referenceSHA256: String
        let referenceRecipeID: String
        let boundaryRevision: String
        let builderRevision: String
        let exporterRevision: String
        let sizePolicyRevision: String
        let metersPerSVGUnit: Double
        let neckLengthMultiplier: Double
        let transitionHeightMeters: Double
        let transitionSegments: Int
        // Present only when recognition bound both authored neck shoulders.
        let authoredNeckShoulders: [Int]?
    }
    struct StandardMeshSeed: Equatable, Codable {
        let schema: String
        let stage: String
        let vertexCount: Int
        let standard: [Vector2]
        let loops: [LoopInfo]
        let nozzle: NozzleIndices
        /// Original Planned metadata matches the historical compiler serialization.
        /// Actual local material values are in material.calibratedRegions.
        let chambers: [PlannedChamber]
        let throats: [PlannedThroat]
        let interior: InteriorMesh
        let compiledRestEdgeLength: [Double]
        let regionOrder: [String]
        let material: MaterialSnapshot
        let source: Source
    }
    struct Exported {
        let seed: StandardMeshSeed
        let bytes: Data
        let sha256: String
    }
    private struct PreparedMaterial: Codable {
        let lambdaMax: Double
        let nozzleLambdaStd: Double
        let nozzleThicknessScale: Double
        let nozzleTipThickening: [Double]
        let nozzleMaxStretchRatio: Double
        let nozzleTransitionLengthMeters: Double
        init(_ m: CustomShapeStandardMeshBuilder.Material) {
            lambdaMax = m.lambdaMax; nozzleLambdaStd = m.nozzleLambdaStd
            nozzleThicknessScale = m.nozzleThicknessScale; nozzleTipThickening = m.nozzleTipThickening
            nozzleMaxStretchRatio = m.nozzleMaxStretchRatio; nozzleTransitionLengthMeters = m.nozzleTransitionLengthMeters
        }
    }
    private struct Binding: Codable {
        let plan: RegionPlan
        let interior: InteriorMesh
        let material: PreparedMaterial
        let sourceSHA256: String
        let shapeID: String
        let referenceSHA256: String
        let referenceRecipeID: String
        let transitionHeightMeters: Double
        let transitionSegments: Int
        let conversionRecipe: CustomShapeGeometryInput.ConversionRecipe
        let initializationContext: InitializationContext
        let builderRevision: String
    }
    static func bindingSHA256(prepared p: CustomShapeStandardMeshBuilder.Prepared,
                              initializationContext: InitializationContext, limits: Limits) throws -> String {
        try preflight(p, context: initializationContext, limits: limits)
        let b = p.boundary, input = b.input
        let binding = Binding(plan: p.plan, interior: p.interior, material: PreparedMaterial(p.material),
                              sourceSHA256: input.sourceSHA256, shapeID: input.id.rawValue,
                              referenceSHA256: b.recipe.referenceSHA256, referenceRecipeID: b.recipe.referenceRecipeID,
                              transitionHeightMeters: b.recipe.transitionHeightMeters, transitionSegments: b.recipe.transitionSegments,
                              conversionRecipe: input.conversionRecipe, initializationContext: initializationContext,
                              builderRevision: CustomShapeStandardMeshBuilder.revision)
        let bytes = try CustomShapeDigest.encode(binding)
        guard bytes.count <= limits.bindingBytes else { throw ExportError.resourceLimit }
        return CustomShapeDigest.sha256(bytes)
    }

    static func export(prepared p: CustomShapeStandardMeshBuilder.Prepared, expectedSourceSHA256: String,
                       expectedPreparedSHA256: String, sourceID: String, law: LatexLaw,
                       initializationContext context: InitializationContext,
                       accuracy: CustomShapeStandardMeshBuilder.Accuracy,
                       meshLimits: CustomShapeStandardMeshBuilder.Limits, limits: Limits) throws -> Exported {
        try preflight(p, context: context, limits: limits)
        guard !sourceID.isEmpty, sourceID.utf8.count <= limits.textBytes else { throw ExportError.invalidParameters }
        guard [accuracy.positionMeters, accuracy.relativeArea, accuracy.weightSum].allSatisfy({ $0.isFinite && $0 > 0 }),
              accuracy.relativeArea < 1, accuracy.weightSum < 1,
              [meshLimits.boundaryVertices, meshLimits.regions, meshLimits.regionEdges, meshLimits.latticeCandidates,
               meshLimits.totalVertices, meshLimits.triangles, meshLimits.denseWeightCells,
               meshLimits.quadraticPairs, meshLimits.recoveryScanProxy].allSatisfy({ $0 > 0 }) else { throw ExportError.invalidParameters }
        let input = p.boundary.input
        guard CustomShapeDigest.sha256(input.sourceSVG) == input.sourceSHA256,
              expectedSourceSHA256 == input.sourceSHA256 else { throw ExportError.sourceDrift }
        let fingerprint = try bindingSHA256(prepared: p, initializationContext: context, limits: limits)
        guard expectedPreparedSHA256 == fingerprint else { throw ExportError.preparedDrift }
        try requireContext(context)
        guard sameLaw(law, .calibrated), abs(law.lambdaMax - historicalLMAX) < 1e-12,
              abs(p.material.lambdaMax - historicalLMAX) < 1e-12,
              !p.plan.chambers.isEmpty,
              p.plan.chambers.allSatisfy({ $0.lambdaStd.isFinite && abs($0.lambdaStd - historicalLSTD) < 1e-12 && $0.lambdaStd.bitPattern == p.plan.chambers[0].lambdaStd.bitPattern }) else {
            throw ExportError.materialMismatch
        }
        // Check all reconstructed geometry/mapping promises before initialization.
        guard p.plan.positions.count <= meshLimits.boundaryVertices,
              p.boundary.outer.count + p.boundary.holes.reduce(0, { $0 + $1.count }) == p.plan.positions.count,
              p.mapping.newToOld.count == p.plan.positions.count, p.mapping.oldToNew.count == p.plan.positions.count else { throw ExportError.boundaryDrift }
        var cursor = 0
        for (i, loop) in p.plan.loops.enumerated() {
            guard loop.start == cursor, loop.count >= 3, loop.count <= p.plan.positions.count - cursor,
                  loop.kind == (i == 0 ? .outer : .hole) else { throw ExportError.boundaryDrift }
            cursor += loop.count
        }
        guard !p.plan.loops.isEmpty, cursor == p.plan.positions.count,
              p.plan.loops.map(\.count) == [p.boundary.outer.count] + p.boundary.holes.map(\.count),
              p.plan.positions.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else { throw ExportError.boundaryDrift }
        for (i, loop) in p.plan.loops.enumerated() {
            let area = PolygonMath.signedArea(of: p.plan.positions, indices: Array(loop.start..<(loop.start + loop.count)))
            guard area.isFinite, (i == 0 ? area > 0 : area < 0) else { throw ExportError.boundaryDrift }
        }
        let old = p.boundary.outer + p.boundary.holes.flatMap { $0 }
        for (i, oldID) in p.mapping.newToOld.enumerated() {
            guard old.indices.contains(oldID), p.mapping.oldToNew[oldID] == i, p.plan.positions[i] == old[oldID] else { throw ExportError.boundaryDrift }
        }
        guard p.boundary.hasBoundReference else { throw ExportError.boundaryDrift }
        let semantic = p.boundary.semantics
        guard semantic.lips.count == 2, semantic.knot.count == 2, semantic.nozzleVertices.count == 6,
              (semantic.lips + semantic.knot + semantic.nozzleVertices).allSatisfy({ p.mapping.oldToNew.indices.contains($0) }),
              p.plan.nozzle.lips == semantic.lips.map({ p.mapping.oldToNew[$0] }),
              p.plan.nozzle.knot == semantic.knot.map({ p.mapping.oldToNew[$0] }),
              Set(p.plan.nozzle.vertices) == Set(semantic.nozzleVertices.map({ p.mapping.oldToNew[$0] })),
              p.plan.nozzle.axis == semantic.outwardAxis,
              p.plan.throats.filter(\.isNozzle).count == 1,
              p.plan.throats.first(where: \.isNozzle)?.vertexIDs == p.plan.nozzle.vertices else { throw ExportError.boundaryDrift }
        for mark in semantic.orderedMarks {
            guard p.mapping.oldToNew.indices.contains(mark.vertexID), p.mapping.roleIDs[mark.role] == p.mapping.oldToNew[mark.vertexID] else { throw ExportError.boundaryDrift }
        }
        let outerCount = p.plan.loops[0].count
        guard zip(p.plan.nozzle.vertices, p.plan.nozzle.vertices.dropFirst()).allSatisfy({ ($0.0 + 1) % outerCount == $0.1 }) else { throw ExportError.boundaryDrift }
        try CustomShapeStandardMeshBuilder.validateRegions(p.plan, accuracy: accuracy, limits: meshLimits)
        try CustomShapeStandardMeshBuilder.validateInterior(p.interior, plan: p.plan, accuracy: accuracy, limits: meshLimits)
        guard p.plan.nozzle.tipThickening == p.material.nozzleTipThickening,
              p.plan.nozzle.maxStretchRatio == p.material.nozzleMaxStretchRatio,
              p.plan.nozzle.transitionLength == p.material.nozzleTransitionLengthMeters,
              let plannedNozzle = p.plan.throats.first(where: \.isNozzle),
              plannedNozzle.lambdaStd == p.material.nozzleLambdaStd,
              plannedNozzle.thicknessScale == p.material.nozzleThicknessScale else { throw ExportError.materialMismatch }
        // This one call is the historical static material calibration. No time step follows it.
        let (balloon, _) = try KeyframeGenerator.makeBalloon(plan: p.plan, law: law)
        try requireContext(context)
        // Historical generator calibration creates a reference-backend body.
        // Read once through its public checked API; never expose owned live regions.
        let calibratedRegions = try balloon.legacyRegionReferences()
        guard balloon.positions == p.plan.positions, balloon.previousPositions == p.plan.positions,
              balloon.velocities.allSatisfy({ $0 == .zero }), balloon.restEdgeLengths.count == p.plan.positions.count,
              balloon.restEdgeLengths.allSatisfy({ $0.isFinite && $0 > 0 }),
              calibratedRegions.count == p.plan.chambers.count + p.plan.throats.count,
              let descriptor = balloon.nozzle else { throw ExportError.invalidCalibration }
        var regionSnapshots: [RegionCalibration] = []
        for r in calibratedRegions {
            let numbers = [r.lambdaStd, r.thicknessScale, r.maxLambdaFraction, r.standardArea, r.deflatedArea,
                           r.standardVolume, r.volumeCoefficient, r.perimeter, r.perimeter0]
            guard numbers.allSatisfy({ $0.isFinite && $0 > 0 }), r.lambdaStd > 1,
                  r.edgeThicknessFactors.values.allSatisfy({ $0.isFinite && $0 > 0 }),
                  r.branchLambda.map(\.isFinite) ?? true, r.lambdaCapRatio.map(\.isFinite) ?? true,
                  r.lambdaCap.isFinite || r.lambdaCap == .infinity else { throw ExportError.invalidCalibration }
            regionSnapshots.append(RegionCalibration(name: r.name, kind: r.kind, volumeModel: r.volumeModel,
                                                      vertexIDs: r.vertexIDs, edgeIDs: r.edgeIDs, clusterIDs: r.clusterIDs,
                                                      lambdaStd: r.lambdaStd, thicknessScale: r.thicknessScale,
                                                      maxLambdaFraction: r.maxLambdaFraction, lambdaCap: r.lambdaCap.isFinite ? r.lambdaCap : nil,
                                                      lambdaCapRatio: r.lambdaCapRatio, branchLambda: r.branchLambda,
                                                      edgeThicknessFactors: r.edgeThicknessFactors.sorted(by: { $0.key < $1.key }).map { .init(edgeID: $0.key, factor: $0.value) },
                                                      derivesLambdaStdFromThickness: r.derivesLambdaStdFromThickness,
                                                      derivesThicknessFromChamberPressure: r.derivesThicknessFromChamberPressure,
                                                      standardArea: r.standardArea, deflatedArea: r.deflatedArea, standardVolume: r.standardVolume,
                                                      volumeCoefficient: r.volumeCoefficient, perimeter: r.perimeter, perimeter0: r.perimeter0))
        }
        let nozzle = NozzleCalibration(regionIndex: descriptor.regionIndex, chamberIndex: descriptor.chamberIndex,
                                       roots: [descriptor.rootA, descriptor.rootB], knot: [descriptor.knotA, descriptor.knotB],
                                       lips: [descriptor.lipA, descriptor.lipB], transitionLength: descriptor.transitionLength,
                                       knotWidthRatio: descriptor.knotWidthRatio, tipWidthRatio: descriptor.tipWidthRatio,
                                       referenceRootWidth: descriptor.referenceRootWidth)
        guard [nozzle.transitionLength, nozzle.knotWidthRatio, nozzle.tipWidthRatio, nozzle.referenceRootWidth].allSatisfy({ $0.isFinite && $0 >= 0 }),
              nozzle.referenceRootWidth > 0, nozzle.roots == [plannedNozzle.vertexIDs.first!, plannedNozzle.vertexIDs.last!],
              Set(nozzle.knot) == Set(p.plan.nozzle.knot), Set(nozzle.lips) == Set(p.plan.nozzle.lips) else { throw ExportError.invalidCalibration }
        guard balloon.edgeOwner.count == p.plan.positions.count,
              balloon.edgeOwner.allSatisfy({ calibratedRegions.indices.contains($0) }) else { throw ExportError.invalidCalibration }
        var retained: [RetainedNozzleEdge] = []
        let nozzleSet = Set(p.plan.nozzle.vertices)
        for loop in p.plan.loops {
            for k in 0..<loop.count {
                let i = loop.start + k, j = loop.start + (k + 1) % loop.count
                guard balloon.nextVertex[i] == j else { throw ExportError.invalidCalibration }
                if nozzleSet.contains(i) && nozzleSet.contains(j) {
                    guard balloon.edgeOwner[i] == descriptor.regionIndex else { throw ExportError.invalidCalibration }
                    retained.append(.init(startID: i, endID: j, compiledMeters: balloon.restEdgeLengths[i]))
                }
            }
        }
        guard retained.count == 5, Set(retained.map(\.startID)) == Set(plannedNozzle.vertexIDs.dropLast()) else { throw ExportError.invalidCalibration }
        let material = MaterialSnapshot(law: LawSnapshot(law), lambdaMax: law.lambdaMax, chamberLambdaStd: p.plan.chambers[0].lambdaStd, historicalLSTD: historicalLSTD, historicalLMAX: historicalLMAX,
                                        initializationContext: context, calibratedRegions: regionSnapshots, nozzle: nozzle,
                                        boundaryEdgeOwner: balloon.edgeOwner, retainedNozzleEdges: retained, nozzleTransitionApplied: false)
        let b = p.boundary
        let authoredShoulders: [Int]?
        if case .preserveSVGNeck = input.selection {
            guard let leftRoot = p.mapping.roleIDs[.leftRoot], let left = p.mapping.roleIDs[.leftBodyJoin],
                  let right = p.mapping.roleIDs[.rightBodyJoin] else { throw ExportError.boundaryDrift }
            authoredShoulders = p.plan.nozzle.vertices.first == leftRoot ? [left, right] : [right, left]
        } else { authoredShoulders = nil }
        let source = Source(sourceID: sourceID, shapeID: input.id.rawValue, sourceSHA256: input.sourceSHA256,
                            preparedSHA256: fingerprint, referenceSHA256: b.recipe.referenceSHA256, referenceRecipeID: b.recipe.referenceRecipeID,
                            boundaryRevision: b.revision, builderRevision: CustomShapeStandardMeshBuilder.revision,
                            exporterRevision: revision, sizePolicyRevision: input.conversionRecipe.sizePolicyRevision,
                            metersPerSVGUnit: input.conversionRecipe.metersPerSVGUnit, neckLengthMultiplier: b.appliedTubeLengthMultiplier,
                            transitionHeightMeters: b.recipe.transitionHeightMeters, transitionSegments: b.recipe.transitionSegments,
                            authoredNeckShoulders: authoredShoulders)
        let seed = StandardMeshSeed(schema: schema, stage: "standardMeshPrepared", vertexCount: p.plan.positions.count,
                                    standard: p.plan.positions, loops: p.plan.loops, nozzle: p.plan.nozzle,
                                    chambers: p.plan.chambers, throats: p.plan.throats, interior: p.interior,
                                    compiledRestEdgeLength: balloon.restEdgeLengths, regionOrder: regionSnapshots.map(\.name),
                                    material: material, source: source)
        let bytes = try CustomShapeDigest.encode(seed)
        guard bytes.count <= limits.seedBytes else { throw ExportError.resourceLimit }
        return Exported(seed: seed, bytes: bytes, sha256: CustomShapeDigest.sha256(bytes))
    }
    private static func sameLaw(_ a: LatexLaw, _ b: LatexLaw) -> Bool {
        zip([a.c1, a.c2, a.t0, a.lambdaMax, a.hardenExponent], [b.c1, b.c2, b.t0, b.lambdaMax, b.hardenExponent]).allSatisfy { $0.0.bitPattern == $0.1.bitPattern }
    }
    private static func requireContext(_ c: InitializationContext) throws {
        guard c.ringSectorMaxLambdaFraction.bitPattern == MeshInstantiation.ringSectorMaxLambdaFraction.bitPattern,
              c.knotWidthRatio.bitPattern == MeshInstantiation.knotWidthRatio.bitPattern,
              c.knotTipRatio.bitPattern == MeshInstantiation.knotTipRatio.bitPattern else { throw ExportError.initializationContextDrift }
    }
    private static func preflight(_ p: CustomShapeStandardMeshBuilder.Prepared, context: InitializationContext, limits l: Limits) throws {
        guard [l.sourceBytes, l.bindingBytes, l.seedBytes, l.textBytes, l.planEntries, l.regionPairWork].allSatisfy({ $0 > 0 }),
              [context.ringSectorMaxLambdaFraction, context.knotWidthRatio, context.knotTipRatio].allSatisfy(\.isFinite),
              context.ringSectorMaxLambdaFraction > 0, context.knotWidthRatio >= 0, context.knotTipRatio >= 0 else { throw ExportError.invalidParameters }
        guard p.boundary.input.sourceSVG.count <= l.sourceBytes else { throw ExportError.resourceLimit }
        var counts: [Int] = [p.plan.positions.count, p.plan.loops.count, p.interior.interiorPoints.count, p.interior.boundaryDistance.count, p.interior.uv.count,
                             p.mapping.oldToNew.count, p.mapping.newToOld.count, p.mapping.edges.count]
        counts += p.plan.chambers.flatMap { [$0.vertexIDs.count, $0.adjacentThroats.count, $0.adjacentChambers.count] }
        counts += p.plan.throats.flatMap { [$0.vertexIDs.count, $0.sideRanges.count, $0.neighbors.count] }
        counts += p.interior.triangles.map(\.count)
        counts += p.interior.meanValueWeights.flatMap { [$0.indices.count, $0.weights.count] }
        var total = 0
        for count in counts { guard count <= l.planEntries - total else { throw ExportError.resourceLimit }; total += count }
        let regionCount = p.plan.chambers.count + p.plan.throats.count
        guard regionCount > 0, regionCount <= l.regionPairWork / regionCount else { throw ExportError.resourceLimit }
        let texts = p.plan.chambers.flatMap { [$0.name] + $0.adjacentThroats + $0.adjacentChambers }
            + p.plan.throats.flatMap { [$0.name] + $0.neighbors } + p.plan.warnings
            + [p.plan.nozzle.regionName, p.boundary.input.sourceSHA256, p.boundary.recipe.referenceSHA256, p.boundary.recipe.referenceRecipeID]
        var textCount = 0
        for value in texts { guard value.utf8.count <= l.textBytes - textCount else { throw ExportError.resourceLimit }; textCount += value.utf8.count }
    }
}
