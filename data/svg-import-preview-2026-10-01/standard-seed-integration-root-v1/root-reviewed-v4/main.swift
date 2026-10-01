import Foundation
import Darwin
import BalloonCore
import BalloonMeshKit

private enum FixtureError: Error, CustomStringConvertible {
    case usage
    case unsafePath(String)
    case fixture(String)
    var description: String {
        switch self {
        case .usage: return "usage: seed-fixture --emit-seeds /absolute/repo/.build/output-dir | --decode /absolute/repo/.build/asset.balloonmesh [sidecar.json]"
        case .unsafePath(let path): return "path must stay inside repository .build: \(path)"
        case .fixture(let reason): return reason
        }
    }
}

private enum FixtureKind: String, Codable { case rectangleSingleRegion, rectangleWithHole, rectangleTwoRegions, rectangleAutomaticRegions, rectangleAutomaticRegionsWithHole }

private struct FixtureRecord: Codable {
    let kind: FixtureKind
    let automaticPartitionParameters: [String: Double]?
    let sourceFile: String
    let sourceBytes: Int
    let sourceSHA256: String
    let sourceID: String
    let shapeID: String
    let seedFile: String
    let seedSHA256: String
    let preparedSHA256: String
    let conversionRecipe: CustomShapeGeometryInput.ConversionRecipe
    let neckSelection: String
    let neckBaseX: Double
    let neckBaseY: Double
    let neckDirectionX: Double
    let neckDirectionY: Double
    let cutDepthMeters: Double
    let boundaryToleranceMeters: Double
    let referenceRecipeID: String
    let referenceSHA256: String
    let transitionHeightMeters: Double
    let transitionSegments: Int
    let regionNames: [String]
    let triangulationSteinerSpacingFactor: Double
    let triangulationBoundaryClearance: Double
    let accuracyPositionMeters: Double
    let accuracyRelativeArea: Double
    let accuracyWeightSum: Double
    let nozzleLambdaMax: Double
    let nozzleLambdaStd: Double
    let nozzleThicknessScale: Double
    let nozzleTipThickening: [Double]
    let nozzleMaxStretchRatio: Double
    let nozzleTransitionLengthMeters: Double
    let initializationContextRingSectorMaxLambdaFraction: Double
    let initializationContextKnotWidthRatio: Double
    let initializationContextKnotTipRatio: Double
    let builderLimitBoundaryVertices: Int
    let builderLimitRegions: Int
    let builderLimitRegionEdges: Int
    let builderLimitLatticeCandidates: Int
    let builderLimitTotalVertices: Int
    let builderLimitTriangles: Int
    let builderLimitDenseWeightCells: Int
    let builderLimitQuadraticPairs: Int
    let builderLimitRecoveryScanProxy: Int
    let exporterLimitSourceBytes: Int
    let exporterLimitBindingBytes: Int
    let exporterLimitSeedBytes: Int
    let exporterLimitTextBytes: Int
    let exporterLimitPlanEntries: Int
    let exporterLimitRegionPairWork: Int
}
private struct FixtureManifest: Codable {
    let schema: String
    let purpose: String
    let executionBoundary: String
    let fixtures: [FixtureRecord]
}
private struct BuiltFixture {
    let kind: FixtureKind
    let svg: Data
    let boundary: CustomShapeStandardNeckBoundary
    let prepared: CustomShapeStandardMeshBuilder.Prepared
    let exported: CustomShapeStandardMeshSeedExporter.Exported
    let sourceID: String
    let fingerprint: String
}

private let rectangleSVG = #"<svg viewBox="0 0 200 1013.4149581949955"><path d="M0 0 L200 0 L200 1013.4149581949955 L0 1013.4149581949955 Z"/></svg>"#
private let rectangleWithHoleSVG = #"<svg viewBox="0 0 200 1013.4149581949955"><path fill-rule="evenodd" d="M0 0 L200 0 L200 1013.4149581949955 L0 1013.4149581949955 Z M70 5 L90 5 L90 15 L70 15 Z"/></svg>"#
private let fixtureUUID = UUID(uuidString: "ae5adf51-8c83-4cc8-b2d1-b0017393cb5c")!
private let builderLimits = CustomShapeStandardMeshBuilder.Limits(
    boundaryVertices: 4096, regions: 32, regionEdges: 16384, latticeCandidates: 10000,
    totalVertices: 12000, triangles: 24000, denseWeightCells: 10000000,
    quadraticPairs: 100000000, recoveryScanProxy: 100000000000000
)
private let builderAccuracy = CustomShapeStandardMeshBuilder.Accuracy(
    positionMeters: 1e-9, relativeArea: 1e-8, weightSum: 1e-8
)
private let fixtureMaterial = CustomShapeStandardMeshBuilder.Material(
    lambdaMax: 5.805714285714285, nozzleLambdaStd: 1.15, nozzleThicknessScale: 1,
    nozzleTipThickening: [2, 4], nozzleMaxStretchRatio: 2,
    nozzleTransitionLengthMeters: 0.01842420974433299
)
private let exporterLimits = CustomShapeStandardMeshSeedExporter.Limits(
    sourceBytes: 100000, bindingBytes: 4000000, seedBytes: 8000000,
    textBytes: 16384, planEntries: 1000000, regionPairWork: 100000
)
private let initializationContext = CustomShapeStandardMeshSeedExporter.InitializationContext(
    ringSectorMaxLambdaFraction: 0.9, knotWidthRatio: 0.9, knotTipRatio: 0
)

