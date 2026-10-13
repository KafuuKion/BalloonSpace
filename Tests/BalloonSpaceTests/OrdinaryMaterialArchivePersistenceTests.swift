import Foundation
import XCTest
import BalloonCore
@testable import BalloonSpace

#if BALLOONSPACE_NC7_ORDINARY1X_DAILY && BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
/// Native App adapter coverage. This file is not part of the Core-only Linux gate.
final class OrdinaryMaterialArchivePersistenceTests: XCTestCase {
    struct FrozenOldSavedBalloon: Codable {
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
    }

    private func recipe() throws -> LocalNeckMaterialRecipe {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources")
        return try LocalNeckMaterialRecipe.prepare(indexData: Data(contentsOf: root.appendingPathComponent("NC7/accepted-index.json")),
            resourceData: Data(contentsOf: root.appendingPathComponent("NC7/assets/round.nc7geometry.json")),
            family: "round", policy: .current1xSingleBodyV1)
    }
    func testStrictMaterialCodecPreservesLegacyAndRejectsOldReaderDowngrade() throws {
        let r = try recipe()
        var legacy = WorldPersistence.SavedBalloon(shape: "round", color: .ice, x: 2, y: 2,
            fill: 1, species: .air, tied: true, autoInflating: false, layer: "normal")
        legacy.neckSoftnessDefault = 50; legacy.sizeScale = 1; legacy.sizeMultiplier = 1
        let absent = try NC7StableValidation.json(legacy)
        let old = try NC7StableValidation.decode(absent, as: FrozenOldSavedBalloon.self)
        XCTAssertEqual(try NC7StableValidation.json(old), absent)
        XCTAssertNil(try NC7StableValidation.decode(absent, as: WorldPersistence.SavedBalloon.self).ordinaryMaterialArchive)
        legacy.ordinaryMaterialArchive = r.archiveIdentity
        let material = try NC7StableValidation.json(legacy)
        XCTAssertEqual(try NC7StableValidation.decode(material, as: WorldPersistence.SavedBalloon.self).ordinaryMaterialArchive,
            r.archiveIdentity)
        XCTAssertThrowsError(try NC7StableValidation.decode(material, as: FrozenOldSavedBalloon.self))
        guard case var .object(fields) = absent else { return XCTFail("object required") }
        fields[CandidateText("ordinaryMaterialArchive")] = .null
        XCTAssertThrowsError(try NC7StableValidation.decode(.object(fields), as: WorldPersistence.SavedBalloon.self))
    }
    func testActualSnapshotCaptureAndNormalizerPreserveMaterialDescriptor() throws {
        let registryBefore = GasSpecies.registry, overridesBefore = GasSpecies.molarMassOverride
        defer {
            XCTAssertEqual(GasSpecies.registry, registryBefore)
            XCTAssertEqual(GasSpecies.molarMassOverride, overridesBefore)
        }
        let r = try recipe()
        var settings = PhysicsSettings(); settings.gravity = 0; settings.softness = 50
        settings.skinLeakEnabled = false; settings.nozzleLeakEnabled = false
        settings.overInflationRecoverySlider = 0; settings.globalSizeScale = 1; settings.shapeSizeScale = [:]
        let obstacles = ObstacleSnapshot(timestamp: 0, displays: [.init(id: 1,
            frame: .init(x: 0,y: 0,width: 4,height: 4))], windows: [])
        let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 7),
            birthMaterialPolicies: [.round: .authenticatedLocalNeck(r)])
        let snapshot = try world.step(realElapsed: 0, obstacles: obstacles, commands: [
            .registerMesh(r.sourceBoundAsset),
            .ordinaryBeginBirthBatch(.init(revision: 1,purpose: .birth,requestedCount: 1,replaceAll: false)),
            .positionedBirth(shape: .round,color: .ice,placement: .init(position: .init(x: 2,y: 2),layer: .normal,
                neckSoftnessDefault: 50,sizeScale: 0.5)),.ordinaryCommandFence(revision: 1)])
        let saved = WorldPersistence.saved(from: snapshot)
        let decoded = try NC7StableValidation.decode(NC7StableValidation.json(saved), as: WorldPersistence.SavedWorld.self)
        let b = try XCTUnwrap(decoded.balloons.first)
        XCTAssertEqual(b.ordinaryMaterialArchive, r.archiveIdentity)
        XCTAssertEqual(b.ordinaryGasArchive, snapshot.balloons.first?.ordinaryGasArchive)
        // Throwing prechecks keep an invalid fixture in XCTest rather than failClosed.
        // registry() is a pure check and does not open a checkpoint lease/context.
        try NC7StableValidation.world(decoded)
        try NC7StableCheckpoint.registry()
        let requests = WorldPersistence.restoreCommands(from: decoded, available: [.round],
            colors: [b.color], limit: settings.maxBalloonCount)
        XCTAssertEqual(requests.count, 1)
        let normalized = try NC7BirthCommandNormalizer.normalize(requests, assets: [r.sourceBoundAsset], settings: settings,
            obstacles: obstacles, existing: [], resolveDecor: { _ in .none })
        guard case let .restoreBalloon(_,_,_,_,_,_,_,_,_,_,_,_,_,_,_,gas,material, _) = try XCTUnwrap(normalized.first) else {
            return XCTFail("restore command required")
        }
        XCTAssertEqual(material,b.ordinaryMaterialArchive); XCTAssertEqual(gas,b.ordinaryGasArchive)
    }
    func testDirectWorld2ArchiveRefusesMaterialBeforeBodyConstruction() throws {
        let r = try recipe()
        var b = WorldPersistence.SavedBalloon(shape: "round", color: .ice, x: 2, y: 2,
            fill: 1, species: .air, tied: true, autoInflating: false, layer: "normal")
        b.ordinaryMaterialArchive = r.archiveIdentity
        let saved = WorldPersistence.SavedWorld(savedAt: Date(timeIntervalSince1970: 0), balloons: [b], connections: [])
        // Empty catalog would fail later; identity must refuse before InitialBody construction.
        XCTAssertThrowsError(try WorldPersistence.restoredWorld2Scene(from: saved, assets: [], settings: PhysicsSettings())) {
            guard let error = $0 as? WorldPersistence.World2ArchiveError,
                  case let .unsupported(reason) = error else { return XCTFail("typed World2 archive refusal required") }
            XCTAssertEqual(reason, "ordinary material archive is not a World2 recipe")
        }
    }

}
#endif
