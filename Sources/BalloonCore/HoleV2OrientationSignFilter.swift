#if BALLOON_DONUT_PRODUCT_PREPARATION && BALLOON_ORIENTATION_SIGN_FILTER_EXPERIMENT
import Foundation
import OrientationEnvironment

// Experimental sign-only route. The define is an administrative build opt-in,
// not evidence of compiler correctness, product approval or security authority.
// Execution requires separate exact-binary inspection for the actual toolchain,
// target, flags and link/LTO configuration. There is no cached FP capability.
// Only finite-Double sign() is covered by the reviewed 133 < 160 capacity proof.
// Exact orientation values, accumulated dyadics and other budget APIs are not.
enum HoleV2OrientationSignFilter {
    typealias I = SoftBalloon.RestorationInterval
    struct Step { let name: String; let value: I }
    struct Trace { var steps: [Step] = []; var reason = ""; var corners: [[Int]] = [] }
    enum Decline: Error { case unsupported }
    static func normalOrZero(_ x: Double) -> Bool {
        let bits = x.bitPattern & 0x7fff_ffff_ffff_ffff
        return bits == 0 || (bits > 0x0010_0000_0000_0000 && bits < 0x7ff0_0000_0000_0000)
    }
    static func supported(_ x: I) -> Bool {
        x.isExactZero || (x.lo != 0 && x.hi != 0 && normalOrZero(x.lo) && normalOrZero(x.hi))
    }
    static func exponent(_ x: Double) -> Int { Int((x.bitPattern >> 52) & 2047) - 1023 }
    static func admitProduct(_ a: I, _ b: I, _ trace: inout Trace?) throws {
        if a.isExactZero || b.isExactZero { return }
        let exponents = [exponent(a.lo)+exponent(b.lo), exponent(a.lo)+exponent(b.hi),
                         exponent(a.hi)+exponent(b.lo), exponent(a.hi)+exponent(b.hi)]
        if trace != nil { trace!.corners.append(exponents) }
        guard exponents.allSatisfy({ $0 >= -1021 && $0 <= 1021 }) else {
            trace?.reason = "product_exponent"; throw Decline.unsupported
        }
    }
    static func checked(_ value: I, _ name: String, _ trace: inout Trace?) throws -> I {
        if trace != nil { trace!.steps.append(Step(name:name, value:value)) }
        guard supported(value) else { trace?.reason = "intermediate_" + name; throw Decline.unsupported }
        return value
    }
    static func certify(_ a: Vector2, _ b: Vector2, _ c: Vector2, minus: Double,
                        trace: inout Trace?) -> Int? {
        guard HoleV2Dyadic.cap >= 133 else { trace?.reason = "capability"; return nil }
        // No arithmetic probe may run before verifying masked traps and normal mode.
        guard balloon_orientation_environment_supported() == 1 else { trace?.reason = "environment"; return nil }
        guard SoftBalloon.restorationFloatingPointSupported() else { trace?.reason = "runtime_probe"; return nil }
        let values = [a.x,a.y,b.x,b.y,c.x,c.y,minus]
        guard values.allSatisfy(normalOrZero) else { trace?.reason = "input_class"; return nil }
        do {
            let ax = try I(a.x), ay = try I(a.y), bx = try I(b.x), by = try I(b.y)
            let cx = try I(c.x), cy = try I(c.y), m = try I(minus)
            let dx = try checked(bx - ax, "dx", &trace)
            let ey = try checked(cy - ay, "ey", &trace)
            try admitProduct(dx, ey, &trace)
            let left = try checked(dx * ey, "left", &trace)
            let dy = try checked(by - ay, "dy", &trace)
            let ex = try checked(cx - ax, "ex", &trace)
            try admitProduct(dy, ex, &trace)
            let right = try checked(dy * ex, "right", &trace)
            let determinant = try checked(left - right, "determinant", &trace)
            let final = try checked(determinant - m, "final", &trace)
            if final.lo > 0 { trace?.reason = "positive"; return 1 }
            if final.hi < 0 { trace?.reason = "negative"; return -1 }
            trace?.reason = "contains_zero"; return nil
        } catch {
            if trace?.reason == "" { trace?.reason = "interval_error" }
            return nil
        }
    }
}
#endif
