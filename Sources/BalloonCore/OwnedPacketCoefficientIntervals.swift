#if BALLOON_DONUT_PRODUCT_PREPARATION
import Foundation

// Exact donor coefficient-packing closure. Diagnostic counters and unrelated
// query/candidate/oracle entry points are absent; semantic guards are retained.
final class OwnedPacketCoefficientIntervals {
    typealias Q = BoundedRational

    struct Interval {
        let lo: Float
        let hi: Float
        init(lo: Float, hi: Float) { self.lo = lo; self.hi = hi }
    }
    struct PackedFloatRow {
        let hi: [Float]
        let lo: [Float]
    }
    enum Failure: Error {
        case dimensions, normalization, coefficientWidth, nonfinite
        case noFiniteNearest, neighborVerification
    }
    @discardableResult private func reject(_ reason: String) -> Bool { false }
    private func normalOrZero(_ x: Float) -> Bool {
        x.isFinite && (x == 0 || abs(x) >= Float.leastNormalMagnitude)
    }
    private func eligible(_ i: Interval) -> Bool {

        guard i.lo.isFinite, i.hi.isFinite else { return reject("nonfiniteEndpoint") }
        guard i.lo <= i.hi else { return reject("reversedInterval") }
        guard normalOrZero(i.lo), normalOrZero(i.hi) else { return reject("subnormalEndpoint") }
        return true
    }

    // This preparation function accepts NORMALIZED INTEGER rows only. It does
    // not perform an unbounded LCM search or change the representation admission.
    private func scaled(normalized: [Q]) throws -> [Q] {

        guard normalized.count == 4 else { throw Failure.dimensions }
        guard normalized[3].sign > 0,
              normalized.allSatisfy({ $0.canonicalWords.denominatorWords == [1] })
        else { throw Failure.normalization }
        var width = 1
        for q in normalized {
            let words = q.canonicalWords.numeratorWords
            guard words.count <= 4 else { throw Failure.coefficientWidth }
            if let last = words.last {
                width = max(width, (words.count - 1) * 32 + 32 - last.leadingZeroBitCount)
            }
        }
        guard width <= 128 else { throw Failure.coefficientWidth }
        let scale = try Q(exactly: pow(2.0, Double(width)))
        return try normalized.map { try $0.divided(by: scale) }
    }
    func coefficients(normalized: [Q]) -> [Interval]? {

        do {
            let values = try scaled(normalized: normalized)
            var out: [Interval] = []
            for q in values {
                let interval = try exactEnclosure(q)
                guard eligible(interval) else { reject("coefficientFloatIneligible"); return nil }
                out.append(interval)
            }
            guard out[3].lo > 0 else { reject("coefficientDenominatorIneligible"); return nil }
            return out
        } catch {
            reject("coefficientPreparation:\(String(describing: error))")
            return nil
        }
    }
    // Correctly rounded finite binary32 conversion used for coefficient enclosure.
    // At most five candidate rounding cells are tested. Double conversion is a
    // seed, never evidence of the final rounding decision. Arithmetic refusal
    // from BoundedRational propagates; no guessed neighbor is returned.
    func nearest(_ exact: Q) throws -> Float {

        if exact.isZero { return 0 }
        let double = try exact.toDouble()
        guard double.isFinite else { throw Failure.noFiniteNearest }
        var seed = Float(double)
        if !seed.isFinite { seed = exact.sign < 0 ? -Float.greatestFiniteMagnitude : Float.greatestFiniteMagnitude }
        var candidates = [seed]
        var down = seed, up = seed
        for _ in 0..<2 {
            down = down.nextDown; up = up.nextUp
            if down.isFinite { candidates.append(down) }
            if up.isFinite { candidates.append(up) }
        }
        let overflowMidpoint = try Q(exactly: Double(Float.greatestFiniteMagnitude))
            .adding(Q(exactly: pow(2.0, 103.0)))
        for f in candidates {

            let fq = try Q(exactly: Double(f))
            if try fq.compared(to: exact) == 0 { return f == 0 ? (exact.sign < 0 ? -Float.zero : Float.zero) : f }
            let lower: Q, upper: Q
            if f == -Float.greatestFiniteMagnitude { lower = overflowMidpoint.negated() }
            else { lower = try Q(exactly: Double(f.nextDown)).adding(fq).divided(by: Q(2)) }
            if f == Float.greatestFiniteMagnitude { upper = overflowMidpoint }
            else { upper = try fq.adding(Q(exactly: Double(f.nextUp))).divided(by: Q(2)) }
            let lc = try exact.compared(to: lower), uc = try exact.compared(to: upper)
            let even = (f.bitPattern & 1) == 0
            if (lc > 0 || (lc == 0 && even)) && (uc < 0 || (uc == 0 && even)) {
                return f == 0 ? Float(bitPattern: exact.sign < 0 ? 0x80000000 : 0) : f
            }
        }
        let magnitude = exact.sign < 0 ? exact.negated() : exact
        if try magnitude.compared(to: overflowMidpoint) >= 0 { throw Failure.noFiniteNearest }
        throw Failure.neighborVerification
    }
    private func exactEnclosure(_ exact: Q) throws -> Interval {
        let f = try nearest(exact), represented = try Q(exactly: Double(f))
        let comparison = try represented.compared(to: exact)
        let lo = comparison > 0 ? f.nextDown : f
        let hi = comparison < 0 ? f.nextUp : f
        guard lo.isFinite, hi.isFinite else { throw Failure.nonfinite }
        return Interval(lo: lo, hi: hi)
    }
}
#endif
