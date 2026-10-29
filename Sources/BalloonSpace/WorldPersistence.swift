import Foundation
import BalloonCore
import BalloonWorld2

/// 世界快照的持久化（架构4.3）：气球数、类型、颜色、气量、位置、连接在退出、中止和每60秒写一次。
/// 「启动时重置气球数量」未勾选时从这里恢复。
/// 存的是「相对标准状态的气量比例」而不是摩尔数，换了资产版本或尺寸倍率后仍然可用。
final class WorldPersistence {
    static let shared = WorldPersistence()

    struct SavedBalloon: Codable {
        struct GasComponent: Codable, Equatable {
            var speciesID: String
            var moleFraction: Double
        }
        var shape: String
        var color: BalloonColor
        var x: Double
        var y: Double
        /// 总气量相对标准状态的比例。
        var fill: Double
        var species: GasSpecies
        var tied: Bool
        var autoInflating: Bool
        var layer: String
        /// 图案叠加选择（需求1下半，图案批次4，IF-7）。
        ///
        /// **`Optional`而不是手写容缺`init(from:)`**：`SavedBalloon`本身靠合成的`Codable`，
        /// Swift为`Optional`属性生成的解码固定走`decodeIfPresent`——老存档没有这个键时解出`nil`，
        /// 不会像非`Optional`必填字段那样让`decodeIfPresent<SavedBalloon>`因为嵌套抛错而勾连到
        /// 整个`SavedWorld`（`connections`同一个文件里的`indexB: Int?`就是这个原理）。
        /// `BalloonDecor`自己也有容缺`init(from:)`：万一将来它加了字段，旧`decor`块也不会解不出来。
        var decor: BalloonDecor? = nil
        /// `layer`是**用户在右键菜单里显式选的**，还是退避退出来的（需求方2026-09-18 的优先缺陷）。
        ///
        /// 不存这一位时，恢复出来的`.behind`气球在世界里没有任何退避状态，
        /// `PhysicsWorld.endFrame`那一整段返回判定的入口是`retreat.isRetreated`，于是一条都不进——
        /// 它被当成「用户手动摆的层级」永远留在窗口后面（需求方原话「重启就在后面」）。
        ///
        /// **`Optional`的理由与`decor`同**：合成的`Codable`对`Optional`属性走`decodeIfPresent`，
        /// 老存档没有这个键时解出`nil`，不会把整份`SavedWorld`带崩。
        /// **`nil`按「退避层级」处理**（即恢复后可归还）：需求方从来没有手动把球放到后层过，
        /// 而把老存档一律当成「显式」正是这条缺陷本身。代价是：真在旧版本里手动摆过层级的用户，
        /// 升级后那一摆会在窗口让开时归还一次，之后再摆就存得下了。
        var layerIsExplicit: Bool? = nil
        /// 逐球「禁用退避」（需求方2026-09-18菜单变更第2项，IF-9）。
        /// 与`decor`同一条容缺理由：`Optional`让合成的`Codable`走`decodeIfPresent`，
        /// 老存档没有这个键时解出`nil`（＝没禁用），不会因为缺键把整只气球甚至整份存档拖垮。
        var retreatDisabled: Bool? = nil
        /// Q71：nil表示采用出生默认值，老存档缺键时也按默认值恢复。
        var neckSoftnessOverride: Double? = nil
        /// Q71：出生时继承的形状默认值。旧存档缺键时采用当前形状默认值。
        var neckSoftnessDefault: Double? = nil
        /// Q73：当前有效线性尺寸倍率。旧存档缺键时按当前形状设置出生。
        var sizeScale: Double? = nil
        /// Q73：已出生气球的单球滑块值，旧存档缺键按1倍。
        var sizeMultiplier: Double? = nil
        /// 2.x逐物种摩尔分数。旧存档缺键时由`species`恢复成单一气体。
        var gasComposition: [GasComponent]? = nil
        /// 自动充气在开启时捕获的气体种类，与后来切换的`nextGasSpeciesID`分开。
        var autoInflateSpeciesID: String? = nil
        /// 2.x removal in progress; old archives restore as an active balloon.
        var isRemoving: Bool? = nil
        var ordinaryGasArchive: Ordinary1xGasArchive? = nil
        var ordinaryMaterialArchive: OrdinaryMaterialArchive? = nil
        var ordinaryFluidArchive: Ordinary1xFluidArchive? = nil
        /// Version 3 only: canonical tagged UTF-8 JSON retained as opaque bytes.
        /// Codable's base64 field preserves bytes until the strict Core decoder;
        /// nil is omitted, leaving every legacy record's encoding unchanged.
        var selectedDryColdPayloadJSON: Data? = nil
    }

