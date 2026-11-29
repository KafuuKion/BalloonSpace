import AppKit
import Carbon.HIToolbox
import BalloonCore

/// 快捷键（需求4.1.4.5）：全局快捷键用Carbon的`RegisterEventHotKey`（不需要辅助功能授权，
/// 与`NSEvent`全局监视器相比也不会漏掉被其他应用吃掉的组合）；非全局时用本地监视器，只在应用有焦点时响应。
///
/// 冲突检测：勾选「全局快捷键」时做一次性检查，注册失败的项记进`conflicts`供设置界面高亮，
/// 本次只注册未冲突的（需求原文）。
final class HotkeyManager {
    /// 触发回调。
    var perform: ((HotkeyAction) -> Void)?
    /// 上次应用设置时检测到冲突的动作（设置界面高亮用）。
    private(set) var conflicts: Set<HotkeyAction> = []

    private var registered: [EventHotKeyRef?] = []
    private var actionByID: [UInt32: HotkeyAction] = [:]
    private var localMonitor: Any?
    private var handler: EventHandlerRef?
    private var nextID: UInt32 = 1
    private var bindings: [HotkeyAction: HotkeyBinding] = [:]
    private var globalEnabled = false

    private static let signature: OSType = 0x424C4E53  // 'BLNS'

    deinit { unregisterAll() }

    /// Release registrations while an optional input surface is hidden.
    /// A later apply(settings:) reinstalls the user's unchanged bindings.
    func stop() { unregisterAll() }

