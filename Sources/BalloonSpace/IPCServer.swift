import Foundation
import BalloonCore

/// 本机控制协议（需求4.3.1，架构3.2）：Unix域套接字，一行一条JSON。
///
/// 请求：`{"command":"<名字>","args":{...}}`；
/// 应答：`{"ok":true,"result":{...}}`或`{"ok":false,"error":"..."}`。
/// 只做本机套接字，不开网络端口；文件权限0600，只有当前用户能连。
final class IPCServer {
    struct Request: Decodable {
        var command: String
        var args: [String: IPCValue]?
    }

    /// 处理一条命令，返回结果字典。抛错时转成`{"ok":false}`。
    var handle: ((String, [String: IPCValue]) throws -> [String: IPCValue])?

    private var listenFD: Int32 = -1
    /// Inode of the socket file this process bound; stop() removes only that file.
    private var boundInode: ino_t?
    private var source: DispatchSourceRead?
    private let queue = DispatchQueue(label: "dev.kion.balloonspace.ipc")
    private(set) var socketURL: URL

    init(directory: URL? = nil) {
        let base = directory ?? Self.defaultSocketDirectory
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true,
            attributes: base.path.hasPrefix("/private/tmp/") ? [.posixPermissions: 0o700] : nil)
        socketURL = base.appendingPathComponent("control.sock")
    }

    /// Fixed control-socket folder shared with `balloonctl` (CLI, requirement 4.3.1).
    /// Falls back to a short per-user path when the home folder would push the
    /// socket past sockaddr_un's 104-byte limit.
    static var defaultSocketDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("BalloonSpace", isDirectory: true)
        if base.appendingPathComponent("control.sock").path.utf8.count < 100 { return base }
        return URL(fileURLWithPath: "/private/tmp/balloonspace-\(getuid())", isDirectory: true)
    }
    /// 默认套接字路径，`balloonctl`也用这个。
    static var defaultSocketPath: String { defaultSocketDirectory.appendingPathComponent("control.sock").path }

    private func address() -> sockaddr_un? {
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let path = socketURL.path
        let pathCapacity = MemoryLayout.size(ofValue: addr.sun_path)
        guard path.utf8.count < pathCapacity else { return nil }
        withUnsafeMutablePointer(to: &addr.sun_path) { raw in
            raw.withMemoryRebound(to: CChar.self, capacity: pathCapacity) { dst in
                for (i, byte) in path.utf8.enumerated() { dst[i] = CChar(bitPattern: byte) }
                dst[path.utf8.count] = 0
            }
        }
        return addr
    }

    func start() {
        let path = socketURL.path
        guard var addr = address() else { NSLog("BalloonSpace: IPC套接字路径过长：%@", path); return }
        let size = socklen_t(MemoryLayout<sockaddr_un>.size)
        // Another running BalloonSpace (e.g. a comparison build) may own this socket:
        // never take it over. Only a stale file from an unclean exit is removed.
        let probe = socket(AF_UNIX, SOCK_STREAM, 0)
        if probe >= 0 {
            let live = withUnsafePointer(to: &addr) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(probe, $0, size) }
            } == 0
            close(probe)
            if live { NSLog("BalloonSpace: 控制套接字已被另一个运行中的BalloonSpace使用：%@", path); return }
        }
        try? FileManager.default.removeItem(at: socketURL)
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { NSLog("BalloonSpace: IPC套接字创建失败"); return }
        let bound = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, size) }
        }
        guard bound == 0, listen(fd, 8) == 0 else {
            NSLog("BalloonSpace: IPC套接字绑定失败（errno %d）", errno)
            close(fd)
            return
        }
        chmod(path, 0o600)
        var info = stat()
        boundInode = stat(path, &info) == 0 ? info.st_ino : nil
        listenFD = fd
        let src = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        src.setEventHandler { [weak self] in self?.accept() }
        src.resume()
        source = src
    }

    func stop() {
        source?.cancel()
        source = nil
        if listenFD >= 0 { close(listenFD) }
        listenFD = -1
        var info = stat()
        if let boundInode, stat(socketURL.path, &info) == 0, info.st_ino == boundInode {
            try? FileManager.default.removeItem(at: socketURL)
        }
        boundInode = nil
    }

    private func accept() {
        let client = Darwin.accept(listenFD, nil, nil)
        guard client >= 0 else { return }
        defer { close(client) }
        var buffer = [UInt8](repeating: 0, count: 64 * 1024)
        let n = read(client, &buffer, buffer.count)
        guard n > 0 else { return }
        let data = Data(buffer[0..<n])
        var response: [String: IPCValue]
        do {
            let request = try JSONDecoder().decode(Request.self, from: data)
            let result = try handle?(request.command, request.args ?? [:]) ?? [:]
            response = ["ok": .bool(true), "result": .object(result)]
        } catch let error as IPCError {
            response = ["ok": .bool(false), "error": .string(error.message)]
        } catch {
            response = ["ok": .bool(false), "error": .string(String(describing: error))]
        }
        if var out = try? JSONEncoder().encode(response) {
            out.append(0x0A)
            out.withUnsafeBytes { _ = write(client, $0.baseAddress, out.count) }
        }
    }
}

struct IPCError: Error {
    var message: String
    init(_ message: String) { self.message = message }
}

/// 协议里允许的值（JSON基本类型）。
enum IPCValue: Codable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case array([IPCValue])
    case object([String: IPCValue])
    case null

    var stringValue: String? { if case let .string(s) = self { return s }; return nil }
    var doubleValue: Double? {
        switch self {
        case let .number(v): return v
        case let .string(s): return Double(s)
        case let .bool(b): return b ? 1 : 0
        default: return nil
        }
    }
    var intValue: Int? { doubleValue.map { Int($0) } }
    var boolValue: Bool? {
        switch self {
        case let .bool(b): return b
        case let .string(s): return ["true", "yes", "1", "on"].contains(s.lowercased())
        case let .number(v): return v != 0
        default: return nil
        }
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null; return }
        if let v = try? c.decode(Bool.self) { self = .bool(v); return }
        if let v = try? c.decode(Double.self) { self = .number(v); return }
        if let v = try? c.decode(String.self) { self = .string(v); return }
        if let v = try? c.decode([IPCValue].self) { self = .array(v); return }
        if let v = try? c.decode([String: IPCValue].self) { self = .object(v); return }
        throw DecodingError.dataCorruptedError(in: c, debugDescription: "不支持的JSON值")
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case let .string(v): try c.encode(v)
        case let .number(v): try c.encode(v)
        case let .bool(v): try c.encode(v)
        case let .array(v): try c.encode(v)
        case let .object(v): try c.encode(v)
        case .null: try c.encodeNil()
        }
    }
}
