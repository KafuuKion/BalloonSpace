import AppKit
import CoreGraphics
import ImageIO
import SwiftUI
import BalloonCore

/// 图案批次5「设置界面」的可视化画布（方案§6.2/§6.3、决策195「批次5必须接的口」）。
///
/// 本文件分三层，各自的可验证程度不同：
/// 1. `OverlayCanvasGeometry`与`BalloonMeshAsset.standardPoint(atUV:)`：纯几何，**可以**在无屏环境
///    下单元测试（画布像素→世界→uv→世界→画布像素的往返误差）。
/// 2. `OverlaySlotEditor`/`PatternLibraryEditor`：图像库与叠加位列表的增删改，纯数据操作，
///    不依赖`NSView`，同样可以单测。
/// 3. `OverlayCanvasNSView`/`OverlayCanvasRepresentable`：真正的`NSView`，负责点选、位置拖动、右键菜单
///    与真管线预览图的显示；位置回调写入与属性面板相同的平摊uv和边界距离。

// MARK: - 1. 纯几何：画布 ↔ 世界 ↔ uv

/// 画布像素 ↔ 标准态世界坐标的换算（方案§3.3步骤①②的Swift实现）。
///
/// 与`OverlayResolver`一样是纯函数集合，`viewSize`之外不读任何`NSView`状态，因此可在无屏环境下
/// 直接构造并单元测试往返误差。相机参数（`origin`/`span`）按资产的标准态参考包围盒外扩一圈留白算出，
/// 编辑器画轮廓与算拖拽点用的是同一份，二者不会走两套不同的相机参数而对不上。
struct OverlayCanvasGeometry: Equatable {
    /// 画布左上角对应的世界坐标（米）——画布约定`isFlipped == true`，y向下，与方案§3.3的公式一致。
    var origin: Vector2
    /// 画布横纵跨度对应的世界尺寸（米）。
    var span: Vector2
    var viewSize: CGSize

    /// - Parameter margin: 留白比例，相对包围盒长边；手柄有半径，紧贴边界会被裁掉一半。
    init?(asset: BalloonMeshAsset, viewSize: CGSize, margin: Double = 0.15) {
        guard viewSize.width > 1, viewSize.height > 1,
              let box = asset.standardBoundingBox else { return nil }
        let w = box.max.x - box.min.x, h = box.max.y - box.min.y
        guard w > 1e-9, h > 1e-9 else { return nil }
        let pad = Swift.max(w, h) * margin
        // **aspectFit，不是铺满**（需求方2026-09-18实测第1条）：原来把`w + 2·pad`直接映射到画布宽、
        // `h + 2·pad`直接映射到画布高，x与y的「每米多少点」就是两个不同的数——画布不是正方形时
        // 轮廓当场被拉成面板的比例（donut竖向拉长成椭圆环、round变长条）。
        // 这里两个方向取同一个比例（短边那个），长边方向把`span`补足到整块画布、内容居中，
        // 于是`worldPoint`/`pixel`那两行公式一个字不用改，就自动成了「等比居中、四周留边」。
        let contentW = w + 2 * pad, contentH = h + 2 * pad
        let scale = Swift.min(Double(viewSize.width) / contentW, Double(viewSize.height) / contentH)
        let spanX = Double(viewSize.width) / scale
        let spanY = Double(viewSize.height) / scale
        let cx = (box.min.x + box.max.x) / 2, cy = (box.min.y + box.max.y) / 2
        origin = Vector2(x: cx - spanX / 2, y: cy - spanY / 2)
        span = Vector2(x: spanX, y: spanY)
        self.viewSize = viewSize
    }

    /// 每米多少画布点。`aspectFit`之后x、y同一个值（这正是第1条的判据），
    /// 贴图预览按它把世界尺寸换成画布尺寸。
    var pixelsPerMeter: Double { Double(viewSize.width) / span.x }

    /// 纵向的「每米多少点」。与`pixelsPerMeter`相等是`aspectFit`成立的充要条件，
    /// 单独留一个访问器是为了让测试能把两个方向分别量出来比。
    var pixelsPerMeterVertical: Double { Double(viewSize.height) / span.y }

    /// 方案§3.3步骤②：画布像素 → 标准态世界坐标。
    /// `wx = originX + px/canvasWidth*spanX`；`wy = originY + (1 - py/canvasHeight)*spanY`
    /// （画布y向下、世界y向上，这一行就是那一次翻转）。
    func worldPoint(fromPixel p: CGPoint) -> Vector2 {
        Vector2(x: origin.x + Double(p.x) / Double(viewSize.width) * span.x,
                y: origin.y + (1 - Double(p.y) / Double(viewSize.height)) * span.y)
    }

