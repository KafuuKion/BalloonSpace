import AppKit
import SwiftUI

/// Embedded future settings pane. It creates no window and sends no WorldCommand.
@MainActor
final class PressureCalibrationViewController: NSViewController {
    private var model: PressureCalibrationSettings
    private let apply: (PressureConfiguration) throws -> Void
    private let revoke: () throws -> Void
    private let consumerAvailable: Bool
    private let supportedModes: [PressureMode]
    private let saveModePreference: (PressureMode) throws -> Void
    private let saveConfiguration: (PressureConfiguration) throws -> Void
    private var cancelled = false
    private var statusKey = "功能默认关闭。先测量普通点击，再测量舒适重按。"
    private let status = NSTextField(wrappingLabelWithString: "")
    private let values = NSTextField(labelWithString: "")
    private let help = NSTextField(wrappingLabelWithString: "")
    private let availability = NSTextField(wrappingLabelWithString: "")
    private let mode = NSPopUpButton()
    private let multiplierLabel = NSTextField(labelWithString: "")
    private let multiplierValue = NSTextField(labelWithString: "")
    private let multiplier = NSSlider(value: 1, minValue: PressureConfiguration.multiplierRange.lowerBound,
                                      maxValue: PressureConfiguration.multiplierRange.upperBound,
                                      target: nil, action: nil)
    private let enabled = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let install = NSButton(title: "", target: nil, action: nil)
    private let cancel = NSButton(title: "", target: nil, action: nil)
    private lazy var pad = PressureCalibrationSurface(frame: .zero, profile: model.draft.profile, maximumEventAge:model.configuration.maxSampleAge) { [weak self] kind, sample, now in
        guard let self, !self.cancelled else { throw PressureCalibrationSettings.Failure.calibrationRequired }
        try self.model.mark(kind, sample: sample, now: now, acceptedHeldState:true)
        self.refresh()
    }

