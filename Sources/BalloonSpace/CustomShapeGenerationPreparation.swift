import Foundation
import BalloonCore
import BalloonMeshKit

/// Native preparation for an explicitly configured, still-uncertified candidate.
/// Reuses the existing reader/cut/frozen neck/builder/static-calibration chain.
enum CustomShapeGenerationPreparation {
    struct Recipe: Codable, Equatable, Sendable {
        let revision: String
        let cutDepthSVGUnits: Double
        let transitionHeightMeters: Double
        let transitionSegments: Int
        /// An explicit connection comes from saved nozzle options; older drafts retain the standard cut.
        static func singleRegion(transitionHeightMeters: Double, connection: CustomShapeImportOptions.StandardNeckConnection? = nil) -> Self {
            Self(revision: "existing-single-region-hole-preserving-static-chain-v2",
                 cutDepthSVGUnits: connection?.cutDepthSVGUnits ?? CustomShapeImportOptions.StandardNeckConnection.defaults.cutDepthSVGUnits,
                 transitionHeightMeters: connection?.transitionHeightMeters ?? transitionHeightMeters, transitionSegments: 12)
        }
    }
    struct Prepared {
        let input: CustomShapeGeometryInput
        let seed: CustomShapeStandardMeshSeedExporter.Exported
        let generation: CustomShapeGeneration
        let recipe: Recipe
    }
    static func prepare(draft: CustomShapeDraftFiles, recipe: Recipe) throws -> Prepared {
        try Task.checkCancellation()
        try CustomShapeGenerationInputGuard.validate(draft.sourceSVG)
        guard recipe.revision == "existing-single-region-hole-preserving-static-chain-v2",
              recipe.cutDepthSVGUnits.isFinite, recipe.cutDepthSVGUnits > 0,
              recipe.transitionHeightMeters.isFinite, recipe.transitionHeightMeters > 0,
              recipe.transitionSegments >= 1, recipe.transitionSegments <= 64 else {
            throw CustomShapeGenerationFailure(code: "invalid_recipe", reason: "静态生成配方无效。")
        }
        var input = try CustomShapeGeometryInput.prepare(id: draft.record.id, sourceSVG: draft.sourceSVG,
            expectedSourceSHA256: draft.record.sourceSHA256, options: draft.record.options)
        try Task.checkCancellation()
        let boundary: CustomShapeStandardMeshBuilder.Boundary
        let appliedNeck: CustomShapeAppliedNeck
        var appliedRecipe = recipe
        if case .preserveSVGNeck = input.selection {
            boundary = try .init(preserving: input)
            appliedNeck = .preservedSVGNeck
        } else {
            do {
                boundary = .init(try Self.standardBoundary(input, recipe: recipe))
            } catch {
                guard case .automaticStandard = input.selection,
                      (error as? CustomShapeNeckCutGeometry.PreparationError) == .ambiguousCut
                        || (error as? CustomShapeStandardNeckBoundary.PreparationError) == .cutTooNarrow else { throw error }
                // Reuse the archived hole-preserving shape support only for the
                // explicit automatic choice. No change to the requested height.
                input = try CustomShapeGeometryInput.prepare(id: input.id, sourceSVG: input.sourceSVG,
                    expectedSourceSHA256: input.sourceSHA256, options: input.requestedOptions,
                    automaticAnchorPolicy: .holePreservingOuterSupportV2)
                let result = try Self.selectBoundary(input: input, recipe: recipe)
                boundary = .init(result.boundary)
                appliedRecipe = result.recipe
            }
            appliedNeck = .standard
        }
        // Reuse the reviewed one-region seed construction. The body walk retains
        // every hole with a forward/reverse bridge; bridge contributions cancel.
        // Material regions never create separate runtime contents inventories.
        let specification = singleRegionSpecification(boundary)
        var triangulation = Triangulator.Options()
        triangulation.steinerSpacingFactor = 1; triangulation.boundaryClearance = 0.25
        let limits = CustomShapeStandardMeshBuilder.Limits(boundaryVertices: 4096, regions: 32,
            regionEdges: 16384, latticeCandidates: 10000, totalVertices: 12000, triangles: 24000,
            denseWeightCells: 10000000, quadraticPairs: 100000000, recoveryScanProxy: 100000000000000)
        let accuracy = CustomShapeStandardMeshBuilder.Accuracy(positionMeters: 1e-9, relativeArea: 1e-8, weightSum: 1e-8)
        let material = CustomShapeStandardMeshBuilder.Material(lambdaMax: 5.805714285714285,
            nozzleLambdaStd: 1.15, nozzleThicknessScale: 1, nozzleTipThickening: [2, 4],
            nozzleMaxStretchRatio: 2, nozzleTransitionLengthMeters: 0.01842420974433299)
        let mesh = try CustomShapeStandardMeshBuilder.prepare(boundary: boundary,
            regions: specification,
            material: material, triangulation: triangulation, accuracy: accuracy, limits: limits)
        let context = CustomShapeStandardMeshSeedExporter.InitializationContext(
            ringSectorMaxLambdaFraction: 0.9, knotWidthRatio: 0.9, knotTipRatio: 0)
        let exportLimits = CustomShapeStandardMeshSeedExporter.Limits(sourceBytes: 100000,
            bindingBytes: CustomShapeCandidateBundle.generatedPayloadByteLimit,
            seedBytes: CustomShapeCandidateBundle.generatedPayloadByteLimit, textBytes: 16384,
            planEntries: 1000000, regionPairWork: 100000)
        let preparedHash = try CustomShapeStandardMeshSeedExporter.bindingSHA256(
            prepared: mesh, initializationContext: context, limits: exportLimits)
        try Task.checkCancellation()
        let seed = try CustomShapeStandardMeshSeedExporter.export(prepared: mesh,
            expectedSourceSHA256: input.sourceSHA256, expectedPreparedSHA256: preparedHash,
            sourceID: "saved-draft:" + draft.record.id.rawValue + ":" + draft.record.revision.uuidString.lowercased(),
            law: .calibrated, initializationContext: context, accuracy: accuracy,
            meshLimits: limits, limits: exportLimits)
        let generation = CustomShapeGeneration(pipelineRevision: CustomShapeNativeGenerationTool.revision,
                                               appliedNeck: appliedNeck, fallbackReason: nil)
        try generation.validate(options: input.requestedOptions)
        return Prepared(input: input, seed: seed, generation: generation, recipe: appliedRecipe)
    }


