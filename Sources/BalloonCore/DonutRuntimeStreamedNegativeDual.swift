#if BALLOON_SELECTED_HOLE_WORLD_CYCLE_FIXTURE
// Generator-only dimension extension. Existing RefinedNegativeDual is untouched.
// Full active Gram/LDL in supplied row order, exact ascending-coordinate support.
// Stream point coefficients rather than retaining a k*dimension interval matrix.
// No tolerance, jitter, row deletion, or minimum-policy change.
// Explicit default-off small-row192 fallback retains cumulative guards.
enum DonutRuntimeStreamedNegativeDual {
    typealias Bounds = RefinedNegativeDual.Bounds
    typealias Certificate = RefinedNegativeDual.Certificate
    typealias Refusal = RefinedNegativeDual.Refusal
    typealias TierReport = RefinedNegativeDual.TierReport
    typealias Report = RefinedNegativeDual.Report
    private final class Accounting {
        var arraySteps = 0
        var minimumExponent: Int? = nil
        var maximumExponent: Int? = nil
        let context: BoundedDyadic.Context
        init(_ context: BoundedDyadic.Context) { self.context = context }
        func array(_ count: Int) throws {
            try context.charge(count)
            // Every increment is bounded by the unchanged Context limb cap.
            arraySteps += count
        }
        func observe(_ x: BoundedDyadic.Interval) {
            for e in [x.lower, x.upper] where e.sign != 0 {
                minimumExponent = min(minimumExponent ?? e.exponent, e.exponent)
                maximumExponent = max(maximumExponent ?? e.exponent, e.exponent)
            }
        }
        func input(_ B: [[Double]], _ row: Int, _ column: Int) throws -> Double {
            try array(4) // Two 64-bit indexed reads, two UInt32 work units each.
            return B[row][column]
        }
        func rhs(_ d: [Double], _ row: Int) throws -> Double {
            try array(2); return d[row]
        }
        func point(_ x: Double) throws -> BoundedDyadic.Interval {
            let e = try BoundedDyadic.fromDoubleBits(x.bitPattern, context)
            let value = try BoundedDyadic.interval(e, e, context)
            observe(value); return value
        }
        func op(_ operation: BoundedDyadic.BinaryOperation,
                _ x: BoundedDyadic.Interval, _ y: BoundedDyadic.Interval) throws -> BoundedDyadic.Interval {
            let value: BoundedDyadic.Interval
            switch operation {
            case .multiply, .divide:
                try array(16) // Sign-branch and endpoint bookkeeping, precharged.
                value = try extrema(operation, x, y)
            default:
                value = try BoundedDyadic.binary(operation, x, y, context)
            }
            observe(value); return value
        }
        // Monotonic interval extrema. Endpoint arithmetic remains the unchanged
        // bounded kernel with directed rounding; no midpoint or epsilon test.
        private func extrema(_ operation: BoundedDyadic.BinaryOperation,
                             _ a: BoundedDyadic.Interval,
                             _ b: BoundedDyadic.Interval) throws -> BoundedDyadic.Interval {
            typealias E = BoundedDyadic.Endpoint
            func scalar(_ x: E, _ y: E, _ direction: BoundedDyadic.Direction) throws -> E {
                try BoundedDyadic.binary(operation, x, y, direction: direction, context)
            }
            func interval(_ low: (E,E), _ high: (E,E)) throws -> BoundedDyadic.Interval {
                try BoundedDyadic.interval(scalar(low.0, low.1, .down),
                                           scalar(high.0, high.1, .up), context)
            }
            let al=a.lower, ah=a.upper, bl=b.lower, bh=b.upper
            switch operation {
            case .divide:
                guard bl.sign>0 else { throw BoundedDyadic.Refusal.zeroDivisor }
                let low = al.sign>=0 ? (al,bh) : (al,bl)
                let high = ah.sign>=0 ? (ah,bl) : (ah,bh)
                return try interval(low,high)
            case .multiply:
                if al.sign>=0 {
                    if bl.sign>=0 { return try interval((al,bl),(ah,bh)) }
                    if bh.sign<=0 { return try interval((ah,bl),(al,bh)) }
                    return try interval((ah,bl),(ah,bh))
                }
                if ah.sign<=0 {
                    if bl.sign>=0 { return try interval((al,bh),(ah,bl)) }
                    if bh.sign<=0 { return try interval((ah,bh),(al,bl)) }
                    return try interval((al,bh),(al,bl))
                }
                if bl.sign>=0 { return try interval((al,bh),(ah,bh)) }
                if bh.sign<=0 { return try interval((ah,bl),(al,bl)) }
                let l1=try scalar(al,bh,.down), l2=try scalar(ah,bl,.down)
                let h1=try scalar(al,bl,.up), h2=try scalar(ah,bh,.up)
                let low=try BoundedDyadic.compareEndpoints(l1,l2,context)<=0 ? l1:l2
                let high=try BoundedDyadic.compareEndpoints(h1,h2,context)>=0 ? h1:h2
                return try BoundedDyadic.interval(low,high,context)
            default:
                throw BoundedDyadic.Refusal.invalidInput
            }
        }
        func negate(_ x: BoundedDyadic.Interval) throws -> BoundedDyadic.Interval {
            let value = try BoundedDyadic.negate(x, context)
            observe(value); return value
        }
    }
    private struct Arena {
        // One freshly allocated unaliased mutable array, avoiding nested-row COW.
        // Immutable endpoint magnitudes are shared, never mutated by the owner.
        var cells: [BoundedDyadic.Interval]
        let copyWork: Int
        let accounting: Accounting
        init(count: Int, zero: BoundedDyadic.Interval, accounting: Accounting) throws {
            // Conservatively charge full two-endpoint (10-word) read + write,
            // including potential materialization, per stored interval cell.
            let copyWork = accounting.context.endpointWordLimit * 4
            try accounting.array(count * copyWork)
            self.copyWork = copyWork
            self.cells = [BoundedDyadic.Interval](repeating: zero, count: count)
            self.accounting = accounting
        }
        func get(_ index: Int) throws -> BoundedDyadic.Interval {
            try accounting.array(copyWork); return cells[index]
        }
        mutating func put(_ index: Int, _ value: BoundedDyadic.Interval) throws {
            try accounting.array(copyWork); accounting.observe(value); cells[index] = value
        }
    }
    private enum NumericalFailure: Error {
        case pivot, winner, converted
    }

