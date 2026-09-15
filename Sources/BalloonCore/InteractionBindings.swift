import Foundation

/// 修饰键组合（需求方2026-09-15：交互修饰键需可在设置里修改，这里是默认值）。
public struct ModifierCombo: Equatable, Codable, Sendable {
    public var command: Bool
    public var shift: Bool
    public var option: Bool
    public var control: Bool

    public init(command: Bool = false, shift: Bool = false, option: Bool = false, control: Bool = false) {
        self.command = command
        self.shift = shift
        self.option = option
        self.control = control
    }

    public var isEmpty: Bool { !command && !shift && !option && !control }

    /// 事件的修饰键集合是否正好匹配本组合再加上可选的附加键（附加键由调用方单独判定）。
    public func matches(command: Bool, shift: Bool, option: Bool, control: Bool, ignoring extra: ModifierCombo = ModifierCombo()) -> Bool {
        func eq(_ a: Bool, _ b: Bool, _ ignore: Bool) -> Bool { ignore ? true : a == b }
        return eq(command, self.command, extra.command)
            && eq(shift, self.shift, extra.shift)
            && eq(option, self.option, extra.option)
            && eq(control, self.control, extra.control)
    }
}

/// 鼠标交互的修饰键绑定（P5设置项，默认值由需求方2026-09-15确定）。
/// 左键点击本身不带修饰键时是选中与拖动，不在此列。
public struct InteractionBindings: Equatable, Codable, Sendable {
    /// 按压气球（外力从外向内作用在球皮上）。
    public var press: ModifierCombo
    /// 拉扯气球（外力从内向外）。
    public var pull: ModifierCombo
    /// 力度加倍的附加键。
    public var boost: ModifierCombo
    /// 唤起右键菜单（与macOS一致）。
    public var contextMenu: ModifierCombo

    public init(press: ModifierCombo = ModifierCombo(command: true),
                pull: ModifierCombo = ModifierCombo(command: true, shift: true),
                boost: ModifierCombo = ModifierCombo(option: true),
                contextMenu: ModifierCombo = ModifierCombo(control: true)) {
        self.press = press
        self.pull = pull
        self.boost = boost
        self.contextMenu = contextMenu
    }

    public static let `default` = InteractionBindings()
}
