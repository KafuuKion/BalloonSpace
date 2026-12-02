import AppKit
import SwiftUI
import BalloonCore

/// 色值解析与格式化（需求4.1.4.2）：
/// 6位HEX按RGB解析并自动加`#`；8位HEX按ARGB解析并自动加`#`；`rgb()`、`rgba()`、`argb()`原样解析。
enum ColorValueParser {
    struct Parsed {
        var red: Double
        var green: Double
        var blue: Double
        var alpha: Double
    }

    static func parse(_ raw: String, locale: Locale = .current) -> Parsed? {
        let text = SettingsInput.normalize(raw).lowercased()
        guard !text.isEmpty else { return nil }
        if let open = text.firstIndex(of: "("), text.hasSuffix(")") {
            let name = String(text[text.startIndex..<open])
            let body = String(text[text.index(after: open)..<text.index(before: text.endIndex)])
            let count: Int
            switch name {
            case "rgb": count = 3
            case "rgba", "argb": count = 4
            default: return nil
            }

            func values(_ fields: [Substring], decimalComma: Bool = false) -> [Double]? {
                guard fields.count == count else { return nil }
                let parts = fields.compactMap { field -> Double? in
                    let value = field.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard decimalComma, value.contains(",") else { return Double(value) }
                    let sides = value.split(separator: ",", omittingEmptySubsequences: false)
                    guard sides.count == 2, sides[0].last?.isNumber == true,
                          sides[1].first?.isNumber == true else { return nil }
                    return Double(value.replacingOccurrences(of: ",", with: "."))
                }
                guard parts.count == count, parts.allSatisfy(\.isFinite) else { return nil }
                return parts
            }

            let parts: [Double]
            if body.contains(","),
               let standard = values(body.split(separator: ",", omittingEmptySubsequences: false)) {
                // The App's own comma-separated, decimal-dot RGBA is valid in every locale.
                parts = standard
            } else {
                // Spaces and slash delimit channels when a locale uses comma for decimals.
                let groups = body.split(separator: "/", omittingEmptySubsequences: false)
                guard groups.count <= 2, groups.allSatisfy({ $0.contains { !$0.isWhitespace } }),
                      let spaced = values(groups.flatMap { $0.split(whereSeparator: \.isWhitespace) },
                                          decimalComma: locale.decimalSeparator == ",") else { return nil }
                parts = spaced
            }
            switch name {
            case "rgb":
                return Parsed(red: channel(parts[0]), green: channel(parts[1]), blue: channel(parts[2]), alpha: 1)
            case "rgba":
                return Parsed(red: channel(parts[0]), green: channel(parts[1]), blue: channel(parts[2]),
                              alpha: alphaChannel(parts[3]))
            case "argb":
                return Parsed(red: channel(parts[1]), green: channel(parts[2]), blue: channel(parts[3]),
                              alpha: alphaChannel(parts[0]))
            default:
                return nil
            }
        }
        let hex = text.hasPrefix("#") ? String(text.dropFirst()) : text
        guard hex.allSatisfy({ $0.isHexDigit }) else { return nil }
        func byte(_ start: Int) -> Double {
            let i = hex.index(hex.startIndex, offsetBy: start)
            let j = hex.index(i, offsetBy: 2)
            return Double(UInt8(hex[i..<j], radix: 16) ?? 0) / 255.0
        }
        switch hex.count {
        case 6: return Parsed(red: byte(0), green: byte(2), blue: byte(4), alpha: 1)
        case 8: return Parsed(red: byte(2), green: byte(4), blue: byte(6), alpha: byte(0))  // ARGB
        default: return nil
        }
    }

    /// 通道值：0到1的小数按比例，其余按0到255。
    private static func channel(_ v: Double) -> Double {
        let x = v > 1.0 ? v / 255.0 : v
        return min(max(x, 0), 1)
    }

    private static func alphaChannel(_ v: Double) -> Double {
        let x = v > 1.0 ? v / 255.0 : v
        return min(max(x, 0), 1)
    }

    /// 所有通道都能以字节精确表示时回填HEX，其余以已有的RGBA格式保留精度。
    static func format(_ preset: ColorPreset) -> String {
        let channels = [preset.red, preset.green, preset.blue, preset.alpha].map { min(max($0, 0), 1) }
        let bytes = channels.map { Int(($0 * 255).rounded()) }
        guard zip(channels, bytes).allSatisfy({ $0.0 == Double($0.1) / 255 }) else {
            return "rgba(" + channels.map { String($0) }.joined(separator: ",") + ")"
        }

        let rgb = String(format: "%02X%02X%02X", bytes[0], bytes[1], bytes[2])
        if bytes[3] == 255 { return "#" + rgb }
        return String(format: "#%02X", bytes[3]) + rgb
    }
}