private func triangulationOptions() -> Triangulator.Options {
    var options = Triangulator.Options()
    options.steinerSpacingFactor = 1
    options.boundaryClearance = 0.25
    return options
}
private func makeBoundary(_ svg: Data) throws -> CustomShapeStandardNeckBoundary {
    let preview = try CustomShapeImportPreviewDocument.read(data: svg)
    let options = try CustomShapeImportOptions(
        neckSelection: .nozzle(base: .init(x: 0.5, y: 1), directionX: 0, directionY: 1),
        neckLengthMultiplier: 1, previewFrame: preview.frame
    )
    let input = try CustomShapeGeometryInput.prepare(
        id: CustomShapeID(uuid: fixtureUUID), sourceSVG: svg,
        expectedSourceSHA256: CustomShapeDigest.sha256(svg), options: options
    )
    let cut = try CustomShapeNeckCutGeometry.prepare(
        input: input, cutDepthMeters: 10 * input.conversionRecipe.metersPerSVGUnit,
        boundaryToleranceMeters: 1e-9
    )
    return try CustomShapeStandardNeckBoundary.prepare(
        cut: cut,
        recipe: .init(referenceRecipeID: FrozenRoundStandardNeckProfile.recipeID,
                      referenceSHA256: FrozenRoundStandardNeckProfile.sourceSHA256,
                      transitionHeightMeters: 0.08, transitionSegments: 12)
    )
}

/// Existing fixture's explicit one-chamber complement and hole-bridge construction.
/// This is input data for this utility, not an automatic partition policy.
private func oneRegionSpecification(_ boundary: CustomShapeStandardNeckBoundary) -> CustomShapeStandardMeshBuilder.RegionSpecification {
    let n = boundary.outer.count
    let nozzle = boundary.semantics.nozzleVertices
    var ids = [nozzle.last!]
    var vertex = nozzle.last!
    repeat { vertex = (vertex + 1) % n; ids.append(vertex) } while vertex != nozzle.first!
    let flattened = boundary.outer + boundary.holes.flatMap { $0 }
    var start = n
    for hole in boundary.holes {
        var holeIDs = Array(start..<(start + hole.count))
        if (PolygonMath.signedArea(of: flattened, indices: ids) > 0) == (PolygonMath.signedArea(hole) > 0) { holeIDs.reverse() }
        var best = Double.infinity
        var outerIndex = 0
        var holeIndex = 0
        for i in ids.indices {
            for j in holeIDs.indices {
                let distance = flattened[ids[i]].distance(to: flattened[holeIDs[j]])
                if distance < best { best = distance; outerIndex = i; holeIndex = j }
            }
        }
        let ring = Array(holeIDs[holeIndex...]) + Array(holeIDs[..<holeIndex])
        ids.insert(contentsOf: ring + [ring[0], ids[outerIndex]], at: outerIndex + 1)
        start += hole.count
    }
    var chamber = PlannedChamber(name: "body", kind: .blob, vertexIDs: ids,
                                 lambdaStd: 4.354285714285713, adjacentThroats: ["nozzle"], adjacentChambers: [])
    chamber.lambdaStdExplicit = true
    chamber.thicknessScale = 1
    chamber.maxLambdaFraction = 0.985
    return .init(chambers: [chamber], nonNozzleThroats: [], nozzleNeighbor: "body")
}
private func twoRegionSpecification(_ boundary: CustomShapeStandardNeckBoundary) throws -> CustomShapeStandardMeshBuilder.RegionSpecification {
    let original = oneRegionSpecification(boundary).chambers[0]
    guard let split = original.vertexIDs.firstIndex(where: { id in
        if case .originalOuterVertex(0) = boundary.vertexSources[id] { return true }
        return false
    }), let joinVertex = boundary.semantics.orderedMarks.first(where: { $0.role == .rightBodyJoin })?.vertexID,
       let join = original.vertexIDs.firstIndex(of: joinVertex) else {
        throw FixtureError.fixture("rectangle split marks were not found")
    }
    let low = min(split, join), high = max(split, join)
    let sideA = Array(original.vertexIDs[low...high])
    let sideB = Array(original.vertexIDs[high...]) + Array(original.vertexIDs[..<low]) + [original.vertexIDs[low]]
    var chamberA = PlannedChamber(name: "bodyA", kind: .blob, vertexIDs: sideA, lambdaStd: 4.354285714285713,
                                  adjacentThroats: [], adjacentChambers: ["bodyB"])
    var chamberB = PlannedChamber(name: "bodyB", kind: .blob, vertexIDs: sideB, lambdaStd: 4.354285714285713,
                                  adjacentThroats: ["nozzle"], adjacentChambers: ["bodyA"])
    let roots = Set([boundary.semantics.nozzleVertices.first!, boundary.semantics.nozzleVertices.last!])
    if roots.isSubset(of: Set(chamberA.vertexIDs)) {
        chamberA.adjacentThroats = ["nozzle"]
        chamberB.adjacentThroats = []
    }
    chamberA.lambdaStdExplicit = true
    chamberA.thicknessScale = 1
    chamberA.maxLambdaFraction = 0.985
    chamberB.lambdaStdExplicit = true
    chamberB.thicknessScale = 1.2
    chamberB.maxLambdaFraction = 0.985
    let nozzleNeighbor = chamberA.adjacentThroats.isEmpty ? "bodyB" : "bodyA"
    return .init(chambers: [chamberA, chamberB], nonNozzleThroats: [], nozzleNeighbor: nozzleNeighbor)
}

