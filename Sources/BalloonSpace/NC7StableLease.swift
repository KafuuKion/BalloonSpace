#if BALLOONSPACE_NC7_ORDINARY1X_DAILY
import Foundation
import Darwin

struct NC7StorageFailure: Error, CustomStringConvertible {
    let operation: String
    let reason: String
    var description: String { "\(operation): \(reason)" }
}

enum NC7ReadResult<Value> {
    case missing
    case valid(Value)
    case readFailed(NC7StorageFailure)
    case validationFailed(NC7StorageFailure)
}

enum NC7CommitResult: Equatable {
    case durable // File/directory fsync confirmed; not hardware power-loss/F_FULLFSYNC assurance.
    // Rename succeeded. Never retry automatically after this result.
    case committedDurabilityUnknown(String)
    // Rename already happened, but a trusted-UID binding/integrity check failed.
    case committedIntegrityRejected(String)
}

/// One synchronous queue owns every store operation. The lock is never unlinked.
/// Descriptor-relative I/O checks bindings. flock is advisory: the current UID
/// is trusted to cooperate. It cannot prevent every malicious same-UID race.
final class NC7StableLease {
    let rootURL: URL
    let identity: CandidateJSON
    let compatibilitySHA256: String
    private struct DirectoryLink { let parent: Int32; let name: String; let fd: Int32 }
    private var chain: [DirectoryLink] = []
    private var rootFD: Int32 = -1
    private var lockFD: Int32 = -1
    private let queue = DispatchQueue(label: "BalloonSpace.NC7.stable-storage")
    private var closed = false
    private var failure: String?
    private var admittedCurrentNames = Set<String>()
    private var status = "PREPARED"
    var lastResult: String { queue.sync { status } }
    private let validate: (String, CandidateJSON) throws -> Void
    // Only the independent component harness supplies this hook. The App never does.
    private let fault: ((String) throws -> Void)?
    private let maximumBytes = CandidateJSONCodec.maxBytes

