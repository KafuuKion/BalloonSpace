import Foundation

/// One explicitly owned generation per shape at a time. No catalog/runtime registration.
actor CustomShapeGenerationCoordinator {
    struct Result: Sendable {
        let candidate: CustomShapeCandidateStore.Snapshot
        let job: UUID
        let jobDirectory: URL
        let rawMeshSHA256: String
        let packagedMeshSHA256: String
        let seedSHA256: String
    }
    private struct MappingRecipe: Encodable {
        static let version = "native-generation-mapping-recipe-v2"
        let format: String
        let stage: String
        let futureReport: String
        let semanticValidation: String
        let sourceDraftRevision: UUID
        let sourceSHA256: String
        let options: CustomShapeImportOptions
        let preparationRecipe: CustomShapeGenerationPreparation.Recipe
        let requestedPreparationRecipe: CustomShapeGenerationPreparation.Recipe?
        let requestedAutomaticTransitionHeight: Bool?
        let seedSHA256: String
        let rawMeshSHA256: String
        let packagedMeshSHA256: String
        let nativeImplementationSHA256: String
        let seedBytes: Data
        let toolReceiptBytes: Data
        let boundaryDisposition: CustomShapeBoundaryDisposition
    }
    private let sourceStore: CustomShapeStore
    private let candidateStore: CustomShapeCandidateStore
    private let tool: CustomShapeNativeGenerationTool
    private let nativeImplementationSHA256: String
    private let referenceImplementationSHA256: String
    private let expectedNumericalRuntime: [String: String]?
    private var active: Set<CustomShapeID> = []
    init(sourceStore: CustomShapeStore, candidateStore: CustomShapeCandidateStore,
         tool: CustomShapeNativeGenerationTool, nativeImplementationSHA256: String,
         referenceImplementationSHA256: String, expectedNumericalRuntime: [String: String]? = nil) throws {
        guard [nativeImplementationSHA256, referenceImplementationSHA256].allSatisfy({
            $0.utf8.count == 64 && $0.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
        }) else { throw CustomShapeGenerationFailure(code: "implementation_binding", reason: "必须提供实测原生实现与标准气嘴依赖SHA-256。") }
        self.sourceStore = sourceStore; self.candidateStore = candidateStore; self.tool = tool
        self.nativeImplementationSHA256 = nativeImplementationSHA256
        self.referenceImplementationSHA256 = referenceImplementationSHA256
        self.expectedNumericalRuntime = expectedNumericalRuntime
    }
    func generate(id: CustomShapeID, expectedDraftRevision: UUID, expectedSourceSHA256: String,
                  expectedOptions: CustomShapeImportOptions,
                  recipe: CustomShapeGenerationPreparation.Recipe,
                  expectedCandidateRevision: UUID? = nil,
                  automaticallyFitTransitionHeight: Bool = false) async throws -> Result {
        guard active.insert(id).inserted else {
            throw CustomShapeGenerationFailure(code: "duplicate_request", reason: "此形状已有生成任务，请等待或取消该任务。")
        }
        defer { active.remove(id) }
        try Task.checkCancellation()
        let draft = try sourceStore.loadGenerationDraft(id: id, expectedRevision: expectedDraftRevision)
        guard draft.record.sourceSHA256 == expectedSourceSHA256, draft.record.options == expectedOptions else {
            throw CustomShapeGenerationFailure(code: "stale_draft", reason: "来源或导入参数已改变，未启动生成。")
        }
        let preparation = try CustomShapeGenerationPreparation.prepare(draft: draft, recipe: recipe,
            automaticallyFitTransitionHeight: automaticallyFitTransitionHeight)
        let output = try await tool.run(seed: preparation.seed.bytes,
            expectedSHA256: preparation.seed.sha256, sourceID: preparation.seed.seed.source.sourceID)
        try Task.checkCancellation()
        guard let mesh = try JSONSerialization.jsonObject(with: output.rawMesh) as? [String: Any],
              let sidecar = try JSONSerialization.jsonObject(with: output.sidecar) as? [String: Any],
              let seedObject = try JSONSerialization.jsonObject(with: preparation.seed.bytes) as? [String: Any],
              let standardSeed = sidecar["standardSeed"] as? [String: Any],
              let keyframes = mesh["keyframes"] as? [String: Any],
              let actualStandard = keyframes["standard"] as? [Any],
              let seedStandard = seedObject["standard"] as? [Any],
              let actualSource = standardSeed["source"] as? [String: Any],
              let seedSource = seedObject["source"] as? [String: Any],
              let actualMaterial = standardSeed["material"] as? [String: Any],
              let seedMaterial = seedObject["material"] as? [String: Any],
              standardSeed["inputSHA256"] as? String == preparation.seed.sha256,
              standardSeed["schema"] as? String == preparation.seed.seed.schema,
              NSArray(array: actualStandard).isEqual(to: seedStandard),
              NSDictionary(dictionary: actualSource).isEqual(to: seedSource),
              NSDictionary(dictionary: actualMaterial).isEqual(to: seedMaterial) else {
            throw CustomShapeGenerationFailure(code: "output_provenance", reason: "生成输出未匹配实测标准种子、来源或静态材料；原草稿已保留。")
        }
        guard mesh["shape"] as? String == id.rawValue,
              mesh["sourceSHA256"] as? String == expectedSourceSHA256, mesh["sourceSVG"] == nil else {
            throw CustomShapeGenerationFailure(code: "mesh_binding", reason: "生成资产来源绑定不匹配。")
        }
        // Packaging adds exactly one provenance field. Raw API bytes remain in mapping recipe/job.
        guard output.rawMesh.first == 123, output.rawMesh.last == 125 else {
            throw CustomShapeGenerationFailure(code: "tool_protocol", reason: "生成资产必须是完整JSON对象。")
        }
        var packaged = Data(#"{"sourceSVG":"source.svg","#.utf8)
        packaged.append(output.rawMesh.dropFirst())
        let rawHash = CustomShapeDigest.sha256(output.rawMesh), packagedHash = CustomShapeDigest.sha256(packaged)
        let mapping = MappingRecipe(format: MappingRecipe.version, stage: "generatedUncertified",
            futureReport: "pending", semanticValidation: "unvalidated", sourceDraftRevision: expectedDraftRevision,
            sourceSHA256: expectedSourceSHA256, options: expectedOptions, preparationRecipe: preparation.recipe,
            requestedPreparationRecipe: preparation.recipe == recipe ? nil : recipe,
            requestedAutomaticTransitionHeight: automaticallyFitTransitionHeight ? true : nil,
            seedSHA256: preparation.seed.sha256, rawMeshSHA256: rawHash, packagedMeshSHA256: packagedHash,
            nativeImplementationSHA256: nativeImplementationSHA256, seedBytes: preparation.seed.bytes,
            toolReceiptBytes: output.receipt,
            boundaryDisposition: .read(receipt: output.receipt, expectedMeshSHA256: rawHash))
        let files: [CustomShapeCandidateBundle.File] = [
            .init(role: .mesh, version: "balloonmesh/1.1", bytes: packaged),
            .init(role: .ssfSidecar, version: "historical-rn3-ssf-v1", bytes: output.sidecar),
            // Raw bytes remain in the job. The persisted mesh recovers them by undoing the
            // one provenance prefix above and checking rawMeshSHA256; avoid a second copy.
            .init(role: .mappingRecipe, version: MappingRecipe.version, bytes: try CustomShapeDigest.encode(mapping)),
            .init(role: .materialRegions, version: "static-calibrated-regions-v1", bytes: try CustomShapeDigest.encode(preparation.seed.seed.material))]
        guard CustomShapeCandidateBundle.fitsGeneratedPayload(files.map { $0.bytes.count }) else {
            throw CustomShapeGenerationFailure(code: "output_limit", reason: "候选包超出文件大小限制。")
        }
        guard let receipt = try JSONSerialization.jsonObject(with: output.receipt) as? [String: Any] else {
            throw CustomShapeGenerationFailure(code: "tool_protocol", reason: "生成工具回执格式无效。")
        }
        let numericalRuntime = receipt["numericalRuntime"] as? [String: String] ?? [:]
        guard !numericalRuntime.isEmpty else { throw CustomShapeGenerationFailure(code: "runtime_binding", reason: "缺少实测数值运行时依赖。") }
        if let expectedNumericalRuntime, numericalRuntime != expectedNumericalRuntime {
            throw CustomShapeGenerationFailure(code: "runtime_binding", reason: "数值运行时与受信任配置不匹配，未发布候选。")
        }
        let closure = ["native": nativeImplementationSHA256, "tool": output.closureSHA256,
            "numericalRuntime": CustomShapeDigest.sha256(try CustomShapeDigest.encode(numericalRuntime))]
        let dependencies: [CustomShapeCandidateBundle.Dependency] = [
            .init(name: "generator", revision: CustomShapeNativeGenerationTool.revision,
                  sha256: CustomShapeDigest.sha256(try CustomShapeDigest.encode(closure))),
            .init(name: "standard-neck-reference", revision: FrozenRoundStandardNeckProfile.recipeID,
                  sha256: referenceImplementationSHA256)]
        let bundle = try CustomShapeCandidateBundle.prepare(input: preparation.input, generation: preparation.generation,
            dependencies: dependencies, files: files, stage: .generatedUncertified)
        let request = CustomShapeCandidateStore.Request(id: id, sourceDraftRevision: expectedDraftRevision,
            sourceSHA256: expectedSourceSHA256, options: expectedOptions, generation: preparation.generation,
            dependencies: dependencies, bundleSHA256: bundle.manifest.bundleSHA256, stage: .generatedUncertified)
        // Size the write for the candidate being published, not the developer cache.
        let requiredBytes = Int64(files.reduce(draft.sourceSVG.count + bundle.manifestBytes.count + 65536) { $0 + $1.bytes.count }) * 3
        var storage = candidateStore.root
        while !FileManager.default.fileExists(atPath: storage.path) && storage.path != "/" { storage.deleteLastPathComponent() }
        if let fs = try? FileManager.default.attributesOfFileSystem(forPath: storage.path),
           let free = fs[.systemFreeSize] as? NSNumber, free.int64Value < requiredBytes {
            throw CustomShapeGenerationFailure(code: "disk_limit", reason: "候选发布的磁盘空间不足，原草稿和当前候选已保留。")
        }
        let snapshot = try sourceStore.withCurrentGenerationDraft(id: id, expectedRevision: expectedDraftRevision,
            expectedSourceSHA256: expectedSourceSHA256, expectedOptions: expectedOptions) { current in
                guard current.sourceSVG == draft.sourceSVG else { throw CustomShapeError.conflict }
                try Task.checkCancellation()
                return try candidateStore.save(prepared: bundle, sourceSVG: current.sourceSVG, request: request,
                    expectedRevision: expectedCandidateRevision, beforePublishing: { try Task.checkCancellation() })
            }
        return Result(candidate: snapshot, job: output.job, jobDirectory: output.jobDirectory,
            rawMeshSHA256: rawHash, packagedMeshSHA256: packagedHash, seedSHA256: preparation.seed.sha256)
    }
}