    /// 上面那一步的逆：世界坐标 → 画布像素。画轮廓、画手柄都要用（手柄存的是uv，
    /// 先经`BalloonMeshAsset.standardPoint(atUV:)`换回世界坐标，再用这个函数换成画布像素）。
    func pixel(fromWorld w: Vector2) -> CGPoint {
        CGPoint(x: CGFloat((w.x - origin.x) / span.x * Double(viewSize.width)),
                y: CGFloat((1 - (w.y - origin.y) / span.y) * Double(viewSize.height)))
    }
}

/// 鼠标按下后固定被拖动的叠加位，并保留抓取点相对图案中心的偏移。
/// 纯值类型，坐标转换与越界行为可在不启动窗口的情况下验证。
struct OverlayCanvasDragState: Equatable {
    var slotID: UUID
    var pointerOffset: CGPoint

    func anchor(at pointer: CGPoint, geometry: OverlayCanvasGeometry,
                asset: BalloonMeshAsset) -> (uv: Vector2, boundaryDistance: Double)? {
        let center = CGPoint(x: pointer.x - pointerOffset.x, y: pointer.y - pointerOffset.y)
        let world = geometry.worldPoint(fromPixel: center)
        guard let mapped = asset.uv(atStandardPoint: world),
              (0...1).contains(mapped.uv.x), (0...1).contains(mapped.uv.y) else { return nil }
        return mapped
    }
}

extension BalloonMeshAsset {
    /// `uv(atStandardPoint:)`的反函数：材料坐标(uv) → 标准态世界坐标。
    ///
    /// 画布要把存盘的平摊锚点（`OverlaySlot.anchorU/V`）换回屏幕位置才能画手柄——用户拖到哪、
    /// 存的是那一点的uv，界面重新打开时要能查回同一个屏幕位置。做法与正向查询完全对称：
    /// 正向是「世界坐标算重心权重，插值uv」，这里是「uv算重心权重，插值世界坐标」，
    /// 权重来自同一套`interior.triangles`。三角形数量在千级，线性扫描足够快。
    func standardPoint(atUV uv: Vector2) -> Vector2? {
        guard !interior.triangles.isEmpty else { return nil }
        for t in interior.triangles where t.count >= 3 {
            guard t[0] < interior.uv.count, t[1] < interior.uv.count, t[2] < interior.uv.count else { continue }
            let a = interior.uv[t[0]], b = interior.uv[t[1]], c = interior.uv[t[2]]
            let v0 = b - a, v1 = c - a, v2 = uv - a
            let den = v0.x * v1.y - v1.x * v0.y
            // 退化三角形（三点在uv空间共线）没有内部，跳过
            guard abs(den) > 1e-18 else { continue }
            let w1 = (v2.x * v1.y - v1.x * v2.y) / den
            let w2 = (v0.x * v2.y - v2.x * v0.y) / den
            let w0 = 1 - w1 - w2
            let eps = -1e-9
            guard w0 >= eps, w1 >= eps, w2 >= eps else { continue }
            guard let pa = standardPosition(ofVertex: t[0]),
                  let pb = standardPosition(ofVertex: t[1]),
                  let pc = standardPosition(ofVertex: t[2]) else { continue }
            return pa * w0 + pb * w1 + pc * w2
        }
        return nil
    }
}

// MARK: - 1b. 贴图预览：一张图在画布上占哪一块、上什么色

/// 一张贴图在画布上的位置与大小（画布像素）。纯值，可在无屏环境下单测。
struct OverlayPatchGeometry: Equatable {
    /// 贴片中心，画布像素（画布`isFlipped`，y向下）。
    var center: CGPoint
    /// 贴片自身坐标轴上的半宽半高，画布像素（旋转之前）。
    var halfWidth: CGFloat
    var halfHeight: CGFloat
    /// 画布坐标系里的旋转角，弧度。世界是y向上、画布是y向下，所以它与`rotationDegrees`反号。
    var rotation: CGFloat
}

/// 画布上的**实际贴图预览**（需求方2026-09-18实测第4条：原来只画了一个粉色圆加十字的标记点，
/// 加了叠加位也看不到图案，改位置/大小/不透明度/着色/颜色来源/启用都没有任何反馈）。
///
/// **是2D近似，不是真管线**：方案§6.3原文要求画布背景走`BalloonRenderer`的离屏渲染，
/// 需求方2026-09-18把这一条放宽成「平摊坐标、2D近似即可，不必走Metal」。所以这里在平摊
/// 材料坐标里摆贴片，不做弧面映射（`CurvedSurfaceMapping`那一层）——好处是贴片中心与用户拖的
/// 手柄严格重合；代价是球边缘附近的贴片在真机上会比预览里稍大一点、并向外挪一点。
enum OverlayPatternPreview {
    /// 贴图解码缓存：拖一次手柄要重画几十帧，每帧对每一位重新解一遍PNG会明显卡顿。
    /// 键是`PatternImage.id`，与落盘文件名一一对应。
    private static var decoded: [UUID: CGImage] = [:]

    /// 图像库变化（导入、移除、换图）后要清一次：文件可能已经换成另一张图。
    static func invalidateCache() { decoded.removeAll() }

