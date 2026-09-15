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
    /// 充气一次（需求方2026-09-15：左键一律是抓住，充气改用修饰键，避免与抓取冲突）。
    public var inflateOnce: ModifierCombo
    /// 放气一次。
    public var deflateOnce: ModifierCombo

    public init(press: ModifierCombo = ModifierCombo(command: true),
                pull: ModifierCombo = ModifierCombo(command: true, shift: true),
                boost: ModifierCombo = ModifierCombo(option: true),
                contextMenu: ModifierCombo = ModifierCombo(control: true),
                inflateOnce: ModifierCombo = ModifierCombo(option: true),
                deflateOnce: ModifierCombo = ModifierCombo(shift: true, option: true)) {
        self.press = press
        self.pull = pull
        self.boost = boost
        self.contextMenu = contextMenu
        self.inflateOnce = inflateOnce
        self.deflateOnce = deflateOnce
    }

    public static let `default` = InteractionBindings()
}

/// 事件里的修饰键状态（UI层转成它，`BalloonCore`不引AppKit）。
public struct InteractionModifiers: Equatable, Sendable {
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
}

public extension InteractionBindings {
    /// 这组修饰键对应的球皮外力模式（都不匹配时为nil）。加力键作为附加键忽略。
    /// 拉扯优先于按压：默认绑定里拉扯是「按压 + shift」，先判更具体的那个。
    func surfaceForceMode(modifiers m: InteractionModifiers) -> SurfaceForceMode? {
        if !pull.isEmpty, pull.matches(command: m.command, shift: m.shift, option: m.option, control: m.control, ignoring: boost) {
            return .pull
        }
        if !press.isEmpty, press.matches(command: m.command, shift: m.shift, option: m.option, control: m.control, ignoring: boost) {
            return .press
        }
        return nil
    }

    /// 这组修饰键对应的一次性充放气动作（决策86）。先判球皮外力（它们要按住command），都不匹配时才看这里：
    /// option是充气一次、shift+option是放气一次；command+option是「按压并加力」，不是充气。
    func puffAction(modifiers m: InteractionModifiers) -> InflateMode? {
        if surfaceForceMode(modifiers: m) != nil { return nil }
        if !deflateOnce.isEmpty, deflateOnce.matches(command: m.command, shift: m.shift, option: m.option, control: m.control) {
            return .deflateOnce
        }
        if !inflateOnce.isEmpty, inflateOnce.matches(command: m.command, shift: m.shift, option: m.option, control: m.control) {
            return .once
        }
        return nil
    }

    /// 是否按下了加力键。
    func isBoosted(modifiers m: InteractionModifiers) -> Bool {
        if boost.isEmpty { return false }
        return (!boost.command || m.command) && (!boost.shift || m.shift)
            && (!boost.option || m.option) && (!boost.control || m.control)
    }
}
