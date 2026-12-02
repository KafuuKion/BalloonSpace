import SwiftUI

private struct NozzleDragPreview {
    let anchor: CGPoint?
    var translation: CGSize

    init(start: CGPoint, translation: CGSize, layout: CustomShapeImportPreviewLayout, outer: [CGPoint]) {
        anchor = layout.nozzleBase(near: start, outer: outer).map(layout.screenPoint)
        self.translation = translation
    }
}

/// Hosts an independent editor. Nil options mean an unfinished selection and disable saving.
/// The caller explicitly saves a draft; this view never generates or registers an asset.
struct CustomShapeImportPreviewView: View {
    @State private var session: CustomShapeImportPreviewSession
    @GestureState private var dragPreview: NozzleDragPreview?
    @GestureState private var regionDragPreview: [CustomShapePoint]?
    private let markerRadius: CGFloat = 4
    @State private var message: String?
    private let fallbackTransitionHeightMeters: Double
    private let onOptionsChange: (CustomShapeImportOptions?) -> Void

    init(document: CustomShapeImportPreviewDocument, restoredOptions: CustomShapeImportOptions? = nil,
         fallbackTransitionHeightMeters: Double = CustomShapeImportOptions.StandardNeckConnection.defaults.transitionHeightMeters,
         onOptionsChange: @escaping (CustomShapeImportOptions?) -> Void = { _ in }) throws {
        _session = State(initialValue: try CustomShapeImportPreviewSession(document: document, restoredOptions: restoredOptions))
        self.fallbackTransitionHeightMeters = fallbackTransitionHeightMeters
        self.onOptionsChange = onOptionsChange
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L("选择气嘴与颈部")).font(.headline)
            Picker(L("选择方式"), selection: Binding(get: { session.mode }, set: { session.selectMode($0); publish() })) {
                Text(L("自动建议")).tag(CustomShapeImportPreviewSession.Mode.automatic)
                Text(L("手选气嘴")).tag(CustomShapeImportPreviewSession.Mode.nozzle)
                Text(L("保留原颈部")).tag(CustomShapeImportPreviewSession.Mode.region)
            }.pickerStyle(.segmented)
            Text(instructions).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            GeometryReader { geometry in
                if let layout = try? CustomShapeImportPreviewLayout(frame: session.document.frame, viewport: CGRect(origin: .zero, size: geometry.size)) {
                    Canvas { context, size in
                        var drawingContext = context
                        drawPreview(context: &drawingContext, layout: layout, size: size)
                    }
                        .background(Color.primary.opacity(0.04))
                        .contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance: 0)
                            .updating($dragPreview) { value, preview, _ in
                                guard session.mode == .nozzle else { return }
                                if preview == nil {
                                    preview = NozzleDragPreview(start: value.startLocation, translation: value.translation,
                                                                layout: layout, outer: session.document.outer)
                                } else {
                                    preview?.translation = value.translation
                                }
                            }
                            .updating($regionDragPreview) { value, preview, _ in
                                preview = session.closedRegionAfterDrag(from: value.startLocation, to: value.location,
                                                                        layout: layout, markerRadius: markerRadius)
                            }
                            .onEnded { value in finishGesture(value, layout: layout) })
                }
            }.frame(minHeight: 280, idealHeight: 360)
            Text(coordinateDescription).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
            if session.mode == .automatic {
                Button(L("采用建议位置并手动调整")) { perform { try session.useSuggestedNozzle() } }.disabled(session.document.suggestedNozzle == nil)
            } else if session.mode == .nozzle {
                if session.canUndoManualNozzle {
                    Button(L("撤销手选气嘴位置")) { session.undoManualNozzle(); publish() }
                } else if session.canUndoSuggestedNozzle {
                    Button(L("撤销采用建议位置")) { session.undoSuggestedNozzle(); publish() }
                }
            }
            if session.mode == .nozzle, session.nozzle != nil {
                HStack {
                    Text(L("切深（SVG单位）"))
                    TextField("", value: Binding(get: { connection.cutDepthSVGUnits }, set: { value in
                        perform { try session.setStandardNeckConnection(.init(cutDepthSVGUnits: value,
                            transitionHeightMeters: connection.transitionHeightMeters)) }
                    }), format: .number.precision(.fractionLength(0...10)))
                    .frame(width: 122).accessibilityLabel(L("切深（SVG单位）"))
                    Text(L("连接过渡高度（毫米）"))
                    TextField("", value: Binding(get: { connection.transitionHeightMeters * 1000 }, set: { value in
                        perform { try session.setStandardNeckConnection(.init(cutDepthSVGUnits: connection.cutDepthSVGUnits,
                            transitionHeightMeters: value / 1000)) }
                    }), format: .number)
                    .frame(width: 80).accessibilityLabel(L("连接过渡高度（毫米）"))
                }
            }
            if session.mode == .region {
                HStack {
                    Button(L("完成区域")) { perform { try session.completeRegion() } }.disabled(session.region.count < 3 || session.regionIsComplete)
                    Button(regionUndoTitle) { session.undoLastRegionEdit(); publish() }
                        .disabled(!session.canUndoRegionEdit)
                    Button(L("重新选择")) { session.resetRegion(); publish() }
                    Text(session.regionIsComplete ? L("区域已闭合") : String(format: L("已选%d个点"), session.region.count)).font(.caption)
                }
            }
            HStack {
                Text(L("颈部长度"))
                // A preserved SVG neck keeps its own length; generation only accepts 1.00×.
                Slider(value: Binding(get: { session.mode == .region ? 1 : session.neckLengthMultiplier },
                                      set: { value in perform { try session.setNeckLength(value) } }), in: 0.6...1.5)
                    .disabled(session.mode == .region)
                Text(String(format: "%.2f×", session.mode == .region ? 1 : session.neckLengthMultiplier)).monospacedDigit().frame(width: 55)
            }
            Text(L("默认使用标准气嘴，颈长1.0倍，可连续调整到0.6至1.5倍。保留原颈部时需检查选区是否可用；未完成检查前仅保存草稿。")).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if let message { Text(message).font(.callout).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
        }.padding().onAppear { publish() }
    }
    private var regionUndoTitle: String {
        if session.canUndoRegionReset { return L("撤销重新选择") }
        return session.canUndoClosedRegionMove ? L("撤销上次移动") : L("撤销上一点")
    }
    private var connection: CustomShapeImportOptions.StandardNeckConnection {
        session.connectionForEditing(transitionHeightMeters: fallbackTransitionHeightMeters)
    }
    private var instructions: String {
        switch session.mode {
        case .automatic: return L("圆点和箭头是建议的气嘴位置与朝向。可以采用建议后调整，也可以自己选择。最终可用性仍需检查。")
        case .nozzle: return L("从球身轮廓上的气嘴基点向外拖拽，松开时确定位置与朝向。再次拖拽可以修改。")
        case .region:
            if session.regionIsComplete { return L("拖动选区上的点可调整要保留的颈部区域。") }
            return L("依次点击原有颈部周围的点，再点击「完成区域」闭合多边形。选区应覆盖需要保留的颈部。")
        }
    }
    private var coordinateDescription: String {
        let f = session.document.frame
        let basis = f.basis == .svgViewBox ? L("SVG原坐标范围(viewBox)") : L("SVG原坐标范围(绘图边界)")
        return String(format: "%@: x %.4g…%.4g, y %.4g…%.4g", basis, f.minX, f.minX + f.width, f.minY, f.minY + f.height)
    }
    private func publish() {
        do { let options = try session.options(); message = nil; onOptionsChange(options) }
        catch { onOptionsChange(nil); message = errorText(error) }
    }
    private func perform(_ action: () throws -> Void) {
        do { try action(); publish() } catch { message = errorText(error) }
    }
    private func errorText(_ error: Error) -> String {
        if case CustomShapeError.invalidInput(let detail) = error { return L(detail) }
        return L("选择未完成，请检查气嘴方向或颈部区域。")
    }
    private func finishGesture(_ value: DragGesture.Value, layout: CustomShapeImportPreviewLayout) {
        switch session.mode {
        case .automatic: break
        case .nozzle:
            perform { try session.setNozzle(start: value.startLocation, end: value.location, layout: layout) }
        case .region:
            if session.regionIsComplete {
                if let updated = session.closedRegionAfterDrag(from: value.startLocation, to: value.location,
                                                               layout: layout, markerRadius: markerRadius) {
                    perform { try session.applyClosedRegionDrag(updated) }
                }
                return
            }
            guard layout.normalizedPoint(value.startLocation) != nil else { message = L("请在SVG坐标范围内选择，留白区域不能保存为选点。"); return }
            guard let end = layout.normalizedPoint(value.location) else { message = L("请在SVG坐标范围内选择，留白区域不能保存为选点。"); return }
            guard hypot(value.translation.width, value.translation.height) < 5 else { message = L("请逐点点击选择颈部区域。"); return }
            perform { try session.appendRegionPoint(end) }
        }
    }
    private func drawPreview(context: inout GraphicsContext, layout: CustomShapeImportPreviewLayout, size: CGSize) {
        var body = Path()
        for ring in [session.document.outer] + session.document.holes {
            guard let first = ring.first else { continue }
            body.move(to: layout.svgPoint(first))
            for point in ring.dropFirst() { body.addLine(to: layout.svgPoint(point)) }
            body.closeSubpath()
        }
        // Even-odd fill retains holes regardless of the reader's ring orientation.
        context.fill(body, with: .color(.accentColor.opacity(0.20)), style: FillStyle(eoFill: true))
        context.stroke(body, with: .color(.primary.opacity(0.8)), lineWidth: 1.5)
        context.stroke(Path(layout.drawingRect), with: .color(.secondary.opacity(0.25)), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
        let regionPoints = regionDragPreview ?? session.region
        if session.mode == .region, let first = regionPoints.first {
            var region = Path(); region.move(to: layout.screenPoint(first))
            for point in regionPoints.dropFirst() { region.addLine(to: layout.screenPoint(point)) }
            if session.regionIsComplete { region.closeSubpath(); context.fill(region, with: .color(.orange.opacity(0.25))) }
            context.stroke(region, with: .color(.orange), lineWidth: 2)
            for point in regionPoints { marker(context: &context, at: layout.screenPoint(point), color: .orange) }
        }
        let selection = session.mode == .automatic ? session.document.suggestedNozzle : session.nozzle
        if session.mode != .region, case .nozzle(let base, let dx, let dy) = selection {
            let start = layout.screenPoint(base)
            let screenDX = dx * layout.drawingRect.width, screenDY = dy * layout.drawingRect.height
            let norm = hypot(screenDX, screenDY)
            if norm > 0 {
                let ux = screenDX / norm, uy = screenDY / norm
                // Leave room for the arrowhead and stroke when the nozzle faces a canvas edge.
                let bounds = CGRect(origin: .zero, size: size).insetBy(dx: 6, dy: 6)
                let edgeX = ux < 0 ? bounds.minX : bounds.maxX
                let edgeY = uy < 0 ? bounds.minY : bounds.maxY
                let availableX = ux == 0 ? CGFloat.infinity : (edgeX - start.x) / ux
                let availableY = uy == 0 ? CGFloat.infinity : (edgeY - start.y) / uy
                let length = min(48, availableX, availableY)
                let end = CGPoint(x: start.x + ux * length, y: start.y + uy * length)
                arrow(context: &context, start: start, end: end, color: session.mode == .automatic ? .secondary : .orange)
            }
        }
        if session.mode == .nozzle, let preview = dragPreview, let start = preview.anchor {
            let end = CGPoint(x: start.x + preview.translation.width, y: start.y + preview.translation.height)
            arrow(context: &context, start: start, end: end, color: .orange)
        }
    }
    private func marker(context: inout GraphicsContext, at point: CGPoint, color: Color) {
        context.fill(Path(ellipseIn: CGRect(x: point.x - markerRadius, y: point.y - markerRadius,
                                           width: 2 * markerRadius, height: 2 * markerRadius)), with: .color(color))
    }
    private func arrow(context: inout GraphicsContext, start: CGPoint, end: CGPoint, color: Color) {
        let dx = end.x - start.x, dy = end.y - start.y, length = hypot(dx, dy)
        guard length > 0 else { return }
        var path = Path(); path.move(to: start); path.addLine(to: end)
        let ux = dx / length, uy = dy / length
        path.move(to: CGPoint(x: end.x - 9 * ux + 5 * uy, y: end.y - 9 * uy - 5 * ux)); path.addLine(to: end)
        path.addLine(to: CGPoint(x: end.x - 9 * ux - 5 * uy, y: end.y - 9 * uy + 5 * ux))
        context.stroke(path, with: .color(color), lineWidth: 2); marker(context: &context, at: start, color: color)
    }
}