private func build(_ kind: FixtureKind, svgText: String) throws -> BuiltFixture {
    let svg = Data(svgText.utf8)
    let boundary = try makeBoundary(svg)
    let prepared: CustomShapeStandardMeshBuilder.Prepared
    switch kind {
    case .rectangleAutomaticRegions, .rectangleAutomaticRegionsWithHole:
        let scale = boundary.cut.input.conversionRecipe.metersPerSVGUnit
        let regionMaterial = CustomShapeAutomaticRegionPreparation.RegionMaterial(lambdaStd: 4.354285714285713, thicknessScale: 1, maxLambdaFraction: 0.985)
        let options = PreservingPartitioner.Options(defaultLambdaStd: regionMaterial.lambdaStd, nozzleLambdaStd: fixtureMaterial.nozzleLambdaStd, throatRatio: 0.55, minThroatEdges: 3, throatWindowMeters: 100 * scale, widthSmoothingRadiusMeters: 2 * scale, ringHoleVisibility: 0.6, sectorCount: 4, geometryToleranceMeters: 1e-9, maximumVertices: 4096, maximumQuadraticPairs: 100000000, maximumRegions: 32, maximumRegionEdges: 16384, maximumVisibilityChecks: 10000000)
        prepared = try CustomShapeAutomaticRegionPreparation.prepare(boundary: boundary, partitionOptions: options, regionMaterial: regionMaterial, material: fixtureMaterial, triangulation: triangulationOptions(), accuracy: builderAccuracy, limits: builderLimits).mesh
    case .rectangleSingleRegion, .rectangleWithHole, .rectangleTwoRegions:
        let regions = kind == .rectangleTwoRegions ? try twoRegionSpecification(boundary) : oneRegionSpecification(boundary)
        prepared = try CustomShapeStandardMeshBuilder.prepare(boundary: boundary, regions: regions, material: fixtureMaterial, triangulation: triangulationOptions(), accuracy: builderAccuracy, limits: builderLimits)
    }
    let sourceID = "attachment-compatibility-narrow-rectangle-v1:\(kind.rawValue)"
    let fingerprint = try CustomShapeStandardMeshSeedExporter.bindingSHA256(
        prepared: prepared, initializationContext: initializationContext, limits: exporterLimits
    )
    let exported = try CustomShapeStandardMeshSeedExporter.export(
        prepared: prepared, expectedSourceSHA256: boundary.cut.input.sourceSHA256,
        expectedPreparedSHA256: fingerprint, sourceID: sourceID, law: .calibrated,
        initializationContext: initializationContext, accuracy: builderAccuracy,
        meshLimits: builderLimits, limits: exporterLimits
    )
    return BuiltFixture(kind: kind, svg: svg, boundary: boundary, prepared: prepared,
                        exported: exported, sourceID: sourceID, fingerprint: fingerprint)
}