    static func image(for id: UUID) -> CGImage? {
        if let hit = decoded[id] { return hit }
        guard let data = try? Data(contentsOf: PatternImageLibrary.fileURL(for: id)),
              let src = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
        decoded[id] = image
        return image
    }

    /// 贴片在画布上的几何。
    ///
    /// **尺寸口径必须与着色器一致**（`BalloonRenderer.shaderSource`里`d.x *= bboxAspect`那一段）：
    /// `halfWidth`的单位是「参考包围盒**高度**的比例」——着色器先把u方向乘上`bboxAspect = W/H`
    /// 再与`halfU`比，等价于在世界里量出半宽`halfWidth × H`。半高再除图像自身的宽高比，
    /// 正方形的图给出的就是正方形的贴片。两处各算一遍会错两遍，所以这里照抄那一份。
    static func patchGeometry(slot: OverlaySlot, imageAspect: Double,
                              asset: BalloonMeshAsset, geo: OverlayCanvasGeometry) -> OverlayPatchGeometry? {
        guard let box = asset.standardBoundingBox,
              let world = asset.standardPoint(atUV: Vector2(x: slot.anchorU, y: slot.anchorV)) else { return nil }
        let boxHeight = box.max.y - box.min.y
        guard boxHeight > 1e-9 else { return nil }
        let halfWWorld = slot.halfWidth * boxHeight
        let halfHWorld = halfWWorld / Swift.max(imageAspect, 1e-4)
        let ppm = geo.pixelsPerMeter
        return OverlayPatchGeometry(center: geo.pixel(fromWorld: world),
                                    halfWidth: CGFloat(halfWWorld * ppm),
                                    halfHeight: CGFloat(halfHWorld * ppm),
                                    rotation: CGFloat(-slot.rotationDegrees * Double.pi / 180))
    }

    /// 预览用的着色颜色。运行时是逐球抽的（`OverlayResolver`按`decor.tints`挑候选），
    /// 编辑器里没有具体某只球，所以：固定色用它本身；随机列表取**第一个**候选（用户看得见自己配的
    /// 第一项，比随机跳色好判断）；取气球色用第一个颜色预设按`lighten`掺白，没有预设时用中性灰。
    static func tintColor(_ source: OverlayTintSource, presets: [ColorPreset]) -> OverlayRGBA {
        switch source {
        case let .fixed(rgba):
            return rgba
        case let .randomList(candidates):
            guard let first = candidates.first else { return .white }
            switch first {
            case let .literal(rgba): return rgba
            case let .preset(name):
                guard let p = presets.first(where: { $0.name == name }) else { return .white }
                return OverlayRGBA(red: p.red, green: p.green, blue: p.blue)
            }
        case let .followBalloon(lighten):
            let base = presets.first.map { OverlayRGBA(red: $0.red, green: $0.green, blue: $0.blue) }
                ?? OverlayRGBA(red: 0.5, green: 0.5, blue: 0.5)
            let k = Swift.min(Swift.max(lighten, 0), 1)
            return OverlayRGBA(red: base.red + (1 - base.red) * k,
                               green: base.green + (1 - base.green) * k,
                               blue: base.blue + (1 - base.blue) * k)
        }
    }

    /// 按着色模式给贴图上色，返回一张新的`CGImage`。口径与着色器的三档一致
    /// （0原色、1乘色、2蒙版，见`OverlayTintMode.shaderIndex`）。
    static func inked(_ image: CGImage, mode: OverlayTintMode, tint: OverlayRGBA) -> CGImage? {
        guard mode != .original else { return image }
        let w = image.width, h = image.height
        guard w > 0, h > 0,
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let rect = CGRect(x: 0, y: 0, width: w, height: h)
        let color = CGColor(srgbRed: tint.red, green: tint.green, blue: tint.blue, alpha: 1)
        ctx.draw(image, in: rect)
        ctx.setFillColor(color)
        switch mode {
        case .multiply:
            ctx.setBlendMode(.multiply)
            ctx.fill(rect)
            // `.multiply`在dst全透明处的结果是src本身（分离式混合的Porter-Duff外壳），
            // 不补这一步，图案外那一圈透明区会被整块填成实色。`.destinationIn`把alpha拿回来。
            ctx.setBlendMode(.destinationIn)
            ctx.draw(image, in: rect)
        case .stencil:
            // `.sourceIn`：结果 = 新颜色 × 原alpha，正好是「拿alpha当形状、整张换色」。
            ctx.setBlendMode(.sourceIn)
            ctx.fill(rect)
        case .original:
            break
        }
        return ctx.makeImage()
    }
}

// MARK: - 2. 纯数据操作：图像库与叠加位列表的增删改