    struct SavedConnection: Codable {
        var kind: String
        /// 两端在`balloons`数组里的下标（ID每次启动都会变，不能存ID）。
        var indexA: Int
        var indexB: Int?
        /// 共享气嘴可能连接两只以上气球。老存档没有该字段时仍按`indexA/indexB`恢复。
        var memberIndices: [Int]? = nil
        /// 窗口连接只在恢复时仍能找到同一个真实窗口才重建。
        var windowID: Int? = nil
        /// 锚点相对窗口左下角的偏移。用可选字段兼容既有存档。
        var windowLocalX: Double? = nil
        var windowLocalY: Double? = nil
        /// New connections retain a fixed edge and ratio; missing fields keep the old absolute offset semantics.
        var windowEdge: WindowEdge? = nil
        var windowEdgeT: Double? = nil
    }

    struct SavedWorld: Codable {
        var version = 1
        var savedAt: Date
        var balloons: [SavedBalloon]
        var connections: [SavedConnection]
        /// 2.x手动充气后续选择；旧存档没有时按空气。
        var nextGasSpeciesID: String? = nil
        /// Only custom assets used by this world; omitted in old/built-in archives.
        var customAssetReferences: [String: CustomShapeWorldAssetReference]? = nil
    }

    enum World2ArchiveError: Error, CustomStringConvertible {
        case unsupported(String)

        var description: String {
            if case let .unsupported(reason) = self { return "2.x archive unsupported: \(reason)" }
            return "2.x archive unsupported"
        }
    }

    private let fileURL: URL
    private let queue = DispatchQueue(label: "dev.kion.balloonspace.worldstate")