private func allowedBuildPath(_ raw: String, mustExist: Bool) throws -> URL {
    guard raw.hasPrefix("/") else { throw FixtureError.unsafePath(raw) }
    let fm = FileManager.default
    let repo = URL(fileURLWithPath: fm.currentDirectoryPath, isDirectory: true).standardizedFileURL
    let buildRoot = repo.appendingPathComponent(".build", isDirectory: true).resolvingSymlinksInPath()
    let candidate = URL(fileURLWithPath: raw).standardizedFileURL.resolvingSymlinksInPath()
    guard candidate.path.hasPrefix(buildRoot.path + "/") else { throw FixtureError.unsafePath(raw) }
    if mustExist && !fm.fileExists(atPath: candidate.path) { throw FixtureError.unsafePath(raw) }
    return candidate
}

private func emitSeeds(to rawOutputPath: String) throws {
    let output = try allowedBuildPath(rawOutputPath, mustExist: false)
    try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
    let inputs: [(FixtureKind, String, String)] = [
        (.rectangleSingleRegion, "rectangle.svg", rectangleSVG),
        (.rectangleWithHole, "rectangle-with-hole.svg", rectangleWithHoleSVG),
        (.rectangleTwoRegions, "rectangle-two-regions.svg", rectangleSVG),
        (.rectangleAutomaticRegions, "rectangle-automatic.svg", rectangleSVG),
        (.rectangleAutomaticRegionsWithHole, "rectangle-automatic-hole.svg", rectangleWithHoleSVG),
    ]
    var records: [FixtureRecord] = []
    for (kind, sourceFile, svgText) in inputs {
        let built = try build(kind, svgText: svgText)
        let seedFile = "\(kind.rawValue).seed.json"
        let conversion = built.boundary.cut.input.conversionRecipe
        try built.svg.write(to: output.appendingPathComponent(sourceFile), options: .atomic)
        try built.exported.bytes.write(to: output.appendingPathComponent(seedFile), options: .atomic)
        records.append(FixtureRecord(
            kind: kind, automaticPartitionParameters: (kind == .rectangleAutomaticRegions || kind == .rectangleAutomaticRegionsWithHole) ? ["defaultLambdaStd": 4.354285714285713, "nozzleLambdaStd": 1.15, "regionThicknessScale": 1, "regionMaxLambdaFraction": 0.985, "throatRatio": 0.55, "minThroatEdges": 3, "throatWindowMeters": 100 * conversion.metersPerSVGUnit, "widthSmoothingRadiusMeters": 2 * conversion.metersPerSVGUnit, "ringHoleVisibility": 0.6, "sectorCount": 4, "geometryToleranceMeters": 1e-9, "maximumVertices": 4096, "maximumQuadraticPairs": 100000000, "maximumRegions": 32, "maximumRegionEdges": 16384, "maximumVisibilityChecks": 10000000] : nil, sourceFile: sourceFile, sourceBytes: built.svg.count,
            sourceSHA256: built.boundary.cut.input.sourceSHA256, sourceID: built.sourceID,
            shapeID: built.boundary.cut.input.id.rawValue, seedFile: seedFile,
            seedSHA256: built.exported.sha256, preparedSHA256: built.fingerprint,
            conversionRecipe: conversion, neckSelection: "nozzle(base:0.5,1; direction:0,1)",
            neckBaseX: 0.5, neckBaseY: 1, neckDirectionX: 0, neckDirectionY: 1,
            cutDepthMeters: 10 * conversion.metersPerSVGUnit, boundaryToleranceMeters: 1e-9,
            referenceRecipeID: built.boundary.recipe.referenceRecipeID,
            referenceSHA256: built.boundary.recipe.referenceSHA256,
            transitionHeightMeters: built.boundary.recipe.transitionHeightMeters,
            transitionSegments: built.boundary.recipe.transitionSegments,
            regionNames: built.prepared.plan.chambers.map(\.name) + built.prepared.plan.throats.map(\.name),
            triangulationSteinerSpacingFactor: 1, triangulationBoundaryClearance: 0.25,
            accuracyPositionMeters: builderAccuracy.positionMeters,
            accuracyRelativeArea: builderAccuracy.relativeArea, accuracyWeightSum: builderAccuracy.weightSum,
            nozzleLambdaMax: fixtureMaterial.lambdaMax, nozzleLambdaStd: fixtureMaterial.nozzleLambdaStd,
            nozzleThicknessScale: fixtureMaterial.nozzleThicknessScale,
            nozzleTipThickening: fixtureMaterial.nozzleTipThickening,
            nozzleMaxStretchRatio: fixtureMaterial.nozzleMaxStretchRatio,
            nozzleTransitionLengthMeters: fixtureMaterial.nozzleTransitionLengthMeters,
            initializationContextRingSectorMaxLambdaFraction: initializationContext.ringSectorMaxLambdaFraction,
            initializationContextKnotWidthRatio: initializationContext.knotWidthRatio,
            initializationContextKnotTipRatio: initializationContext.knotTipRatio,
            builderLimitBoundaryVertices: builderLimits.boundaryVertices,
            builderLimitRegions: builderLimits.regions,
            builderLimitRegionEdges: builderLimits.regionEdges,
            builderLimitLatticeCandidates: builderLimits.latticeCandidates,
            builderLimitTotalVertices: builderLimits.totalVertices,
            builderLimitTriangles: builderLimits.triangles,
            builderLimitDenseWeightCells: builderLimits.denseWeightCells,
            builderLimitQuadraticPairs: builderLimits.quadraticPairs,
            builderLimitRecoveryScanProxy: builderLimits.recoveryScanProxy,
            exporterLimitSourceBytes: exporterLimits.sourceBytes,
            exporterLimitBindingBytes: exporterLimits.bindingBytes,
            exporterLimitSeedBytes: exporterLimits.seedBytes,
            exporterLimitTextBytes: exporterLimits.textBytes,
            exporterLimitPlanEntries: exporterLimits.planEntries,
            exporterLimitRegionPairWork: exporterLimits.regionPairWork
        ))
    }
    let manifest = FixtureManifest(
        schema: "standard-seed-integration-fixtures/1.0",
        purpose: "Builder-to-real-seed-exporter integration inputs for Python API parity.",
        executionBoundary: "generatedUncertified seed only; no certification, App, physics integration, or keyframe generation",
        fixtures: records
    )
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    try encoder.encode(manifest).write(to: output.appendingPathComponent("fixture-manifest.json"), options: .atomic)
    print("wrote 5 seed JSON files under \(output.path)")
}