/// 添加颜色时按明度加色相生成默认命名（需求4.1.4.2「如：浅青色、深蓝色」）。
enum ColorNaming {
    private static let hues: [(upper: Double, name: String)] = [
        (15, "红色"), (45, "橙色"), (70, "黄色"), (150, "绿色"), (190, "青色"),
        (250, "蓝色"), (290, "紫色"), (330, "品红色"), (360, "红色")
    ]

    static func name(hue: Double, brightness: Double) -> String {
        let degrees = min(max(hue, 0), 1) * 360
        let hueName = L(hues.first { degrees <= $0.upper }?.name ?? "灰色")
        let level: String
        switch brightness {
        case ..<0.35: level = L("深")
        case ..<0.75: level = ""
        default: level = L("浅")
        }
        return level + hueName
    }
}

/// 取色器桥接：`NSColorPanel`是单例，用一个对象接住回调。
final class ColorPickerBridge: NSObject {
    static let shared = ColorPickerBridge()
    private var handler: ((NSColor) -> Void)?

    /// `current`是打开时要回填的当前颜色（需求方2026-09-16：不传的话取色器停在上一次的颜色上，没法微调）。
    func pick(current: NSColor?, _ handler: @escaping (NSColor) -> Void) {
        self.handler = handler
        let panel = NSColorPanel.shared
        panel.showsAlpha = true
        // 先断开回调再回填，否则回填本身会立刻触发一次changed、把当前颜色又写回去（无害但多余）
        panel.setTarget(nil)
        panel.setAction(nil)
        if let current { panel.color = current }
        panel.setTarget(self)
        panel.setAction(#selector(changed(_:)))
        panel.makeKeyAndOrderFront(nil)
    }

    @objc private func changed(_ sender: NSColorPanel) { handler?(sender.color) }
}

extension BalloonShape {
    var displayName: String {
        switch self {
        case .round: return L("圆形")
        case .heart: return L("心形")
        case .bunny: return L("兔子")
        case .donut: return L("甜甜圈")
        case .treble: return L("高音谱号")
        case .notes: return L("音符")
        case .rabbitCookie: return L("兔子饼干")
        case .custom: return L("自定义形状")
        }
    }
}

extension HotkeyAction {
    /// 快捷键分组（需求方2026-09-17需求3之五：「视觉密度太高、布局与其他面板不同，需要给快捷键分类」）。
    /// 分组名要与既有的菜单项文案错开：本地化表是字典字面量，键重了会在启动时直接崩
    /// （「充气」「放气」「连接」「气嘴」都已经被右键菜单用掉了）。
    enum Category: String, CaseIterable {
        case add = "增删气球动作"
        case inflate = "充气动作"
        case deflate = "放气动作"
        case connect = "连接与解除"
        case nozzle = "气嘴动作"
        case auto = "自动充气动作"
    }

    var category: Category {
        switch self {
        case .addRandomBalloon, .addSelectedCountBalloons, .removeRandomBalloon, .removeSelectedBalloons:
            return .add
        case .inflateRandomOnce, .inflateSelectedOnce, .inflateSelectedToStandard, .inflateAllToStandard,
             .inflateRandomToMax, .inflateSelectedToMax, .inflateAllToMax:
            return .inflate
        case .deflateRandomOnce, .deflateSelectedOnce:
            return .deflate
        case .connectSelected, .bindSelectedForever, .disconnectAll,
             .disconnectAllBalloonToBalloon, .disconnectAllBalloonToWindow:
            return .connect
        case .openRandomNozzle, .openSelectedNozzle, .openAllNozzles:
            return .nozzle
        case .autoInflateRandom, .autoInflateSelected, .autoInflateAll:
            return .auto
        }
    }