    init(directory: URL? = nil) {
        #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
        guard directory == nil else { NC7StableCheckpoint.failClosed("A daily store cannot redirect its root") }
        fileURL = NC7StableCheckpoint.rootURL.appendingPathComponent("world.json")
        #else
        let base = directory ?? FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent(NC7OrdinaryAppCandidate.applicationSupportName, isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        fileURL = base.appendingPathComponent("world.json")
        #endif
    }

    func load() -> SavedWorld? {
        #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
        do { return try NC7StableCheckpoint.readWorld() }
        catch { NC7StableCheckpoint.failClosed(error) }
        #else
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        return try? JSONDecoder().decode(SavedWorld.self, from: data)
        #endif
    }

    /// Wait for this instance's already submitted serial writes, without a timing guess.
    /// Call before reopening the store through a different instance.
    func waitForPendingWrites() { queue.sync {} }

    /// 从世界快照提取要保存的内容。
    func save(_ snapshot: WorldSnapshot, windows: [WindowObstacle] = []) {
        let world = WorldPersistence.saved(from: snapshot, windows: windows)
        write(world)
    }

    /// The App physics thread captured this complete 2.x archive alongside its displayed snapshot.
    func save(_ archive: SavedWorld) {
        write(archive)
    }

    /// 2.x场景的独立保存入口，供离屏验证；App实验权威入口使用同一物理帧捕获的存档值。
    func save(_ scene: World2FixedScene) throws {
        try write(WorldPersistence.saved(from: scene))
    }

    #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
    /// Explicit App boundary; never executes failClosed or selects SettingsStore.
    func saveOrdinary(_ archive: SavedWorld, settings: AppSettings,
                      epoch: UUID?, publication: UInt64) -> OrdinaryPersistenceOutcome<Void> {
        NC7StableCheckpoint.saveWorldOutcome(archive, settings: settings,
            epoch: epoch, publication: publication)
    }
    #endif

    private func write(_ world: SavedWorld) {
        #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
        do { try NC7StableCheckpoint.saveWorld(world, settings: SettingsStore.shared.settings) }
        catch { NC7StableCheckpoint.failClosed(error) }
        #else
        let url = fileURL
        queue.async {
            guard let data = try? JSONEncoder().encode(world) else { return }
            try? data.write(to: url, options: .atomic)
        }
        #endif
    }

    /// 快照到存档结构的纯换算（原来是`save(_:)`的前半段）。
    ///
    /// 抽出来是给屏幕重配用的（轨八）：重配后要「保持气球、只把位置映射到新布局」，
    /// 走的就是「快照→存档结构→映射位置→`restoreCommands`」这条路——与启动时从存档恢复
    /// **完全同一条代码路径**，不另写一份出生逻辑，形状/颜色/气量/气体/打结/自动充气/层级/
    /// 图案/显式层级/禁用退避这九项因此逐字段跟着走。
    static func saved(from snapshot: WorldSnapshot, windows: [WindowObstacle] = []) -> SavedWorld {
        var index: [BalloonID: Int] = [:]
        var balloons: [SavedBalloon] = []
        for b in snapshot.balloons {
            index[b.id] = balloons.count
            balloons.append(SavedBalloon(shape: b.shape.rawValue, color: b.color,
                                         x: Double(b.centroid.x), y: Double(b.centroid.y),
                                         fill: b.fillRatio, species: b.dominantSpecies,
                                         tied: b.nozzle.isTied, autoInflating: b.isAutoInflating,
                                         layer: b.layer.rawValue, decor: b.decor,
                                         layerIsExplicit: b.layerIsExplicit,
                                         retreatDisabled: b.retreatDisabled,
                                         neckSoftnessOverride: b.neckSoftnessOverride,
                                         neckSoftnessDefault: b.neckSoftnessDefault,
                                         sizeScale: b.sizeScale,
                                         sizeMultiplier: b.sizeMultiplier))
            #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
            balloons[balloons.count - 1].ordinaryGasArchive = b.ordinaryGasArchive
            balloons[balloons.count - 1].ordinaryMaterialArchive = b.ordinaryMaterialArchive
            balloons[balloons.count - 1].ordinaryFluidArchive = b.ordinaryFluidArchive
            balloons[balloons.count - 1].autoInflateSpeciesID = b.ordinaryFluidArchive?.autoInflateSpeciesID ?? b.ordinaryGasArchive?.autoInflateSpeciesID
            #endif
        }
        var connections: [SavedConnection] = snapshot.connections.compactMap { c in
            guard let a = index[c.balloonA] else { return nil }
            switch c.kind {
            case .rubberBandBalloon:
                guard let other = c.balloonB, let b = index[other] else { return nil }
                return SavedConnection(kind: c.kind.rawValue, indexA: a, indexB: b)
            case .rubberBandWindow:
                guard let windowID = c.windowID else { return nil }
                if let anchor = c.windowEdgeAnchor {
                    guard anchor.isValid else { return nil }
                    return SavedConnection(kind: c.kind.rawValue, indexA: a, indexB: nil,
                                           windowID: windowID, windowEdge: anchor.edge, windowEdgeT: anchor.t)
                }
                guard let window = windows.first(where: { $0.id == windowID }) else { return nil }
                return SavedConnection(kind: c.kind.rawValue, indexA: a, indexB: nil,
                                       windowID: windowID,
                                       windowLocalX: Double(c.endpointB.x) - window.frame.x,
                                       windowLocalY: Double(c.endpointB.y) - window.frame.y)
            }
        }
        for node in snapshot.sharedNozzleNodes {
            let members = node.members.compactMap { index[$0] }
            guard members.count > 1 else { continue }
            connections.append(SavedConnection(kind: "sharedNozzle", indexA: members[0],
                                               indexB: members[1], memberIndices: members))
        }
        #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
        return SavedWorld(version: snapshot.ordinaryFluidStartupState == .notSelected ? 1 : 2, savedAt: Date(), balloons: balloons, connections: connections,
            nextGasSpeciesID: snapshot.ordinaryNextGasSpeciesID)
        #else
        return SavedWorld(savedAt: Date(), balloons: balloons, connections: connections)
        #endif
    }

    /// A separate 2.x source path. Daily 1.x records use their own region/species inventory.
    /// This does not write the file while the 1.x App world remains authoritative.
    static func saved(from scene: World2FixedScene) throws -> SavedWorld {
        let frame = scene.snapshot()
        let rendered = try scene.renderSnapshotBalloons()
        let links = try scene.renderSnapshotConnections()
        return try saved(frame: frame, rendered: rendered, connections: links.connections,
                         sharedNozzleNodes: links.sharedNozzleNodes)
    }

    /// Reuses the product readback of the same committed frame instead of regenerating its geometry.
    static func saved(frame: World2FixedScene.Frame, snapshot: WorldSnapshot) throws -> SavedWorld {
        try saved(frame: frame, rendered: snapshot.balloons, connections: snapshot.connections,
                  sharedNozzleNodes: snapshot.sharedNozzleNodes)
    }

    private static func saved(frame: World2FixedScene.Frame, rendered: [BalloonSnapshot],
                              connections renderedConnections: [ConnectionSnapshot], sharedNozzleNodes: [SharedNozzleNodeSnapshot]) throws -> SavedWorld {
        guard frame.bodies.count == rendered.count else { throw World2ArchiveError.unsupported("body/readback count mismatch") }
        let indices = Dictionary(uniqueKeysWithValues: frame.bodies.enumerated().map { ($0.element.id, $0.offset) })
        var balloons: [SavedBalloon] = []
        for (body, image) in zip(frame.bodies, rendered) {
            guard body.id == image.id, body.totalMoles > 0,
                  image.neckSoftnessOverride.map({ $0.isFinite && (0...100).contains($0) }) ?? true,
                  image.neckSoftnessDefault.isFinite, (0...100).contains(image.neckSoftnessDefault),
                  body.gasComposition.allSatisfy({ $0.moles.isFinite && $0.moles >= 0 }) else {
                throw World2ArchiveError.unsupported("body has invalid gas or stored neck preferences")
            }
            let components = body.gasComposition.map {
                SavedBalloon.GasComponent(speciesID: $0.speciesID, moleFraction: $0.moles / body.totalMoles)
            }
            guard !components.isEmpty else { throw World2ArchiveError.unsupported("empty gas mixture") }
            balloons.append(SavedBalloon(shape: body.shape.rawValue, color: body.color,
                                         x: Double(image.centroid.x), y: Double(image.centroid.y),
                                         fill: image.fillRatio, species: image.dominantSpecies,
                                         tied: body.isNozzleTied, autoInflating: body.isAutoInflating,
                                         layer: body.layer.rawValue, decor: body.decor,
                                         layerIsExplicit: body.layerIsExplicit,
                                         retreatDisabled: image.retreatDisabled,
                                         neckSoftnessOverride: image.neckSoftnessOverride,
                                         neckSoftnessDefault: image.neckSoftnessDefault,
                                         sizeScale: body.sizeScale, sizeMultiplier: body.sizeMultiplier,
                                         gasComposition: components,
                                         autoInflateSpeciesID: body.autoInflateSpeciesID,
                                         isRemoving: body.isRemoving))
        }
        var connections: [SavedConnection] = []
        for link in renderedConnections {
            guard let a = indices[link.balloonA] else { throw World2ArchiveError.unsupported("connection source is missing") }
            switch link.kind {
            case .rubberBandBalloon:
                guard let id = link.balloonB, let b = indices[id] else {
                    throw World2ArchiveError.unsupported("connection target is missing")
                }
                connections.append(SavedConnection(kind: link.kind.rawValue, indexA: a, indexB: b))
            case .rubberBandWindow:
                guard let id = link.windowID else {
                    throw World2ArchiveError.unsupported("connection window identity is missing")
                }
                if let anchor = link.windowEdgeAnchor {
                    guard anchor.isValid else { throw World2ArchiveError.unsupported("invalid window edge anchor") }
                    connections.append(SavedConnection(kind: link.kind.rawValue, indexA: a, indexB: nil,
                                                       windowID: id, windowEdge: anchor.edge, windowEdgeT: anchor.t))
                    continue
                }
                guard let window = frame.windows.first(where: { $0.id == id }) else {
                    throw World2ArchiveError.unsupported("connection window is missing")
                }
                connections.append(SavedConnection(kind: link.kind.rawValue, indexA: a, indexB: nil,
                                                   windowID: id,
                                                   windowLocalX: Double(link.endpointB.x) - window.frame.x,
                                                   windowLocalY: Double(link.endpointB.y) - window.frame.y))
            }
        }
        for node in sharedNozzleNodes {
            let members = try node.members.map { id -> Int in
                guard let index = indices[id] else { throw World2ArchiveError.unsupported("shared nozzle member is missing") }
                return index
            }
            guard members.count >= 2 else { throw World2ArchiveError.unsupported("shared nozzle has too few members") }
            connections.append(SavedConnection(kind: "sharedNozzle", indexA: members[0], indexB: members[1],
                                               memberIndices: members))
        }
        return SavedWorld(version: 2, savedAt: Date(), balloons: balloons,
                          connections: connections, nextGasSpeciesID: frame.nextGasSpeciesID)
    }

    /// Old single-gas archives enter the 2.x gas-only scene; unsupported connections and Q71 overrides fail clearly.
    /// A non-explicit retreat layer is restored with the spawned-behind return path, as in the 1.x archive path.
    static func restoredWorld2Scene(from saved: SavedWorld, assets: [BalloonMeshAsset],
                                    settings: PhysicsSettings, obstacles: ObstacleSnapshot = .empty,
                                    connectionTuning: World2FixedScene.ConnectionTuning? = nil,
                                    automaticSeedDeferralEnabled: Bool = false,
                                    islandParallelism: Int = 1, cohortAssemblyParallelism: Bool = false,
                                    sparseBaseValuesBuffered: Bool = false) throws -> World2FixedScene {
        guard saved.version != 3,
              saved.balloons.allSatisfy({ $0.selectedDryColdPayloadJSON == nil
                  && $0.ordinaryMaterialArchive == nil && $0.ordinaryFluidArchive == nil }) else {
            throw World2ArchiveError.unsupported("ordinary material archive is not a World2 recipe")
        }
        guard saved.connections.isEmpty || connectionTuning != nil else {
            throw World2ArchiveError.unsupported("connection restoration needs explicit G parameters")
        }
        guard saved.balloons.count <= settings.maxBalloonCount else {
            throw World2ArchiveError.unsupported("archive exceeds the configured body count")
        }
        var bodies: [World2FixedScene.InitialBody] = []
        for (ordinal, balloon) in saved.balloons.enumerated() {
            guard let shape = BalloonShape(rawValue: balloon.shape),
                  let asset = assets.first(where: { $0.shape == shape.rawValue }),
                  let layer = BalloonLayer(rawValue: balloon.layer),
                  balloon.x.isFinite, balloon.y.isFinite, balloon.fill.isFinite, balloon.fill > 0,
                  balloon.neckSoftnessOverride.map({ $0.isFinite && (0...100).contains($0) }) ?? true,
                  balloon.neckSoftnessDefault.map({ $0.isFinite && (0...100).contains($0) }) ?? true else {
                throw World2ArchiveError.unsupported("body \(ordinal) has missing asset, invalid state or stored neck preferences")
            }
            let multiplier = balloon.sizeMultiplier ?? 1
            let effectiveScale = balloon.sizeScale ?? settings.sizeScale(for: shape.rawValue)
            let legacySpeciesID: String
            if GasSpecies.isRegistered(balloon.species.rawValue)
                || settings.customGases.contains(where: { $0.id == balloon.species.rawValue }) {
                legacySpeciesID = balloon.species.rawValue
            } else {
                NSLog("BalloonSpace: 存档里的气体「%@」这次启动没有注册，按空气恢复", balloon.species.rawValue)
                legacySpeciesID = GasSpecies.air.rawValue
            }
            let components = (balloon.gasComposition
                ?? [SavedBalloon.GasComponent(speciesID: legacySpeciesID, moleFraction: 1)])
                .map { World2FixedScene.InitialBody.RestoredGas.Component(speciesID: $0.speciesID,
                                                                           moleFraction: $0.moleFraction) }
            let gas = World2FixedScene.InitialBody.RestoredGas(
                fillRatio: balloon.fill, components: components,
                tied: balloon.tied, autoInflating: balloon.autoInflating,
                autoInflateSpeciesID: balloon.autoInflateSpeciesID ?? legacySpeciesID,
                birthScale: effectiveScale / multiplier, sizeMultiplier: multiplier)
            let safePos = Vector2(x: balloon.x, y: balloon.y)
            bodies.append(.init(id: ordinal + 1, asset: asset, layer: layer,
                                color: balloon.color, decor: balloon.decor ?? .none,
                                layerIsExplicit: balloon.layerIsExplicit ?? false,
                                restoredGas: gas, restoredCentroid: safePos,
                                retreatDisabled: balloon.retreatDisabled ?? false,
                                isRemoving: balloon.isRemoving ?? false,
                                neckSoftnessOverride: balloon.neckSoftnessOverride,
                                neckSoftnessDefault: balloon.neckSoftnessDefault))
        }
        guard let nextGas = GasSpecies(rawValue: saved.nextGasSpeciesID ?? "air") else {
            throw World2ArchiveError.unsupported("next gas is not registered")
        }
        let scene = try World2FixedScene(bodies: bodies, settings: settings, obstacles: obstacles,
                                        assets: assets, nextGas: nextGas, connectionTuning: connectionTuning,
                                        automaticSeedDeferralEnabled: automaticSeedDeferralEnabled,
                                        islandParallelism: islandParallelism, cohortAssemblyParallelism: cohortAssemblyParallelism,
                                        sparseBaseValuesBuffered: sparseBaseValuesBuffered)
        if !saved.connections.isEmpty {
            let ids = bodies.map(\.id)
            let commands = connectionCommands(from: saved, ids: ids, windows: obstacles.windows)
            let expected = saved.connections.filter { link in
                link.kind != ConnectionSnapshot.Kind.rubberBandWindow.rawValue
                    || (link.windowID.map { id in obstacles.windows.contains(where: { $0.id == id }) } ?? false)
            }.count
            guard commands.count == expected else {
                throw World2ArchiveError.unsupported("archive contains an invalid connection")
            }
            _ = try scene.step(realElapsed: 0, commands: commands)
        }
        return scene
    }

    /// 屏幕重配后把整份存档的气球位置从旧主屏区域映射到新主屏区域（轨八）。
    ///
    /// 只动 `x`/`y` 两个字段，其余原样带过去——「合理、可靠地把断开前的气球位置与状态映射到
    /// 新布局」里的「状态」就是靠这一点保住的。映射规则本身在 `DisplayManager.remap`。
    static func remapped(_ saved: SavedWorld, from old: BoardRect, to new: BoardRect,
                         margin: Double) -> SavedWorld {
        var out = saved
        out.balloons = saved.balloons.map { b in
            var copy = b
            let p = DisplayManager.remap(point: Vector2(x: b.x, y: b.y), from: old, to: new, margin: margin)
            copy.x = p.x
            copy.y = p.y
            return copy
        }
        return out
    }

    enum LegacyRestoreRouteError: Error { case selectedArchiveRequiresReplacement }
    /// Pure route admission, available in all reader profiles and testable
    /// without the compatibility wrapper's fail-closed process boundary.
    static func requireLegacyRestoreRoute(_ saved: SavedWorld) throws {
        guard saved.version != 3, saved.balloons.allSatisfy({ $0.selectedDryColdPayloadJSON == nil }) else {
            throw LegacyRestoreRouteError.selectedArchiveRequiresReplacement
        }
    }

    /// 恢复命令。形状在本次启动没有资产、或颜色已从配置里删掉时，退回可用的第一项而不是丢弃这只气球。
    static func restoreCommands(from saved: SavedWorld, available: [BalloonShape],
                                colors: [BalloonColor], limit: Int) -> [WorldCommand] {
        do {
            return try restoreCommandsForCustomAssets(from: saved, available: available,
                colors: colors, limit: limit, references: [:])
        } catch {
            // Legacy callers cannot silently reuse a custom UUID with different
            // contents. The custom consumer uses the throwing entry below.
            NSLog("BalloonSpace restore blocked: %@", String(describing: error))
            return []
        }
    }

    static func savedForCustomCapture(from snapshot: WorldSnapshot, windows: [WindowObstacle] = [],
                                     references: [String: CustomShapeWorldAssetReference]) throws -> SavedWorld {
        let references = try CustomShapeWorldReferences.capture(shapeIDs: snapshot.balloons.map { $0.shape.rawValue }, loaded: references)
        var archive = saved(from: snapshot, windows: windows)
        archive.customAssetReferences = references
        return archive
    }

    static func restoreCommandsForCustomAssets(from saved: SavedWorld, available: [BalloonShape],
                                               colors: [BalloonColor], limit: Int,
                                               references: [String: CustomShapeWorldAssetReference]) throws -> [WorldCommand] {
        try CustomShapeWorldReferences.validate(shapeIDs: saved.balloons.map { $0.shape },
            saved: saved.customAssetReferences, loaded: references)
        // This guard is intentionally outside every profile conditional. An
        // unsupported reader must stop before conversion/destructive replacement.
        do { try requireLegacyRestoreRoute(saved) }
        catch {
            #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
            NC7StableCheckpoint.failClosed(error)
            #else
            fputs("BalloonSpace restore blocked: selected archive requires an admitted replacement World\n", stderr)
            exit(EXIT_FAILURE)
            #endif
        }
        #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
        do {
            try NC7StableValidation.world(saved)
            try NC7StableCheckpoint.registry()
            try NC7StableValidation.demand(saved.balloons.count <= limit
                && saved.balloons.allSatisfy { b in available.contains { $0.rawValue == b.shape } },
                "Restore catalog/count mismatch; no fallback or truncation")
        } catch { NC7StableCheckpoint.failClosed(error) }
        #endif
        guard !available.isEmpty else { return [] }
        var out: [WorldCommand] = []
        for b in saved.balloons.prefix(max(limit, 0)) {
            #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
            guard let shape = BalloonShape(rawValue: b.shape) else {
                NC7StableCheckpoint.failClosed("Admitted shape disappeared during restore")
            }
            let color = b.color
            #else
            // Keep authored identity even when its asset is absent; Core rejects missing
            // custom registration instead of restoring a different built-in geometry.
            let shape = BalloonShape(rawValue: b.shape).flatMap { $0.isCustom || available.contains($0) ? $0 : nil } ?? available[0]
            let color = colors.first { $0.key == b.color.key } ?? b.color
            #endif
            let layer = BalloonLayer(rawValue: b.layer) ?? .normal
            // 气体名容缺（IF-5）：存档里可能是用户后来删掉的自定义气体，退回空气而不是丢掉这只气球。
            // `GasSpecies`的解码是不校验注册表的，正是为了在这里还能把原来的名字打进日志。
            var species = b.species
            if !GasSpecies.isRegistered(species.rawValue) {
                NSLog("BalloonSpace: 存档里的气体「%@」这次启动没有注册，按空气恢复", species.rawValue)
                species = .air
            }
            out.append(.restoreBalloon(shape: shape, color: color,
                                       position: Vector2(x: b.x, y: b.y), fill: b.fill,
                                       species: species, tied: b.tied,
                                       autoInflating: b.autoInflating, layer: layer,
                                       // 原样使用存档里的选择，不重新解析（方案§5.4末段：
                                       // 「重启后图案与颜色一字不变」全部的机制就在这一行）
                                       decor: b.decor ?? .none,
                                       // 缺字段（老存档）按「退避层级」处理，理由见`SavedBalloon.layerIsExplicit`
                                       layerIsExplicit: b.layerIsExplicit ?? false,
                                       // IF-9 同上：缺键＝没禁用，旧存档恢复出来的行为逐位不变
                                       retreatDisabled: b.retreatDisabled ?? false,
                                       neckSoftnessOverride: b.neckSoftnessOverride,
                                       neckSoftnessDefault: b.neckSoftnessDefault,
                                       sizeScale: b.sizeScale,
                                       sizeMultiplier: b.sizeMultiplier,
                                       ordinaryGasArchive: b.ordinaryGasArchive,
                                       ordinaryMaterialArchive: b.ordinaryMaterialArchive, ordinaryFluidArchive: b.ordinaryFluidArchive))
        }
        return out
    }

    #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
    static func savedForOrdinaryCapture(from snapshot: WorldSnapshot, windows: [WindowObstacle] = [],
                                       allowPending: Bool = false) throws -> SavedWorld {
        if SelectedDryAppBridge.hasSelectedState(snapshot) {
            return try SelectedDryAppBridge.capture(snapshot, windows: windows)
        }
        let selected = snapshot.ordinaryFluidStartupState != .notSelected
        guard snapshot.ordinaryFluidCaptureFailure == nil else {
            throw NC7StorageFailure(operation: "fluid-capture", reason: "Exact fluid capture failed; no gas fallback")
        }
        if selected {
            guard (allowPending || snapshot.ordinaryFluidStartupState == .completed),
                  snapshot.balloons.allSatisfy({ $0.ordinaryFluidArchive != nil && $0.ordinaryGasArchive == nil }) else {
                throw NC7StorageFailure(operation: "fluid-capture", reason: "Incomplete fluid startup or body coverage")
            }
        }
        var archive = saved(from: snapshot, windows: windows)
        archive.version = selected ? 2 : 1
        return archive
    }
    #endif

    /// Apply the same startup shape/color/count policy to both the archive and the command stream.
    /// Prefix truncation keeps surviving indices stable; shared nodes retain their surviving members.
    static func startupArchive(from saved: SavedWorld, available: [BalloonShape], colors: [BalloonColor], limit: Int) -> SavedWorld {
        do {
            return try startupArchiveForCustomAssets(from: saved, available: available,
                colors: colors, limit: limit, references: [:])
        } catch {
            // Keep the recoverable archive intact; the custom consumer handles
            // the typed error instead of turning an identity mismatch into an empty world.
            NSLog("BalloonSpace startup archive blocked: %@", String(describing: error))
            return saved
        }
    }

    static func startupArchiveForCustomAssets(from saved: SavedWorld, available: [BalloonShape],
                                               colors: [BalloonColor], limit: Int,
                                               references: [String: CustomShapeWorldAssetReference]) throws -> SavedWorld {
        let commands = try restoreCommandsForCustomAssets(from: saved, available: available,
            colors: colors, limit: limit, references: references)
        var result = saved
        result.balloons = Array(saved.balloons.prefix(commands.count))
        for (index, command) in commands.enumerated() {
            if case let .restoreBalloon(shape, color, _, _, species, _, _, layer, _, _, _, _, _, _, _, _, _, _) = command {
                result.balloons[index].shape = shape.rawValue
                result.balloons[index].color = color
                result.balloons[index].species = species
                result.balloons[index].layer = layer.rawValue
            }
        }
        let count = result.balloons.count
        result.connections = saved.connections.compactMap { link in
            if link.kind == "sharedNozzle" {
                let members = (link.memberIndices ?? [link.indexA, link.indexB].compactMap { $0 }).filter { (0..<count).contains($0) }
                guard members.count >= 2 else { return nil }
                var node = link
                node.indexA = members[0]
                node.indexB = members[1]
                node.memberIndices = members
                return node
            }
            guard (0..<count).contains(link.indexA), link.indexB.map({ (0..<count).contains($0) }) ?? true else { return nil }
            return link
        }
        return result
    }

    /// 连接的恢复要等气球都出生、拿到ID之后才能发（`AppDelegate`在恢复后的第一帧快照里做）。
    #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
    /// Freeze the missing-window drop rule before birth admission, in archive order.
    struct StartupConnectionPromise {
        private let archive: SavedWorld
        let expectedCount: Int
        private let windowIDs: Set<Int>
        init(archive: SavedWorld, windows: [WindowObstacle]) throws {
            var selected = archive
            let present = Set(windows.map(\.id))
            selected.connections = archive.connections.filter { link in
                link.kind != ConnectionSnapshot.Kind.rubberBandWindow.rawValue
                    || link.windowID.map { present.contains($0) } == true
            }
            self.archive = selected
            expectedCount = selected.connections.count
            windowIDs = Set(selected.connections.compactMap(\.windowID))
            // Synthetic IDs validate templates only; never submitted to Core.
            let ordinals = Array(0..<archive.balloons.count)
            try NC7StableValidation.demand(WorldPersistence.connectionCommands(from: selected,
                ids: ordinals, windows: windows).count == expectedCount, "Invalid startup connection template")
        }
        func bind(orderedBirthIDs: [BalloonID], windows: [WindowObstacle]) throws -> [WorldCommand] {
            try NC7StableValidation.demand(orderedBirthIDs.count == archive.balloons.count
                && Set(orderedBirthIDs).count == orderedBirthIDs.count, "Birth receipt cardinality/identity")
            try NC7StableValidation.demand(windowIDs.isSubset(of: Set(windows.map(\.id))),
                "Promised startup window disappeared after begin")
            let commands = WorldPersistence.connectionCommands(from: archive,
                ids: orderedBirthIDs, windows: windows)
            try NC7StableValidation.demand(commands.count == expectedCount, "Startup connection promise changed")
            return commands
        }
    }
    #endif

    static func connectionCommands(from saved: SavedWorld, ids: [BalloonID],
                                   windows: [WindowObstacle] = []) -> [WorldCommand] {
        saved.connections.compactMap { c in
            guard ids.indices.contains(c.indexA) else { return nil }
            switch c.kind {
            case ConnectionSnapshot.Kind.rubberBandBalloon.rawValue:
                guard let bi = c.indexB, ids.indices.contains(bi) else { return nil }
                return .connect(idA: ids[c.indexA], idB: ids[bi])
            case ConnectionSnapshot.Kind.rubberBandWindow.rawValue:
                guard let windowID = c.windowID,
                      let window = windows.first(where: { $0.id == windowID }) else { return nil }
                if c.windowEdge != nil || c.windowEdgeT != nil {
                    guard let edge = c.windowEdge, let t = c.windowEdgeT else { return nil }
                    let anchor = WindowEdgeAnchor(edge: edge, t: t)
                    guard anchor.point(in: window.frame) != nil else { return nil }
                    return .connectToWindowEdge(id: ids[c.indexA], windowID: windowID, anchor: anchor)
                }
                guard let x = c.windowLocalX, let y = c.windowLocalY, x.isFinite, y.isFinite else { return nil }
                return .connectToWindow(id: ids[c.indexA], windowID: windowID,
                                        localPoint: Vector2(x: x, y: y))
            case "sharedNozzle":
                let indices = c.memberIndices ?? [c.indexA, c.indexB].compactMap { $0 }
                let members = indices.compactMap { ids.indices.contains($0) ? ids[$0] : nil }
                guard members.count > 1 else { return nil }
                return .bindForever(ids: members)
            default:
                return nil
            }
        }
    }

    /// 恢复命令可能分多帧出生。只有计划内气球全都拿到实际新ID之后才生成连接命令。
    static func connectionCommandsIfReady(from saved: SavedWorld, replacing oldIDs: Set<BalloonID>,
                                          restoredCount: Int, snapshot: WorldSnapshot,
                                          windows: [WindowObstacle]) -> [WorldCommand]? {
        let ids = snapshot.balloons.map(\.id).filter { !oldIDs.contains($0) }
        guard ids.count >= restoredCount else { return nil }
        return connectionCommands(from: saved, ids: Array(ids.prefix(restoredCount)), windows: windows)
    }
}
