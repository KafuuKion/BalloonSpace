import Foundation
import BalloonCore
import BalloonMeshKit

/// Values only. The editor owns its task; the existing coordinator owns publication.
struct CustomShapeAuthoringService: Sendable {
    struct Request: Sendable {
        let record: CustomShapeRecord
        let transitionHeightMeters: Double
        let previousCandidateRevision: UUID?
        var automaticallyFitTransitionHeight = false
    }
    let generate: @Sendable (Request) async throws -> CustomShapeCandidateStore.Snapshot
    let load: @Sendable (CustomShapeRecord) async throws -> CustomShapeCandidateStore.Snapshot?
}
typealias CustomShapeAuthoringFactory = @Sendable () async throws -> CustomShapeAuthoringService

/// One lazy capability per library, shared by all its editors. No startup file reads.
actor CustomShapeAuthoringCapability {
    private let root: URL
    private var pending: Task<CustomShapeAuthoringService, Error>?
    init(root: URL) { self.root = root }
    func service() async throws -> CustomShapeAuthoringService {
        if let pending { return try await pending.value }
        let root = root
        let task = Task.detached { try CustomShapeAuthoringProvider.bundled(storageRoot: root) }
        pending = task
        do { return try await task.value }
        catch { pending = nil; throw error }
    }
}

/// Pure-Swift SVG authoring provider backed directly by `BalloonMeshKit.SVGv2Pipeline`.
/// Zero external Python/NumPy runtime required; generates native Schema v2 (`balloonmesh/2.0`) assets directly.
enum CustomShapeAuthoringProvider {
    static let pipelineRevision = "svg-v2-swift-pipeline-2.1"
    private static let generatorHash = CustomShapeDigest.sha256(Data("BalloonMeshKit.SVGv2Pipeline/2.1".utf8))
    private static let previousDependencies: [CustomShapeCandidateBundle.Dependency] = [
        .init(name: "generator", revision: "svg-v2-swift-pipeline-2.0",
              sha256: CustomShapeDigest.sha256(Data("BalloonMeshKit.SVGv2Pipeline/2.0".utf8))),
        .init(name: "standard-neck-reference", revision: "d3-neck-v2",
              sha256: CustomShapeDigest.sha256(Data("SmoothAssetResampler/2.0+D3Neck".utf8))),
    ]

    private struct RecipeRecord: Codable {
        let preparationRecipe: CustomShapeGenerationPreparation.Recipe
        let requestedPreparationRecipe: CustomShapeGenerationPreparation.Recipe?
        let requestedAutomaticTransitionHeight: Bool
        let validation: CustomShapeV2Validation.Report
    }

    /// Pure-Swift `SVGv2Pipeline` is compiled directly into the app binary and always available.
    static var availableInProfile: Bool { true }

    static func hasBundledManifest(in bundle: Bundle) -> Bool {
        bundle == .main || bundle.url(forResource: "CustomShapeAuthoringProvider", withExtension: "json") != nil
    }

    static var nativeDependencies: [CustomShapeCandidateBundle.Dependency] {
        [
            .init(name: "generator", revision: pipelineRevision, sha256: generatorHash),
            .init(name: "standard-neck-reference", revision: FrozenRoundStandardNeckProfile.recipeID,
                  sha256: FrozenRoundStandardNeckProfile.sourceSHA256),
        ]
    }

    /// Extracts the native Schema v2 `BalloonMeshAssetV2` stored in a generated candidate snapshot (if present).
    static func assetV2(from snapshot: CustomShapeCandidateStore.Snapshot) -> BalloonMeshAssetV2? {
        guard let sidecar = nativeSidecar(snapshot),
              let asset = try? BalloonMeshAssetV2.load(sidecar.bytes),
              asset.schema == BalloonMeshAssetV2.schemaVersion, asset.shape == snapshot.bundle.manifest.id.rawValue else {
            return nil
        }
        return asset
    }

