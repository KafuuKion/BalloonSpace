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
    static let pipelineRevision = "svg-v2-swift-pipeline-2.0"
    private static let generatorHash = CustomShapeDigest.sha256(Data("BalloonMeshKit.SVGv2Pipeline/2.0".utf8))
    private static let neckReferenceHash = CustomShapeDigest.sha256(Data("SmoothAssetResampler/2.0+D3Neck".utf8))

    /// Pure-Swift `SVGv2Pipeline` is compiled directly into the app binary and always available.
    static var availableInProfile: Bool { true }

    static func hasBundledManifest(in bundle: Bundle) -> Bool {
        bundle == .main || bundle.url(forResource: "CustomShapeAuthoringProvider", withExtension: "json") != nil
    }

    static var nativeDependencies: [CustomShapeCandidateBundle.Dependency] {
        [
            .init(name: "generator", revision: pipelineRevision, sha256: generatorHash),
            .init(name: "standard-neck-reference", revision: "d3-neck-v2", sha256: neckReferenceHash),
        ]
    }

    /// Extracts the native Schema v2 `BalloonMeshAssetV2` stored in a generated candidate snapshot (if present).
    static func assetV2(from snapshot: CustomShapeCandidateStore.Snapshot) -> BalloonMeshAssetV2? {
        if let sidecar = snapshot.bundle.files.first(where: { $0.role == .ssfSidecar && $0.version == BalloonMeshAssetV2.schemaVersion }),
           let v2 = try? JSONDecoder().decode(BalloonMeshAssetV2.self, from: sidecar.bytes) {
            return v2
        }
        return try? SVGv2Pipeline.buildAssetV2(
            fromSVGData: snapshot.sourceSVG,
            options: .init(shapeName: snapshot.bundle.manifest.id.rawValue)
        )
    }

    static func bundled(storageRoot: URL) throws -> CustomShapeAuthoringService {
        let sourceStore = CustomShapeStore(root: storageRoot)
        let candidateRoot = storageRoot.appendingPathComponent("candidates", isDirectory: true)
        let deps = nativeDependencies

        return CustomShapeAuthoringService(generate: { request in
            let draft = try sourceStore.loadGenerationDraft(
                id: request.record.id,
                expectedRevision: request.record.revision
            )
            let input = try CustomShapeGeometryInput.prepare(
                id: draft.record.id,
                sourceSVG: draft.sourceSVG,
                expectedSourceSHA256: draft.record.sourceSHA256,
                options: draft.record.options,
                automaticAnchorPolicy: .holePreservingOuterSupportV2
            )

            let nozzleHint: NozzleHint
            switch input.selection {
            case let .automaticStandard(suggestion):
                nozzleHint = NozzleHint(base: suggestion.base, direction: suggestion.direction)
            case let .nozzle(req):
                nozzleHint = NozzleHint(base: req.base, direction: req.direction)
            case let .preserveSVGNeck(region):
                if !region.isEmpty {
                    let avg = region.reduce(Vector2.zero, +) * (1.0 / Double(region.count))
                    let dir = avg.normalized(or: Vector2(x: 0, y: -1))
                    nozzleHint = NozzleHint(base: avg, direction: dir)
                } else {
                    nozzleHint = NozzleHint(base: Vector2(x: 0, y: -0.15), direction: Vector2(x: 0, y: -1))
                }
            }

            let outline = OutlineInput(outer: input.outer, holes: input.holes, nozzle: nozzleHint)
            let v2 = try SVGv2Pipeline.buildAssetV2(
                from: outline,
                sourceSVG: "source.svg",
                options: .init(shapeName: draft.record.id.rawValue)
            )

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
            struct RecipeRecord: Codable {
                struct Prep: Codable { let transitionHeightMeters: Double }
                let preparationRecipe: Prep
                let requestedAutomaticTransitionHeight: Bool
            }
            let recipeBytes = try CustomShapeDigest.encode(RecipeRecord(
                preparationRecipe: .init(transitionHeightMeters: request.transitionHeightMeters),
                requestedAutomaticTransitionHeight: request.automaticallyFitTransitionHeight
            ))

            let appliedNeck: CustomShapeAppliedNeck
            if case .preserveSVGNeck = draft.record.options.neckSelection {
                appliedNeck = .preservedSVGNeck
            } else {
                appliedNeck = .standard
            }
            let generation = CustomShapeGeneration(
                pipelineRevision: pipelineRevision,
                appliedNeck: appliedNeck,
                fallbackReason: nil
            )
            let files: [CustomShapeCandidateBundle.File] = [
                .init(role: .mesh, version: bridged.schema, bytes: meshBytes),
                .init(role: .ssfSidecar, version: BalloonMeshAssetV2.schemaVersion, bytes: v2Bytes),
                .init(role: .materialRegions, version: "v2-regions/1", bytes: regionsBytes),
                .init(role: .mappingRecipe, version: "v2-recipe/1", bytes: recipeBytes),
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
                expectedRevision: request.previousCandidateRevision
            )
        }, load: { record in
            try CustomShapeCandidateStore(root: candidateRoot).loadGenerated(
                draft: record,
                dependencies: deps,
                previousDependencies: []
            )
        })
    }
}