/// 图像库的增删改（不依赖`NSWindow`，供`PatternSettingsTab`调用，也是`--视图模型层的增删改--`单测的对象）。
enum PatternLibraryEditor {
    /// 删除一张图像前要不要弹确认：找出还在引用它的类型名（方案§6.2「移除时若仍被引用，弹确认并列出类型名」）。
    static func shapesReferencing(_ imageID: UUID, in overlays: [String: ShapeOverlayConfig]) -> [String] {
        overlays.filter { $0.value.slots.contains { $0.imageID == imageID } }.map { $0.key }.sorted()
    }

    /// 真正执行删除：摘掉库条目，并把所有类型里引用它的叠加位一并删掉。
    /// 不清理的话界面上会留着一堆「图像已找不到」的叠加位条目——`OverlayResolver.resolve`本身
    /// 会把它们当不可用位跳过、不会崩，但配置里留死引用不如干净地一起摘掉。
    ///
    /// **走的是`OverlaySlotEditor.removeSlot`这条唯一的删除路径**（需求方2026-09-18实测第6条）：
    /// 原来这里直接`slots.removeAll`，`selection == .fixed(ids)`里那几个id就留成了死引用——
    /// 用「删叠加位」按钮删同一位会一并清掉，用「移除图像」删却不会，两条路径行为不一致。
    /// 一并返回被摘掉的叠加位id，调用方据此清当前选中项。
    @discardableResult
    static func remove(imageID: UUID, images: inout [PatternImage],
                       overlays: inout [String: ShapeOverlayConfig]) -> Set<UUID> {
        images.removeAll { $0.id == imageID }
        var removed: Set<UUID> = []
        for key in overlays.keys {
            guard var config = overlays[key] else { continue }
            for slot in config.slots where slot.imageID == imageID {
                removed.insert(slot.id)
                OverlaySlotEditor.removeSlot(&config, id: slot.id)
            }
            overlays[key] = config
        }
        return removed
    }

    /// 改名。长度裁到100（与`ColorPreset.name`同一口径,`AppSettings.clamped()`没有覆盖这个字段，
    /// 在这里裁，界面上一次成型）。
    static func rename(_ images: inout [PatternImage], id: UUID, to name: String) {
        guard let i = images.firstIndex(where: { $0.id == id }) else { return }
        images[i].name = String(name.prefix(100))
    }
}

/// 一个类型内叠加位列表的增删改与顺序调整（不依赖`NSWindow`）。
///
/// **重排的已知代价**（方案§5.3，决策195记过一次）：`BalloonDecor.slots`存的是下标，不是`id`；
/// 重排会让**已经生成**的气球引用到错的下标，图案对错位。方案原文建议「上移下移时同步修正
/// 世界里已有气球的decor」，做法是发一批`setDecor`命令——批次5时`WorldCommand`还没有这个命令，
/// 新增它属于改`BalloonCore`的接口级改动（IF流程），当时不在「设置界面」的任务与文件归属范围内，
/// 就地记为未完成项留给批次6。
///
/// **批次6接上**：`WorldCommand.setDecor`（IF-8）落地后，`indexRemap`/`remapDecor`这两个纯函数
/// 就是修正逻辑本身；调用方是`AppDelegate.fixupOverlayIndices(previous:current:)`，在设置变更时
/// 对比新旧`shapeOverlays`，把受影响形状的每只已出生气球的`decor`按新下标重发一遍`setDecor`。
enum OverlaySlotEditor {
    static func addSlot(_ config: inout ShapeOverlayConfig, imageID: UUID, name: String) {
        config.slots.append(OverlaySlot(name: name, imageID: imageID))
    }

    static func removeSlot(_ config: inout ShapeOverlayConfig, id: UUID) {
        config.slots.removeAll { $0.id == id }
        if case var .fixed(ids) = config.selection {
            ids.removeAll { $0 == id }
            config.selection = .fixed(ids)
        }
    }

    static func moveUp(_ config: inout ShapeOverlayConfig, id: UUID) {
        guard let i = config.slots.firstIndex(where: { $0.id == id }), i > 0 else { return }
        config.slots.swapAt(i, i - 1)
    }

    static func moveDown(_ config: inout ShapeOverlayConfig, id: UUID) {
        guard let i = config.slots.firstIndex(where: { $0.id == id }), i < config.slots.count - 1 else { return }
        config.slots.swapAt(i, i + 1)
    }

    /// 挪到数组末尾：命中测试与画布上的"最上层"都按数组顺序（末尾最上）。
    static func moveToFront(_ config: inout ShapeOverlayConfig, id: UUID) {
        guard let i = config.slots.firstIndex(where: { $0.id == id }), i != config.slots.count - 1 else { return }
        config.slots.append(config.slots.remove(at: i))
    }

    static func moveToBack(_ config: inout ShapeOverlayConfig, id: UUID) {
        guard let i = config.slots.firstIndex(where: { $0.id == id }), i != 0 else { return }
        config.slots.insert(config.slots.remove(at: i), at: 0)
    }