    private static func standardBoundary(_ input: CustomShapeGeometryInput, recipe: Recipe) throws -> CustomShapeStandardNeckBoundary {
        try Task.checkCancellation()
        let cut = try CustomShapeNeckCutGeometry.prepare(input: input,
            cutDepthMeters: recipe.cutDepthSVGUnits * input.conversionRecipe.metersPerSVGUnit,
            boundaryToleranceMeters: 1e-9)
        return try CustomShapeStandardNeckBoundary.prepare(cut: cut,
            recipe: .init(referenceRecipeID: FrozenRoundStandardNeckProfile.recipeID,
                          referenceSHA256: FrozenRoundStandardNeckProfile.sourceSHA256,
                          transitionHeightMeters: recipe.transitionHeightMeters,
                          transitionSegments: recipe.transitionSegments))
    }


    private struct BoundarySelection {
        let boundary: CustomShapeStandardNeckBoundary
        let recipe: Recipe
    }

    private static func selectBoundary(input: CustomShapeGeometryInput, recipe: Recipe) throws -> BoundarySelection {
        let firstFailure: Error
        do {
            return .init(boundary: try standardBoundary(input, recipe: recipe), recipe: recipe)
        } catch {
            guard (error as? CustomShapeNeckCutGeometry.PreparationError) == .ambiguousCut
                || (error as? CustomShapeStandardNeckBoundary.PreparationError) == .cutTooNarrow else { throw error }
            firstFailure = error
        }
        guard case .automaticStandard(let suggestion) = input.selection else { throw firstFailure }
        let scale = input.conversionRecipe.metersPerSVGUnit
        let axis = suggestion.direction
        let right = Vector2(x: -axis.y, y: axis.x)
        let depths = Array(Set(input.outer.map { (suggestion.base - $0).dot(axis) / scale })).sorted()
        let bounds = input.conversionRecipe.bodyBoundsSVG
        let eps = max(bounds.width, bounds.height) * scale * Double.ulpOfOne * 128
        // Original v8 support, not a shoulder guess: the first interval whose
        // transverse cut spans the existing neck gets one full validation.
        for (a, b) in zip(depths, depths.dropFirst()) {
            try Task.checkCancellation()
            let depth = a + (b - a) / 2
            guard depth.isFinite, depth > recipe.cutDepthSVGUnits, a < depth, depth < b else { continue }
            let center = suggestion.base - axis * (depth * scale)
            let signed = input.outer.map { ($0 - center).dot(axis) }
            if signed.contains(where: { abs($0) <= eps }) { continue }
            var crossings: [Double] = []
            for i in input.outer.indices {
                let next = (i + 1) % input.outer.count
                if (signed[i] > 0) != (signed[next] > 0) {
                    let t = signed[i] / (signed[i] - signed[next])
                    crossings.append((input.outer[i] + (input.outer[next] - input.outer[i]) * t - center).dot(right))
                }
            }
            guard crossings.count == 2,
                  crossings.min()! < FrozenRoundStandardNeckProfile.left.last!.x - eps * 32,
                  crossings.max()! > FrozenRoundStandardNeckProfile.right.last!.x + eps * 32 else { continue }
            let applied = Recipe(revision: recipe.revision, cutDepthSVGUnits: depth,
                transitionHeightMeters: recipe.transitionHeightMeters, transitionSegments: recipe.transitionSegments)
            return .init(boundary: try standardBoundary(input, recipe: applied), recipe: applied)
        }
        throw firstFailure
    }