    var displayName: String {
        switch self {
        case .addRandomBalloon: return L("添加1只随机气球")
        case .addSelectedCountBalloons: return L("添加所选数量的气球")
        case .removeRandomBalloon: return L("移除1只随机气球")
        case .removeSelectedBalloons: return L("移除所选气球")
        case .inflateRandomOnce: return L("随机给1只气球充气1次")
        case .inflateSelectedOnce: return L("给所选气球充气1次")
        case .inflateSelectedToStandard: return L("给所选气球充气到标准状态")
        case .inflateAllToStandard: return L("给所有气球充气到标准状态")
        case .inflateRandomToMax: return L("随机给1只气球充气到极限状态")
        case .inflateSelectedToMax: return L("给所选气球充气到极限状态")
        case .inflateAllToMax: return L("给所有气球充气到极限状态")
        case .deflateRandomOnce: return L("随机给1只气球放气1次")
        case .deflateSelectedOnce: return L("给所选气球放气1次")
        case .connectSelected: return L("连接所选气球")
        case .bindSelectedForever: return L("让所选气球永远在一起")
        case .disconnectAll: return L("解除所有连接")
        case .disconnectAllBalloonToBalloon: return L("解除所有气球与气球的连接")
        case .disconnectAllBalloonToWindow: return L("解除所有气球与窗口的连接")
        case .openRandomNozzle: return L("随机解开1只气球的气嘴")
        case .openSelectedNozzle: return L("解开所选气球的气嘴")
        case .openAllNozzles: return L("解开所有气球的气嘴")
        case .autoInflateRandom: return L("随机给1只气球启用自动充气")
        case .autoInflateSelected: return L("给所选气球启用自动充气")
        case .autoInflateAll: return L("给所有气球启用自动充气")
        }
    }

    /// 需求原文里给这些动作附的说明。
    var note: String? {
        switch self {
        case .removeSelectedBalloons, .inflateSelectedOnce, .deflateSelectedOnce,
             .openSelectedNozzle, .autoInflateSelected:
            return L("无选择时，对象为最后选择的气球")
        case .inflateSelectedToStandard, .inflateSelectedToMax:
            return L("无选择时，对象为最后选择的气球")
        case .inflateAllToStandard:
            return L("大于标准状态的气球不受影响")
        default:
            return nil
        }
    }
}

/// 快捷键录入：点一下进入捕获状态，按下的组合即为绑定（需求4.1.4.5）。
struct HotkeyRecorderView: NSViewRepresentable {
    @Binding var binding: HotkeyBinding?

    func makeNSView(context: Context) -> HotkeyRecorderNSView {
        let view = HotkeyRecorderNSView()
        view.onChange = { binding = $0 }
        view.binding = binding
        return view
    }

    func updateNSView(_ nsView: HotkeyRecorderNSView, context: Context) {
        nsView.binding = binding
        nsView.needsDisplay = true
    }
}

final class HotkeyRecorderNSView: NSView {
    var onChange: ((HotkeyBinding?) -> Void)?
    var binding: HotkeyBinding?
    private(set) var isRecording = false

    override var intrinsicContentSize: NSSize { NSSize(width: 110, height: 22) }
    override var acceptsFirstResponder: Bool { true }

    override func mouseDown(with event: NSEvent) {
        isRecording = true
        window?.makeFirstResponder(self)
        needsDisplay = true
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        // AppKit checks menu shortcuts before falling back to keyDown.
        guard isRecording, window?.firstResponder === self,
              event.type == .keyDown, event.modifierFlags.contains(.command) else {
            return super.performKeyEquivalent(with: event)
        }
        recordKeyDown(event)
        return true
    }

    override func keyDown(with event: NSEvent) {
        guard isRecording else { super.keyDown(with: event); return }
        recordKeyDown(event)
    }

    private func recordKeyDown(_ event: NSEvent) {
        let mods = HotkeyManager.shortcutModifiers(event.modifierFlags)
        _ = record(HotkeyBinding(keyCode: event.keyCode, modifiers: mods))
    }

    func record(_ value: HotkeyBinding) -> Bool {
        guard isRecording, window?.firstResponder === self else { return false }
        isRecording = false
        needsDisplay = true
        // A bare Escape cancels recording and leaves the existing binding alone.
        if value.keyCode != 53 || value.modifiers != 0 {
            binding = value
            onChange?(value)
        }
        return true
    }

    override func resignFirstResponder() -> Bool {
        isRecording = false
        needsDisplay = true
        return true
    }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 5, yRadius: 5)
        (isRecording ? NSColor.controlAccentColor.withAlphaComponent(0.18) : NSColor.controlBackgroundColor).setFill()
        path.fill()
        NSColor.separatorColor.setStroke()
        path.stroke()
        let text = isRecording ? L("按下快捷键…") : (binding.map { HotkeyManager.displayString($0) } ?? L("未设置"))
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11),
            .foregroundColor: binding == nil && !isRecording ? NSColor.secondaryLabelColor : NSColor.labelColor
        ]
        let size = (text as NSString).size(withAttributes: attributes)
        (text as NSString).draw(at: NSPoint(x: (bounds.width - size.width) / 2,
                                            y: (bounds.height - size.height) / 2), withAttributes: attributes)
    }
}