    static func operationForCheck(_ operation: BoundedDyadic.BinaryOperation,
                                  _ a: BoundedDyadic.Interval, _ b: BoundedDyadic.Interval,
                                  context: BoundedDyadic.Context) throws -> BoundedDyadic.Interval {
        try Accounting(context).op(operation,a,b)
    }
    // Caller retains one generator-scoped Context for the QP, with a permanent full
    // 50.6M reservation and 16*k*dimension dense-materialization reservation.
    static func certify(B: [[Double]], d: [Double], context c: BoundedDyadic.Context) -> Report {
        let a = Accounting(c)
        var tiers: [TierReport] = []
        func report(_ certificate: Certificate? = nil, _ refusal: Refusal? = nil,
                    _ kernel: BoundedDyadic.Refusal? = nil) -> Report {
            Report(certificate: certificate, refusal: refusal, kernelRefusal: kernel,
                   tiers: tiers, counters: c.counters, chargedArraySteps: a.arraySteps,
                   minimumObservedEndpointExponent: a.minimumExponent,
                   maximumObservedEndpointExponent: a.maximumExponent)
        }
        do { try c.beginAttempt() } catch let e as BoundedDyadic.Refusal {
            return report(nil, .kernel, e)
        } catch { return report(nil, .kernel, .contextUnknown) }
        let k = B.count
        // Bounds precede dimension-controlled allocation and traversal.
        guard k > 0, k <= 64, d.count == k, let dimension = B.first?.count,
              dimension > 512, dimension <= 1024, k * dimension <= 32_768 else { return report(nil, .invalidShape) }
        do { try a.array(2 * k) } catch let e as BoundedDyadic.Refusal { return report(nil, .kernel, e) }
        catch { return report(nil, .kernel, .contextUnknown) }
        guard B.allSatisfy({ $0.count == dimension }) else { return report(nil, .invalidShape) }
        var supports: [[Int]] = []
        do {
            try a.array(4 * k + 256) // Outer references/capacity + two tier records.
            supports.reserveCapacity(k); tiers.reserveCapacity(2)
            for row in 0..<k {
                guard try a.rhs(d, row).isFinite else { return report(nil, .nonfinite) }
                try a.array(2 * dimension)
                var columns: [Int] = []; columns.reserveCapacity(dimension)
                for column in 0..<dimension {
                    let value = try a.input(B, row, column)
                    guard value.isFinite else { return report(nil, .nonfinite) }
                    if value != 0 { try a.array(2); columns.append(column) }
                }
                try a.array(4); supports.append(columns)
            }
        } catch let e as BoundedDyadic.Refusal { return report(nil, .kernel, e) }
        catch { return report(nil, .kernel, .contextUnknown) }
        var last: Refusal = .pivotUnresolved
#if WORLD_SMALL_QP_192_FALLBACK_EXPERIMENT
        let tierCount = k <= 16 && c.permits192Fallback ? 3 : 2
#else
        let tierCount = 2
#endif
        for tierIndex in 0..<tierCount {
            let precision = tierIndex == 0 ? 128 : (tierIndex == 1 ? 160 : 192)
#if WORLD_SMALL_QP_192_FALLBACK_EXPERIMENT
            if precision == 192 {
                // Refuse before any third-report allocation on failed charge.
                do { try a.array(128) }
                catch let e as BoundedDyadic.Refusal { return report(nil, .kernel, e) }
                catch { return report(nil, .kernel, .contextUnknown) }
                tiers.reserveCapacity(3)
            }
#endif
            var certificate: Certificate? = nil
            var refusal: Refusal? = nil
            var kernel: BoundedDyadic.Refusal? = nil
            do {
                try c.beginTier(precision)
                do { certificate = try solveTier(B: B, d: d, supports: supports,
                                                 precision: precision, accounting: a) }
                catch NumericalFailure.pivot { refusal = .pivotUnresolved }
                catch NumericalFailure.winner { refusal = .winnerUnresolved }
                catch NumericalFailure.converted { refusal = .convertedBoundsUnresolved }
                catch let e as BoundedDyadic.Refusal { refusal = .kernel; kernel = e }
                catch { refusal = .kernel; kernel = .contextUnknown }
                try c.endTier()
            } catch let e as BoundedDyadic.Refusal { refusal = .kernel; kernel = e }
            catch { refusal = .kernel; kernel = .contextUnknown }
            tiers.append(TierReport(precision: precision, refusal: refusal,
                                    kernelRefusal: kernel, counters: c.counters))
            if let certificate, refusal == nil, kernel == nil { return report(certificate) }
            last = refusal ?? .kernel
            if let kernel {
                if kernel == .intervalBudget && c.counters.intervalOperations < c.limits.intervalOperations
                    && c.counters.tierIntervalOperations >= c.limits.tierIntervalOperations && tierIndex + 1 < tierCount {
                    continue
                }
                return report(nil, .kernel, kernel)
            }
        }
        return report(nil, last)
    }

