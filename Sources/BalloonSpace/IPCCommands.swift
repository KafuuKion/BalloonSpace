import AppKit
import BalloonCore

enum IPCAddCount {
    static func resolve(_ value: IPCValue?, maximum: Int) throws -> Int {
        guard let value else { return 1 }
        let requested: Double?
        switch value {
        case .number(let number): requested = number
        case .string(let text): requested = Double(SettingsInput.normalize(text))
        default: requested = nil
        }
        guard let number = requested, number.isFinite, number >= 0,
              number.rounded(.towardZero) == number else {
            throw IPCError(L("气球数量必须是非负整数。"))
        }
        return Int(min(number, Double(maximum)))
    }
}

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
            let world2 = world2DiagnosticState()
            let power = onMain { self.currentPowerPingFields() }
            return ["pong": .bool(true), "version": .string(IPCProtocol.version),
                    "build": .string(buildRevision), "world2Authority": .string(world2.authority),
                    "world2IsolatedPreview": .bool(world2.isolatedPreview),
                    "world2IslandParallelism": world2.islandParallelism.map { IPCValue.number(Double($0)) } ?? .null,
                    "world2CohortAssemblyParallelism": world2.cohortAssemblyParallelism.map(IPCValue.bool) ?? .null,
                    "world2SparseBaseValuesBuffered": world2.sparseBaseValuesBuffered.map(IPCValue.bool) ?? .null,
                    "world2Failure": world2.failure.map(IPCValue.string) ?? .null,
                    "powerLevel": .string(power.level),
                    "powerExplanation": .string(power.explanation),
                    "slowDownFactor": .number(Double(power.slowDownFactor)),
                    "frameStatistics": power.frameStatistics.map(IPCValue.string) ?? .null,
                    "displayLinkPaused": .bool(power.displayLinkPaused)]

        case "statusbar":
            return onMain { self.currentStatusBarDiagnostics() }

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
                    "blocksAllBalloonLayers": .bool(w.blocksAllBalloonLayers),
                    "x": .number(Double(r.x)), "y": .number(Double(r.y)),
                    "width": .number(Double(size.x)), "height": .number(Double(size.y)),
                ])
            }
            // 上下双屏下「窗口对气球完全不起作用」要靠这两项当场判（需求方2026-09-18）：
            // `mainScreenTopPoints`是CG→AppKit那一步唯一的常数，它一错整张窗口表就整体平移；
            // `regions`是参与的允许区域。把窗口矩形与区域摆在一起看，错位一眼就能认出来。
            let probes = onMain { () -> [ScreenProbe] in
                self.refreshScreenProbeCache()
                return self.currentScreenProbes
            }
            return ["windows": .array(list),
                    "dockBackgroundDiagnostics": try currentDockBackgroundDiagnostics(),
                    "boundsInsetPoints": .number(settingsStore.settings.windowBoundsInset),
                    "mainScreenTopPoints": .number(Double(WindowTracker.mainScreenTopPoints(screens: probes))),
                    "mainDisplayOnly": .bool(settingsStore.settings.mainDisplayOnly),
                    "screens": .array(probes.map { p in
                        .object(["displayID": .number(Double(p.displayID)), "main": .bool(p.isMain),
                                 "x": .number(Double(p.frame.minX)), "y": .number(Double(p.frame.minY)),
                                 "width": .number(Double(p.frame.width)), "height": .number(Double(p.frame.height))])
                    }),
                    "regions": .array(obstacles.displays.map { r in
                        let origin = displays.toPoints(Vector2(x: r.frame.minX, y: r.frame.minY))
                        let size = displays.toPoints(Vector2(x: r.frame.width, y: r.frame.height))
                        return .object(["displayID": .number(Double(r.id)),
                                        "x": .number(Double(origin.x)), "y": .number(Double(origin.y)),
                                        "width": .number(Double(size.x)), "height": .number(Double(size.y))])
                    }),
                    // 落在任何允许区域之外的窗口数：仅主屏时这个数等于窗口总数，就说明换算错位了
                    "windowsOutsideRegions": .number(Double(obstacles.windows.filter { w in
                        !obstacles.displays.contains { r in
                            w.frame.maxX > r.frame.minX && w.frame.minX < r.frame.maxX
                                && w.frame.maxY > r.frame.minY && w.frame.minY < r.frame.maxY
                        }
                    }.count)),
                    "count": .number(Double(list.count))]

        case "displays":
            // 诊断（决策137的后续）：当场抓一份「屏幕 × 允许区域 × 覆盖表面 × 气球归属」的完整快照，
            // 同时写一个文件。多屏下「气球全消失」复现不了的根因就靠这条抓：需求方复现时跑一次
            // `balloonctl displays`，把返回的`log`那个文件发过来即可。
            // `NSScreen`与`NSWindow`只能在主线程读，IPC在自己的队列上，所以整段同步回主线程。
            let write = args["write"]?.boolValue ?? true
            let snapshot = onMain {
                let captured = self.captureDisplayState(reason: "balloonctl displays")
                let world2 = self.world2DiagnosticState()
                return DisplayDiagnostics.addingWorld2Status(to: captured,
                                                              authority: world2.authority,
                                                              failure: world2.failure)
            }
            let anomalies = DisplayDiagnostics.analyze(snapshot)
            var result: [String: IPCValue] = [
                "report": .string(DisplayDiagnostics.report(snapshot, anomalies: anomalies)),
                "anomalies": .array(anomalies.map {
                    .object(["severity": .string($0.severity.rawValue), "code": .string($0.code),
                             "detail": .string($0.detail)])
                }),
                "screens": .array(snapshot.screens.map { s in
                    .object(["displayID": .number(Double(s.displayID)), "main": .bool(s.isMain),
                             "x": .number(Double(s.frame.minX)), "y": .number(Double(s.frame.minY)),
                             "width": .number(Double(s.frame.width)), "height": .number(Double(s.frame.height)),
                             "visibleX": .number(Double(s.visibleFrame.minX)), "visibleY": .number(Double(s.visibleFrame.minY)),
                             "visibleWidth": .number(Double(s.visibleFrame.width)), "visibleHeight": .number(Double(s.visibleFrame.height)),
                             "backingScaleFactor": .number(s.backingScaleFactor),
                             "physicalWidthMillimeters": .number(s.physicalWidthMillimeters)])
                }),
                "regions": .array(snapshot.regions.map { r in
                    .object(["displayID": .number(Double(r.id)),
                             "x": .number(r.frame.minX), "y": .number(r.frame.minY),
                             "width": .number(r.frame.width), "height": .number(r.frame.height)])
                }),
                "surfaces": .array(snapshot.surfaces.map { f in
                    .object(["displayID": .number(Double(f.displayID)), "layer": .string(f.layer.rawValue),
                             "screenFrameX": .number(Double(f.screenFrame.minX)),
                             "screenFrameY": .number(Double(f.screenFrame.minY)),
                             "screenFrameWidth": .number(Double(f.screenFrame.width)),
                             "screenFrameHeight": .number(Double(f.screenFrame.height)),
                             "windowX": .number(Double(f.windowFrame.minX)),
                             "windowY": .number(Double(f.windowFrame.minY)),
                             "windowVisible": .bool(f.windowIsVisible),
                             "windowLevel": .number(Double(f.windowLevel)),
                             "ignoresMouseEvents": .bool(f.ignoresMouseEvents),
                             "hasMetalDevice": .bool(f.hasMetalDevice),
                             "metalDevice": .string(f.metalDeviceName),
                             "drawableWidth": .number(Double(f.drawableSize.width)),
                             "drawableHeight": .number(Double(f.drawableSize.height)),
                             "contentsScale": .number(f.contentsScale),
                             "hadContent": .bool(f.hadContent)])
                }),
                "balloons": .array(snapshot.balloons.map { b in
                    let region = snapshot.regions.first { $0.frame.contains(b.centroidWorld) }
                    let pick = DisplayDiagnostics.surfaceIndex(centerPoints: b.centroidPoints, layer: b.layer,
                                                               surfaces: snapshot.surfaces)
                    return .object(["id": .number(Double(b.id)), "shape": .string(b.shape),
                                    "layer": .string(b.layer.rawValue),
                                    "x": .number(b.centroidWorld.x), "y": .number(b.centroidWorld.y),
                                    "pointX": .number(Double(b.centroidPoints.x)),
                                    "pointY": .number(Double(b.centroidPoints.y)),
                                    // null表示质心不在任何允许区域里
                                    "regionID": region.map { IPCValue.number(Double($0.id)) } ?? .null,
                                    "surfaceDisplayID": pick.index.map { IPCValue.number(Double(snapshot.surfaces[$0].displayID)) } ?? .null,
                                    "surfaceFallback": .bool(pick.usedFallback)])
                }),
                "mainDisplayOnly": .bool(snapshot.mainDisplayOnly),
                "multiDisplayMode": .string(snapshot.multiDisplayMode.rawValue),
                "boundaryMode": .string(snapshot.boundaryMode.rawValue),
                "pointsPerMeter": .number(snapshot.pointsPerMeter),
                "displayScale": .number(snapshot.displayScale),
                "expectedDisplayScale": snapshot.expectedDisplayScale.map { IPCValue.number($0) } ?? .null,
                "usedFallbackScale": .bool(snapshot.usedFallbackScale),
                "renderingSuspended": .bool(snapshot.renderingSuspended),
                "world2Authority": snapshot.world2Authority.map(IPCValue.string) ?? .null,
                "world2Failure": snapshot.world2Failure.map(IPCValue.string) ?? .null,
                "trackedWindowCount": .number(Double(snapshot.trackedWindowCount)),
                "registeredShapes": .array(snapshot.registeredShapes.sorted().map { .string($0) })
            ]
            if write, let url = DisplayDiagnostics.write(snapshot, anomalies: anomalies) {
                result["log"] = .string(url.path)
            }
            return result

        case "retreat":
            // 诊断（需求方2026-09-18「退避到窗口后方之后不会自动返回普通层」）：逐只气球打出
            // 层级、退避原因、进入退避的帧、各返回判据当前的量与门限，并写一个文件。
            // 复现时跑一次`balloonctl retreat`，把返回的`log`那个文件发过来即可。
            // 数据来自物理线程算好的`WorldSnapshot.retreatDiagnostics`，不在这条队列上碰世界。
            let writeRetreat = args["write"]?.boolValue ?? true
            let retreatSnapshot = captureRetreatState(reason: "balloonctl retreat")
            var retreatResult: [String: IPCValue] = [
                "report": .string(RetreatDiagnostics.report(retreatSnapshot)),
                "count": .number(Double(retreatSnapshot.balloons.count)),
                "suspicious": .number(Double(RetreatDiagnostics.suspicious(retreatSnapshot).count)),
                "balloons": .array(retreatSnapshot.balloons.map { AppDelegate.retreatIPCValue($0) }),
            ]
            if writeRetreat, let url = RetreatDiagnostics.write(retreatSnapshot) {
                retreatResult["log"] = .string(url.path)
            }
            return retreatResult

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
                    "pinned": .bool(b.isPinned),
                    // 图案叠加（需求1下半，图案批次4，IF-7）：新增字段，旧客户端不认识就忽略，
                    // 与既有字段同一种风格——按值列出，不额外暴露内部下标以外的语义。
                    "hasDecor": .bool(b.decor != BalloonDecor.none),
                    "decorSlots": .array(b.decor.slots.map { .number(Double($0)) }),
                    // Idle sleep (Q65/R22): left out of the physics step until woken.
                    "asleep": .bool(b.isAsleep)
                ])
            }
            return ["balloons": .array(balloons),
                    "paused": .bool(snap?.isPaused ?? false),
                    "count": .number(Double(balloons.count)),
                    "balloonsAsleep": .number(Double((snap?.balloons ?? []).filter(\.isAsleep).count))]

        case "add":
            // Bound work before generating colors, decorations and one command
            // per requested balloon. Core also checks the remaining live slots.
            let count = try IPCAddCount.resolve(args["count"], maximum: settingsStore.settings.maxBalloonCount)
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
            // 出生解析（图案批次5）：`resolveOverlayDecor`要读写`overlayRNG`（`AppDelegate`的一份可变状态，
            // 只在主线程用），而IPC命令跑在自己的队列上（`IPCServer`那条私有`DispatchQueue`）——
            // 不经`onMain`直接从这条队列调用会与主线程（菜单、快捷键都会摸同一份`overlayRNG`）出现
            // 数据竞争。本函数其余分支处理设置变更时也是同一个理由用`DispatchQueue.main.async`，
            // 这里需要结果所以用`onMain`同步等一次，不会死锁（主线程从不反过来等IPC队列）。
            let outcome: (Int, StartupCommandTransfer.SubmissionResult) = onMain {
                let commands: [WorldCommand] = (0..<count).map { _ in
                    let s = shape ?? shapes[Int.random(in: 0..<shapes.count)]
                    let c = color ?? (colors.isEmpty ? .ice : colors[Int.random(in: 0..<colors.count)])
                    return .addBalloon(shape: s, color: c, decor: resolveOverlayDecor(shape: s), count: 1)
                }
                return (commands.count, enqueueWithResult(commands))
            }
            guard outcome.1 == .accepted || outcome.1 == .ignored else {
                throw IPCError("世界尚不可接纳新增气球，请在启动完成后重试")
            }
            return ["added": .number(Double(outcome.0))]

        case "pointer.grab", "pointer.drag":
            let positionInput = command == "pointer.drag"
            guard let phase=args["phase"]?.stringValue else {throw IPCError("Pointer phase missing")}
            let worldCommand:WorldCommand
            if phase == "end" {worldCommand = positionInput ? .dragEnd : .grabEnd}
            else {
                guard let x=args["x"]?.doubleValue,let y=args["y"]?.doubleValue,x.isFinite,y.isFinite else {throw IPCError("Finite world pointer required")}
                let point=Vector2(x:x,y:y)
                if phase == "begin" {
                    let ids=try resolveIDs(args,allowAll:false)
                    guard ids.count==1 else {throw IPCError("One grabbed body required")}
                    worldCommand = positionInput ? .dragBegin(id:ids[0],worldPoint:point) : .grabBegin(id:ids[0],worldPoint:point)
                } else if phase == "move" {worldCommand = positionInput ? .dragMove(worldPoint:point) : .grabMove(worldPoint:point)}
                else {throw IPCError("Unknown pointer phase")}
            }
            let result=enqueueWithResult([worldCommand])
            guard result == .accepted else {throw IPCError("Pointer command not accepted")}
            return ["queued":.bool(true),"phase":.string(phase),"path":.string(positionInput ? "AppDelegate.enqueue -> existing drag WorldCommand position constraint" : "AppDelegate.enqueue -> existing grab WorldCommand; no direct position writes")]

        case "remove":
            let ids = try resolveIDs(args, allowAll: true)
            let submission = try enqueueIPC(ids.map { .removeBalloon(id: $0) })
            // Legacy count field counts requested targets, not completed removals.
            return ["removed": .number(Double(ids.count)), "submission": .string(submission),
                    "applicationConfirmed": .bool(false)]

        case "inflate", "deflate":
            let ids = try resolveIDs(args, allowAll: true)
            let modeName = args["mode"]?.stringValue ?? (command == "inflate" ? "once" : "deflateOnce")
            guard let mode = InflateMode(rawValue: modeName) else { throw IPCError("未知的充放气模式：\(modeName)") }
            let submission = try enqueueIPC(ids.map { .inflate(id: $0, mode: mode, cursor: nil) })
            // Actual application is observed later from the accepted World frame.
            return ["affected": .number(Double(ids.count)), "submission": .string(submission),
                    "applicationConfirmed": .bool(false)]

        case "gas":
            let ids = try resolveIDs(args, allowAll: true)
            guard let name = args["species"]?.stringValue, let species = gasMenuSpecies(name) else {
                throw IPCError("请用species指定当前项目中的气体ID")
            }
            let submission = try enqueueIPC(ids.map { .setGas(id: $0, species: species) })
            return ["affected": .number(Double(ids.count)), "submission": .string(submission),
                    "applicationConfirmed": .bool(false)]

        case "color":
            let generation = appearanceIPCWorldGeneration()
            let ids = try resolveIDs(args, allowAll: true)
            guard let name = args["color"]?.stringValue else { throw IPCError("需要参数color") }
            guard let color = settingsStore.balloonColors.first(where: { $0.key == name }) else {
                throw IPCError("未知的颜色：\(name)")
            }
            let submission = try enqueueIPC(ids.map { .setColor(id: $0, color: color) }, worldGeneration: generation)
            return ["affected": .number(Double(ids.count)), "submission": .string(submission),
                    "applicationConfirmed": .bool(false)]

        case "decor":
            // 图案批次6，IF-8：与`color`同一口径，走`WorldCommand.setDecor`。`--none true`清空图案；
            // 否则要给`--slots`（下标数组，逗号分隔，`balloonctl`已把它解析成JSON数组），
            // `--tints`可省略（各位按0，即固定色/跟随球色时渲染侧本就不看这个下标），`--seed`默认0。
            let generation = appearanceIPCWorldGeneration()
            let ids = try resolveIDs(args, allowAll: true)
            let decor: BalloonDecor
            if args["none"]?.boolValue == true {
                decor = .none
            } else {
                guard case let .array(slotValues)? = args["slots"] else {
                    throw IPCError("需要参数slots（逗号分隔的下标数组）或none:true")
                }
                let slots = slotValues.compactMap { $0.intValue }.map { UInt8(clamping: $0) }
                let tints: [UInt8]
                if case let .array(tintValues)? = args["tints"] {
                    tints = tintValues.compactMap { $0.intValue }.map { UInt8(clamping: $0) }
                } else {
                    tints = Array(repeating: 0, count: slots.count)
                }
                decor = BalloonDecor(slots: slots, tints: tints, seed: UInt32(truncatingIfNeeded: args["seed"]?.intValue ?? 0))
            }
            let submission = try enqueueIPC(ids.map { .setDecor(id: $0, decor: decor) }, worldGeneration: generation)
            return ["affected": .number(Double(ids.count)), "submission": .string(submission),
                    "applicationConfirmed": .bool(false)]

        case "autoinflate":
            let ids = try resolveIDs(args, allowAll: true)
            let on = args["on"]?.boolValue ?? true
            let submission = try enqueueIPC(ids.map { .autoInflate(id: $0, on: on) })
            return ["affected": .number(Double(ids.count)), "submission": .string(submission),
                    "applicationConfirmed": .bool(false)]

        case "nozzle":
            let ids = try resolveIDs(args, allowAll: true)
            let tie = args["tie"]?.boolValue ?? false
            let submission = try enqueueIPC(ids.map { tie ? .tieNozzle(id: $0) : .openNozzle(id: $0) })
            return ["affected": .number(Double(ids.count)), "submission": .string(submission),
                    "applicationConfirmed": .bool(false)]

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
            let outcome: Result<Void, Error> = onMain {
                Result {
                    var data = try JSONEncoder().encode(self.settingsStore.settings)
                    var object = try JSONDecoder().decode([String: IPCValue].self, from: data)
                    guard object[key] != nil else { throw IPCError("没有这个设置项：" + key) }
                    object[key] = value
                    data = try JSONEncoder().encode(object)
                    let updated = try JSONDecoder().decode(AppSettings.self, from: data)
                    try self.settingsStore.updateAdmitted { $0 = updated }
                }
            }
            do { try outcome.get() }
            catch { throw IPCError("设置更新被拒绝：" + String(describing: error)) }
            return ["set": .string(key)]

        case "settings.open":
            onMain { self.openSettings() }
            // Compatibility acknowledgement: handler returned, not visibility proof.
            return ["opened": .bool(true), "handlerCompleted": .bool(true)]

        case "settings.reset":
            let outcome: Result<Void, Error> = onMain {
                Result { try self.settingsStore.resetToDefaultsAdmitted() }
            }
            do { try outcome.get() }
            catch { throw IPCError("设置重置被拒绝：" + String(describing:error)) }
            return ["reset": .bool(true)]

        case "metrics":
            let snap = currentSnapshot()
            let world2 = world2DiagnosticState()
            let power = onMain { self.currentPowerPingFields() }
            let cadence = onMain { self.currentFrameCadenceDiagnostics() }
            let cadenceValue = try JSONDecoder().decode(IPCValue.self, from: JSONEncoder().encode(cadence))
            return ["frameCadence": cadenceValue,
                    "balloons": .number(Double(snap?.balloons.count ?? 0)),
                    // Idle sleep (Q65/R22): how many are asleep, and which.
                    "balloonsAsleep": .number(Double((snap?.balloons ?? []).filter(\.isAsleep).count)),
                    "asleepBalloonIDs": .array((snap?.balloons ?? []).filter(\.isAsleep).map { .number(Double($0.id)) }),
                    "cpuPercent": .number(performanceCPUPercent),
                    "gpuPercent": .number(performanceGPUPercent),
                    "physicsStepMilliseconds": .number((snap?.stepDuration ?? 0) * 1000),
                    "world2Authority": .string(world2.authority),
                    "world2IsolatedPreview": .bool(world2.isolatedPreview),
                    "world2IslandParallelism": world2.islandParallelism.map { IPCValue.number(Double($0)) } ?? .null,
                    "world2CohortAssemblyParallelism": world2.cohortAssemblyParallelism.map(IPCValue.bool) ?? .null,
                    "world2SparseBaseValuesBuffered": world2.sparseBaseValuesBuffered.map(IPCValue.bool) ?? .null,
                    "world2Failure": world2.failure.map(IPCValue.string) ?? .null,
                    "powerLevel": .string(power.level),
                    "powerExplanation": .string(power.explanation),
                    "slowDownFactor": .number(Double(power.slowDownFactor)),
                    "frameStatistics": power.frameStatistics.map(IPCValue.string) ?? .null,
                    "displayLinkPaused": .bool(power.displayLinkPaused)]

        case "quit":
            DispatchQueue.main.async { NSApplication.shared.terminate(nil) }
            return ["quitting": .bool(true)]

        default:
            throw IPCError("未知命令：\(command)。可用命令见`balloonctl help`")
        }
    }

    /// 抓一份退避状态（`balloonctl retreat`与将来的自动落盘走同一条路径）。
    /// 全部取自物理线程已经算好的`WorldSnapshot.retreatDiagnostics`，这条队列不碰世界。
    func captureRetreatState(reason: String) -> RetreatDiagnostics.Snapshot {
        let snapshot = currentCommandTargetSnapshot()
        lock.lock()
        let trackedWindows = latestObstacles.windows.count
        lock.unlock()
        let physics = settingsStore.physicsSettings
        return RetreatDiagnostics.Snapshot(
            reason: reason, appVersion: appVersion, buildRevision: buildRevision,
            tick: snapshot?.tick ?? -1, simTime: snapshot?.simTime ?? 0,
            isPaused: snapshot?.isPaused ?? false, trackedWindowCount: trackedWindows,
            retreatBehindEnabled: physics.retreatBehindEnabled,
            retreatFrontEnabled: physics.retreatFrontEnabled,
            retreatCoverageThreshold: physics.retreatCoverageThreshold,
            retreatCoverageHysteresis: physics.retreatCoverageHysteresis,
            squeezeThreshold: physics.squeezeThreshold,
            areaDeficitThreshold: physics.areaDeficitThreshold,
            balloons: snapshot?.retreatDiagnostics ?? [])
    }

    /// 一只气球的退避诊断转成IPC值。**拆成独立函数**：写成一整个字面量时
    /// 类型检查器在这条表达式上超时（"unable to type-check this expression in reasonable time"）。
    static func retreatIPCValue(_ b: RetreatDiagnostic) -> IPCValue {
        var o: [String: IPCValue] = [:]
        o["id"] = .number(Double(b.id))
        o["shape"] = .string(b.shape.rawValue)
        o["layer"] = .string(b.layer.rawValue)
        o["layerIsExplicit"] = .bool(b.layerIsExplicit)
        o["pinned"] = .bool(b.isPinned)
        o["retreated"] = .bool(b.isRetreated)
        o["reason"] = .string(b.reason)
        o["enteredTick"] = .number(Double(b.enteredTick))
        o["retreatedSeconds"] = .number(b.retreatedSeconds)
        o["blockerIDs"] = .array(b.blockerIDs.map { IPCValue.number(Double($0)) })
        o["blockersStillTracked"] = .array(b.blockersStillTracked.map { IPCValue.number(Double($0)) })
        o["coverage"] = .number(b.coverage)
        o["coverageReleaseBelow"] = .number(b.coverageReleaseBelow)
        o["allWindowOverlap"] = .number(b.allWindowOverlap)
        o["allWindowOverlapLimit"] = .number(b.allWindowOverlapLimit)
        o["blockerOverlap"] = .number(b.blockerOverlap)
        o["blockerOverlapLimit"] = .number(b.blockerOverlapLimit)
        o["crowding"] = b.crowding.isFinite ? .number(b.crowding) : .string(String(b.crowding))
        o["crowdingReleaseBelow"] = .number(b.crowdingReleaseBelow)
        o["areaDeficit"] = .number(b.areaDeficit)
        o["worstSqueeze"] = .number(b.worstSqueeze)
        o["speedLimitRemaining"] = .number(b.speedLimitRemaining)
        o["normalLayerEntryRemaining"] = .number(b.normalLayerEntryRemaining)
        o["releaseSatisfied"] = .bool(b.releaseSatisfied)
        o["verdict"] = .string(b.verdict)
        return .object(o)
    }

    /// 同步回主线程取值。`NSScreen`、`NSWindow`与`CAMetalLayer`都只能在主线程读，而IPC跑在自己的队列上。
    /// 主线程从不反过来等IPC队列，所以这里`sync`不会死锁。
    private func onMain<T>(_ body: () -> T) -> T {
        Thread.isMainThread ? body() : DispatchQueue.main.sync(execute: body)
    }

    /// 解析目标气球：`id`单个、`ids`多个、`all`为全部、`selected`为当前选中。
    private func resolveIDs(_ args: [String: IPCValue], allowAll: Bool) throws -> [BalloonID] {
        let snap = currentCommandTargetSnapshot()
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
        "ping", "help", "statusbar", "windows", "displays", "retreat", "list", "metrics",
        "add", "remove", "inflate", "deflate", "gas", "color", "decor", "autoinflate", "nozzle",
        "pause", "resume", "settings.get", "settings.set", "settings.open", "settings.reset", "quit"
    ]
}
