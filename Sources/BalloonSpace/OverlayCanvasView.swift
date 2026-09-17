import AppKit
import SwiftUI
import BalloonCore

/// 图案批次5「设置界面」的可视化拖拽画布（方案§6.2/§6.3、决策195「批次5必须接的口」）。
///
/// 本文件分三层，各自的可验证程度不同（今晚锁屏、没有`NSWindow`，见任务约束）：
/// 1. `OverlayCanvasGeometry`与`BalloonMeshAsset.standardPoint(atUV:)`：纯几何，**可以**在无屏环境
///    下单元测试（画布像素→世界→uv→世界→画布像素的往返误差）。
/// 2. `OverlaySlotEditor`/`PatternLibraryEditor`：图像库与叠加位列表的增删改，纯数据操作，
///    不依赖`NSView`，同样可以单测。
/// 3. `OverlayCanvasNSView`/`OverlayCanvasRepresentable`：真正的`NSView`与拖拽交互，
///    只能验编译，排版与手感要等需求方解锁设备后现场看。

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
        origin = Vector2(x: box.min.x - pad, y: box.min.y - pad)
        span = Vector2(x: w + 2 * pad, y: h + 2 * pad)
        self.viewSize = viewSize
    }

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
    static func remove(imageID: UUID, images: inout [PatternImage], overlays: inout [String: ShapeOverlayConfig]) {
        images.removeAll { $0.id == imageID }
        for key in overlays.keys {
            overlays[key]?.slots.removeAll { $0.imageID == imageID }
        }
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

// MARK: - 3. NSView：可视化拖拽（只能验编译，排版待需求方在场时看）

/// 画布上的一次拖拽结束事件：把画布点换成平摊uv+boundaryDistance之后回调给SwiftUI一侧提交。
typealias OverlayCanvasMoveHandler = (_ id: UUID, _ anchorU: Double, _ anchorV: Double, _ boundaryDistance: Double) -> Void

/// 标准态轮廓 + 可拖拽手柄。用`NSView`而不是SwiftUI（方案§6.3）：右键菜单、重叠手柄的命中测试
/// 「最上层先命中」都要靠自己实现，`Button`/`DragGesture`收不到右键、也不方便控制命中优先级。
///
/// **背景简化为标准态轮廓线稿，不是真管线渲染**：方案§6.3原文要求画布背景走真正的Metal管线
/// （材质/花纹/图案的所见即所得）。批次5按编排者的任务描述简化成「读`MeshAsset`的标准态顶点
/// 画轮廓」——今晚没有`NSWindow`，界面排版本来就要等需求方在场再看一遍，这一步简化不影响
/// 「坐标换算对不对」这个能验证的部分，也不影响后续换成真管线背景（届时只需替换`draw(_:)`
/// 里画轮廓的那几行，手柄与交互逻辑不用动）。真管线背景留给批次6或需求方在场时再补。
final class OverlayCanvasNSView: NSView {
    var asset: BalloonMeshAsset? { didSet { needsDisplay = true } }
    var slots: [OverlaySlot] = [] { didSet { needsDisplay = true } }
    var selectedSlotID: UUID? { didSet { needsDisplay = true } }
    var onSelect: (UUID?) -> Void = { _ in }
    var onMove: OverlayCanvasMoveHandler = { _, _, _, _ in }
    var onDelete: (UUID) -> Void = { _ in }
    /// `true`置顶（挪到数组末尾），`false`置底。
    var onReorder: (_ id: UUID, _ bringToFront: Bool) -> Void = { _, _ in }

    private var draggingID: UUID?
    private var draggingLastValidUV: Vector2?
    private var draggingBoundaryDistance: Double = 1
    /// 命中判定半径（点），比画出来的手柄稍大一点，方便点中。
    private static let hitRadius: CGFloat = 12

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
        guard let asset, let geo = geometry() else {
            drawPlaceholder()
            return
        }
        drawOutline(asset: asset, geo: geo)
        drawHandles(asset: asset, geo: geo)
    }

    private func drawPlaceholder() {
        let text = L("没有可用的资产") as NSString
        let attrs: [NSAttributedString.Key: Any] = [.foregroundColor: NSColor.secondaryLabelColor]
        let size = text.size(withAttributes: attrs)
        text.draw(at: NSPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2), withAttributes: attrs)
    }

    /// 标准态轮廓：逐环连成闭合折线，even-odd填充让donut一类的孔正确镂空
    /// （`LoopInfo.kind`分`outer`/`hole`，even-odd不需要额外区分方向就能镂空）。
    private func drawOutline(asset: BalloonMeshAsset, geo: OverlayCanvasGeometry) {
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
    }

    private func drawHandles(asset: BalloonMeshAsset, geo: OverlayCanvasGeometry) {
        for slot in slots {
            guard let world = asset.standardPoint(atUV: Vector2(x: slot.anchorU, y: slot.anchorV)) else { continue }
            let p = geo.pixel(fromWorld: world)
            let selected = slot.id == selectedSlotID
            let radius: CGFloat = selected ? 8 : 6
            let rect = NSRect(x: p.x - radius, y: p.y - radius, width: radius * 2, height: radius * 2)
            (selected ? NSColor.controlAccentColor : NSColor.systemOrange).setFill()
            NSBezierPath(ovalIn: rect).fill()
            let ring = NSBezierPath(ovalIn: rect)
            ring.lineWidth = 1
            NSColor.white.setStroke()
            ring.stroke()
            // 中心十字：圆点本身有半径，容易被误当成"锚点在圆周上"
            let cross = NSBezierPath()
            cross.move(to: CGPoint(x: p.x - radius - 3, y: p.y)); cross.line(to: CGPoint(x: p.x + radius + 3, y: p.y))
            cross.move(to: CGPoint(x: p.x, y: p.y - radius - 3)); cross.line(to: CGPoint(x: p.x, y: p.y + radius + 3))
            cross.lineWidth = 1
            NSColor.labelColor.setStroke()
            cross.stroke()
        }
    }

    /// 重叠手柄「最上面的先命中」：数组末尾视为最上层（与`OverlaySlotEditor.moveToFront`同一口径）。
    private func hitTest(at point: NSPoint, asset: BalloonMeshAsset, geo: OverlayCanvasGeometry) -> UUID? {
        for slot in slots.reversed() {
            guard let world = asset.standardPoint(atUV: Vector2(x: slot.anchorU, y: slot.anchorV)) else { continue }
            let p = geo.pixel(fromWorld: world)
            let dx = point.x - p.x, dy = point.y - p.y
            if dx * dx + dy * dy <= Self.hitRadius * Self.hitRadius { return slot.id }
        }
        return nil
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let point = convert(event.locationInWindow, from: nil)
        guard let asset, let geo = geometry(), let hit = hitTest(at: point, asset: asset, geo: geo) else {
            onSelect(nil)
            return
        }
        draggingID = hit
        onSelect(hit)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let draggingID, let asset, let geo = geometry() else { return }
        let point = convert(event.locationInWindow, from: nil)
        let world = geo.worldPoint(fromPixel: point)
        // 落在球外：`uv(atStandardPoint:)`返回nil，手柄留在最后一个合法位置，不跟着光标飞出去
        // （方案§3.3第③步的既定行为：「编辑器据此拒绝放置、把手柄吸回球内」）。
        guard let (uv, bd) = asset.uv(atStandardPoint: world) else { return }
        draggingLastValidUV = uv
        draggingBoundaryDistance = bd
        // 拖拽过程中只更新本地视图状态做即时反馈，不逐像素回调`onMove`：那会在每一次鼠标移动
        // 事件里都写一次`AppSettings`、触发一次`SettingsStore.didChange`通知与一次纹理/预解析
        // 重建（`AppDelegate.applyOverlaySettings`），拖一下手柄没必要付这个代价。真正提交
        // 在`mouseUp`里做一次。
        if let idx = slots.firstIndex(where: { $0.id == draggingID }) {
            slots[idx].anchorU = uv.x
            slots[idx].anchorV = uv.y
            slots[idx].boundaryDistance = bd
            needsDisplay = true
        }
    }

    override func mouseUp(with event: NSEvent) {
        defer { draggingID = nil; draggingLastValidUV = nil }
        guard let draggingID, let uv = draggingLastValidUV else { return }
        onMove(draggingID, uv.x, uv.y, draggingBoundaryDistance)
    }

    override func rightMouseDown(with event: NSEvent) {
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

/// 桥接进SwiftUI（方案§6.3：可视化拖拽必须是`NSView`，用`NSViewRepresentable`包一层）。
struct OverlayCanvasRepresentable: NSViewRepresentable {
    var asset: BalloonMeshAsset?
    var slots: [OverlaySlot]
    var selectedSlotID: UUID?
    var onSelect: (UUID?) -> Void
    var onMove: OverlayCanvasMoveHandler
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
        view.selectedSlotID = selectedSlotID
        view.onSelect = onSelect
        view.onMove = onMove
        view.onDelete = onDelete
        view.onReorder = onReorder
    }
}
