import Foundation

/// Damps a body's nonrigid (relative) velocity toward a lagged copy of it, which
/// removes membrane vibration without touching translation or rotation.
/// Pure: no position, history, gas or owner writes. Called at the end-filter
/// seam after velocity retention.
///
/// The step (1, or -(u·d)/|d|² in the mass metric) strictly lowers the nonrigid
/// kinetic energy, and `d` has no rigid component, so linear and angular
/// momentum are unchanged. Protected area cycles keep their area rate from
/// turning more negative. Plain floating point; the earlier interval-arithmetic
/// certification of these same facts was dropped (about 8% of the physics step).
enum SelectedPassiveVibrationFilter {
    static let cycleVersion = "selected-passive-signed-area-cycles/1"
    static let version = "selected-passive-vibration-area-rate-v1"
    static let instantaneousVersion = "selected-instantaneous-empty-deformation-v1"
    enum Failure: Error { case invalidInput, arithmeticUnresolved }
    struct Receipt {
        let reason: String
        let alpha: Double
        let protectedAreaCount: Int
    }
    struct Result { let velocities: [Vector2]; let memory: [Vector2]; let receipt: Receipt }

    private struct Split { let nonrigid: [Vector2] }
    private static func finite(_ v: Vector2) -> Bool { v.x.isFinite && v.y.isFinite }
    private static func add(_ a: Vector2, _ b: Vector2) -> Vector2 { Vector2(x: a.x + b.x, y: a.y + b.y) }
    private static func sub(_ a: Vector2, _ b: Vector2) -> Vector2 { Vector2(x: a.x - b.x, y: a.y - b.y) }
    private static func mul(_ a: Vector2, _ x: Double) -> Vector2 { Vector2(x: a.x * x, y: a.y * x) }
    private static func dot(_ a: Vector2, _ b: Vector2) -> Double { a.x * b.x + a.y * b.y }

    /// Velocity minus its mass-weighted rigid part (translation + rotation about the centre of mass).
    private static func split(_ q: [Vector2], _ v: [Vector2], _ m: [Double]) throws -> Split {
        let n = q.count, base = q[0]
        var total = 0.0, c = Vector2(x: 0, y: 0), vc = Vector2(x: 0, y: 0)
        for i in 0..<n { total += m[i]; c = add(c, mul(sub(q[i], base), m[i])); vc = add(vc, mul(v[i], m[i])) }
        guard total.isFinite, total > 0, finite(c), finite(vc) else { throw Failure.arithmeticUnresolved }
        c = mul(c, 1 / total); vc = mul(vc, 1 / total)
        var inertia = 0.0, angular = 0.0
        for i in 0..<n {
            let x = sub(sub(q[i], base), c), dv = sub(v[i], vc)
            inertia += m[i] * dot(x, x); angular += m[i] * (x.x * dv.y - x.y * dv.x)
        }
        guard inertia.isFinite, inertia >= 0, angular.isFinite else { throw Failure.arithmeticUnresolved }
        let w = inertia > 0 ? angular / inertia : 0
        var u = [Vector2](); u.reserveCapacity(n)
        for i in 0..<n {
            // The same offset as above, recomputed with the same operations instead of stored.
            let r = sub(sub(q[i], base), c)
            let uv = sub(v[i], add(vc, Vector2(x: -w * r.y, y: w * r.x)))
            guard finite(uv) else { throw Failure.arithmeticUnresolved }
            u.append(uv)
        }
        return Split(nonrigid: u)
    }
    /// Signed-area rate gradient of each protected cycle (one entry per fluid domain).
    private static func areaGradient(_ q: [Vector2], _ cycles: [[Int]]) throws -> [Vector2] {
        let members = cycles.flatMap { $0 }
        guard !cycles.isEmpty, cycles.allSatisfy({ $0.count >= 3 }), Set(members).count == members.count,
              members.allSatisfy({ q.indices.contains($0) }) else { throw Failure.invalidInput }
        var g = [Vector2](repeating: Vector2(x: 0, y: 0), count: q.count)
        for ids in cycles { for k in ids.indices {
            let a = q[ids[(k + ids.count - 1) % ids.count]], b = q[ids[(k + 1) % ids.count]]
            g[ids[k]] = Vector2(x: 0.5 * (b.y - a.y), y: 0.5 * (a.x - b.x))
        }}
        return g
    }
    private static func rate(_ g: [Vector2], _ v: [Vector2]) -> Double {
        var result = 0.0
        for i in v.indices { result += dot(g[i], v[i]) }
        return result
    }