    static func validationReport(from snapshot: CustomShapeCandidateStore.Snapshot) -> CustomShapeV2Validation.Report? {
        let manifest = snapshot.bundle.manifest
        guard manifest.recipe.generation.pipelineRevision == pipelineRevision,
              manifest.recipe.dependencies == nativeDependencies,
              let file = snapshot.bundle.files.first(where: { $0.role == .mappingRecipe && $0.version == "v2-recipe/2" }),
              let recipeDigest = manifest.files.first(where: { $0.role == .mappingRecipe }),
              recipeDigest.sha256 == CustomShapeDigest.sha256(file.bytes),
              let nativeDigest = manifest.files.first(where: { $0.role == .ssfSidecar }),
              nativeSidecar(snapshot) != nil,
              let recipe = try? JSONDecoder().decode(RecipeRecord.self, from: file.bytes),
              recipe.validation.passed,
              recipe.validation.previewMeshSHA256 == manifest.assetSHA256,
              recipe.validation.nativeAssetSHA256 == nativeDigest.sha256 else { return nil }
        return recipe.validation
    }

    private static func nativeSidecar(_ snapshot: CustomShapeCandidateStore.Snapshot) -> CustomShapeCandidateBundle.File? {
        let manifest = snapshot.bundle.manifest
        guard let sidecar = snapshot.bundle.files.first(where: { $0.role == .ssfSidecar && $0.version == BalloonMeshAssetV2.schemaVersion }),
              let digest = manifest.files.first(where: { $0.role == .ssfSidecar }),
              digest.version == sidecar.version, digest.byteCount == sidecar.bytes.count,
              digest.sha256 == CustomShapeDigest.sha256(sidecar.bytes) else { return nil }
        return sidecar
    }

    static func bundled(storageRoot: URL) throws -> CustomShapeAuthoringService {
        let sourceStore = CustomShapeStore(root: storageRoot)
        let candidateRoot = candidateDirectory(in: storageRoot)
        let deps = nativeDependencies

        return CustomShapeAuthoringService(generate: { request in
            let draft = try sourceStore.loadGenerationDraft(
                id: request.record.id,
                expectedRevision: request.record.revision
            )
            let requested = CustomShapeGenerationPreparation.Recipe.singleRegion(
                transitionHeightMeters: request.transitionHeightMeters, connection: draft.record.options.standardNeckConnection)
            let (input, outer, semantics, applied, appliedNeck) = try prepareBoundary(
                draft, recipe: requested, automaticallyFitHeight: request.automaticallyFitTransitionHeight)
            let v2: BalloonMeshAssetV2
            do {
                v2 = try SVGv2Pipeline.buildAssetV2(
                    authoredOuter: outer, holes: input.holes, nozzleVertices: semantics.nozzleVertices,
                    outwardAxis: semantics.outwardAxis, sourceSVG: "source.svg",
                    options: .init(shapeName: draft.record.id.rawValue))
            } catch is MeshKitError {
                throw CustomShapeGenerationFailure(code: "v2_mesh",
                    reason: "当前轮廓无法生成可用网格。请调整SVG或气嘴、颈部设置后重试。原草稿和已有结果已保留。")
            }

            // Attach exact provenance onto the legacy-bridged mesh for CustomShapeCandidateBundle integrity verification
            var bridged = v2.toLegacyAsset()
            bridged.shape = draft.record.id.rawValue
            bridged.sourceSVG = "source.svg"
            bridged.sourceSHA256 = draft.record.sourceSHA256

            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            let meshBytes = try encoder.encode(bridged)
            let v2Bytes = try encoder.encode(v2)
            let regionsBytes = try CustomShapeDigest.encode([
                "schema": "v2-regions/1",
                "shape": draft.record.id.rawValue,
            ])
            let validation = try CustomShapeV2Validation.validate(v2, input: input,
                nativeAssetSHA256: CustomShapeDigest.sha256(v2Bytes), previewMeshSHA256: CustomShapeDigest.sha256(meshBytes))
            let recipeBytes = try CustomShapeDigest.encode(RecipeRecord(
                preparationRecipe: applied, requestedPreparationRecipe: requested == applied ? nil : requested,
                requestedAutomaticTransitionHeight: request.automaticallyFitTransitionHeight, validation: validation
            ))

            let generation = CustomShapeGeneration(
                pipelineRevision: pipelineRevision,
                appliedNeck: appliedNeck,
                fallbackReason: nil
            )
            let files: [CustomShapeCandidateBundle.File] = [
                .init(role: .mesh, version: bridged.schema, bytes: meshBytes),
                .init(role: .ssfSidecar, version: BalloonMeshAssetV2.schemaVersion, bytes: v2Bytes),
                .init(role: .materialRegions, version: "v2-regions/1", bytes: regionsBytes),
                .init(role: .mappingRecipe, version: "v2-recipe/2", bytes: recipeBytes),
            ]
            let prepared = try CustomShapeCandidateBundle.prepare(
                input: input,
                generation: generation,
                dependencies: deps,
                files: files,
                stage: .generatedUncertified
            )
            let storeReq = CustomShapeCandidateStore.Request(
                id: draft.record.id,
                sourceDraftRevision: draft.record.revision,
                sourceSHA256: draft.record.sourceSHA256,
                options: draft.record.options,
                generation: generation,
                dependencies: deps,
                bundleSHA256: prepared.manifest.bundleSHA256,
                stage: .generatedUncertified
            )
            return try CustomShapeCandidateStore(root: candidateRoot).save(
                prepared: prepared,
                sourceSVG: draft.sourceSVG,
                request: storeReq,
                expectedRevision: request.previousCandidateRevision,
                beforePublishing: { try Task.checkCancellation() }
            )
        }, load: { record in
            try CustomShapeCandidateStore(root: candidateRoot).loadGenerated(
                draft: record,
                dependencies: deps,
                previousDependencies: [previousDependencies]
            )
        })
    }