    init(root: URL, identity: CandidateJSON,
         fault: ((String) throws -> Void)? = nil,
         validate: @escaping (String, CandidateJSON) throws -> Void) throws {
        rootURL = root; self.identity = identity; self.validate = validate
        self.fault = fault
        compatibilitySHA256 = try CandidateDigest.canonical(identity)
        do {
            try openChain(root)
            lockFD = openat(rootFD, "instance.lock", O_RDWR | O_CREAT | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK, 0o600)
            guard lockFD >= 0 else { throw problem("open-lock") }
            _ = try inspectFile(lockFD, name: "instance.lock", limit: 0)
            guard flock(lockFD, LOCK_EX | LOCK_NB) == 0 else { throw problem("flock") }
            try verifyChain()
            // Interrupted temporaries/history copies are retained and never restored.
            // Current records are admitted before App singletons exist.
            for name in try namesUnlocked() where name != "instance.lock" {
                // Finder metadata is not a checkpoint. Leave it untouched.
                if name == ".DS_Store" {
                    var metadata = stat()
                    if fstatat(rootFD, name, &metadata, AT_SYMLINK_NOFOLLOW) == 0,
                       metadata.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG),
                       metadata.st_uid == getuid() { continue }
                }
                #if BALLOONSPACE_SVG_FUTURE
                if try admitCustomStoreDirectory(name) { continue }
                #endif
                let entry = try classify(name)
                guard let bytes = try readBytes(name) else { throw problem("inventory-entry-disappeared") }
                if entry.retained {
                    // A missing current world/settings record is a hard failure.
                    // A pattern can remain unresolved until its exact PNG is reimported.
                    if name.hasPrefix("history-") && entry.kind != "pattern" {
                        guard try readBytes(entry.currentName) != nil else {
                            throw NC7StorageFailure(operation: "inventory", reason: "Current record missing; history retained")
                        }
                    }
                } else {
                    _ = try admit(bytes, expectedKind: entry.kind)
                    admittedCurrentNames.insert(name)
                }
            }
        } catch { closeDescriptors(); throw error }
    }

    #if BALLOONSPACE_SVG_FUTURE
    /// These two directories are owned by the existing custom draft/candidate
    /// stores, not by the stable JSON envelope codec. Their contents are verified
    /// by those stores when selected/loaded; unknown root entries still reject.
    private func admitCustomStoreDirectory(_ name: String) throws -> Bool {
        guard name == "custom-shapes" || name == "custom-shape-authoring" else { return false }
        let fd = openat(rootFD, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { throw problem("custom-store-directory-open") }
        defer { close(fd) }
        let opened = try directoryInfo(fd, owned: false)
        var named = stat()
        guard opened.st_uid == getuid(),
              fstatat(rootFD, name, &named, AT_SYMLINK_NOFOLLOW) == 0,
              named.st_mode & mode_t(S_IFMT) == mode_t(S_IFDIR),
              named.st_dev == opened.st_dev, named.st_ino == opened.st_ino else {
            throw NC7StorageFailure(operation: "custom-store-directory", reason: "Owner, type or directory binding rejected")
        }
        return true
    }
    #endif

    private func problem(_ operation: String) -> NC7StorageFailure {
        NC7StorageFailure(operation: operation, reason: String(cString: strerror(errno)))
    }
    private func directoryInfo(_ fd: Int32, owned: Bool) throws -> stat {
        var s = stat()
        guard fstat(fd, &s) == 0, s.st_mode & mode_t(S_IFMT) == mode_t(S_IFDIR),
              (s.st_uid == getuid() || (!owned && s.st_uid == 0)), s.st_mode & 0o022 == 0,
              !owned || s.st_mode & 0o777 == 0o700 else {
            throw NC7StorageFailure(operation: "directory", reason: "Owner, mode or type rejected")
        }
        return s
    }
    private func openChain(_ root: URL) throws {
        guard root.isFileURL, root.path.hasPrefix("/"), !root.pathComponents.contains("..") else {
            throw NC7StorageFailure(operation: "root", reason: "Absolute unaliased path required")
        }
        let first = open("/", O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard first >= 0 else { throw problem("open-root") }
        chain.append(DirectoryLink(parent: -1, name: "/", fd: first))
        _ = try directoryInfo(first, owned: false)
        var parent = first
        let components = root.pathComponents.filter { $0 != "/" }
        guard !components.isEmpty else { throw NC7StorageFailure(operation: "root", reason: "Filesystem root rejected") }
        for (i, name) in components.enumerated() {
            guard !name.isEmpty, name != ".", name != "..", !name.contains("/"), !name.contains("\0") else {
                throw NC7StorageFailure(operation: "path-component", reason: "Rejected")
            }
            var info = stat()
            if fstatat(parent, name, &info, AT_SYMLINK_NOFOLLOW) != 0 {
                guard errno == ENOENT else { throw problem("inspect-directory") }
                _ = try directoryInfo(parent, owned: false)
                guard mkdirat(parent, name, 0o700) == 0 else { throw problem("mkdirat") }
                guard fsync(parent) == 0 else { throw problem("flush-parent-directory") }
            }
            let next = openat(parent, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            guard next >= 0 else { throw problem("openat-directory") }
            chain.append(DirectoryLink(parent: parent, name: name, fd: next))
            _ = try directoryInfo(next, owned: i == components.count - 1)
            parent = next
        }
        rootFD = parent
    }
    private func verifyChain() throws {
        for link in chain {
            let opened = try directoryInfo(link.fd, owned: link.fd == rootFD)
            if link.parent >= 0 {
                var named = stat()
                guard fstatat(link.parent, link.name, &named, AT_SYMLINK_NOFOLLOW) == 0,
                      named.st_dev == opened.st_dev, named.st_ino == opened.st_ino,
                      named.st_mode & mode_t(S_IFMT) == mode_t(S_IFDIR) else {
                    throw NC7StorageFailure(operation: "directory-binding", reason: "Path changed")
                }
            }
        }
        guard !closed, lockFD >= 0 else { throw NC7StorageFailure(operation: "lease", reason: "Closed") }
        _ = try inspectFile(lockFD, name: "instance.lock", limit: 0)
    }
    private func inspectFile(_ fd: Int32, name: String, limit: Int) throws -> stat {
        var s = stat(), named = stat()
        guard fstat(fd, &s) == 0, s.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG),
              s.st_uid == getuid(), s.st_nlink == 1, s.st_mode & 0o777 == 0o600,
              s.st_size >= 0, s.st_size <= limit,
              fstatat(rootFD, name, &named, AT_SYMLINK_NOFOLLOW) == 0,
              s.st_dev == named.st_dev, s.st_ino == named.st_ino else {
            throw NC7StorageFailure(operation: "regular-file", reason: "Owner, link, size, mode or binding rejected: \(name)")
        }
        return s
    }
    private func filename(_ name: String) throws {
        guard !name.isEmpty, name != ".", name != "..", !name.contains("/"), !name.contains("\0"),
              name.utf8.count <= 240 else { throw NC7StorageFailure(operation: "filename", reason: "Rejected") }
    }
    private func classify(_ name: String) throws -> (kind: String, retained: Bool, currentName: String) {
        if name.hasPrefix("pending-") || name.hasPrefix("history-") {
            let prefix = 8
            guard name.count > prefix + 42,
                  let token = UUID(uuidString: String(name.dropLast(5).suffix(36))),
                  name.hasSuffix("-" + token.uuidString.lowercased() + ".json") else {
                throw NC7StorageFailure(operation: "inventory", reason: "Unknown retained entry")
            }
            let current = String(name.dropFirst(prefix).dropLast(42)) + ".json"
            let origin = try classify(current)
            guard !origin.retained else { throw problem("nested-retained-entry") }
            return (origin.kind, true, current)
        }
        if name == "world.json" { return ("world", false, name) }
        if name == "settings.json" { return ("settings", false, name) }
        for (prefix, kind) in [("pattern-", "pattern"), ("draft-", "draft")] where name.hasPrefix(prefix) && name.hasSuffix(".json") {
            guard let id = UUID(uuidString: String(name.dropFirst(prefix.count).dropLast(5))),
                  name == prefix + id.uuidString.lowercased() + ".json" else { throw problem("record-filename") }
            return (kind, false, name)
        }
        throw NC7StorageFailure(operation: "inventory", reason: "Unknown entry retained: " + name)
    }
    private func readBytes(_ name: String) throws -> Data? {
        try filename(name)
        try fault?("read-open")
        let fd = openat(rootFD, name, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
        guard fd >= 0 else { if errno == ENOENT { return nil }; throw problem("read-open") }
        defer { close(fd) }
        let before = try inspectFile(fd, name: name, limit: maximumBytes)
        var bytes = Data(), buffer = [UInt8](repeating: 0, count: 65536)
        while true {
            let count = buffer.withUnsafeMutableBytes { Darwin.read(fd, $0.baseAddress!, $0.count) }
            if count < 0 { if errno == EINTR { continue }; throw problem("read") }
            if count == 0 { break }
            bytes.append(contentsOf: buffer.prefix(count))
            guard bytes.count <= maximumBytes else { throw problem("read-size") }
        }
        let after = try inspectFile(fd, name: name, limit: maximumBytes)
        guard before.st_size == after.st_size, bytes.count == before.st_size,
              before.st_mtimespec.tv_sec == after.st_mtimespec.tv_sec,
              before.st_mtimespec.tv_nsec == after.st_mtimespec.tv_nsec,
              before.st_ctimespec.tv_sec == after.st_ctimespec.tv_sec,
              before.st_ctimespec.tv_nsec == after.st_ctimespec.tv_nsec else {
            throw NC7StorageFailure(operation: "read", reason: "Concurrent byte mutation")
        }
        return bytes
    }
    private func readCurrentBytes(_ name: String) throws -> Data? {
        let bytes = try readBytes(name)
        if bytes == nil {
            let historyPrefix = "history-" + String(name.dropLast(5)) + "-"
            let historyExists = try namesUnlocked().contains { $0.hasPrefix(historyPrefix) }
            // Only a pattern missing before this lease opened can remain unresolved.
            let hasBlockingHistory = try classify(name).kind != "pattern" && historyExists
            guard !admittedCurrentNames.contains(name) && !hasBlockingHistory else {
                throw NC7StorageFailure(operation: "current-disappeared", reason: "Previously admitted current is missing; no default/empty fallback: " + name)
            }
        }
        return bytes
    }
    private func namesUnlocked() throws -> [String] {
        let copy = dup(rootFD)
        guard copy >= 0, let directory = fdopendir(copy) else { if copy >= 0 { close(copy) }; throw problem("fdopendir") }
        defer { closedir(directory) }
        rewinddir(directory)
        var names = [String]()
        errno = 0
        while let entry = readdir(directory) {
            let name = withUnsafePointer(to: &entry.pointee.d_name) {
                $0.withMemoryRebound(to: CChar.self, capacity: 256) { String(cString: $0) }
            }
            if name != "." && name != ".." { try filename(name); names.append(name) }
            errno = 0
        }
        guard errno == 0 else { throw problem("readdir") }
        return names.sorted()
    }
    static func sameDataContract(_ stored: CandidateJSON, _ current: CandidateJSON) throws -> Bool {
        if stored == current { return true }
        let empty = CandidateJSON.object([String: CandidateJSON]())
        return (try? stored.replacing("sourcePins", with: empty) == current.replacing("sourcePins", with: empty)) == true
    }

    static func admitsStoredIdentity(_ stored: CandidateJSON, current: CandidateJSON, kind: String) throws -> Bool {
        if try sameDataContract(stored, current) { return true }
        #if BALLOON_SHARED_WET_REFERENCE_FUTURE && BALLOONSPACE_SVG_FUTURE
        guard kind == "settings" || kind == "pattern",
              stored["fluidPolicy"] == .text("gas-only;fluid-refused/1"),
              current["fluidPolicy"] == .text("shared-wet-reference;owned-ledger-checkpoint;legacy-fluid-startup-disabled/1"),
              case let .array(registry)? = current["gasRegistry"] else { return false }
        let water = registry.filter { $0["id"] == .text("liquidWater") }
        let dry = registry.filter { $0["id"] != .text("liquidWater") }
        guard water.count == 1, water[0]["isLiquid"] == .bool(true),
              dry.allSatisfy({ $0["isLiquid"] == .bool(false) }),
              stored["gasRegistry"] == .array(dry) else { return false }
        let predecessor = try current.replacing("fluidPolicy", with: .text("gas-only;fluid-refused/1"))
            .replacing("gasRegistry", with: .array(dry))
        return try sameDataContract(stored, predecessor)
        #else
        return false
        #endif
    }

    private func admittedEnvelope(_ bytes: Data, expectedKind: String?) throws -> (kind: String, payload: CandidateJSON) {
        let raw = try CandidateJSONCodec.decode(bytes)
        guard case let .object(fields) = raw,
              Set(fields.keys.map(\.string)) == Set(["schema", "kind", "compatibility", "compatibilitySHA256", "payload", "payloadSHA256"]),
              raw["schema"] == .text("ordinary1x-stable-envelope/2"),
              let storedIdentity = raw["compatibility"],
              raw["compatibilitySHA256"] == .text(try CandidateDigest.canonical(storedIdentity)),
              let payload = raw["payload"], raw["payloadSHA256"] == .text(try CandidateDigest.canonical(payload)),
              case let .string(kind)? = raw["kind"], expectedKind == nil || expectedKind == kind.string,
              try Self.admitsStoredIdentity(storedIdentity, current: identity, kind: kind.string) else {
            throw NC7StorageFailure(operation: "envelope", reason: "Schema, full identity, kind or payload digest mismatch")
        }
        return (kind.string, payload)
    }
    private func admit(_ bytes: Data, expectedKind: String?) throws -> CandidateJSON {
        let record = try admittedEnvelope(bytes, expectedKind: expectedKind)
        try validate(record.kind, record.payload)
        return record.payload
    }
    func read(_ name: String, kind: String) -> NC7ReadResult<CandidateJSON> {
        readRecord(name, kind: kind) { try admit($0, expectedKind: kind) }
    }
    private func readRecord<Value>(_ name: String, kind: String,
                                   admitRecord: (Data) throws -> Value) -> NC7ReadResult<Value> {
        queue.sync {
            do { try verifyChain()
                let entry = try classify(name)
                guard !entry.retained && entry.kind == kind else { throw problem("read-name-kind") }
                guard let bytes = try readCurrentBytes(name) else { return .missing }
                do {
                    let value = try admitRecord(bytes)
                    admittedCurrentNames.insert(name)
                    return .valid(value)
                }
                catch { failure = String(describing: error); status = "VALIDATION_FAILED: " + failure!
                    return .validationFailed(NC7StorageFailure(operation: "load", reason: failure!)) }
            } catch { failure = String(describing: error); status = "READ_FAILED: " + failure!
                return .readFailed(NC7StorageFailure(operation: "load", reason: failure!)) }
        }
    }
    func payload(_ name: String, kind: String) throws -> CandidateJSON? {
        try payloadResult(read(name, kind: kind))
    }
    // This closure is the record-specific validator and returns the value it admitted.
    func payload<Value>(_ name: String, kind: String,
                        validating decode: (CandidateJSON) throws -> Value) throws -> Value? {
        try payloadResult(readRecord(name, kind: kind) {
            try decode(admittedEnvelope($0, expectedKind: kind).payload)
        })
    }
    private func payloadResult<Value>(_ result: NC7ReadResult<Value>) throws -> Value? {
        switch result {
        case .missing: return nil
        case let .valid(value): return value
        case let .readFailed(error), let .validationFailed(error): throw error
        }
    }
    private func writeNew(_ name: String, bytes: Data) throws {
        try fault?("new-file-open")
        let fd = openat(rootFD, name, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw problem("new-file") }
        defer { close(fd) }
        _ = try inspectFile(fd, name: name, limit: maximumBytes)
        try bytes.withUnsafeBytes { raw in
            try fault?("write-bytes")
            var done = 0
            while done < raw.count {
                let n = Darwin.write(fd, raw.baseAddress!.advanced(by: done), raw.count - done)
                if n < 0 && errno == EINTR { continue }
                guard n > 0 else { throw problem("write") }; done += n
            }
        }
        try fault?("file-fsync")
        guard fsync(fd) == 0 else { throw problem("flush-file") }
        _ = try inspectFile(fd, name: name, limit: maximumBytes)
    }
    func save(_ name: String, kind: String, payload: CandidateJSON,
              requireAbsent: Bool = false) throws -> NC7CommitResult {
        try queue.sync {
            do {
                try verifyChain(); try filename(name)
                let entry = try classify(name)
                guard !entry.retained && entry.kind == kind else { throw problem("save-name-kind") }
                guard failure == nil else { throw NC7StorageFailure(operation: "save-blocked", reason: failure!) }
                try fault?("pre-encode")
                try validate(kind, payload)
                let envelope = CandidateJSON.object(["schema": .text("ordinary1x-stable-envelope/2"), "kind": .text(kind),
                    "compatibility": identity, "compatibilitySHA256": .text(compatibilitySHA256),
                    "payload": payload, "payloadSHA256": .text(try CandidateDigest.canonical(payload))])
                let bytes = try CandidateJSONCodec.encode(envelope)
                try fault?("post-encode-pre-decode")
                guard try admit(bytes, expectedKind: kind) == payload else { throw problem("encode-decode-validation") }
                let previous = try readCurrentBytes(name)
                guard !requireAbsent || previous == nil else { throw problem("recovery-target-exists") }
                if let previous { _ = try admit(previous, expectedKind: kind); admittedCurrentNames.insert(name) }
                let token = UUID().uuidString.lowercased()
                let temporary = "pending-" + String(name.dropLast(5)) + "-" + token + ".json"
                try writeNew(temporary, bytes: bytes)
                guard try readBytes(temporary) == bytes else { throw problem("verify-new-bytes") }
                let pendingFD = openat(rootFD, temporary, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
                guard pendingFD >= 0 else { throw problem("hold-pending-fd") }
                defer { close(pendingFD) }
                _ = try inspectFile(pendingFD, name: temporary, limit: maximumBytes)
                if let previous {
                    try fault?("history-copy")
                    try writeNew("history-" + String(name.dropLast(5)) + "-" + token + ".json", bytes: previous)
                    guard fsync(rootFD) == 0 else { throw problem("flush-history-directory") }
                }
                try verifyChain()
                // No external writer is admitted; also reject changes by a writer ignoring flock.
                guard try readCurrentBytes(name) == previous else { throw problem("target-changed-before-commit") }
                try fault?("before-rename")
                // The hook models a same-UID writer ignoring the advisory flock.
                // Keep the verified FD, and check name/bytes/lock again after it.
                try verifyChain()
                _ = try inspectFile(pendingFD, name: temporary, limit: maximumBytes)
                guard try readBytes(temporary) == bytes, try readCurrentBytes(name) == previous else {
                    throw problem("pre-rename-binding-or-bytes-changed")
                }
                let renamed = requireAbsent
                    ? renameatx_np(rootFD, temporary, rootFD, name, UInt32(RENAME_EXCL))
                    : renameat(rootFD, temporary, rootFD, name)
                guard renamed == 0 else { throw problem("atomic-rename") }
                admittedCurrentNames.insert(name)
                do {
                    try fault?("after-rename-before-verification")
                    try verifyChain()
                    _ = try inspectFile(pendingFD, name: name, limit: maximumBytes)
                    guard let committed = try readCurrentBytes(name), committed == bytes,
                          try admit(committed, expectedKind: kind) == payload else {
                        throw problem("committed-record-integrity")
                    }
                } catch {
                    failure = "Rename completed; current/lock binding or bytes rejected: " + String(describing: error)
                    status = "COMMITTED_INTEGRITY_REJECTED: " + failure!
                    return .committedIntegrityRejected(failure!)
                }
                do {
                    try fault?("after-rename-dir-fsync")
                    guard fsync(rootFD) == 0 else { throw problem("flush-committed-directory") }
                } catch {
                    failure = "Atomic commit completed; directory durability unknown"
                    status = "COMMITTED_DURABILITY_UNKNOWN: " + failure!
                    return .committedDurabilityUnknown(failure!)
                }
                status = "DURABLE: " + name
                return .durable
            } catch { failure = String(describing: error); status = "SAVE_FAILED_PRESERVED: " + failure!; throw error }
        }
    }
    func recordNames(prefix: String) throws -> [String] {
        try queue.sync { try verifyChain(); return try namesUnlocked().filter { $0.hasPrefix(prefix) && $0.hasSuffix(".json") } }
    }
    func drain() throws { try queue.sync { try verifyChain(); guard fsync(rootFD) == 0 else { throw problem("drain-flush") } } }
    func closeAfterDrain() throws {
        try queue.sync {
            try verifyChain()
            guard fsync(rootFD) == 0 else { throw problem("close-flush") }
            closed = true; closeDescriptors()
        }
    }
    private func closeDescriptors() {
        if lockFD >= 0 { close(lockFD); lockFD = -1 }
        for link in chain.reversed() { close(link.fd) }; chain = []; rootFD = -1
    }
    deinit { closeDescriptors() }
}
#endif
