import Foundation

/// BalloonSpace的命令行控制工具（需求4.3.1）。经本机Unix域套接字与主进程通信，一行一条JSON。
///
/// 用法：
///   balloonctl list
///   balloonctl add --shape heart --color 浅粉色 --count 3
///   balloonctl inflate --all --mode toStandard
///   balloonctl settings.set --key softness --value 70
///   balloonctl --json '{"command":"list"}'
///
/// 退出码：0成功，1应用返回错误，2连不上应用，3参数有误。

func controlSocketPath() -> String {
    #if BALLOONSPACE_CANDIDATE_CONTROL_SOCKET
    let args = CommandLine.arguments
    guard args.filter({ $0 == "--socket" }).count == 1,
          let i = args.firstIndex(of: "--socket"), i + 1 < args.count, args[i + 1].hasPrefix("/") else {
        fail("此候选需用 --socket <绝对路径> 指定本次运行的控制口，见 current-control.json。", code: 3)
    }
    return args[i + 1]
    #else
    if let i = CommandLine.arguments.firstIndex(of: "--socket"), i + 1 < CommandLine.arguments.count {
        return CommandLine.arguments[i + 1]
    }
    let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        .appendingPathComponent("BalloonSpace", isDirectory: true)
    return base.appendingPathComponent("control.sock").path
    #endif
}

func fail(_ message: String, code: Int32) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(code)
}

func usage() -> String {
    #if BALLOONSPACE_CANDIDATE_CONTROL_SOCKET
    return """
    balloonctl：BalloonSpace QA 候选的本机命令行工具

    用法：balloonctl list --socket <绝对路径> --raw
          balloonctl settings.get --key defaultBalloonCount --socket <绝对路径>
          balloonctl --json '{"command":"list"}' --socket <绝对路径>

    从所选运行的 product-use/current-control.json 读取 socket。
    此候选不会默认连接旧版应用。支持的公开命令：
      ping | list | metrics | add | remove | inflate | deflate | color
      gas (目标) --species <当前项目中的气体ID>
      decor (目标) (--slots 0,1 [--tints 0,0] [--seed N] | --none true)
      autoinflate (目标) [--on true|false]
      pause | resume | save | quit
      settings.get | settings.set | settings.reset | settings.open
    """
    #else
    return """
    balloonctl：BalloonSpace的命令行控制工具

    用法：balloonctl <命令> [--键 值 ...]
          balloonctl --json '<一条JSON请求>'

    命令：
      ping                                 检查应用是否在运行
      help                                 列出应用支持的命令
      statusbar                            当前菜单栏图标的图像、可见性与窗口位置
      list                                 列出当前所有气球
      metrics                              当前性能指标
      displays   [--write false]           显示器、允许区域、覆盖表面与气球归属的完整快照，
                                           同时写~/Library/Logs/BalloonSpace/display-state-<时间>.log
                                           （多屏下「气球全消失」时跑这一条，把那个文件发出来）
      windows                              物理当前看到的窗口矩形（屏幕点）、参与的允许区域、
                                           主屏上沿常数与「落在区域之外的窗口数」
                                           （多屏下「窗口对气球不起作用」时跑这一条）
      retreat    [--write false]           逐只气球的退避诊断：层级、是不是用户显式摆的、退避原因、
                                           进入退避的帧、各返回判据当前的量与门限，同时写
                                           ~/Library/Logs/BalloonSpace/retreat-state-<时间>.log
                                           （气球卡在窗口后面回不来时跑这一条，把那个文件发出来）
      add        [--shape 类型] [--color 颜色] [--count 数量]
      remove     (--id N | --ids N,M | --selected | --all)
      inflate    (目标) [--mode once|toStandard|toMax]
      deflate    (目标) [--mode deflateOnce|toEmpty]
      gas        (目标) --species 名字            内置五种是air|helium|hydrogen|carbonDioxide|liquidWater，
                                           另外可以用设置里已注册的自定义气体名（IF-5）
      color      (目标) --color 颜色名
      decor      (目标) (--slots 0,1 [--tints 0,0] [--seed N] | --none true)
                                           更换已出生气球的图案叠加（图案批次6，IF-8）
      autoinflate (目标) [--on true|false]
      nozzle     (目标) [--tie true|false]
      pause | resume | quit
      settings.get [--key 键]
      settings.set --key 键 --value 值
      settings.open                        打开设置窗口
      settings.reset

    通用选项：
      --socket <路径>   指定套接字（默认~/Library/Application Support/BalloonSpace/control.sock）
      --raw             原样输出应答JSON
    """
    #endif
}

/// 把`--键 值`解析成JSON参数。数字、true/false与逗号分隔的整数列表会转成对应的JSON类型。
func parseArguments(_ argv: [String]) -> [String: Any] {
    var args: [String: Any] = [:]
    var i = 0
    while i < argv.count {
        let token = argv[i]
        guard token.hasPrefix("--") else { i += 1; continue }
        let key = String(token.dropFirst(2))
        // Raw controls only the response presentation; do not consume the next flag.
        if key == "raw" { i += 1; continue }
        if key == "socket" || key == "json" { i += 2; continue }
        // 无值的开关（--all、--selected）按true
        if i + 1 >= argv.count || argv[i + 1].hasPrefix("--") {
            args[key] = true
            i += 1
            continue
        }
        let raw = argv[i + 1]
        // `--slots`/`--tints`（图案批次6`decor`命令的下标数组）与`--ids`同一口径：逗号分隔转数组。
        if key == "ids" || key == "slots" || key == "tints" {
            args[key] = raw.split(separator: ",").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
        } else if let v = Int(raw) {
            args[key] = v
        } else if let v = Double(raw) {
            args[key] = v
        } else if raw == "true" || raw == "false" {
            args[key] = raw == "true"
        } else {
            args[key] = raw
        }
        i += 2
    }
    return args
}