    static func candidateDirectory(in storageRoot: URL) -> URL {
        storageRoot.appendingPathComponent("candidates", isDirectory: true)
    }

    private static func prepareBoundary(
        _ draft: CustomShapeDraftFiles, recipe: CustomShapeGenerationPreparation.Recipe, automaticallyFitHeight: Bool
    ) throws -> (CustomShapeGeometryInput, [Vector2], CustomShapeStandardNeckBoundary.Semantics,
                 CustomShapeGenerationPreparation.Recipe, CustomShapeAppliedNeck) {
        let options = draft.record.options
        let input = try CustomShapeGeometryInput.prepare(id: draft.record.id, sourceSVG: draft.sourceSVG,
            expectedSourceSHA256: draft.record.sourceSHA256, options: options, automaticAnchorPolicy: .holePreservingOuterSupportV2)
        if case .preserveSVGNeck = input.selection {
            let semantics = try CustomShapePreservedNeckBoundary.recognize(input)
            return (input, input.outer, semantics, recipe, .preservedSVGNeck)
        }
        let policy: CustomShapeStandardNeckBoundary.TransitionHeightPolicy = automaticallyFitHeight ? .fitDefault : .reportLimit
        do {
            let boundary = try CustomShapeGenerationPreparation.standardBoundary(input, recipe: recipe, transitionPolicy: policy)
            return (input, boundary.outer, boundary.semantics, recipe.applying(boundary.recipe.transitionHeightMeters), .standard)
        } catch {
            guard case .automaticStandard = input.selection else { throw error }
            let initialError = error
            let alternateSupports: [CustomShapeGeometryInput.AutomaticAnchorPolicy] = [.clockwiseSupport, .counterClockwiseSupport]
            for support in alternateSupports {
                try Task.checkCancellation()
                let alternate = try CustomShapeGeometryInput.prepare(id: input.id, sourceSVG: input.sourceSVG,
                    expectedSourceSHA256: input.sourceSHA256, options: options, automaticAnchorPolicy: support)
                if let boundary = try? CustomShapeGenerationPreparation.standardBoundary(alternate, recipe: recipe, transitionPolicy: policy) {
                    return (alternate, boundary.outer, boundary.semantics, recipe.applying(boundary.recipe.transitionHeightMeters), .standard)
                }
            }
            throw initialError
        }
    }
}