private func decodeBalloonMesh(at rawAssetPath: String, sidecarPath rawSidecarPath: String?) throws {
    let assetURL = try allowedBuildPath(rawAssetPath, mustExist: true)
    let asset = try BalloonMeshAsset.load(Data(contentsOf: assetURL))
    var seedMetadata: [String: Any] = [:]
    if let rawSidecarPath {
        let sidecarURL = try allowedBuildPath(rawSidecarPath, mustExist: true)
        if let sidecar = try JSONSerialization.jsonObject(with: Data(contentsOf: sidecarURL)) as? [String: Any],
           let standardSeed = sidecar["standardSeed"] as? [String: Any] { seedMetadata = standardSeed }
    }
    let summary: [String: Any] = [
        "schema": asset.schema, "shape": asset.shape, "vertexCount": asset.vertexCount,
        "loopCount": asset.loops.count, "chamberCount": asset.chambers.count,
        "throatCount": asset.throats.count, "restEdgeLengthCount": asset.unstretchedEdgeLength.count,
        "areaTableCount": asset.areaTables.count, "certification": "unverified",
        "readbackScope": "BalloonMeshAsset.load schema decode only", "seedMetadata": seedMetadata,
    ]
    let bytes = try JSONSerialization.data(withJSONObject: summary, options: [.prettyPrinted, .sortedKeys])
    print(String(decoding: bytes, as: UTF8.self))
}

do {
    let arguments = CommandLine.arguments
    guard arguments.count >= 3 else { throw FixtureError.usage }
    switch arguments[1] {
    case "--emit-seeds":
        guard arguments.count == 3 else { throw FixtureError.usage }
        try emitSeeds(to: arguments[2])
    case "--decode":
        guard arguments.count == 3 || arguments.count == 4 else { throw FixtureError.usage }
        try decodeBalloonMesh(at: arguments[2], sidecarPath: arguments.count == 4 ? arguments[3] : nil)
    default: throw FixtureError.usage
    }
} catch {
    fputs("seed-fixture: \(error)\n", stderr)
    exit(EXIT_FAILURE)
}