    init(profile: PressureProfile, consumerAvailable: Bool = false, supportedModes: [PressureMode] = [.depthPress, .amplify],
         preferredMode: PressureMode = .depthPress,
         initialConfiguration: PressureConfiguration? = nil,
         saveModePreference: @escaping (PressureMode) throws -> Void = { _ in },
         saveConfiguration: @escaping (PressureConfiguration) throws -> Void = { _ in },
         apply: @escaping (PressureConfiguration) throws -> Void,
         revoke: @escaping () throws -> Void) throws {
        let initial = try PressureCalibrationSettings(profile: profile, preferredMode: preferredMode,
                                                      initialConfiguration: initialConfiguration)
        // A previously configured host must match the initial state (OFF for fresh calibration,
        // or the validated restored configuration when reopening Settings).
        try apply(initial.configuration)
        model = initial
        self.saveModePreference = saveModePreference
        self.saveConfiguration = saveConfiguration
        self.apply = apply; self.revoke = revoke; self.consumerAvailable = consumerAvailable; self.supportedModes = supportedModes
        if initial.configuration.enabled {
            statusKey = "已按明确选择开启。"
        } else if initial.hasInstalledRange {
            statusKey = "校准已安装，效果仍关闭。重按值必须高于普通点击值。"
        }
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { return nil }

    static func bound<Target: Equatable>(to host: AppKitPressureHost<Target>,
                             calibration: AppKitPressureHost<Target>.Coordinator.Calibration,
                             consumerAvailable: Bool = false) throws -> PressureCalibrationViewController {
        try PressureCalibrationViewController(profile: host.calibrationProfile(for: calibration),
            consumerAvailable: consumerAvailable,
            apply: { try host.configure($0, for: calibration) },
            revoke: { try host.invalidateCalibration(calibration) })
    }

    override func loadView() {
        view = NSView()
        mode.addItems(withTitles: [L("按压（纵深）"), L("加力（当前动作）")])
        mode.target = self; mode.action = #selector(modeChanged)
        enabled.target = self; enabled.action = #selector(enableChanged)
        multiplier.target = self; multiplier.action = #selector(multiplierChanged)
        multiplier.isContinuous = false
        multiplier.widthAnchor.constraint(greaterThanOrEqualToConstant: 180).isActive = true
        install.target = self; install.action = #selector(installCalibration)
        cancel.target = self; cancel.action = #selector(cancelCalibration)
        let controls = NSStackView(views: [mode, enabled])
        controls.orientation = .horizontal; controls.spacing = 10
        let response = NSStackView(views: [multiplierLabel, multiplier, multiplierValue])
        response.orientation = .horizontal; response.alignment = .centerY; response.spacing = 10
        let actions = NSStackView(views: [install, cancel])
        actions.orientation = .horizontal; actions.spacing = 10
        let stack = NSStackView(views: [help, pad, values, controls, response, actions, availability, status])
        stack.orientation = .vertical; stack.alignment = .leading; stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
            stack.topAnchor.constraint(equalTo: view.topAnchor, constant: 12),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: view.bottomAnchor, constant: -12),
            pad.heightAnchor.constraint(equalToConstant: 96),
            pad.widthAnchor.constraint(equalTo: stack.widthAnchor)
        ])
        refreshLocalizedInterface()
    }

    func refreshLocalizedInterface() {
        guard isViewLoaded else { return }
        mode.item(at: 0)?.title = L("按压（纵深）")
        mode.item(at: 1)?.title = L("加力（当前动作）")
        enabled.title = L("启用压力效果")
        multiplierLabel.stringValue = L("压力响应倍率")
        multiplier.setAccessibilityLabel(multiplierLabel.stringValue)
        install.title = L("安装校准（保持关闭）")
        cancel.title = L("取消校准并关闭")
        help.stringValue = L("在下方区域按住触摸板：按 B 标记普通点击，按 R 标记舒适重按。无需最大力度。数值是相对压力，不是牛顿或硬件安全力。")
        availability.stringValue = L(consumerAvailable
            ? "选择模式不会自动开启；校准安装后仍保持关闭。"
            : "校准组件可独立准备；当前尚未接入实际气球压力效果，启用不可用。")
        pad.needsDisplay = true
        refresh()
    }

    private func applyAndSave(_ next: PressureConfiguration) throws {
        let previous = model.configuration
        try apply(next)
        do { try saveConfiguration(next) }
        catch {
            try? apply(previous)
            throw error
        }
    }

    private func refresh() {
        func display(_ value: Double?) -> String { value.map { String(format: "%.3f", $0) } ?? L("未标记") }
        values.stringValue = String(format: L("普通点击：%@；舒适重按：%@"),
                                    display(model.ordinary), display(model.comfortable))
        status.stringValue = L(statusKey)
        mode.selectItem(at: model.configuration.mode == .depthPress ? 0 : 1)
        mode.isEnabled = !cancelled
        multiplier.isEnabled = !cancelled && consumerAvailable
        multiplier.doubleValue = model.configuration.multiplier
        multiplierValue.stringValue = String(format: "%.2f×", locale: .current, model.configuration.multiplier)
        enabled.state = !cancelled && model.configuration.enabled ? .on : .off
        enabled.isEnabled = !cancelled && model.hasInstalledRange && consumerAvailable && supportedModes.contains(model.configuration.mode)
        install.isEnabled = !cancelled && model.draft.ordinary != nil && model.draft.comfortable != nil
    }
    @objc private func modeChanged() {
        do {
            let selected: PressureMode = mode.indexOfSelectedItem == 0 ? .depthPress : .amplify
            if model.configuration.enabled && !supportedModes.contains(selected) {
                try model.setEnabled(false, apply: applyAndSave)
            }
            let previous = model.configuration
            try model.selectMode(selected) { next in
                try apply(next)
                do {
                    try saveModePreference(selected)
                    try saveConfiguration(next)
                } catch {
                    try? apply(previous)
                    throw error
                }
            }
            statusKey = "模式已选择；不会自动开启效果。"
        } catch { statusKey = "未应用模式：校准已失效或主机拒绝，请重新进入校准。" }
        refresh()
    }
    @objc private func multiplierChanged() {
        guard !cancelled, consumerAvailable else { refresh(); return }
        do { try model.setMultiplier(multiplier.doubleValue, apply: applyAndSave) }
        catch { statusKey = "未应用压力倍率，请重新进入校准。" }
        refresh()
    }

    @objc private func enableChanged() {
        guard consumerAvailable, supportedModes.contains(model.configuration.mode), !cancelled else { refresh(); return }
        do {
            try model.setEnabled(enabled.state == .on, apply: applyAndSave)
            statusKey = model.configuration.enabled ? "已按明确选择开启。" : "已关闭压力效果。"
        } catch { statusKey = "未开启：校准上下文已失效，请重新进入校准。" }
        refresh()
    }
    @objc private func installCalibration() {
        guard !cancelled, let low = model.draft.ordinary, let high = model.draft.comfortable else { return }
        do {
            // Engineering initial relative hysteresis, not a physical safety limit
            // or user-mandated constant; existing mapper validates the measured range.
            try model.install(hysteresis: (high - low) * 0.05, apply: applyAndSave)
            statusKey = "校准已安装，效果仍关闭。重按值必须高于普通点击值。"
        } catch { statusKey = "未安装：请确认舒适重按高于普通点击，且校准上下文仍有效。" }
        refresh()
    }

    var isSessionActive: Bool { !cancelled }

    @objc private func cancelCalibration() { invalidate() }
    func invalidate(preservePersisted: Bool = false) {
        guard !cancelled else { return }
        cancelled = true; pad.invalidate()
        // Revoke even if a configuration callback has failed. Do not re-enable
        // or mint a replacement calibration behind the user's back.
        do { try revoke(); statusKey = "校准已取消，压力效果关闭。重新校准需重新进入此页面。" }
        catch { statusKey = "此校准上下文已失效；本面板已停用。" }
        if !preservePersisted {
            var cleared = PressureConfiguration()
            cleared.mode = model.configuration.mode
            try? saveConfiguration(cleared)
        }
        refresh()
    }
    func dismissPane() {
        pad.endCapture()
        // Installed configuration belongs to the real balloon surface, not this
        // settings page. Closing settings must not silently turn it off.
        if !model.hasInstalledRange { invalidate() }
    }
    override func viewDidDisappear() { dismissPane(); super.viewDidDisappear() }
}

@MainActor
struct PressureCalibrationPane: NSViewControllerRepresentable {
    let controller: PressureCalibrationViewController
    func makeNSViewController(context: Context) -> PressureCalibrationViewController { controller }
    func updateNSViewController(_ nsViewController: PressureCalibrationViewController, context: Context) {}
    static func dismantleNSViewController(_ controller: PressureCalibrationViewController, coordinator: ()) { controller.dismissPane() }
}
