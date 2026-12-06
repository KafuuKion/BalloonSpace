import Foundation
import simd
@inline(__always) func now() -> UInt64 { DispatchTime.now().uptimeNanoseconds }
let E = 32, P = 1000
var ax = (0..<E).map { _ in Float.random(in: 0...1) }, ay = ax.shuffled(), ex = ax.map { $0 * 0.01 }, ey = ay.map { $0 * 0.01 }, inv = ex.map { _ in Float(1e4) }
let px = (0..<P).map { _ in Float.random(in: 0...1) }, py = px.shuffled()
var sink: Float = 0
@inline(never) func run8() -> Float {
    var acc: Float = 0
    ax.withUnsafeBufferPointer { ax in ay.withUnsafeBufferPointer { ay in ex.withUnsafeBufferPointer { ex in ey.withUnsafeBufferPointer { ey in inv.withUnsafeBufferPointer { inv in
        let rax = UnsafeRawPointer(ax.baseAddress!), ray = UnsafeRawPointer(ay.baseAddress!), rex = UnsafeRawPointer(ex.baseAddress!), rey = UnsafeRawPointer(ey.baseAddress!), rinv = UnsafeRawPointer(inv.baseAddress!)
        for i in 0..<P {
            let vx = SIMD8<Float>(repeating: px[i]), vy = SIMD8<Float>(repeating: py[i])
            var best = SIMD8<Float>(repeating: .infinity)
            for g in 0..<(E / 8) {
                let o = g * 32
                let a0 = rax.loadUnaligned(fromByteOffset: o, as: SIMD8<Float>.self), a1 = ray.loadUnaligned(fromByteOffset: o, as: SIMD8<Float>.self)
                let e0 = rex.loadUnaligned(fromByteOffset: o, as: SIMD8<Float>.self), e1 = rey.loadUnaligned(fromByteOffset: o, as: SIMD8<Float>.self)
                let dx = vx - a0, dy = vy - a1
                let t = simd_clamp((dx * e0 + dy * e1) * rinv.loadUnaligned(fromByteOffset: o, as: SIMD8<Float>.self), SIMD8(repeating: 0), SIMD8(repeating: 1))
                let rx = dx - e0 * t, ry = dy - e1 * t
                best = simd_min(best, rx * rx + ry * ry)
            }
            acc += simd_reduce_min(best)
        }
    }}}}}
    return acc
}
@inline(never) func run4() -> Float {
    var acc: Float = 0
    ax.withUnsafeBufferPointer { ax in ay.withUnsafeBufferPointer { ay in ex.withUnsafeBufferPointer { ex in ey.withUnsafeBufferPointer { ey in inv.withUnsafeBufferPointer { inv in
        let rax = UnsafeRawPointer(ax.baseAddress!), ray = UnsafeRawPointer(ay.baseAddress!), rex = UnsafeRawPointer(ex.baseAddress!), rey = UnsafeRawPointer(ey.baseAddress!), rinv = UnsafeRawPointer(inv.baseAddress!)
        for i in 0..<P {
            let vx = SIMD4<Float>(repeating: px[i]), vy = SIMD4<Float>(repeating: py[i])
            var best = SIMD4<Float>(repeating: .infinity)
            for g in 0..<(E / 4) {
                let o = g * 16
                let a0 = rax.loadUnaligned(fromByteOffset: o, as: SIMD4<Float>.self), a1 = ray.loadUnaligned(fromByteOffset: o, as: SIMD4<Float>.self)
                let e0 = rex.loadUnaligned(fromByteOffset: o, as: SIMD4<Float>.self), e1 = rey.loadUnaligned(fromByteOffset: o, as: SIMD4<Float>.self)
                let dx = vx - a0, dy = vy - a1
                let t = simd_clamp((dx * e0 + dy * e1) * rinv.loadUnaligned(fromByteOffset: o, as: SIMD4<Float>.self), SIMD4(repeating: 0), SIMD4(repeating: 1))
                let rx = dx - e0 * t, ry = dy - e1 * t
                best = simd_min(best, rx * rx + ry * ry)
            }
            acc += simd_reduce_min(best)
        }
    }}}}}
    return acc
}
@inline(never) func runScalar() -> Float {
    var acc: Float = 0
    for i in 0..<P {
        var best = Float.infinity
        for k in 0..<E {
            let dx = px[i] - ax[k], dy = py[i] - ay[k]
            let t = min(1, max(0, (dx * ex[k] + dy * ey[k]) * inv[k]))
            let rx = dx - ex[k] * t, ry = dy - ey[k] * t
            best = min(best, rx * rx + ry * ry)
        }
        acc += best
    }
    return acc
}
for (name, f) in [("simd8", run8), ("simd4", run4), ("scalar", runScalar)] as [(String, () -> Float)] {
    var best = UInt64.max
    for _ in 0..<50 { let t0 = now(); sink += f(); best = min(best, now() - t0) }
    print(name, String(format: "%.2f ns per edge-eval (best of 50)", Double(best) / Double(E * P)))
}
print(sink)
