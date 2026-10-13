import Foundation
import BalloonCore

/// Explicit root only: this foundation has no AppSupport side effects and no App startup hook.
/// Immutable revision directories plus one atomic current pointer preserve the previous
/// record on rejected/failed updates. Single App process writer; instances share a lock.
/// Interrupted revisions stay unreferenced for later recovery, never silently replace current.
final class CustomShapeStore {
    private struct Current: Codable { let revision: UUID; let manifestSHA256: String }
    private static let writerLock = NSLock()
    let root: URL
    private let files: FileManager
    init(root: URL, files: FileManager = .default) { self.root = root; self.files = files }
    private func directory(_ id: CustomShapeID) -> URL { root.appendingPathComponent(id.uuid.uuidString.lowercased(), isDirectory: true) }
    private func revisionDirectory(_ id: CustomShapeID, _ revision: UUID) -> URL { directory(id).appendingPathComponent("revisions", isDirectory: true).appendingPathComponent(revision.uuidString.lowercased(), isDirectory: true) }
    private func pointerURL(_ id: CustomShapeID) -> URL { directory(id).appendingPathComponent("current.json") }

    /// New import requires expectedRevision=nil. Editing requires the last read revision.
    /// Drafts and failed reports are saved as such, never upgraded to passed certification.
    @discardableResult
    func save(id: CustomShapeID, expectedRevision: UUID?, displayName: String, originalFilename: String, sourceSVG: Data, options: CustomShapeImportOptions, generatedAsset: Data? = nil, generation: CustomShapeGeneration? = nil, certification: CustomShapeCertification? = nil, now: Date = Date()) throws -> CustomShapeRecord {
        Self.writerLock.lock(); defer { Self.writerLock.unlock() }
        #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
        guard generatedAsset == nil && generation == nil && certification == nil else {
            throw CustomShapeError.invalidInput("稳定专用存档只接收来源草稿，生成资产需要独立catalog契约")
        }
        return try NC7StableCheckpoint.saveDraft(id: id, expectedRevision: expectedRevision,
            displayName: displayName, originalFilename: originalFilename, sourceSVG: sourceSVG,
            options: options, now: now)
        #else
        try options.validate()
        guard !sourceSVG.isEmpty, !displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, now.timeIntervalSinceReferenceDate.isFinite else { throw CustomShapeError.invalidInput("原SVG和形状名称不能为空，保存时间必须有效") }
        guard (generatedAsset == nil) == (generation == nil), generatedAsset != nil || certification == nil else { throw CustomShapeError.invalidInput("生成资产与生成信息必须同时提供，草稿不能携带认证") }
        let sourceHash = CustomShapeDigest.sha256(sourceSVG)
        let assetHash = generatedAsset.map(CustomShapeDigest.sha256)
        if let generation { try generation.validate(options: options) }
        if let bytes = generatedAsset {
            let asset = try BalloonMeshAsset.load(bytes)
            guard asset.shape == id.rawValue, asset.sourceSHA256 == sourceHash, asset.sourceSVG == "source.svg" else { throw CustomShapeError.integrity("生成资产必须绑定自定义ID、真实来源SHA-256和库内source.svg") }
        }
        if let report = certification, let generation {
            guard report.sourceSHA256 == sourceHash, report.assetSHA256 == assetHash, report.recipeSHA256 == (try CustomShapeDigest.recipe(options: options, generation: generation)) else { throw CustomShapeError.integrity("认证报告与来源、生成资产或导入参数不匹配") }
        }
        let pointer = pointerURL(id)
        let previous: Current?
        if files.fileExists(atPath: pointer.path) {
            previous = try JSONDecoder().decode(Current.self, from: Data(contentsOf: pointer))
            let previousDirectory = revisionDirectory(id, previous!.revision)
            let oldManifest = try Data(contentsOf: previousDirectory.appendingPathComponent("manifest.json"))
            guard CustomShapeDigest.sha256(oldManifest) == previous!.manifestSHA256 else { throw CustomShapeError.integrity("现有记录已损坏，未覆盖") }
        } else { previous = nil }
        guard previous?.revision == expectedRevision else { throw CustomShapeError.conflict }
        let record = CustomShapeRecord(schema: 1, id: id, revision: UUID(), displayName: displayName, originalFilename: originalFilename, savedAt: now, options: options, sourceSHA256: sourceHash, assetSHA256: assetHash, generation: generation, certification: certification)
        let manifest = try CustomShapeDigest.encode(record)
        let current = try CustomShapeDigest.encode(Current(revision: record.revision, manifestSHA256: CustomShapeDigest.sha256(manifest)))
        let destination = revisionDirectory(id, record.revision)
        guard !files.fileExists(atPath: destination.path) else { throw CustomShapeError.conflict }
        try files.createDirectory(at: destination, withIntermediateDirectories: true)
        try sourceSVG.write(to: destination.appendingPathComponent("source.svg"), options: .atomic)
        if let generatedAsset { try generatedAsset.write(to: destination.appendingPathComponent("generated.balloonmesh"), options: .atomic) }
        try manifest.write(to: destination.appendingPathComponent("manifest.json"), options: .atomic)
        // Verify prepared bytes before committing the only mutable pointer.
        guard try Data(contentsOf: destination.appendingPathComponent("source.svg")) == sourceSVG, try Data(contentsOf: destination.appendingPathComponent("manifest.json")) == manifest else { throw CustomShapeError.integrity("写入后的来源或资料不一致") }
        if let generatedAsset {
            guard try Data(contentsOf: destination.appendingPathComponent("generated.balloonmesh")) == generatedAsset else { throw CustomShapeError.integrity("写入后的生成资产不一致") }
        }
        try current.write(to: pointer, options: .atomic)
        return record
        #endif
    }