    /// 「旧下标 → 新下标」的搬家表（批次6，`setDecor`修正用，方案§5.3）。
    ///
    /// 按`id`对齐`before`/`after`两份叠加位数组：同一个`id`在两份数组里的下标分别就是修正前后的
    /// 下标；`before`里有、`after`里已经删掉的`id`，映射到`nil`（调用方据此把这一位从`decor`里摘掉）。
    /// 纯函数，不读取气球状态，可在无屏环境下单独验证「重排/删除算出的映射对不对」，
    /// 不必connect到真实的`PhysicsWorld`或`NSMenu`。
    static func indexRemap(before: [OverlaySlot], after: [OverlaySlot]) -> [Int: Int?] {
        var newIndexByID: [UUID: Int] = [:]
        for (i, slot) in after.enumerated() { newIndexByID[slot.id] = i }
        var map: [Int: Int?] = [:]
        for (oldIndex, slot) in before.enumerated() {
            map[oldIndex] = newIndexByID[slot.id]
        }
        return map
    }

    /// 用`indexRemap`算出的映射修正一只气球的`decor`：命中的下标改写成新下标，
    /// 映射不到的（对应叠加位已被删除，或旧下标本就越界）连同同一位的`tint`一起摘掉。
    /// `slots`比`tints`长（容缺解码留下的旧数据）时缺的`tint`按0处理，不崩。
    static func remapDecor(_ decor: BalloonDecor, using map: [Int: Int?]) -> BalloonDecor {
        guard !decor.slots.isEmpty else { return decor }
        var slots: [UInt8] = []
        var tints: [UInt8] = []
        for (i, raw) in decor.slots.enumerated() {
            // `map[Int(raw)]`是`Int??`：外层nil＝旧下标不在`before`范围内（越界，直接摘掉）；
            // 内层nil＝这一位在`after`里已经被删除（同样摘掉）；`?? nil`把两种情况合并成一种。
            guard let newIndex = map[Int(raw)] ?? nil else { continue }
            slots.append(UInt8(clamping: newIndex))
            tints.append(i < decor.tints.count ? decor.tints[i] : 0)
        }
        return BalloonDecor(slots: slots, tints: tints, seed: decor.seed)
    }
}

// MARK: - 2b. 叠加位行上的删除动作（第5条崩溃点）

/// 叠加位列表行上那几个按钮的动作，抽成**不依赖`View`**的一份。
///
/// **为什么要抽出来**（需求方2026-09-18实测第5条「删除已添加的叠加位时应用立即崩溃」）：
/// 崩溃点不在数据结构里，而在调用顺序上。`PatternSettingsTab.slotRow`原来的删除按钮是
///
/// ```swift
/// var c = config.wrappedValue
/// OverlaySlotEditor.removeSlot(&c, id: slot.wrappedValue.id)
/// config.wrappedValue = c                                       // 数组在这一行变短
/// if selectedSlotID == slot.wrappedValue.id { ... }             // 这一行再读已经越界的元素绑定
/// ```
///
/// 而`slot`来自`ForEach(config.slots) { $slot in ... }`——**绑定集合版的`ForEach`给出的元素绑定
/// 是按下标读数组的**（`Data == LazyMapSequence<C.Indices, (C.Index, ID)>`，闭包收到的绑定
/// `get`就是`array[index]`）。用户「添加叠加位」后数组只有一个元素，删掉它之后最后那一行读的是
/// `slots[0]`——数组已空，当场trap，进程signal 5。这正是需求方看到的「立即崩溃」。
///
/// 修法两道：(一) 本函数**先把id取出来再动数组**，写回之后一次都不再读那条元素绑定；
/// (二) 列表改用按值的`ForEach` + 按id现查的绑定（`PatternSettingsTab.slotBinding`），
/// 连「按下标读的元素绑定」本身都不再存在。测试走的是本函数，与界面同一条路径。
enum OverlaySlotRowAction {
    static func delete(config: Binding<ShapeOverlayConfig>, slot: Binding<OverlaySlot>,
                       selection: Binding<UUID?>) {
        // 这一行必须在写回之前：写回之后`slot`这条按下标读的绑定就越界了
        let id = slot.wrappedValue.id
        var c = config.wrappedValue
        OverlaySlotEditor.removeSlot(&c, id: id)
        config.wrappedValue = c
        if selection.wrappedValue == id { selection.wrappedValue = nil }
    }

    /// 上移/下移同理：`move`之后数组顺序变了，再读按下标的元素绑定拿到的是**别人**那一位
    /// （不越界、不崩，但会把上移点成「上移另一位」）。所以id同样先取。
    static func move(config: Binding<ShapeOverlayConfig>, slot: Binding<OverlaySlot>, up: Bool) {
        let id = slot.wrappedValue.id
        var c = config.wrappedValue
        if up { OverlaySlotEditor.moveUp(&c, id: id) } else { OverlaySlotEditor.moveDown(&c, id: id) }
        config.wrappedValue = c
    }
}