    // Conserved reviewed helper: root-reviewed-v4/main.swift, oneRegionSpecification.
    private static func singleRegionSpecification(_ boundary: CustomShapeStandardMeshBuilder.Boundary) -> CustomShapeStandardMeshBuilder.RegionSpecification {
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
                                     lambdaStd: CustomShapeStandardMeshSeedExporter.historicalLSTD, adjacentThroats: ["nozzle"], adjacentChambers: [])
        chamber.lambdaStdExplicit = true
        chamber.thicknessScale = 1
        chamber.maxLambdaFraction = 0.985
        return .init(chambers: [chamber], nonNozzleThroats: [], nozzleNeighbor: "body")
    }

}

struct CustomShapeGenerationFailure: Error, Equatable, CustomStringConvertible {
    let code: String
    let reason: String
    var description: String { reason + " (" + code + ")" }
}

/// XML data only: no WebView, SVG script execution, network, entities or external files.
private final class CustomShapeGenerationInputGuard: NSObject, XMLParserDelegate {
    var rejected = false
    var depth = 0
    var elements = 0
    static func validate(_ bytes: Data) throws {
        guard !bytes.isEmpty, bytes.count <= 100000, let text = String(data: bytes, encoding: .utf8),
              text.range(of: #"<!\s*(DOCTYPE|ENTITY)|<\?xml-stylesheet"#,
                         options: [.regularExpression, .caseInsensitive]) == nil else {
            throw CustomShapeGenerationFailure(code: "unsafe_svg", reason: "SVG超出大小限制或包含外部实体声明。原文件和草稿已保留。")
        }
        let guarder = CustomShapeGenerationInputGuard(), parser = XMLParser(data: bytes)
        parser.shouldResolveExternalEntities = false; parser.delegate = guarder
        guard parser.parse(), !guarder.rejected else {
            throw CustomShapeGenerationFailure(code: "unsafe_svg", reason: "SVG必须是静态轮廓，不能包含脚本、外部资源或过深结构。原文件和草稿已保留。")
        }
    }
    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes attributeDict: [String: String]) {
        depth += 1; elements += 1
        let name = elementName.split(separator: ":").last!.lowercased()
        let forbidden = Set(["script", "foreignobject", "image", "use", "iframe", "object", "style"])
        if depth > 64 || elements > 4096 || forbidden.contains(name) || attributeDict.contains(where: { key, value in
            let k = key.split(separator: ":").last!.lowercased()
            return k.hasPrefix("on") || k == "href" || k == "src" || value.utf8.count > 65536
                || value.range(of: #"url\s*\("#, options: [.regularExpression, .caseInsensitive]) != nil
        }) { rejected = true; parser.abortParsing() }
    }
    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) { depth -= 1 }
    func parser(_ parser: XMLParser, resolveExternalEntityName name: String, systemID: String?) -> Data? {
        rejected = true; parser.abortParsing(); return nil
    }
}