    /// Restarts need no in-memory registry. Missing and corrupt entries remain visible.
    /// Directory enumeration errors propagate instead of being presented as an empty library.
    func inspectAll(policy: CustomShapeCertificationPolicy, now: Date = Date()) throws -> [CustomShapeInspection] {
        #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
        return try inspectDrafts().map { CustomShapeInspection(id: $0.id, record: $0.record,
            issues: [CustomShapeIssue(code: .uncertified, detail: "稳定草稿尚未取得注册资格")]) }
        #else
        guard files.fileExists(atPath: root.path) else { return [] }
        return try files.contentsOfDirectory(at: root, includingPropertiesForKeys: nil).compactMap { url -> CustomShapeID? in
            guard let uuid = UUID(uuidString: url.lastPathComponent), url.lastPathComponent == uuid.uuidString.lowercased() else { return nil }
            return CustomShapeID(uuid: uuid)
        }.sorted { $0.rawValue < $1.rawValue }.map { inspect(id: $0, policy: policy, now: now) }
        #endif
    }

    func inspect(id: CustomShapeID, policy: CustomShapeCertificationPolicy, now: Date = Date()) -> CustomShapeInspection {
        #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
        do { let p = try NC7StableCheckpoint.readDraft(id)
            return CustomShapeInspection(id: id, record: p?.record,
                issues: [CustomShapeIssue(code: .uncertified, detail: "稳定草稿尚未取得注册资格")])
        } catch { return CustomShapeInspection(id: id, record: nil,
            issues: [CustomShapeIssue(code: .unreadableRecord, detail: String(describing: error))]) }
        #else
        Self.writerLock.lock(); defer { Self.writerLock.unlock() }
        return inspectUnlocked(id: id, policy: policy, now: now)
        #endif
    }

