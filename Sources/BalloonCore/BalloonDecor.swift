import Foundation

/// 气球身上的图案叠加（需求1下半，图案批次4，接口变更请求**IF-7**）。
///
/// 世界只透传给渲染，不参与任何物理与判等以外的逻辑——与`BalloonColor`（IF-1）同一口径
/// （`docs/pattern-overlay-design.md` §5.3）。**不塞进`BalloonColor`**：颜色是逐颜色的正交轴，
/// 图案配置是按气球**类型**给的（需求R4），维度对不上；`BalloonColor`还被逐帧拷进每只气球的快照，
/// 变长数组会是白给的分配与拷贝，也会让`WorldSnapshot`「同一命令序列产生逐位相同的快照」这条断言变脆。
///
/// 定长、无引用、`Codable`、`Hashable`：与`BalloonColor`同一口径，快照仍然能逐位比较。
public struct BalloonDecor: Equatable, Hashable, Codable, Sendable {
    /// 生效的叠加位在该类型`ShapeOverlayConfig.slots`数组里的下标，最多8个。
    ///
    /// **用下标而不是`UUID`**：定长、小、`Hashable`便宜；下标越界或配置改过时渲染侧退回「没有图案」，
    /// 不崩（方案§5.3：用户在设置里重排叠加位会让已有气球的图案错位，这是已知代价，界面上只给上移下移）。
    public var slots: [UInt8]
    /// 每一位抽到的颜色在它自己候选列表里的下标（固定色与跟随球色时填0）。与`slots`平行、等长。
    public var tints: [UInt8]
    /// 花纹与图案共用的逐球随机种子（方案§4.2）。
    ///
    /// **替代`BalloonRenderer.patternSeed(for: BalloonID)`那套按气球编号现算的散列**：
    /// `BalloonID`是世界分配的、单调递增、不复用，`world.json`的注释早就写明「ID每次启动都会变，
    /// 不能存ID」；用户手动删掉一只球再重启，后面所有球的ID就整体移位，花纹会集体换一遍
    /// （决策162遗留的未记录隐患）。这个种子在出生那一刻由应用层解析一次、随世界快照持久化，
    /// 与`BalloonID`无关，删球重启不再牵连别的球。
    ///
    /// 只在该气球**类型配置了图案叠加**时才会被赋予非默认值（见`docs/pattern-overlay-design.md` §5.4
    /// `resolveDecor`第1步：没配置就整体返回`.none`）；因此`decor == .none`是渲染侧判断
    /// 「要不要退回按`BalloonID`现算花纹种子」的依据，见`BalloonRenderer`里的调用点。
    public var seed: UInt32

    public init(slots: [UInt8] = [], tints: [UInt8] = [], seed: UInt32 = 0) {
        self.slots = slots
        self.tints = tints
        self.seed = seed
    }

    /// 缺字段回退（决策153/157同款坑）：这个结构体直接落进`world.json`
    /// （`WorldPersistence.SavedBalloon.decor`），将来加字段时不能让老存档的`decor`整段解不出来。
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        slots = try c.decodeIfPresent([UInt8].self, forKey: .slots) ?? []
        tints = try c.decodeIfPresent([UInt8].self, forKey: .tints) ?? []
        seed = try c.decodeIfPresent(UInt32.self, forKey: .seed) ?? 0
    }

    /// 没有图案叠加：老存档、老命令、以及关掉图案功能时的默认值。
    /// 渲染侧据此判断要不要退回`patternSeed(for: id)`那套按ID现算的散列（方案§4.2末段）。
    public static let none = BalloonDecor(slots: [], tints: [], seed: 0)
}
