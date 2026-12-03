import Foundation

/// 标量线性过渡（Q20、Q21）：从`from`到`to`按`duration`秒线性变化；`duration`为0时立即到位。
public struct LinearTransition: Equatable, Codable, Sendable {
    public var from: Double
    public var to: Double
    public var duration: Double
    public var elapsed: Double

    public init(value: Double) {
        from = value
        to = value
        duration = 0
        elapsed = 0
    }

    public init(from: Double, to: Double, duration: Double) {
        self.from = from
        self.to = to
        self.duration = max(duration, 0)
        elapsed = 0
    }

    /// 当前值。
    public var value: Double {
        if duration <= 0 { return to }
        let f = min(elapsed / duration, 1.0)
        return from + (to - from) * f
    }

    public var isFinished: Bool { duration <= 0 || elapsed >= duration }

    public mutating func advance(_ dt: Double) {
        if !isFinished { elapsed = min(elapsed + dt, duration) }
    }

    /// 从当前值出发重新设定目标（目标相同则不重启）。
    public mutating func retarget(to newTarget: Double, duration newDuration: Double) {
        if newTarget == to && !isFinished { return }
        if newTarget == to && isFinished { return }
        let current = value
        from = current
        to = newTarget
        duration = max(newDuration, 0)
        elapsed = 0
    }

    /// 立即设为某值。
    public mutating func snap(to v: Double) {
        from = v
        to = v
        duration = 0
        elapsed = 0
    }
}

/// 环境类设置的过渡状态：气压、重力（带符号大小）、柔软程度、介质密度。介质种类切换时密度线性过渡（算法设计5.4）。
public struct EnvironmentTransition: Equatable, Codable, Sendable {
    public var pressure: LinearTransition
    public var gravity: LinearTransition
    public var softness: LinearTransition
    public var density: LinearTransition

    public init(settings: PhysicsSettings) {
        pressure = LinearTransition(value: settings.ambientPressure)
        gravity = LinearTransition(value: settings.gravity)
        softness = LinearTransition(value: settings.softness)
        density = LinearTransition(value: EnvironmentTransition.mediumDensity(settings))
    }

    static func mediumDensity(_ s: PhysicsSettings) -> Double {
        if let mass = s.localAmbientMolarMass {
            return s.ambientPressure * mass / (PhysicsConstants.gasConstant * PhysicsConstants.environmentTemperature)
        }
        return s.ambientMedium.environmentDensity(pressure: s.ambientPressure, temperature: PhysicsConstants.environmentTemperature)
    }

    /// 设置变化时重定目标；`duration`取有效过渡时长。
    public mutating func retarget(settings: PhysicsSettings) {
        let d = settings.effectiveTransitionDuration
        pressure.retarget(to: settings.ambientPressure, duration: d)
        gravity.retarget(to: settings.gravity, duration: d)
        // Softness 0 is the separate rigid mode (Q4: freeze the form, gas changes only
        // mass and pressure), not the end of the tension scale k(s)=10^((50-s)/25).
        // Interpolating into or out of it passes through up to ~100x tension, which
        // shrinks the balloon to about half its area before rigid mode restores the
        // frozen form in one frame. Switch to or from 0 at once; other changes stay smoothed.
        if settings.softness <= 0 || softness.value <= 0 {
            softness.snap(to: settings.softness)
        } else {
            softness.retarget(to: settings.softness, duration: d)
        }
        density.retarget(to: EnvironmentTransition.mediumDensity(settings), duration: d)
    }

    public mutating func advance(_ dt: Double) {
        pressure.advance(dt)
        gravity.advance(dt)
        softness.advance(dt)
        density.advance(dt)
    }

    public var isFinished: Bool {
        pressure.isFinished && gravity.isFinished && softness.isFinished && density.isFinished
    }

    /// 当前有效环境。
    public var environment: GasEnvironment {
        GasEnvironment(pressure: max(pressure.value, 0), density: max(density.value, 0),
                       gravity: Vector2(x: 0, y: -gravity.value))
    }
}
