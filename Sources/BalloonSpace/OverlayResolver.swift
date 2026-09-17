import Foundation
import BalloonCore

/// 出生时把「这只气球该叠哪些图案、什么颜色」解析成`BalloonDecor`（方案§5.4，图案批次4）。
///
/// **纯函数，无状态**：不读取任何全局单例，输出只由三个输入决定，因此可在无屏环境下单元测试
/// （给定同一个`random`起点，两次调用结果逐位相同——这是`RandomSource`本身的性质，与本函数无关）。
///
/// **`random`必须是应用层自己的实例，不是`PhysicsWorld`那份`RandomSource`**：
/// 后者的每一次调用都会移动核心物理的随机序列，参考对照A到E靠的就是「同一命令与障碍物序列产生
/// 逐位相同快照」，把出生解析接到那份实例上会让每次出生消耗掉的随机数与批次4之前的行为不一致，
/// 对照立即失效。`AppDelegate`持有一份独立的`RandomSource`专供这里使用。
enum OverlayResolver {
    /// 一只气球最多叠几层图案（方案§2.2「一只气球最多叠几张」的批次4默认值，与着色器循环上限一致）。
    /// 批次5起由`AppSettings.maxOverlayLayers`驱动：`AppDelegate.applyOverlaySettings`在启动与
    /// 每次设置变更时把它同步过来；离屏诊断与还没接设置的调用点用这个默认值4。
    static var defaultMaxLayers = 4

    /// 解析出生时的图案叠加选择（方案§5.4）。
    ///
    /// - Parameters:
    ///   - shape: 气球类型，仅用于调用方按`shape.rawValue`从`AppSettings.shapeOverlays`取`config`；
    ///     本函数不自己做这次查找，避免依赖`AppSettings`的具体存储形式。
    ///   - config: 这一类气球的图案配置；`nil`或`enabled == false`时返回`.none`——
    ///     方案§5.4第1步：没配置就不叠、也不领持久化的花纹种子，渲染侧据此退回按`BalloonID`
    ///     现算的散列（决策162的原始口径）。
    ///   - library: 图像库。用来剔除「配置里引用了库里已经删掉的图像」的叠加位——
    ///     配置没有跟着删图同步清理时，与其选中一个查不到纹理片索引、渲染侧只能退回占位纹理的位，
    ///     不如在选择阶段就跳过它，退回的球看起来就是「没有这一处图案」而不是「有一处空白方块」。
    ///   - random: 应用层的随机源（不是核心的`RandomSource`实例，见上）。
    /// - Returns: 解析好的`BalloonDecor`；没有可用叠加位时为`.none`。
    static func resolve(shape: BalloonShape, config: ShapeOverlayConfig?,
                        library: [PatternImage], random: inout RandomSource) -> BalloonDecor {
        guard let config, config.enabled else { return .none }
        let imageIDs = Set(library.map { $0.id })
        // 「可用」= 这一位自己启用 且 引用的图像还在库里
        let usable = config.slots.enumerated().filter { $0.element.enabled && imageIDs.contains($0.element.imageID) }
        guard !usable.isEmpty else { return .none }
        let usableIndices = usable.map { $0.offset }

        var chosen: [Int]
        switch config.selection {
        case .all:
            chosen = usableIndices
        case .randomOne:
            chosen = [usableIndices[random.nextInt(below: usableIndices.count)]]
        case let .randomSubset(lower, upper):
            // 数量在[lower, upper]里均匀取，两端先夹进「可用位数」的范围，避免越界或空区间
            let lo = Swift.max(0, Swift.min(lower, usableIndices.count))
            let hi = Swift.max(lo, Swift.min(upper, usableIndices.count))
            let count = lo + random.nextInt(below: hi - lo + 1)
            chosen = Array(usableIndices.shuffled(using: &random).prefix(count))
        case let .fixed(ids):
            // 按`ids`给出的顺序，只保留仍然可用的那些
            let offsetByID = Dictionary(uniqueKeysWithValues: config.slots.enumerated().map { ($0.element.id, $0.offset) })
            let usableSet = Set(usableIndices)
            chosen = ids.compactMap { offsetByID[$0] }.filter { usableSet.contains($0) }
        }
        // 上限裁到`defaultMaxLayers`（方案§5.4第5步「上限裁到settings.maxOverlayLayers」，
        // 批次4暂未把这个量开放为设置项，见上）
        chosen = Array(chosen.prefix(Swift.max(defaultMaxLayers, 0)))

        // 逐位挑颜色下标（方案§5.4第3步）：固定色与跟随球色都填0（渲染侧读它们时本就不看下标）；
        // 随机列表在候选数里均匀取
        let tints: [UInt8] = chosen.map { idx in
            switch config.slots[idx].tint {
            case .fixed, .followBalloon:
                return 0
            case let .randomList(candidates):
                return candidates.isEmpty ? 0 : UInt8(clamping: random.nextInt(below: candidates.count))
            }
        }
        // 花纹与图案共用的种子（方案§4.2、§5.4第4步）
        let seed = UInt32(truncatingIfNeeded: random.next())
        return BalloonDecor(slots: chosen.map { UInt8(clamping: $0) }, tints: tints, seed: seed)
    }
}