    /// Future catalog callers must obtain verified bytes, not build paths from a display name.
    func loadEligible(id: CustomShapeID, policy: CustomShapeCertificationPolicy, now: Date = Date()) throws -> CustomShapeVerifiedFiles {
        #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
        throw CustomShapeError.invalidInput("稳定来源草稿不能作为注册资产")
        #else
        Self.writerLock.lock(); defer { Self.writerLock.unlock() }
        let inspection = inspectUnlocked(id: id, policy: policy, now: now)
        guard inspection.isEligibleForRegistration, let record = inspection.record else { throw CustomShapeError.unavailable(inspection.issues) }
        let destination = revisionDirectory(id, record.revision)
        let source = try Data(contentsOf: destination.appendingPathComponent("source.svg"))
        let asset = try Data(contentsOf: destination.appendingPathComponent("generated.balloonmesh"))
        guard CustomShapeDigest.sha256(source) == record.sourceSHA256, CustomShapeDigest.sha256(asset) == record.assetSHA256 else { throw CustomShapeError.integrity("校验后文件发生变化，未提供资产") }
        return CustomShapeVerifiedFiles(record: record, sourceSVG: source, generatedAsset: asset)
        #endif
    }

    /// Draft inventory deliberately has no certification policy and cannot establish registration eligibility.
    /// Missing roots are an empty library; directory enumeration errors still propagate.
    func inspectDrafts() throws -> [CustomShapeDraftInspection] {
        #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
        return try NC7StableCheckpoint.inspectDrafts()
        #else
        Self.writerLock.lock(); defer { Self.writerLock.unlock() }
        guard files.fileExists(atPath: root.path) else { return [] }
        let ids = try files.contentsOfDirectory(at: root, includingPropertiesForKeys: nil).compactMap { url -> CustomShapeID? in
            guard let uuid = UUID(uuidString: url.lastPathComponent), url.lastPathComponent == uuid.uuidString.lowercased() else { return nil }
            return CustomShapeID(uuid: uuid)
        }.sorted { $0.rawValue < $1.rawValue }
        return ids.map { inspectDraftUnlocked(id: $0) }
        #endif
    }

    /// Load source bytes for editing, independent of certification and generated-asset availability.
    /// The shared lock covers revision selection, all integrity checks and the returned byte snapshot.
    func loadDraft(id: CustomShapeID, expectedRevision: UUID? = nil) throws -> CustomShapeDraftFiles {
        #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
        guard let p = try NC7StableCheckpoint.readDraft(id) else {
            throw CustomShapeError.integrity("稳定草稿不存在")
        }
        if let expectedRevision, expectedRevision != p.record.revision { throw CustomShapeError.conflict }
        return CustomShapeDraftFiles(record: p.record, sourceSVG: p.sourceSVG)
        #else
        Self.writerLock.lock(); defer { Self.writerLock.unlock() }
        let state = inspectSourceUnlocked(id: id)
        guard let record = state.record else { throw CustomShapeError.unavailable(state.recordIssues + state.sourceIssues) }
        if let expectedRevision, expectedRevision != record.revision { throw CustomShapeError.conflict }
        guard draftIsReadable(state) else {
            throw CustomShapeError.unavailable(state.recordIssues + state.generationIssues + state.sourceIssues)
        }
        guard let source = state.sourceSVG, !source.isEmpty,
              CustomShapeDigest.sha256(source) == record.sourceSHA256 else {
            throw CustomShapeError.integrity("校验后原SVG来源发生变化，未提供草稿")
        }
        return CustomShapeDraftFiles(record: record, sourceSVG: source)
        #endif
    }

    private struct SourceState {
        let record: CustomShapeRecord?
        let revisionDirectory: URL?
        let sourceSVG: Data?
        let recordIssues: [CustomShapeIssue]
        let generationIssues: [CustomShapeIssue]
        let sourceIssues: [CustomShapeIssue]
    }