// MARK: - 3. NSView：画布点选（只能验编译，排版待需求方在场时看）

/// 标准态轮廓 + 图案本身。用`NSView`而不是SwiftUI（方案§6.3）：右键菜单、重叠贴图的命中测试
/// 「最上层先命中」都要靠自己实现，`Button`/`DragGesture`收不到右键、也不方便控制命中优先级。
///
/// **2026-09-18起画的是「轮廓线稿 + 真实贴图」**：需求方实测第4条要求画布把图案画出来，
/// 于是`drawPatterns`按`OverlaySlot`的参数在平摊坐标里摆贴片（2D近似，见`OverlayPatternPreview`）。
/// 球皮本身仍是线稿，材质与花纹仍然看不到——那一半要真管线（图案批次7另接`realPreviewImage`，见下）。
///
/// **十字定位手柄已删除**（需求方2026-09-18第16条第3项）：画布保留可见图案本身作为拖动目标，
/// 不恢复遮挡图案的十字手柄。点中图案即选中并开始拖动；没有可见贴图时仍可在锚点附近点选，
/// 属性面板数字与拖动共同写入同一份位置数据。右键仍可置顶／置底／删除。
final class OverlayCanvasNSView: NSView {
    var asset: BalloonMeshAsset? { didSet { needsDisplay = true } }
    var slots: [OverlaySlot] = [] {
        didSet {
            if let dragState, !slots.contains(where: { $0.id == dragState.slotID }) { cancelDrag() }
            needsDisplay = true
        }
    }
    var selectedSlotID: UUID? { didSet { needsDisplay = true } }
    /// 图像库（第4条）：贴图预览要按`OverlaySlot.imageID`查到这张图的宽高比与落盘文件。
    var images: [PatternImage] = [] { didSet { needsDisplay = true } }
    /// 颜色预设（第4条）：`OverlayTintSource.randomList`里的`.preset(name)`要按名字查色值，
    /// 与`BalloonRenderer.setShapeOverlays`同一口径。
    var colorPresets: [ColorPreset] = [] { didSet { needsDisplay = true } }
    /// 真管线离屏渲染结果（图案批次7，`PatternRenderPreview`）：非nil时背景整张换成这张图，
    /// 不再画线稿轮廓与2D近似贴图；nil时（尚未渲染出来、或没有Metal设备）退回线稿+2D近似，
    /// 不留空白。渲染图按`geometry()`同一套相机参数出图，所以镜头对得上，切换时画面不跳。
    var realPreviewImage: CGImage? { didSet { needsDisplay = true } }
    var onSelect: (UUID?) -> Void = { _ in }
    var onMove: (_ id: UUID, _ anchorU: Double, _ anchorV: Double, _ boundaryDistance: Double) -> Void = { _, _, _, _ in }
    var onDelete: (UUID) -> Void = { _ in }
    /// `true`置顶（挪到数组末尾），`false`置底。
    var onReorder: (_ id: UUID, _ bringToFront: Bool) -> Void = { _, _ in }

    /// 没有可见贴图时的点选命中半径（点）：贴图本身按`OverlayPatchGeometry`精确命中，
    /// 这个半径只用来兜底（禁用/不透明度0/缺图像的叠加位，画布上什么都没画，仍要点得中）。
    private static let hitRadius: CGFloat = 12
    private var dragState: OverlayCanvasDragState?

    /// 画布y向下（方案§3.3假设的方向），与`OverlayCanvasGeometry`的公式对应。
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    private func geometry() -> OverlayCanvasGeometry? {
        guard let asset else { return nil }
        return OverlayCanvasGeometry(asset: asset, viewSize: bounds.size)
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.textBackgroundColor.setFill()
        bounds.fill()
        // 真管线整图优先于「有没有资产」判断：镜头与`geo`同一套参数
        // （`PatternRenderPreview`按同一个包围盒出图），有这张图就直接铺满画布，
        // 不需要再画线稿轮廓或2D近似贴图，也不必等`asset`/`geometry()`齐了才画。
        if let realPreviewImage {
            if let ctx = NSGraphicsContext.current?.cgContext {
                ctx.saveGState()
                ctx.translateBy(x: 0, y: bounds.height)
                ctx.scaleBy(x: 1, y: -1)
                ctx.draw(realPreviewImage, in: CGRect(origin: .zero, size: bounds.size))
                ctx.restoreGState()
            }
            return
        }
        guard let asset, let geo = geometry() else {
            drawPlaceholder()
            return
        }
        let outline = drawOutline(asset: asset, geo: geo)
        drawPatterns(asset: asset, geo: geo, outline: outline)
    }

