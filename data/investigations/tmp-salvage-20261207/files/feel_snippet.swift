// FEEL: shared analysis, given per-frame samples (t, centroid, outline) and the drag cursor.
struct FeelSample { let t: Double; let c: SIMD2<Double>; let h: Double; let w: Double }
func feelReport(_ name: String, drop: [FeelSample], drag: [FeelSample], cursor: [Double], moveEnd: Int, release: Int) {
    let ys = drop.map { $0.c.y }
    let rest = ys.suffix(30).reduce(0, +) / 30
    var minima: [Int] = [], maxima: [Int] = []
    for i in 1..<(ys.count - 1) {
        if ys[i] < ys[i - 1] && ys[i] <= ys[i + 1] { minima.append(i) }
        if ys[i] > ys[i - 1] && ys[i] >= ys[i + 1] && !minima.isEmpty { maxima.append(i) }
    }
    let bounces = maxima.map { ys[$0] - rest }.filter { $0 > 0.002 }
    var settle = drop.count
    for i in stride(from: drop.count - 1, through: 0, by: -1) { if abs(ys[i] - rest) > 0.002 { settle = i + 1; break } }
    let squash = drop.map { $0.h / max($0.w, 1e-9) }.min() ?? 0
    let lags = (0..<moveEnd).map { cursor[$0] - drag[$0].c.x }
    let stopX = cursor[moveEnd - 1]
    let overshoot = (moveEnd..<release).map { drag[$0].c.x - stopX }.max() ?? 0
    let holdRest = drag[release - 1].c.x
    var dragSettle = release
    for i in stride(from: release - 1, through: moveEnd, by: -1) { if abs(drag[i].c.x - holdRest) > 0.002 { dragSettle = i + 1; break } }
    print(String(format: "%@ drop: first floor contact %.2f s, rebound heights %@ mm, settle %.2f s, min h/w %.3f | drag: lag mean %.1f max %.1f mm, overshoot %.1f mm, settle after stop %.2f s, swing after release %.1f mm",
        name, minima.first.map { drop[$0].t } ?? -1, bounces.prefix(4).map { String(format: "%.1f", $0 * 1000) }.joined(separator: ","),
        drop[min(settle, drop.count - 1)].t, squash,
        lags.reduce(0, +) / Double(max(lags.count, 1)) * 1000, (lags.max() ?? 0) * 1000, overshoot * 1000,
        drag[min(dragSettle, drag.count - 1)].t - drag[moveEnd].t,
        ((release..<drag.count).map { abs(drag[$0].c.x - holdRest) }.max() ?? 0) * 1000))
}