    /// 按设置重新注册全部快捷键。
    func apply(settings: AppSettings) {
        unregisterAll()
        conflicts.removeAll()
        bindings = [:]
        for (key, binding) in settings.hotkeys {
            guard let action = HotkeyAction(rawValue: key) else { continue }
            bindings[action] = binding
        }
        globalEnabled = settings.globalHotkeys
        guard !bindings.isEmpty else { return }
        if globalEnabled {
            installCarbonHandler()
            for (action, binding) in bindings.sorted(by: { $0.key.rawValue < $1.key.rawValue }) {
                if !registerGlobal(action: action, binding: binding) { conflicts.insert(action) }
            }
        } else {
            localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
                guard let self else { return event }
                return self.handleLocal(event) ? nil : event
            }
        }
    }

    /// 检查一个候选绑定是否与已注册的冲突（设置界面录入时即时提示）。
    func wouldConflict(_ binding: HotkeyBinding, excluding action: HotkeyAction?) -> Bool {
        for (a, b) in bindings where a != action {
            if b == binding { return true }
        }
        return false
    }

    // MARK: - 本地

    static func shortcutModifiers(_ flags: NSEvent.ModifierFlags) -> UInt {
        flags.intersection(.deviceIndependentFlagsMask).subtracting(.capsLock).rawValue
    }

    private func handleLocal(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let mods = Self.shortcutModifiers(flags)
        // Preserve distinct bindings saved by earlier versions when there is an exact match.
        let exact = bindings.first { $0.value.keyCode == event.keyCode && $0.value.modifiers == flags.rawValue }
        let match = exact ?? bindings.first {
            $0.value.keyCode == event.keyCode
                && Self.shortcutModifiers(.init(rawValue: $0.value.modifiers)) == mods
        }
        guard let match else { return false }
        let responder = (event.window ?? NSApp?.keyWindow)?.firstResponder
        if (responder as? HotkeyRecorderNSView)?.isRecording == true { return false }
        if let calibration = responder as? PressureCalibrationSurface,
           MainActor.assumeIsolated({ calibration.handlesCalibrationKey(event) }) { return false }
        // These are the native Edit menu equivalents. Leave them to AppKit
        // only for the actual text responder; other custom chords still fire.
        if let editor = responder as? NSTextView,
           let key = event.charactersIgnoringModifiers?.lowercased() {
            if mods == NSEvent.ModifierFlags.command.rawValue {
                if editor.isSelectable && (key == "a" || key == "c") { return false }
                if editor.isEditable && (key == "x" || key == "v" || key == "z") { return false }
            }
            let redoModifiers = NSEvent.ModifierFlags([.command, .shift]).rawValue
            if editor.isEditable && key == "z" && mods == redoModifiers { return false }
        }
        perform?(match.key)
        return true
    }

    // MARK: - 全局

    private func installCarbonHandler() {
        guard handler == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let callback: EventHandlerUPP = { _, event, userData in
            guard let event, let userData else { return noErr }
            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                           nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID)
            guard status == noErr else { return noErr }
            let manager = Unmanaged<HotkeyManager>.fromOpaque(userData).takeUnretainedValue()
            if let action = manager.actionByID[hotKeyID.id] {
                DispatchQueue.main.async { manager.perform?(action) }
            }
            return noErr
        }
        InstallEventHandler(GetApplicationEventTarget(), callback, 1, &spec,
                            Unmanaged.passUnretained(self).toOpaque(), &handler)
    }

    private func registerGlobal(action: HotkeyAction, binding: HotkeyBinding) -> Bool {
        let id = nextID
        nextID += 1
        var ref: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: HotkeyManager.signature, id: id)
        let status = RegisterEventHotKey(UInt32(binding.keyCode), HotkeyManager.carbonModifiers(binding.modifiers),
                                         hotKeyID, GetApplicationEventTarget(), 0, &ref)
        guard status == noErr, let ref else { return false }
        registered.append(ref)
        actionByID[id] = action
        return true
    }

    private func unregisterAll() {
        for ref in registered where ref != nil { UnregisterEventHotKey(ref) }
        registered.removeAll()
        actionByID.removeAll()
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        localMonitor = nil
    }

    /// `NSEvent.ModifierFlags`到Carbon修饰键位。
    static func carbonModifiers(_ raw: UInt) -> UInt32 {
        let flags = NSEvent.ModifierFlags(rawValue: raw)
        var out: UInt32 = 0
        if flags.contains(.command) { out |= UInt32(cmdKey) }
        if flags.contains(.shift) { out |= UInt32(shiftKey) }
        if flags.contains(.option) { out |= UInt32(optionKey) }
        if flags.contains(.control) { out |= UInt32(controlKey) }
        return out
    }

    /// 显示用的快捷键文本，如「⌘⇧N」。
    static func displayString(_ binding: HotkeyBinding) -> String {
        let flags = NSEvent.ModifierFlags(rawValue: binding.modifiers)
        var out = ""
        if flags.contains(.control) { out += "⌃" }
        if flags.contains(.option) { out += "⌥" }
        if flags.contains(.shift) { out += "⇧" }
        if flags.contains(.command) { out += "⌘" }
        out += keyName(binding.keyCode)
        return out
    }

    static func keyName(_ keyCode: UInt16) -> String {
        let named: [UInt16: String] = [
            UInt16(kVK_Return): "↩", UInt16(kVK_Tab): "⇥", UInt16(kVK_Space): "空格",
            UInt16(kVK_Delete): "⌫", UInt16(kVK_Escape): "⎋", UInt16(kVK_LeftArrow): "←",
            UInt16(kVK_RightArrow): "→", UInt16(kVK_UpArrow): "↑", UInt16(kVK_DownArrow): "↓"
        ]
        if let n = named[keyCode] { return n }
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let pointer = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else {
            return "键\(keyCode)"
        }
        let data = Unmanaged<CFData>.fromOpaque(pointer).takeUnretainedValue() as Data
        var deadKeys: UInt32 = 0
        var length = 0
        var chars = [UniChar](repeating: 0, count: 4)
        let result = data.withUnsafeBytes { raw -> OSStatus in
            guard let layout = raw.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return -1 }
            return UCKeyTranslate(layout, keyCode, UInt16(kUCKeyActionDisplay), 0,
                                  UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysBit),
                                  &deadKeys, chars.count, &length, &chars)
        }
        guard result == noErr, length > 0 else { return "键\(keyCode)" }
        return String(utf16CodeUnits: chars, count: length).uppercased()
    }
}
