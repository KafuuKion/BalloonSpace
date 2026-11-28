import Foundation
import Darwin

/// Explicit local executable/driver configuration. No shell, install, network or App hooks.
final class CustomShapeNativeGenerationTool: @unchecked Sendable {
    static let revision = "native-static-seed-existing-rn3-v1"
    static let cap = 8_000_000
    private static let scriptNames = ["__init__.py", "api.py", "seed_api.py", "recipe.py", "ssf_generator_rn3.py", "areatable_replica.py", "hole_bem.py", "closure_boundary.py", "authoring_boundary_report.py", "material_cycle_partition.py", "authoring_edge_ownership.py", "chart_render_mapping.py", "reference_render_continuity.py", "reference_topology_repair.py"]
    struct RuntimeRelocation: Sendable {
        let actualPrefix: URL
        let canonicalPrefix: String
        let expectedPins: [String: String]
    }
    struct Configuration: Sendable {
        let python: URL
        let driver: URL
        let repository: URL
        let jobsRoot: URL
        let driverSHA256: String
        let timeoutSeconds: Double
        let frameworkSearchPath: URL?
        let librarySearchPath: URL?
        let runtimeRelocation: RuntimeRelocation?
        init(python: URL, driver: URL, repository: URL, jobsRoot: URL,
             driverSHA256: String, timeoutSeconds: Double,
             frameworkSearchPath: URL? = nil, librarySearchPath: URL? = nil,
             runtimeRelocation: RuntimeRelocation? = nil) {
            self.python = python; self.driver = driver; self.repository = repository
            self.jobsRoot = jobsRoot; self.driverSHA256 = driverSHA256; self.timeoutSeconds = timeoutSeconds
            self.frameworkSearchPath = frameworkSearchPath; self.librarySearchPath = librarySearchPath
            self.runtimeRelocation = runtimeRelocation
        }
    }
    struct Output: Sendable {
        let job: UUID
        let jobDirectory: URL
        let rawMesh: Data
        let sidecar: Data
        let receipt: Data
        let closureSHA256: String
    }
    private final class Running: @unchecked Sendable {
        let lock = NSLock()
        var process: Process?
        var cancelled = false
        func launch(_ p: Process) throws {
            lock.lock(); defer { lock.unlock() }
            guard !cancelled else { throw CancellationError() }
            process = p
            try p.run()
        }
        func cancel() {
            lock.lock(); defer { lock.unlock() }
            cancelled = true
            if let p = process, p.isRunning { p.terminate() }
        }
        func check() throws {
            lock.lock(); defer { lock.unlock() }
            if cancelled { throw CancellationError() }
        }
    }
    let configuration: Configuration
    private let expectedClosure: [String: String]
    let closureSHA256: String
    /// Native fault-injection seam; never populated from SVG, manifests or App UI.
    private let afterLaunchBeforeMarker: (@Sendable (Int32, URL) throws -> Void)?
    init(configuration: Configuration, afterLaunchBeforeMarker: (@Sendable (Int32, URL) throws -> Void)? = nil) throws {
        guard configuration.timeoutSeconds > 0, configuration.timeoutSeconds <= 120,
              [configuration.python, configuration.driver, configuration.repository, configuration.jobsRoot].allSatisfy({
                  $0.isFileURL && $0.path.hasPrefix("/") && $0.standardizedFileURL == $0.resolvingSymlinksInPath()
              }) else { throw CustomShapeGenerationFailure(code: "tool_configuration", reason: "生成工具必须使用受信任的绝对解析路径和有限超时。") }
        self.configuration = configuration
        self.afterLaunchBeforeMarker = afterLaunchBeforeMarker
        expectedClosure = try Self.measure(configuration)
        guard expectedClosure["driver"] == configuration.driverSHA256 else {
            throw CustomShapeGenerationFailure(code: "tool_drift", reason: "生成驱动SHA-256不匹配。")
        }
        closureSHA256 = CustomShapeDigest.sha256(try CustomShapeDigest.encode(expectedClosure))
    }
    private static func processPath(_ url: URL) throws -> String {
        // Foundation shortens /private/var; the Python bridge compares POSIX realpaths.
        guard let path = realpath(url.path, nil) else { throw CocoaError(.fileReadInvalidFileName) }
        defer { free(path) }
        return String(cString: path)
    }
    private static func requireDirectory(_ url: URL) throws {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        guard attributes[.type] as? FileAttributeType == .typeDirectory else {
            throw CustomShapeGenerationFailure(code: "unsafe_path", reason: "工具路径必须为真实目录，不能是符号链接。")
        }
    }
    static func read(_ url: URL, maximum: Int = cap) throws -> Data {
        let a = try FileManager.default.attributesOfItem(atPath: url.path)
        guard a[.type] as? FileAttributeType == .typeRegular,
              let size = a[.size] as? NSNumber, size.int64Value >= 0, size.int64Value <= Int64(maximum) else {
            throw CustomShapeGenerationFailure(code: "unsafe_output", reason: "工具文件不是普通文件或超出读取限制。")
        }
        let handle = try FileHandle(forReadingFrom: url); defer { try? handle.close() }
        let bytes = try handle.read(upToCount: maximum + 1) ?? Data()
        guard bytes.count <= maximum else { throw CustomShapeGenerationFailure(code: "output_limit", reason: "工具输出超出限制。") }
        return bytes
    }
    private static func measure(_ c: Configuration) throws -> [String: String] {
        var closure = ["driver": CustomShapeDigest.sha256(try read(c.driver)),
                       "python": CustomShapeDigest.sha256(try read(c.python, maximum: 64_000_000))]
        for name in scriptNames {
            let relative = "scripts/ssf_standard/" + name
            closure[relative] = CustomShapeDigest.sha256(try read(c.repository.appendingPathComponent(relative)))
        }
        return closure
    }
    func run(seed: Data, expectedSHA256: String, sourceID: String) async throws -> Output {
        let running = Running()
        return try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try await Task.detached { try self.execute(seed: seed, expectedSHA256: expectedSHA256, sourceID: sourceID, running: running) }.value
        } onCancel: { running.cancel() }
    }
    private static func readableReason(_ code: String) -> String {
        switch code {
        case "neck_order": return "标准气嘴与形状连接处的几何顺序不符合现有生成条件。请调整形状或连接高度后重试；原草稿已保留。"
        case "band_infeasible": return "当前形状没有足够空间满足现有生成带区约束。请调整形状或连接高度后重试；原草稿已保留。"
        case "resource_limit": return "生成输入超出当前资源限制；原草稿已保留。"
        default: return "现有生成工具无法处理此输入。原草稿已保留；诊断细节已记录在工具回执中。"
        }
    }
    private func execute(seed: Data, expectedSHA256: String, sourceID: String, running: Running) throws -> Output {
        try running.check()
        let payloadLimit = CustomShapeCandidateBundle.generatedPayloadByteLimit
        guard seed.count <= payloadLimit, CustomShapeDigest.sha256(seed) == expectedSHA256,
              sourceID.utf8.count <= 16384 else { throw CustomShapeGenerationFailure(code: "input_drift", reason: "标准种子输入绑定不匹配。") }
        guard try Self.measure(configuration) == expectedClosure else { throw CustomShapeGenerationFailure(code: "tool_drift", reason: "工具依赖发生变化。") }
        try Self.requireDirectory(configuration.repository)
        let root = configuration.jobsRoot
        if FileManager.default.fileExists(atPath: root.path) { try Self.requireDirectory(root) }
        else {
            try Self.requireDirectory(root.deletingLastPathComponent())
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        }
        let fs = try FileManager.default.attributesOfFileSystem(forPath: root.path)
        guard ((fs[.systemFreeSize] as? NSNumber)?.int64Value ?? 0) >= 10 * 1024 * 1024 * 1024 + 6 * Int64(payloadLimit) else {
            throw CustomShapeGenerationFailure(code: "disk_limit", reason: "磁盘可用空间不足10 GiB，未启动生成。")
        }
        let job = UUID(), destination = root.appendingPathComponent(job.uuidString.lowercased(), isDirectory: true)
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: false)
        try Self.requireDirectory(destination)
        struct Request: Encodable {
            let seedSHA256: String
            let sourceID: String
            let payloadByteLimit: Int
        }
        let request = Request(seedSHA256: expectedSHA256, sourceID: sourceID, payloadByteLimit: payloadLimit)
        try seed.write(to: destination.appendingPathComponent("seed.json"), options: .atomic)
        try CustomShapeDigest.encode(request).write(to: destination.appendingPathComponent("request.json"), options: .atomic)
        let log = destination.appendingPathComponent("tool.log")
        guard FileManager.default.createFile(atPath: log.path, contents: Data()) else { throw CocoaError(.fileWriteUnknown) }
        let handle = try FileHandle(forWritingTo: log); defer { try? handle.close() }
        let p = Process()
        p.executableURL = configuration.python
        p.arguments = ["-I", "-B", try Self.processPath(configuration.driver),
                       "--repository", try Self.processPath(configuration.repository),
                       "--job", try Self.processPath(destination)]
        p.environment = ["PATH": "/usr/bin:/bin", "OPENBLAS_NUM_THREADS": "1", "OMP_NUM_THREADS": "1", "MKL_NUM_THREADS": "1", "VECLIB_MAXIMUM_THREADS": "1", "PYTHONDONTWRITEBYTECODE": "1"]
        // Build-owned child paths only. Finder users provide no runtime environment.
        if let path = configuration.frameworkSearchPath { p.environment?["DYLD_FRAMEWORK_PATH"] = path.path }
        if let path = configuration.librarySearchPath { p.environment?["DYLD_LIBRARY_PATH"] = path.path }
        p.currentDirectoryURL = destination; p.standardOutput = handle; p.standardError = handle
        try running.launch(p)
        // Own the process before any post-launch operation can throw.
        defer {
            if p.isRunning {
                p.terminate(); Thread.sleep(forTimeInterval: 0.05)
                if p.isRunning { kill(p.processIdentifier, SIGKILL) }
            }
            p.waitUntilExit()
            let result = ["pid": Int(p.processIdentifier), "terminationStatus": Int(p.terminationStatus)]
            try? CustomShapeDigest.encode(result).write(to: destination.appendingPathComponent("process-exit.json"), options: .atomic)
        }
        try afterLaunchBeforeMarker?(p.processIdentifier, destination)
        try CustomShapeDigest.encode(["pid": Int(p.processIdentifier)]).write(to: destination.appendingPathComponent("process.json"), options: .atomic)
        let start = ProcessInfo.processInfo.systemUptime
        while p.isRunning {
            try running.check()
            guard ProcessInfo.processInfo.systemUptime - start <= configuration.timeoutSeconds else {
                throw CustomShapeGenerationFailure(code: "timeout", reason: "生成工具超时，原草稿已保留。")
            }
            for n in ["tool.log", "raw.balloonmesh", "ssf.json", "receipt.json"] {
                let url = destination.appendingPathComponent(n)
                if FileManager.default.fileExists(atPath: url.path) {
                    let a = try FileManager.default.attributesOfItem(atPath: url.path)
                    guard a[.type] as? FileAttributeType == .typeRegular,
                          ((a[.size] as? NSNumber)?.int64Value ?? Int64.max) <= Int64(
                            n == "raw.balloonmesh" || n == "ssf.json" ? payloadLimit : Self.cap) else {
                        throw CustomShapeGenerationFailure(code: "output_limit", reason: "生成工具输出超出限制。")
                    }
                }
            }
            Thread.sleep(forTimeInterval: 0.02)
        }
        p.waitUntilExit(); try running.check()
        guard p.terminationStatus == 0 else { throw CustomShapeGenerationFailure(code: "tool_exit", reason: "生成工具异常退出；原草稿已保留。") }
        let receipt = try Self.read(destination.appendingPathComponent("receipt.json"))
        guard var object = try JSONSerialization.jsonObject(with: receipt) as? [String: Any],
              object["closure"] as? [String: String] == expectedClosure,
              object["seedSHA256"] as? String == expectedSHA256,
              object["sourceID"] as? String == sourceID,
              try Self.measure(configuration) == expectedClosure else {
            throw CustomShapeGenerationFailure(code: "tool_drift", reason: "生成工具回执绑定不匹配。")
        }
        guard object["status"] as? String == "generatedUncertified" else {
            throw CustomShapeGenerationFailure(code: object["code"] as? String ?? "tool_refused", reason: Self.readableReason(object["code"] as? String ?? "tool_refused"))
        }
        let raw = try Self.read(destination.appendingPathComponent("raw.balloonmesh"), maximum: payloadLimit)
        let sidecar = try Self.read(destination.appendingPathComponent("ssf.json"), maximum: payloadLimit)
        guard CustomShapeDigest.sha256(raw) == object["meshSHA256"] as? String,
              CustomShapeDigest.sha256(sidecar) == object["sidecarSHA256"] as? String else {
            throw CustomShapeGenerationFailure(code: "output_drift", reason: "生成工具输出SHA-256不匹配。")
        }
        var admittedReceipt = receipt
        if let relocation = configuration.runtimeRelocation {
            guard let actual = object["numericalRuntime"] as? [String: String],
                  actual.count == relocation.expectedPins.count else {
                throw CustomShapeGenerationFailure(code: "runtime_binding", reason: "包内数值运行时依赖不完整。")
            }
            let prefix = try Self.processPath(relocation.actualPrefix)
            var canonical: [String: String] = [:]
            for (path, digest) in actual {
                let url = URL(fileURLWithPath: path)
                guard path.hasPrefix(prefix + "/"), try Self.processPath(url) == path else {
                    throw CustomShapeGenerationFailure(code: "runtime_binding", reason: "数值运行时越出包内边界。")
                }
                let key = relocation.canonicalPrefix + String(path.dropFirst(prefix.count))
                guard canonical.updateValue(digest, forKey: key) == nil else {
                    throw CustomShapeGenerationFailure(code: "runtime_binding", reason: "数值运行时依赖映射重复。")
                }
            }
            guard canonical == relocation.expectedPins else {
                throw CustomShapeGenerationFailure(code: "runtime_binding", reason: "包内数值运行时与受信任内容不匹配。")
            }
            // Keep the driver's exact receipt.json. The extra receipt explicitly
            // distinguishes observed local paths from stable logical identity keys.
            object["actualNumericalRuntime"] = actual
            object["numericalRuntime"] = canonical
            object["runtimeRelocation"] = ["schema": "bundled-runtime-content-relocation/1",
                "rawReceiptSHA256": CustomShapeDigest.sha256(receipt),
                "actualPrefix": prefix, "canonicalPrefix": relocation.canonicalPrefix]
            admittedReceipt = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
            guard admittedReceipt.count <= Self.cap else {
                throw CustomShapeGenerationFailure(code: "output_limit", reason: "运行时绑定回执超出限制。")
            }
            try admittedReceipt.write(to: destination.appendingPathComponent("native-admitted-receipt.json"), options: .atomic)
        }
        return Output(job: job, jobDirectory: destination, rawMesh: raw, sidecar: sidecar, receipt: admittedReceipt, closureSHA256: closureSHA256)
    }
}