    /// Shared source-of-truth checks used by both policy-gated inspection and draft reading.
    /// Asset and certification problems are intentionally kept outside draft readability.
    private func inspectSourceUnlocked(id: CustomShapeID) -> SourceState {
        func issue(_ code: CustomShapeIssueCode, _ detail: String) -> CustomShapeIssue {
            CustomShapeIssue(code: code, detail: detail)
        }
        let pointer = pointerURL(id)
        guard files.fileExists(atPath: pointer.path) else {
            return SourceState(record: nil, revisionDirectory: nil, sourceSVG: nil,
                               recordIssues: [issue(.missingRecord, "缺少自定义形状记录：\(id.rawValue)")],
                               generationIssues: [], sourceIssues: [])
        }
        let current: Current
        let record: CustomShapeRecord
        let destination: URL
        do {
            current = try JSONDecoder().decode(Current.self, from: Data(contentsOf: pointer))
            destination = revisionDirectory(id, current.revision)
            let manifest = try Data(contentsOf: destination.appendingPathComponent("manifest.json"))
            guard CustomShapeDigest.sha256(manifest) == current.manifestSHA256 else {
                throw CustomShapeError.integrity("资料SHA-256不匹配")
            }
            record = try JSONDecoder().decode(CustomShapeRecord.self, from: manifest)
        } catch {
            return SourceState(record: nil, revisionDirectory: nil, sourceSVG: nil,
                               recordIssues: [issue(.unreadableRecord, "无法读取自定义形状资料：\(error)")],
                               generationIssues: [], sourceIssues: [])
        }
        var recordIssues: [CustomShapeIssue] = []
        if record.schema != 1 { recordIssues.append(issue(.unsupportedSchema, "不支持的自定义形状资料版本")) }
        if record.id != id || record.revision != current.revision {
            recordIssues.append(issue(.identityMismatch, "资料ID或修订与目录记录不匹配"))
        }
        var optionsValid = true
        do { try record.options.validate() }
        catch {
            optionsValid = false
            recordIssues.append(issue(.invalidOptions, "导入参数无效：\(error)"))
        }
        var generationIssues: [CustomShapeIssue] = []
        if optionsValid {
            do {
                try record.generation?.validate(options: record.options)
                if (record.assetSHA256 == nil) != (record.generation == nil) {
                    throw CustomShapeError.invalidInput("资产与生成信息不成对")
                }
            } catch {
                generationIssues.append(issue(.invalidAsset, "生成资料无效：\(error)"))
            }
        }

        let sourceURL = destination.appendingPathComponent("source.svg")
        var sourceSVG: Data?
        var sourceIssues: [CustomShapeIssue] = []
        do {
            let bytes = try Data(contentsOf: sourceURL)
            sourceSVG = bytes
            if bytes.isEmpty || CustomShapeDigest.sha256(bytes) != record.sourceSHA256 {
                sourceIssues.append(issue(.changedSource, "原SVG内容已改变或损坏"))
            }
        } catch { sourceIssues.append(issue(.missingSource, "无法读取库内原SVG：\(sourceURL.path)")) }
        return SourceState(record: record, revisionDirectory: destination, sourceSVG: sourceSVG,
                           recordIssues: recordIssues, generationIssues: generationIssues,
                           sourceIssues: sourceIssues)
    }

    private func draftIsReadable(_ state: SourceState) -> Bool {
        guard state.record != nil else { return false }
        let blocking: Set<CustomShapeIssueCode> = [.unreadableRecord, .unsupportedSchema, .identityMismatch,
                                                   .invalidOptions, .missingSource, .changedSource, .missingRecord]
        return !((state.recordIssues + state.sourceIssues).contains { blocking.contains($0.code) })
    }

    private func inspectAssetUnlocked(id: CustomShapeID, record: CustomShapeRecord,
                                      destination: URL) -> [CustomShapeIssue] {
        var issues: [CustomShapeIssue] = []
        func add(_ code: CustomShapeIssueCode, _ detail: String) {
            issues.append(CustomShapeIssue(code: code, detail: detail))
        }
        if let hash = record.assetSHA256 {
            let assetURL = destination.appendingPathComponent("generated.balloonmesh")
            do {
                let bytes = try Data(contentsOf: assetURL)
                if CustomShapeDigest.sha256(bytes) != hash { add(.changedAsset, "生成资产内容已改变或损坏") }
                do {
                    let asset = try BalloonMeshAsset.load(bytes)
                    if asset.shape != id.rawValue || asset.sourceSHA256 != record.sourceSHA256 || asset.sourceSVG != "source.svg" {
                        add(.assetProvenanceMismatch, "生成资产未绑定自定义ID和真实来源")
                    }
                } catch { add(.invalidAsset, "生成资产格式无法读取：\(error)") }
            } catch { add(.missingAsset, "无法读取生成资产：\(assetURL.path)") }
        } else { add(.missingAsset, "自定义形状尚未生成资产") }
        return issues
    }

