import AppKit

/// Calibration pad embedded in Settings.
/// This dedicated calibration pad never forwards mouse events to balloon input.
/// B = mark ordinary click; R = mark comfortable press, while still holding.
/// The owner supplies the actual calibration profile and model callbacks.
@MainActor
final class PressureCalibrationSurface: NSView {
    private let profile: PressureProfile
    private let maximumEventAge: Double
    private let mark: (PressureCalibrationDraft.Mark, PressureEventValue, Double) throws -> Void
    private var latest: PressureEventValue?
    private var sequence: UInt64 = 0
    private var down = false
    private var sequenceStartedAt = 0.0
    private var valid = true
    private enum Message {
        case instruction(String)
        case reading(Double)

        var localized: String {
            switch self {
            case let .instruction(key): return L(key)
            case let .reading(pressure):
                return String(format: L("相对压力 %@。按 B / R 标记；不是牛顿或安全力。"),
                              String(format: "%.3f", pressure))
            }
        }
    }

    private var message = Message.instruction("在此按住触摸板：普通力度时按 B；舒适重按时按 R。无需最大力度。")

    init(frame: NSRect, profile: PressureProfile, maximumEventAge: Double,
         mark: @escaping (PressureCalibrationDraft.Mark, PressureEventValue, Double) throws -> Void) {
        self.profile = profile; self.mark = mark; self.maximumEventAge = maximumEventAge
        super.init(frame: frame)
        // View-local, set BEFORE any gesture. Never calls NSPressureConfiguration.set(),
        // writes system preferences, or changes the existing balloon overlay.
        let behavior: NSEvent.PressureBehavior
        switch profile.behavior {
        case .click: behavior = .primaryClick
        case .generic: behavior = .primaryGeneric
        case .accelerator: behavior = .primaryAccelerator
        case .deepClick: behavior = .primaryDeepClick
        case .deepDrag: behavior = .primaryDeepDrag
        case .unavailable: behavior = .unknown
        }
        pressureConfiguration = NSPressureConfiguration(pressureBehavior: behavior)
    }
    required init?(coder: NSCoder) { return nil }
    override var acceptsFirstResponder: Bool { true }
    override func mouseDown(with event: NSEvent) {
        clearSample()
        guard valid else { return }
        guard sequence < UInt64.max else { message = .instruction("请关闭并重新打开校准。"); needsDisplay = true; return }
        sequence += 1; down = true; sequenceStartedAt=event.timestamp
        // User explicitly clicked this settings pad, not a passive overlay.
        window?.makeFirstResponder(self)
        message = .instruction("保持按住，按 B 标记普通点击，或按 R 标记舒适重按。")
        needsDisplay = true
    }
    override func mouseUp(with event: NSEvent) { clearSample() }
    override func pressureChange(with event: NSEvent) {
        guard down, event.type == .pressure, event.timestamp >= sequenceStartedAt else { return }
        if event.stage == 0 { clearSample(); return }
        guard event.stage == profile.selectedStage,
              Self.kind(event.pressureBehavior) == profile.behavior else {
            latest = nil
            message = .instruction("压力阶段或模式改变，请重新校准；不会混合不同阶段。")
            needsDisplay = true; return
        }
        let now=ProcessInfo.processInfo.systemUptime
        guard event.timestamp.isFinite, now>=event.timestamp,
              now-event.timestamp<=maximumEventAge,
              latest.map({event.timestamp >= $0.timestamp}) ?? true else { return }
        latest = PressureEventValue(sequence: sequence, scope: profile.scope,
            timestamp: event.timestamp, pressure: Double(event.pressure), stage: event.stage,
            stageTransition: Double(event.stageTransition), behavior: profile.behavior)
        message = .reading(Double(event.pressure))
        needsDisplay = true
    }
    private static func calibrationKey(for event: NSEvent) -> String? {
        guard event.modifierFlags.intersection([.command, .control, .option]).isEmpty,
              let key = event.charactersIgnoringModifiers?.lowercased(),
              key == "b" || key == "r" else { return nil }
        return key
    }

    func handlesCalibrationKey(_ event: NSEvent) -> Bool {
        valid && down && Self.calibrationKey(for: event) != nil
    }

    override func keyDown(with event: NSEvent) {
        guard let key = Self.calibrationKey(for: event) else {
            super.keyDown(with: event); return
        }
        guard down, let latest else {
            message = .instruction("尚无当前按压数据；请保持按住校准区域。"); needsDisplay = true; return
        }
        do {
            try mark(key == "b" ? .ordinaryClick : .comfortablePress,
                     latest, ProcessInfo.processInfo.systemUptime)
            message = .instruction(key == "b" ? "普通点击已标记；松开后再测舒适重按。" : "舒适重按已标记。请审阅范围；功能仍未开启。")
        } catch {
            message = .instruction("未记录：样本已过期或校准上下文变化，请重新按压。")
        }
        needsDisplay = true
    }
    override func resignFirstResponder() -> Bool { clearSample(); return super.resignFirstResponder() }
    override func viewWillMove(toWindow newWindow: NSWindow?) {
        clearSample(); super.viewWillMove(toWindow: newWindow)
    }
    func endCapture() { clearSample() }
    func invalidate() { valid = false; clearSample() }
    private func clearSample() {
        down = false; latest = nil; needsDisplay = true
    }
    override func draw(_ dirtyRect: NSRect) {
        NSColor.controlBackgroundColor.setFill(); bounds.fill()
        let inset = bounds.insetBy(dx: 12, dy: 12)
        (message.localized as NSString).draw(in: inset, withAttributes: [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.labelColor])
    }
    private static func kind(_ value: NSEvent.PressureBehavior) -> PressureBehaviorKind {
        switch value {
        case .primaryClick: return .click
        case .primaryGeneric: return .generic
        case .primaryAccelerator: return .accelerator
        case .primaryDeepClick: return .deepClick
        case .primaryDeepDrag: return .deepDrag
        default: return .unavailable
        }
    }
}
