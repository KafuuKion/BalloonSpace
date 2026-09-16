import AppKit
import BalloonCore

/// IPC命令的实现（需求4.3.1）。命令一律翻译成`WorldCommand`或设置变更，不绕过世界改状态。
extension AppDelegate {
    func configureIPC() {
        ipc.handle = { [weak self] command, args in
            guard let self else { throw IPCError("应用正在退出") }
            return try self.runIPC(command: command, args: args)
        }
        ipc.start()
    }

    func runIPC(command: String, args: [String: IPCValue]) throws -> [String: IPCValue] {
        switch command {
        case "ping":
            return ["pong": .bool(true), "version": .string(IPCProtocol.version),
                    "build": .string(buildRevision)]

        case "windows":
            // 诊断（决策140）：把物理当前看到的窗口矩形按**屏幕点**打出来，供需求方与肉眼所见对照。
            // 「窗口判定比看到的大一圈」到底是系统给的边界本身偏大、还是别处，用这条直接对齐，
            // 不需要抓图、也就不会点亮录屏指示器。
            lock.lock()
            let obstacles = latestObstacles
            lock.unlock()
            let list: [IPCValue] = obstacles.windows.map { w in
                let r = displays.toPoints(Vector2(x: w.frame.minX, y: w.frame.minY))
                let size = displays.toPoints(Vector2(x: w.frame.width, y: w.frame.height))
                return .object([
                    "id": .number(Double(w.id)),
                    "layer": .string(w.layer.rawValue),
                    "x": .number(Double(r.x)), "y": .number(Double(r.y)),
                    "width": .number(Double(size.x)), "height": .number(Double(size.y)),
                ])
            }
            return ["windows": .array(list),
                    "boundsInsetPoints": .number(settingsStore.settings.windowBoundsInset),
                    "count": .number(Double(list.count))]

        case "help":
            return ["commands": .array(IPCProtocol.commandNames.map { .string($0) })]

        case "list":
            let snap = currentSnapshot()
            let balloons: [IPCValue] = (snap?.balloons ?? []).map { b in
                .object([
                    "id": .number(Double(b.id)),
                    "shape": .string(b.shape.rawValue),
                    "color": .string(b.color.key),
                    "layer": .string(b.layer.rawValue),
                    "x": .number(Double(b.centroid.x)),
                    "y": .number(Double(b.centroid.y)),
                    "fill": .number(b.fillRatio),
                    "gas": .string(b.dominantSpecies.rawValue),
                    "tied": .bool(b.nozzle.isTied),
                    "autoInflating": .bool(b.isAutoInflating),
                    "selected": .bool(b.isSelected),
                    "pinned": .bool(b.isPinned)
                ])
            }
            return ["balloons": .array(balloons),
                    "paused": .bool(snap?.isPaused ?? false),
                    "count": .number(Double(balloons.count))]

        case "add":
            let count = args["count"]?.intValue ?? 1
            let shapes = availableShapes()
            let colors = settingsStore.balloonColors
            var shape: BalloonShape?
            if let name = args["shape"]?.stringValue {
                guard let parsed = BalloonShape(rawValue: name) else { throw IPCError("未知的气球类型：\(name)") }
                shape = parsed
            }
            var color: BalloonColor?
            if let name = args["color"]?.stringValue {
                guard let found = colors.first(where: { $0.key == name }) else { throw IPCError("未知的颜色：\(name)") }
                color = found
            }
            let commands: [WorldCommand] = (0..<max(count, 0)).map { _ in
                let s = shape ?? shapes[Int.random(in: 0..<shapes.count)]
                let c = color ?? (colors.isEmpty ? .ice : colors[Int.random(in: 0..<colors.count)])
                return .addBalloon(shape: s, color: c, count: 1)
            }
            enqueue(commands)
            return ["added": .number(Double(commands.count))]

        case "remove":
            let ids = try resolveIDs(args, allowAll: true)
            enqueue(ids.map { .removeBalloon(id: $0) })
            return ["removed": .number(Double(ids.count))]

        case "inflate", "deflate":
            let ids = try resolveIDs(args, allowAll: true)
            let modeName = args["mode"]?.stringValue ?? (command == "inflate" ? "once" : "deflateOnce")
            guard let mode = InflateMode(rawValue: modeName) else { throw IPCError("未知的充放气模式：\(modeName)") }
            enqueue(ids.map { .inflate(id: $0, mode: mode, cursor: nil) })
            return ["affected": .number(Double(ids.count))]

        case "gas":
            let ids = try resolveIDs(args, allowAll: true)
            guard let name = args["species"]?.stringValue, let species = GasSpecies(rawValue: name) else {
                throw IPCError("需要参数species，取值：\(GasSpecies.allCases.map { $0.rawValue }.joined(separator: "、"))")
            }
            enqueue(ids.map { .setGas(id: $0, species: species) })
            return ["affected": .number(Double(ids.count))]

        case "color":
            let ids = try resolveIDs(args, allowAll: true)
            guard let name = args["color"]?.stringValue else { throw IPCError("需要参数color") }
            guard let color = settingsStore.balloonColors.first(where: { $0.key == name }) else {
                throw IPCError("未知的颜色：\(name)")
            }
            enqueue(ids.map { .setColor(id: $0, color: color) })
            return ["affected": .number(Double(ids.count))]

        case "autoinflate":
            let ids = try resolveIDs(args, allowAll: true)
            let on = args["on"]?.boolValue ?? true
            enqueue(ids.map { .autoInflate(id: $0, on: on) })
            return ["affected": .number(Double(ids.count))]

        case "nozzle":
            let ids = try resolveIDs(args, allowAll: true)
            let tie = args["tie"]?.boolValue ?? false
            enqueue(ids.map { tie ? .tieNozzle(id: $0) : .openNozzle(id: $0) })
            return ["affected": .number(Double(ids.count))]

        case "pause":
            enqueue([.pause])
            return ["paused": .bool(true)]

        case "resume":
            enqueue([.resume])
            return ["paused": .bool(false)]

        case "settings.get":
            let data = try JSONEncoder().encode(settingsStore.settings)
            let object = try JSONDecoder().decode([String: IPCValue].self, from: data)
            if let key = args["key"]?.stringValue {
                guard let value = object[key] else { throw IPCError("没有这个设置项：\(key)") }
                return [key: value]
            }
            return object

        case "settings.set":
            guard let key = args["key"]?.stringValue, let value = args["value"] else {
                throw IPCError("需要参数key与value")
            }
            var data = try JSONEncoder().encode(settingsStore.settings)
            var object = try JSONDecoder().decode([String: IPCValue].self, from: data)
            guard object[key] != nil else { throw IPCError("没有这个设置项：\(key)") }
            object[key] = value
            data = try JSONEncoder().encode(object)
            let updated = try JSONDecoder().decode(AppSettings.self, from: data)
            DispatchQueue.main.async { self.settingsStore.update { $0 = updated } }
            return ["set": .string(key)]

        case "settings.open":
            DispatchQueue.main.async { self.openSettings() }
            return ["opened": .bool(true)]

        case "settings.reset":
            DispatchQueue.main.async { self.settingsStore.resetToDefaults() }
            return ["reset": .bool(true)]

        case "metrics":
            let snap = currentSnapshot()
            return ["balloons": .number(Double(snap?.balloons.count ?? 0)),
                    "cpuPercent": .number(performanceCPUPercent),
                    "gpuPercent": .number(performanceGPUPercent),
                    "physicsStepMilliseconds": .number((snap?.stepDuration ?? 0) * 1000)]

        case "quit":
            DispatchQueue.main.async { NSApplication.shared.terminate(nil) }
            return ["quitting": .bool(true)]

        default:
            throw IPCError("未知命令：\(command)。可用命令见`balloonctl help`")
        }
    }