    private func drawPlaceholder() {
        let text = L("没有可用的资产") as NSString
        let attrs: [NSAttributedString.Key: Any] = [.foregroundColor: NSColor.secondaryLabelColor]
        let size = text.size(withAttributes: attrs)
        text.draw(at: NSPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2), withAttributes: attrs)
    }

    /// 标准态轮廓：逐环连成闭合折线，even-odd填充让donut一类的孔正确镂空
    /// （`LoopInfo.kind`分`outer`/`hole`，even-odd不需要额外区分方向就能镂空）。
    @discardableResult
    private func drawOutline(asset: BalloonMeshAsset, geo: OverlayCanvasGeometry) -> NSBezierPath {
        let standard = asset.keyframes.standard
        let path = NSBezierPath()
        path.windingRule = .evenOdd
        for loop in asset.loops where loop.count >= 3 {
            var first = true
            for i in loop.start..<(loop.start + loop.count) where i < standard.count {
                let p = geo.pixel(fromWorld: standard[i])
                if first { path.move(to: p); first = false } else { path.line(to: p) }
            }
            path.close()
        }
        NSColor.controlBackgroundColor.setFill()
        path.fill()
        NSColor.secondaryLabelColor.setStroke()
        path.lineWidth = 1.5
        path.stroke()
        return path
    }

    /// 按叠加位参数把**真正的贴图**画出来（第4条）。
    ///
    /// 裁到轮廓之内：图案是印在球皮上的墨，球外不该有；这也让「拖到球边」时的观感与运行时一致。
    /// 画的顺序就是数组顺序（末尾最上，与`moveToFront`、`hitTest`同一口径）。
    /// `enabled == false`的位直接不画——需求方要的就是「改启用看得到预览变化」。
    private func drawPatterns(asset: BalloonMeshAsset, geo: OverlayCanvasGeometry, outline: NSBezierPath) {
        guard !slots.isEmpty, let ctx = NSGraphicsContext.current?.cgContext else { return }
        let byID = Dictionary(images.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for slot in slots where slot.enabled && slot.opacity > 0.001 {
            guard let entry = byID[slot.imageID],
                  let source = OverlayPatternPreview.image(for: slot.imageID),
                  let patch = OverlayPatternPreview.patchGeometry(slot: slot, imageAspect: entry.aspect,
                                                                  asset: asset, geo: geo),
                  patch.halfWidth > 0.25, patch.halfHeight > 0.25,
                  let ink = OverlayPatternPreview.inked(
                    source, mode: slot.tintMode,
                    tint: OverlayPatternPreview.tintColor(slot.tint, presets: colorPresets)) else { continue }
            ctx.saveGState()
            outline.addClip()
            ctx.setAlpha(CGFloat(Swift.min(Swift.max(slot.opacity, 0), 1)))
            ctx.translateBy(x: patch.center.x, y: patch.center.y)
            ctx.rotate(by: patch.rotation)
            // 画布`isFlipped`，CTM已经翻过一次y；`CGContext.draw`按y向上摆图，不再翻一次就是倒的。
            // 贴片矩形以原点为中心，所以翻转之后矩形本身落回原处，只有图内容正过来。
            ctx.scaleBy(x: 1, y: -1)
            ctx.draw(ink, in: CGRect(x: -patch.halfWidth, y: -patch.halfHeight,
                                     width: patch.halfWidth * 2, height: patch.halfHeight * 2))
            ctx.restoreGState()
        }
    }

    /// 命中测试：优先按贴图的真实几何（`OverlayPatchGeometry`，旋转矩形）判定，
    /// 与画出来的图案严格重合；贴图没画出来的位（禁用、不透明度0、缺图像文件）退回锚点附近
    /// 一个固定半径的兜底，否则那一位在画布上什么都没有、永远点不中（第16条第3项：删掉手柄之后
    /// 点选靠的就是图案本身，兜底半径保证「看不见的位」依然选得中，能在属性面板里重新启用它）。
    /// 重叠时「最上面的先命中」：数组末尾视为最上层（与`OverlaySlotEditor.moveToFront`同一口径）。
    func hitTest(at point: NSPoint, asset: BalloonMeshAsset, geo: OverlayCanvasGeometry) -> UUID? {
        let byID = Dictionary(images.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for slot in slots.reversed() {
            if let entry = byID[slot.imageID],
               let patch = OverlayPatternPreview.patchGeometry(slot: slot, imageAspect: entry.aspect,
                                                               asset: asset, geo: geo),
               slot.enabled, slot.opacity > 0.001, patch.halfWidth > 0.25, patch.halfHeight > 0.25 {
                // 转到贴片局部坐标系（先平移到中心，再按贴片旋转角的相反方向转回来）判断是否落在矩形内
                let dx = Double(point.x - patch.center.x), dy = Double(point.y - patch.center.y)
                let cosA = Foundation.cos(Double(-patch.rotation)), sinA = Foundation.sin(Double(-patch.rotation))
                let localX = dx * cosA - dy * sinA, localY = dx * sinA + dy * cosA
                if abs(localX) <= Double(patch.halfWidth), abs(localY) <= Double(patch.halfHeight) { return slot.id }
                continue
            }
            guard let world = asset.standardPoint(atUV: Vector2(x: slot.anchorU, y: slot.anchorV)) else { continue }
            let p = geo.pixel(fromWorld: world)
            let dx = point.x - p.x, dy = point.y - p.y
            if dx * dx + dy * dy <= Self.hitRadius * Self.hitRadius { return slot.id }
        }
        return nil
    }

    override func mouseDown(with event: NSEvent) {
        cancelDrag()
        window?.makeFirstResponder(self)
        let point = convert(event.locationInWindow, from: nil)
        guard let asset, let geo = geometry(), let hit = hitTest(at: point, asset: asset, geo: geo) else {
            onSelect(nil)
            return
        }
        onSelect(hit)
        guard let slot = slots.first(where: { $0.id == hit }) else { return }
        // 不可见位仍按锚点半径选中以便恢复启用，但不允许盲拖一个看不见的图案。
        guard let entry = images.first(where: { $0.id == slot.imageID }),
              slot.enabled, slot.opacity > 0.001,
              let patch = OverlayPatternPreview.patchGeometry(slot: slot, imageAspect: entry.aspect,
                                                               asset: asset, geo: geo),
              patch.halfWidth > 0.25, patch.halfHeight > 0.25 else { return }
        let center = patch.center
        dragState = OverlayCanvasDragState(slotID: hit,
                                           pointerOffset: CGPoint(x: point.x - center.x, y: point.y - center.y))
    }

    override func mouseDragged(with event: NSEvent) {
        guard let state = dragState,
              slots.contains(where: { $0.id == state.slotID }),
              let asset, let geo = geometry() else {
            cancelDrag()
            return
        }
        let point = convert(event.locationInWindow, from: nil)
        guard let anchor = state.anchor(at: point, geometry: geo, asset: asset) else { return }
        onMove(state.slotID, anchor.uv.x, anchor.uv.y, anchor.boundaryDistance)
    }

    override func mouseUp(with event: NSEvent) {
        cancelDrag()
    }

    override func cancelOperation(_ sender: Any?) {
        cancelDrag()
    }

    private func cancelDrag() {
        dragState = nil
    }

    override func rightMouseDown(with event: NSEvent) {
        cancelDrag()
        let point = convert(event.locationInWindow, from: nil)
        guard let asset, let geo = geometry(), let hit = hitTest(at: point, asset: asset, geo: geo) else { return }
        onSelect(hit)
        let menu = NSMenu()
        menu.autoenablesItems = false
        func item(_ title: String, _ action: Selector) -> NSMenuItem {
            let m = NSMenuItem(title: title, action: action, keyEquivalent: "")
            m.target = self
            m.representedObject = hit
            return m
        }
        menu.addItem(item(L("置顶"), #selector(bringToFrontAction(_:))))
        menu.addItem(item(L("置底"), #selector(sendToBackAction(_:))))
        menu.addItem(.separator())
        menu.addItem(item(L("删除"), #selector(deleteAction(_:))))
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }

    @objc private func bringToFrontAction(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID else { return }
        onReorder(id, true)
    }

    @objc private func sendToBackAction(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID else { return }
        onReorder(id, false)
    }

    @objc private func deleteAction(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID else { return }
        onDelete(id)
    }
}

/// 桥接进SwiftUI（方案§6.3：右键菜单与重叠命中测试必须是`NSView`，用`NSViewRepresentable`包一层）。
/// 位置拖动和属性面板数值都写入同一组平摊uv与边界距离。
struct OverlayCanvasRepresentable: NSViewRepresentable {
    var asset: BalloonMeshAsset?
    var slots: [OverlaySlot]
    var images: [PatternImage] = []
    var colorPresets: [ColorPreset] = []
    var selectedSlotID: UUID?
    /// 真管线离屏预览（图案批次7）：非nil时画布背景整张换成这张渲染图。
    var realPreviewImage: CGImage?
    var onSelect: (UUID?) -> Void
    var onMove: (_ id: UUID, _ anchorU: Double, _ anchorV: Double, _ boundaryDistance: Double) -> Void = { _, _, _, _ in }
    var onDelete: (UUID) -> Void
    var onReorder: (_ id: UUID, _ bringToFront: Bool) -> Void

    func makeNSView(context: Context) -> OverlayCanvasNSView {
        let view = OverlayCanvasNSView()
        apply(to: view)
        return view
    }

    func updateNSView(_ view: OverlayCanvasNSView, context: Context) {
        apply(to: view)
    }

    private func apply(to view: OverlayCanvasNSView) {
        view.asset = asset
        view.slots = slots
        view.images = images
        view.colorPresets = colorPresets
        view.selectedSlotID = selectedSlotID
        view.realPreviewImage = realPreviewImage
        view.onSelect = onSelect
        view.onMove = onMove
        view.onDelete = onDelete
        view.onReorder = onReorder
    }
}
