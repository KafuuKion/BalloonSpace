#if BALLOON_SELECTED_TERMINAL_RUN_SEPARATOR

extension SoftBalloon {
    static func terminalRunStrictEpochPair(_ i: Int, _ j: Int, anchor: [Vector2], nextVertex: [Int]) -> RestorationPair? {
        var best: RestorationPair?, bestSeparation = -Double.infinity
        for (e, a, b) in [(i, j, nextVertex[j]), (j, i, nextVertex[i])] {
            let f = nextVertex[e]
            func side(_ v: Int) throws -> RestorationInterval {
                let x = try RestorationInterval(anchor[f].x) - RestorationInterval(anchor[e].x)
                let y = try RestorationInterval(anchor[f].y) - RestorationInterval(anchor[e].y)
                let px = try RestorationInterval(anchor[v].x) - RestorationInterval(anchor[e].x)
                let py = try RestorationInterval(anchor[v].y) - RestorationInterval(anchor[e].y)
                return try x * py - y * px
            }
            let ca: RestorationInterval, cb: RestorationInterval
            do { ca = try side(a); cb = try side(b) } catch { continue }
            let length = anchor[e].distance(to: anchor[f])
            guard ca.isValid, cb.isValid, length.isFinite, length > 0 else { continue }
            let sign: Double
            if ca.lower > 0 && cb.lower > 0 { sign = 1 }
            else if ca.upper < 0 && cb.upper < 0 { sign = -1 }
            else { continue } // No guessed side for tangency or uncertain/crossed input.
            let da = abs((anchor[f] - anchor[e]).cross(anchor[a] - anchor[e]))
            let db = abs((anchor[f] - anchor[e]).cross(anchor[b] - anchor[e]))
            let separation = Swift.min(da, db) / length
            if separation > bestSeparation {
                bestSeparation = separation
                best = RestorationPair(i: i, j: j, edge: e, a: a, b: b, sign: sign)
            }
        }
        return best
    }
}

#endif