    static func step(positions q: [Vector2], velocitiesAfterRetention v: [Vector2], masses m: [Double], memory: [Vector2],
                     dt: Double, gamma: Double, tau: Double, protectedAreaVertexIDs: [[Int]] = [], instantaneous: Bool = false) throws -> Result {
        try step(positions: q, velocitiesAfterRetention: v, masses: m, memory: memory, dt: dt, gamma: gamma, tau: tau,
                 protectedAreaCycles: protectedAreaVertexIDs.map { [$0] }, instantaneous: instantaneous)
    }
    /// One entry is one signed fluid-domain gradient; multiple cycles are not independent floors.
    static func step(positions q: [Vector2], velocitiesAfterRetention v: [Vector2], masses m: [Double], memory: [Vector2],
                     dt: Double, gamma: Double, tau: Double, protectedAreaCycles: [[[Int]]], instantaneous: Bool = false) throws -> Result {
        guard dt.isFinite, gamma.isFinite, tau.isFinite else { throw Failure.invalidInput }
        func identity(_ reason: String, _ lag: [Vector2]) -> Result {
            Result(velocities: v, memory: lag, receipt: Receipt(reason: reason, alpha: 0, protectedAreaCount: protectedAreaCycles.count))
        }
        // Disabled/zero-strength: preserve lag as well as velocity.
        guard gamma > 0, tau > 0, dt > 0 else { return identity("disabled", memory) }
        guard !q.isEmpty, q.count == v.count, q.count == m.count, q.allSatisfy(finite), v.allSatisfy(finite),
              m.allSatisfy({ $0.isFinite && $0 > 0 }) else { throw Failure.invalidInput }
        let u = try split(q, v, m).nonrigid
        if memory.count != q.count { return identity("initialized", u) }
        guard memory.allSatisfy(finite) else { throw Failure.invalidInput }
        let old = try split(q, memory, m).nonrigid, g = min(gamma, 1), k = -expm1(-dt / tau)
        guard k.isFinite, k >= 0, k <= 1 else { throw Failure.arithmeticUnresolved }
        var raw = [Vector2](); raw.reserveCapacity(q.count)
        for i in q.indices {
            let updated = add(old[i], mul(sub(u[i], old[i]), k))
            let delta = instantaneous ? mul(u[i], -g) : mul(sub(updated, u[i]), g)
            guard finite(delta) else { throw Failure.arithmeticUnresolved }
            raw.append(delta)
        }
        let d = try split(q, raw, m).nonrigid
        var ud = 0.0, dd = 0.0
        for i in q.indices { ud += m[i] * dot(u[i], d[i]); dd += m[i] * dot(d[i], d[i]) }
        guard ud.isFinite, dd.isFinite, dd >= 0 else { throw Failure.arithmeticUnresolved }
        // E(a) - E0 = a(u.d + a|d|^2/2): a = 1 when that is a strict decrease,
        // otherwise the energy-optimal a = -u.d/|d|^2 (the old certified filter's
        // effective choice; -2u.d/|d|^2 itself would remove no energy).
        var alpha = dd > 0 && ud < 0 ? (-2 * ud / dd > 1 ? 1 : -ud / dd) : 0
        for cycles in protectedAreaCycles {
            let gradient = try areaGradient(q, cycles)
            let rv = rate(gradient, v), rd = rate(gradient, d)
            guard rv.isFinite, rd.isFinite else { throw Failure.arithmeticUnresolved }
            if rd < 0 { alpha = min(alpha, max(rv, 0) / -rd) }
        }
        guard alpha.isFinite, alpha > 0 else { return identity("identity_filter", u) }
        let candidate = zip(v, d).map { add($0.0, mul($0.1, alpha)) }
        var lag = [Vector2](); lag.reserveCapacity(q.count)
        for i in q.indices { lag.append(add(u[i], mul(sub(candidate[i], v[i]), 1 / g))) }
        guard candidate.allSatisfy(finite), lag.allSatisfy(finite) else { throw Failure.arithmeticUnresolved }
        return Result(velocities: candidate, memory: try split(q, lag, m).nonrigid,
                      receipt: Receipt(reason: "certified_filter", alpha: alpha, protectedAreaCount: protectedAreaCycles.count))
    }
}