    private static func solveTier(B: [[Double]], d: [Double], supports: [[Int]],
                                  precision: Int, accounting a: Accounting) throws -> Certificate {
        let c = a.context, k = B.count
        let gram = 0, factor = k * k, pivot = factor + k * k
        let y = pivot + k, w = y + k, mu = w + k, inverse = mu + k, cellCount = inverse + k
        // G,L,P,y,w,mu,inverse: 2*k^2+5*k cells. Also reserve 2*k
        // output-bound cells and24 local/endpoint-helper copies. At k=64 this
        // is8664; kernel transients reserve up to12 more, below10000 cells.
        return try c.withCells(cellCount + 2 * k + 24) {
            let zero = try BoundedDyadic.interval(.zero, .zero, c)
            var arena = try Arena(count: cellCount, zero: zero, accounting: a)
            let one = try a.point(1.0)
            for i in 0..<k {
                for j in 0...i {
                    var sum = zero
                    var u = 0, v = 0
                    try a.array(8) // Final terminating support-count/reference reads.
                    // Sorted support intersection skips only exact +/-zero
                    // products, retaining ascending original coordinate order.
                    while u < supports[i].count && v < supports[j].count {
                        try a.array(16) // Counts, nested references and index reads.
                        let left = supports[i][u], right = supports[j][v]
                        if left < right { u += 1 }
                        else if right < left { v += 1 }
                        else {
                            let lhs = try a.point(a.input(B, i, left))
                            let rhs = try a.point(a.input(B, j, right))
                            sum = try a.op(.add, sum, a.op(.multiply, lhs, rhs))
                            u += 1; v += 1
                        }
                    }
                    try arena.put(gram + i * k + j, sum)
                    if i != j { try arena.put(gram + j * k + i, sum) }
                }
            }
            // Full original active-row order. All pivots must be positive.
            for j in 0..<k {
                var sum = zero
                for t in 0..<j {
                    let l = try arena.get(factor + j * k + t)
                    let square = try a.op(.multiply, l, l)
                    sum = try a.op(.add, sum, a.op(.multiply, square, arena.get(pivot + t)))
                }
                let p = try a.op(.subtract, arena.get(gram + j * k + j), sum)
                guard p.lower.sign > 0 else { throw NumericalFailure.pivot }
                try arena.put(pivot + j, p)
                // One outward positive reciprocal per pivot, reused below.
                try arena.put(inverse + j, a.op(.divide, one, p))
                if j + 1 < k {
                    for i in (j + 1)..<k {
                        sum = zero
                        for t in 0..<j {
                            let product = try a.op(.multiply, arena.get(factor + i * k + t),
                                                   arena.get(factor + j * k + t))
                            sum = try a.op(.add, sum, a.op(.multiply, product, arena.get(pivot + t)))
                        }
                        let numerator = try a.op(.subtract, arena.get(gram + i * k + j), sum)
                        try arena.put(factor + i * k + j, a.op(.multiply, numerator, arena.get(inverse + j)))
                    }
                }
            }
            for i in 0..<k {
                var sum = zero
                for j in 0..<i {
                    sum = try a.op(.add, sum, a.op(.multiply, arena.get(factor + i * k + j), arena.get(y + j)))
                }
                let value = try a.op(.subtract, a.point(a.rhs(d, i)), sum)
                try arena.put(y + i, value)
                try arena.put(w + i, a.op(.multiply, value, arena.get(inverse + i)))
            }
            for i in stride(from: k - 1, through: 0, by: -1) {
                var sum = zero
                if i + 1 < k {
                    for j in (i + 1)..<k {
                        sum = try a.op(.add, sum, a.op(.multiply, arena.get(factor + j * k + i), arena.get(mu + j)))
                    }
                }
                try arena.put(mu + i, a.op(.subtract, arena.get(w + i), sum))
            }
            func convert(_ x: BoundedDyadic.Interval) throws -> Bounds {
                let lower = Double(bitPattern: try BoundedDyadic.toDoubleBits(x.lower, direction: .down, c))
                let upper = Double(bitPattern: try BoundedDyadic.toDoubleBits(x.upper, direction: .up, c))
                guard lower.isFinite, upper.isFinite, lower <= upper else { throw NumericalFailure.converted }
                return Bounds(lower: lower, upper: upper)
            }
            try a.array(10 * k) // Bounds capacities and returned row-index capacity.
            var pivotBounds: [Bounds] = [], multiplierBounds: [Bounds] = [], remaining: [Int] = []
            pivotBounds.reserveCapacity(k); multiplierBounds.reserveCapacity(k); remaining.reserveCapacity(k)
            for i in 0..<k {
                let value = try convert(arena.get(pivot + i))
                guard value.lower > 0 else { throw NumericalFailure.converted }
                try a.array(6); pivotBounds.append(value); remaining.append(i)
                let multiplier = try convert(arena.get(mu + i))
                try a.array(4); multiplierBounds.append(multiplier)
            }
            var winner: Int? = nil
            for i in 0..<k {
                try a.array(4)
                guard multiplierBounds[i].upper < 0 else { continue }
                var unique = true
                for j in 0..<k where i != j {
                    try a.array(8)
                    if !(multiplierBounds[i].upper < multiplierBounds[j].lower) { unique = false; break }
                }
                if unique { guard winner == nil else { throw NumericalFailure.winner }; winner = i }
            }
            guard let winner else { throw NumericalFailure.winner }
            return Certificate(activeIndex: winner, multiplierBounds: multiplierBounds,
                               reducedPivotBounds: pivotBounds, unitRows: [],
                               remainingRows: remaining, precision: precision)
        }
    }
}

#endif