    /// 解析目标气球：`id`单个、`ids`多个、`all`为全部、`selected`为当前选中。
    private func resolveIDs(_ args: [String: IPCValue], allowAll: Bool) throws -> [BalloonID] {
        let snap = currentSnapshot()
        let existing = snap?.balloons.map { $0.id } ?? []
        if let id = args["id"]?.intValue {
            guard existing.contains(id) else { throw IPCError("没有编号为\(id)的气球") }
            return [id]
        }
        if case let .array(list)? = args["ids"] {
            let ids = list.compactMap { $0.intValue }.filter { existing.contains($0) }
            if ids.isEmpty { throw IPCError("给出的编号都不存在") }
            return ids
        }
        if args["selected"]?.boolValue == true {
            let ids = snap?.balloons.filter { $0.isSelected }.map { $0.id } ?? []
            if ids.isEmpty { throw IPCError("当前没有选中的气球") }
            return ids
        }
        if allowAll, args["all"]?.boolValue == true { return existing }
        throw IPCError("需要指定目标：id、ids、selected或all")
    }
}

/// 协议常量，`balloonctl`与服务端共用一份命令清单。
enum IPCProtocol {
    static let version = "1"
    static let commandNames = [
        "ping", "help", "windows", "list", "metrics",
        "add", "remove", "inflate", "deflate", "gas", "color", "autoinflate", "nozzle",
        "pause", "resume", "settings.get", "settings.set", "settings.open", "settings.reset", "quit"
    ]
}