    private func inspectDraftUnlocked(id: CustomShapeID) -> CustomShapeDraftInspection {
        let state = inspectSourceUnlocked(id: id)
        var issues = state.recordIssues + state.generationIssues + state.sourceIssues
        if let record = state.record {
            if let destination = state.revisionDirectory {
                issues.append(contentsOf: inspectAssetUnlocked(id: id, record: record, destination: destination))
            }
            switch record.certification?.state {
            case .pending: issues.append(CustomShapeIssue(code: .uncertified, detail: "认证尚未完成；草稿来源仍可编辑"))
            case .failed: issues.append(CustomShapeIssue(code: .certificationFailed, detail: "已有认证未通过；草稿来源仍可编辑"))
            case .passed: break
            case nil: issues.append(CustomShapeIssue(code: .uncertified, detail: "草稿尚未认证"))
            }
        }
        return CustomShapeDraftInspection(id: id, record: state.record, issues: issues,
                                          isReadable: draftIsReadable(state))
    }

    private func inspectUnlocked(id: CustomShapeID, policy: CustomShapeCertificationPolicy, now: Date) -> CustomShapeInspection {
        let state = inspectSourceUnlocked(id: id)
        guard let record = state.record, let destination = state.revisionDirectory else {
            return CustomShapeInspection(id: id, record: nil, issues: state.recordIssues)
        }
        var issues = state.recordIssues
        issues.append(contentsOf: state.generationIssues.map {
            CustomShapeIssue(code: .invalidOptions, detail: $0.detail.replacingOccurrences(of: "生成资料无效：", with: "导入参数无效："))
        })
        issues.append(contentsOf: state.sourceIssues)
        issues.append(contentsOf: inspectAssetUnlocked(id: id, record: record, destination: destination))
        func add(_ code: CustomShapeIssueCode, _ detail: String) { issues.append(CustomShapeIssue(code: code, detail: detail)) }
        guard let report = record.certification else {
            add(.uncertified, "自定义形状尚未认证，不能注册")
            return CustomShapeInspection(id: id, record: record, issues: issues)
        }
        switch report.state {
        case .pending: add(.uncertified, "认证尚未完成，不能注册")
        case .failed: add(.certificationFailed, "认证未通过，不能注册；请查看各项失败原因")
        case .passed: break
        }
        if !now.timeIntervalSinceReferenceDate.isFinite || !report.evaluatedAt.timeIntervalSinceReferenceDate.isFinite || report.evaluatedAt > now || report.policyRevision != policy.revision || report.expiresAt.map({ !$0.timeIntervalSinceReferenceDate.isFinite || $0 <= now || $0 <= report.evaluatedAt }) == true { add(.staleCertification, "认证策略已更新、认证时间无效或报告已过期") }
        if let generation = record.generation, let recipe = try? CustomShapeDigest.recipe(options: record.options, generation: generation), report.sourceSHA256 == record.sourceSHA256, report.assetSHA256 == record.assetSHA256, report.recipeSHA256 == recipe {
            // All three bindings match. Passing these checks does not run the certifier.
        } else { add(.certificationBindingMismatch, "认证报告与来源、资产或导入参数不匹配") }
        let gateNames = report.gates.map(\.name)
        if Set(gateNames).count != gateNames.count || !policy.requiredGates.isSubset(of: Set(gateNames)) || report.gates.contains(where: { !$0.passed || $0.name.isEmpty }) { add(.certificationGatesFailed, "必需认证检查缺失、重复或未通过") }
        return CustomShapeInspection(id: id, record: record, issues: issues)
    }
}