func send(_ request: [String: Any]) -> [String: Any] {
    let socketPath = controlSocketPath()
    guard let payload = try? JSONSerialization.data(withJSONObject: request) else {
        fail("请求无法序列化", code: 3)
    }
    let fd = socket(AF_UNIX, SOCK_STREAM, 0)
    guard fd >= 0 else { fail("无法创建套接字", code: 2) }
    defer { close(fd) }
    var addr = sockaddr_un()
    addr.sun_family = sa_family_t(AF_UNIX)
    let capacity = MemoryLayout.size(ofValue: addr.sun_path)
    guard socketPath.utf8.count < capacity else { fail("套接字路径过长", code: 3) }
    withUnsafeMutablePointer(to: &addr.sun_path) { raw in
        raw.withMemoryRebound(to: CChar.self, capacity: capacity) { dst in
            for (i, byte) in socketPath.utf8.enumerated() { dst[i] = CChar(bitPattern: byte) }
            dst[socketPath.utf8.count] = 0
        }
    }
    let size = socklen_t(MemoryLayout<sockaddr_un>.size)
    let connected = withUnsafePointer(to: &addr) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, size) }
    }
    guard connected == 0 else {
        fail("连不上BalloonSpace（\(socketPath)）。应用没在运行，或套接字路径不对。", code: 2)
    }
    var out = payload
    out.append(0x0A)
    let written = out.withUnsafeBytes { write(fd, $0.baseAddress, out.count) }
    guard written > 0 else { fail("写入失败", code: 2) }
    var data = Data()
    var buffer = [UInt8](repeating: 0, count: 64 * 1024)
    while true {
        let n = read(fd, &buffer, buffer.count)
        if n <= 0 { break }
        data.append(contentsOf: buffer[0..<n])
        if data.last == 0x0A { break }
    }
    guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
        fail("应答无法解析", code: 2)
    }
    return object
}

/// 人类可读的输出。
func present(_ command: String, _ result: [String: Any]) -> String {
    // `displays`的正文由应用侧排好版，这里原样打出来再补一行文件路径，需求方复制粘贴或直接发文件都行
    if (command == "displays" || command == "retreat"), let report = result["report"] as? String {
        var lines = [report]
        if let log = result["log"] as? String {
            lines.append("已写入：\(log)")
            lines.append("（把这个文件发给开发即可，不必去Console里翻日志。）")
        }
        return lines.joined(separator: "\n")
    }
    if command == "list", let balloons = result["balloons"] as? [[String: Any]] {
        if balloons.isEmpty { return "当前没有气球" }
        var lines = ["编号\t类型\t颜色\t层级\t气量\t气体\t打结"]
        for b in balloons {
            let fill = (b["fill"] as? Double).map { String(format: "%.0f%%", $0 * 100) } ?? "-"
            lines.append("\(b["id"] ?? "-")\t\(b["shape"] ?? "-")\t\(b["color"] ?? "-")\t\(b["layer"] ?? "-")\t\(fill)\t\(b["gas"] ?? "-")\t\((b["tied"] as? Bool) == true ? "是" : "否")")
        }
        if let paused = result["paused"] as? Bool, paused { lines.append("（已暂停）") }
        return lines.joined(separator: "\n")
    }
    if let data = try? JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys]),
       let text = String(data: data, encoding: .utf8) {
        return text
    }
    return String(describing: result)
}

// MARK: - 入口

let argv = Array(CommandLine.arguments.dropFirst())
#if BALLOONSPACE_CANDIDATE_CONTROL_SOCKET
if argv == ["help"] { print(usage()); exit(0) }
#endif
if argv.isEmpty || argv.contains("-h") || argv.contains("--help") {
    print(usage())
    exit(argv.isEmpty ? 3 : 0)
}

var request: [String: Any]
if let i = argv.firstIndex(of: "--json"), i + 1 < argv.count {
    guard let data = argv[i + 1].data(using: .utf8),
          let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
        fail("--json的内容不是合法JSON", code: 3)
    }
    request = object
} else {
    let command = argv[0]
    guard !command.hasPrefix("--") else { fail("第一个参数应当是命令名。\n\n" + usage(), code: 3) }
    request = ["command": command, "args": parseArguments(Array(argv.dropFirst()))]
}

let response = send(request)
let raw = argv.contains("--raw")
if (response["ok"] as? Bool) == true {
    let result = response["result"] as? [String: Any] ?? [:]
    if raw {
        let data = try! JSONSerialization.data(withJSONObject: response, options: [.prettyPrinted, .sortedKeys])
        print(String(data: data, encoding: .utf8) ?? "")
    } else {
        print(present(request["command"] as? String ?? "", result))
    }
    exit(0)
} else {
    fail(response["error"] as? String ?? "应用返回了错误", code: 1)
}
