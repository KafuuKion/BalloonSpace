#if BALLOON_SELECTED_HOLE_WORLD_CYCLE_FIXTURE && BALLOON_DONUT_RUNTIME_CANDIDATE
// Source-only standalone certificate. No geometry, candidate, or solver state.
// Compile alongside the accepted, unchanged BoundedDyadic.swift.
enum RefinedNegativeDual {
    struct Bounds {
        let lower: Double
        let upper: Double
    }
    struct Certificate {
        let activeIndex: Int
        let multiplierBounds: [Bounds] // EVERY original equality, supplied order.
        let reducedPivotBounds: [Bounds] // Stable remaining-row LDL order.
        let unitRows: [Int]
        let remainingRows: [Int]
        let precision: Int
    }
    enum Refusal: String {
        case invalidShape, nonfinite, unsupportedUnitMask
        case pivotUnresolved, winnerUnresolved, convertedBoundsUnresolved
        case kernel
    }
    struct TierReport {
        let precision: Int
        let refusal: Refusal?
        let kernelRefusal: BoundedDyadic.Refusal?
        let counters: BoundedDyadic.Counters
    }
    struct Report {
        let certificate: Certificate?
        let refusal: Refusal?
        let kernelRefusal: BoundedDyadic.Refusal?
        let tiers: [TierReport]
        let counters: BoundedDyadic.Counters
        let chargedArraySteps: Int // Included in Context.limbSteps, not extra credit.
        let minimumObservedEndpointExponent: Int?
        let maximumObservedEndpointExponent: Int?
    }
    private final class Accounting {
        var arraySteps = 0
        var useBoundedExtrema = false // Enabled only for newly admitted large non-unit blocks.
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
                if useBoundedExtrema {
                    try array(16) // Same sign/endpoint bookkeeping as the reviewed streamed owner.
                    value = try extrema(operation, x, y)
                } else {
                    value = try BoundedDyadic.binary(operation, x, y, context)
                }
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
    private struct Mask {
        let unitRows: [Int]
        let coordinates: [Int]
        let signs: [Int]
        let remaining: [Int]
        let occupied: [Bool]
        let dimension: Int
    }
    private struct Arena {
        // One freshly allocated unaliased mutable array, avoiding nested-row COW.
        // Immutable endpoint magnitudes are shared, never mutated by the owner.
        var cells: [BoundedDyadic.Interval]
        let accounting: Accounting
        init(count: Int, zero: BoundedDyadic.Interval, accounting: Accounting) throws {
            // Conservatively charge full two-endpoint (10-word) read + write,
            // including potential materialization, per stored interval cell.
            try accounting.array(count * 20)
            self.cells = [BoundedDyadic.Interval](repeating: zero, count: count)
            self.accounting = accounting
        }
        func get(_ index: Int) throws -> BoundedDyadic.Interval {
            try accounting.array(20); return cells[index]
        }
        mutating func put(_ index: Int, _ value: BoundedDyadic.Interval) throws {
            try accounting.array(20); accounting.observe(value); cells[index] = value
        }
    }
    private enum NumericalFailure: Error {
        case pivot, winner, converted
    }

    // The caller owns one Context for its entire QP. This entry point consumes
    // an attempt, never creates/replaces Context, and never resets global work.
    // Two fixed tiers only: 128, then 160 if the first proof is unresolved.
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
        // These bounds precede all dimension-controlled loops/allocation.
        guard k > 0, k <= 64, d.count == k, let dimension = B.first?.count,
              dimension > 0, dimension <= 512, k * dimension <= 32_768,
              B.allSatisfy({ $0.count == dimension }) else { return report(nil, .invalidShape) }
        var unitRows: [Int] = [], coordinates: [Int] = [], signs: [Int] = [], remaining: [Int] = []
        var occupied: [Bool]
        do {
            // Reserve bounded metadata capacity before appending: no growth copies.
            // Int/Double element reads/writes conservatively charge two UInt32
            // work units; Bool charges one. References/index metadata are not
            // magnitude accesses, but these extra units share the limb budget.
            try a.array(8 * k) // Four k-element Int buffers, two-word slots.
            unitRows.reserveCapacity(k); coordinates.reserveCapacity(k)
            signs.reserveCapacity(k); remaining.reserveCapacity(k)
            try a.array(256) // Two 64-word diagnostic records: capacity + future writes.
            tiers.reserveCapacity(2)
            try a.array(dimension) // Bool zero writes before bounded allocation.
            occupied = [Bool](repeating: false, count: dimension)
            for row in 0..<k {
                guard try a.rhs(d, row).isFinite else { return report(nil, .nonfinite) }
                var supportCount = 0, coordinate = 0, coefficient = 0.0
                for column in 0..<dimension {
                    let value = try a.input(B, row, column)
                    guard value.isFinite else { return report(nil, .nonfinite) }
                    if value != 0 { supportCount += 1; coordinate = column; coefficient = value }
                }
                if supportCount == 1 && (coefficient == 1 || coefficient == -1) {
                    try a.array(1)
                    guard !occupied[coordinate] else { return report(nil, .unsupportedUnitMask) }
                    try a.array(7) // Three two-word Int appends and one Bool write.
                    occupied[coordinate] = true
                    unitRows.append(row); coordinates.append(coordinate); signs.append(coefficient == 1 ? 1 : -1)
                } else { try a.array(2); remaining.append(row) }
            }
        } catch let e as BoundedDyadic.Refusal { return report(nil, .kernel, e) }
        catch { return report(nil, .kernel, .contextUnknown) }
        // The signed-unit family may be empty: u=0 makes the fixed
        // contribution zero and the reduced system exactly B*B^T. The same
        // positive-pivot and full-order negative-dual proof remains required.
        guard !remaining.isEmpty else {
            return report(nil, .unsupportedUnitMask)
        }
        let mask = Mask(unitRows: unitRows, coordinates: coordinates, signs: signs,
                        remaining: remaining, occupied: occupied, dimension: dimension)
        // Only extend the previously unsupported >16 reduced-row case.
        // Existing supported inputs retain their exact path and accounting.
        var blocks: [[Int]]? = nil
        if remaining.count > 16 {
            do {
                blocks = try supportBlocks(B: B, accounting: a)
                guard let blocks, blocks.count > 1 else { return report(nil, .unsupportedUnitMask) }
                for rows in blocks {
                    try a.array(4 * k * rows.count)
                    let reducedCount = rows.filter({ remaining.contains($0) }).count
                    if reducedCount > 16 {
                        // New scope is non-unit blocks only. Count exact support,
                        // including subnormals, before admitting the polynomial solve.
                        guard reducedCount == rows.count else { return report(nil, .unsupportedUnitMask) }
                        try a.array(dimension)
                        var used = [Bool](repeating: false, count: dimension)
                        for row in rows {
                            for column in 0..<dimension {
                                if try a.input(B, row, column) != 0 { try a.array(1); used[column] = true }
                            }
                        }
                        var width = 0
                        for column in 0..<dimension {
                            try a.array(3)
                            if used[column] { width += 1 }
                        }
                        guard supportsNonUnitBlock(rows: reducedCount, width: width) else {
                            return report(nil, .unsupportedUnitMask)
                        }
                        a.useBoundedExtrema = true
                    }
                }
            } catch let e as BoundedDyadic.Refusal { return report(nil, .kernel, e) }
            catch { return report(nil, .kernel, .contextUnknown) }
        }
        var last: Refusal = .pivotUnresolved
        for precision in [128, 160] {
            var certificate: Certificate? = nil
            var refusal: Refusal? = nil
            var kernel: BoundedDyadic.Refusal? = nil
            do {
                try c.beginTier(precision)
                // solveTier reserves all retained interval arrays + bounded owner
                // locals; unwinding releases them BEFORE endTier or another tier.
                do {
                    if let blocks {
                        certificate = try solveBlocks(B: B, d: d, mask: mask, blocks: blocks,
                                                      precision: precision, accounting: a)
                    } else {
                        certificate = try solveTier(B: B, d: d, mask: mask, precision: precision, accounting: a)
                    }
                }
                catch NumericalFailure.pivot { refusal = .pivotUnresolved }
                catch NumericalFailure.winner { refusal = .winnerUnresolved }
                catch NumericalFailure.converted { refusal = .convertedBoundsUnresolved }
                catch let e as BoundedDyadic.Refusal { refusal = .kernel; kernel = e }
                catch { refusal = .kernel; kernel = .contextUnknown }
                try c.endTier()
            } catch let e as BoundedDyadic.Refusal { refusal = .kernel; kernel = e }
            catch { refusal = .kernel; kernel = .contextUnknown }
            // Capacity and both possible record writes were precharged before
            // proof work. Reporting cannot replace the actual exhaustion cause.
            tiers.append(TierReport(precision: precision, refusal: refusal,
                                    kernelRefusal: kernel, counters: c.counters))
            if let certificate, refusal == nil, kernel == nil { return report(certificate) }
            last = refusal ?? .kernel
            // A tier-local interval cap may allow the next fixed tier. All
            // cumulative exhaustion or other kernel failures stop immediately.
            if let kernel {
                if kernel == .intervalBudget && c.counters.intervalOperations < c.limits.intervalOperations
                    && c.counters.tierIntervalOperations >= c.limits.tierIntervalOperations && precision == 128 {
                    continue
                }
                return report(nil, .kernel, kernel)
            }
        }
        return report(nil, last)
    }

    // Exact binary64 support incidence: +/-zero are absent; every other
    // finite value, including subnormals, joins rows. No dot-product threshold.
    private static func supportBlocks(B: [[Double]], accounting a: Accounting) throws -> [[Int]] {
        let k = B.count, dimension = B[0].count
        try a.array(8 * k + 2 * dimension)
        var label = Array(0..<k)
        var owner = [Int](repeating: -1, count: dimension)
        for row in 0..<k {
            for column in 0..<dimension {
                let value = try a.input(B, row, column)
                if value != 0 {
                    try a.array(4)
                    let prior = owner[column]
                    if prior < 0 { owner[column] = row }
                    else {
                        try a.array(4)
                        let from = label[row], to = label[prior]
                        if from != to {
                            for i in 0..<k {
                                try a.array(4)
                                if label[i] == from { label[i] = to }
                            }
                        }
                    }
                }
            }
        }
        var result: [[Int]] = []
        result.reserveCapacity(k)
        for row in 0..<k {
            // Stable first-occurrence component order and original row order.
            try a.array(8 * k)
            if (0..<row).contains(where: { label[$0] == label[row] }) { continue }
            var rows: [Int] = []
            rows.reserveCapacity(k)
            try a.array(6 * k)
            for i in 0..<k where label[i] == label[row] { rows.append(i) }
            result.append(rows)
        }
        return result
    }

    private static func solveBlocks(B: [[Double]], d: [Double], mask m: Mask, blocks: [[Int]],
                                    precision: Int, accounting a: Accounting) throws -> Certificate {
        let k = B.count, dimension = m.dimension
        try a.array(8 * k + 8 * m.remaining.count)
        var multipliers = [Bounds](repeating: Bounds(lower: 0, upper: 0), count: k)
        var pivots = [Bounds](repeating: Bounds(lower: 0, upper: 0), count: m.remaining.count)
        // Retained global bounds are conservatively charged as interval cells
        // plus the returned block bounds during reassembly. No context/attempt/tier resets here.
        return try a.context.withCells(2 * (k + m.remaining.count)) {
            for rows in blocks {
                try a.array(3 * dimension + 12 * k)
                var used = [Bool](repeating: false, count: dimension)
                var columns: [Int] = []
                columns.reserveCapacity(dimension)
                for row in rows {
                    try a.array(2)
                    for column in 0..<dimension {
                        if try a.input(B, row, column) != 0 { try a.array(1); used[column] = true }
                    }
                }
                for column in 0..<dimension {
                    try a.array(3)
                    if used[column] { columns.append(column) }
                }
                // An all-zero row is singular; never silently discard it.
                guard !columns.isEmpty else { throw NumericalFailure.pivot }
                let width = columns.count
                try a.array(8 * rows.count * width + 20 * rows.count + width)
                var localB: [[Double]] = [], localD: [Double] = []
                var units: [Int] = [], coordinates: [Int] = [], signs: [Int] = [], remaining: [Int] = []
                var occupied = [Bool](repeating: false, count: width)
                localB.reserveCapacity(rows.count); localD.reserveCapacity(rows.count)
                units.reserveCapacity(rows.count); coordinates.reserveCapacity(rows.count)
                signs.reserveCapacity(rows.count); remaining.reserveCapacity(rows.count)
                for (local, row) in rows.enumerated() {
                    try a.array(8 * width + 6 * k)
                    var values: [Double] = []; values.reserveCapacity(width)
                    for column in columns { values.append(try a.input(B, row, column)) }
                    localB.append(values); localD.append(try a.rhs(d, row))
                    if let s = m.unitRows.firstIndex(of: row) {
                        guard let column = columns.firstIndex(of: m.coordinates[s]) else { throw NumericalFailure.pivot }
                        units.append(local); coordinates.append(column); signs.append(m.signs[s]); occupied[column] = true
                    } else { remaining.append(local) }
                }
                guard remaining.count <= 16 || (units.isEmpty &&
                    supportsNonUnitBlock(rows: remaining.count, width: width)) else { throw NumericalFailure.pivot }
                let localMask = Mask(unitRows: units, coordinates: coordinates, signs: signs,
                                     remaining: remaining, occupied: occupied, dimension: width)
                let proof = try solveTier(B: localB, d: localD, mask: localMask, precision: precision,
                                          accounting: a, requireWinner: false)
                for (local, row) in rows.enumerated() {
                    try a.array(10); multipliers[row] = proof.multiplierBounds[local]
                }
                for (i, local) in remaining.enumerated() {
                    try a.array(6 * k + 12)
                    guard let global = m.remaining.firstIndex(of: rows[local]) else { throw NumericalFailure.pivot }
                    pivots[global] = proof.reducedPivotBounds[i]
                }
            }
            var winner: Int? = nil
            for i in 0..<k {
                try a.array(4)
                guard multipliers[i].upper < 0 else { continue }
                var unique = true
                for j in 0..<k where i != j {
                    try a.array(8)
                    if !(multipliers[i].upper < multipliers[j].lower) { unique = false; break }
                }
                if unique { guard winner == nil else { throw NumericalFailure.winner }; winner = i }
            }
            guard let winner else { throw NumericalFailure.winner }
            return Certificate(activeIndex: winner, multiplierBounds: multipliers,
                               reducedPivotBounds: pivots, unitRows: m.unitRows,
                               remainingRows: m.remaining, precision: precision)
        }
    }

    // For n non-unit rows and w used columns, the existing solve performs
    // n(n+1)w + n(n*n-1)/2 + 3n*n + 2n interval binary operations:
    // Gram, LDL, RHS, and both substitutions. Retained arena cells are
    // nw + 2n*n + 5n. Both bounds must fit the already-supported n=16,w=512
    // non-unit solve. This admits sparse-width blocks without a new work,
    // precision, attempt, limb, or cell budget. All arithmetic is bounded by
    // the public k<=64 and dimension<=512 shape checks before multiplication.
    private static func supportsNonUnitBlock(rows n: Int, width w: Int) -> Bool {
        guard n > 0, n <= 64, w > 0, w <= 512 else { return false }
        let cells = n * w + 2 * n * n + 5 * n
        let operations = n * (n + 1) * w + n * (n * n - 1) / 2 + 3 * n * n + 2 * n
        return cells <= 8_784 && operations <= 142_104
    }

    private static func solveTier(B: [[Double]], d: [Double], mask m: Mask, precision: Int,
                                  accounting a: Accounting, requireWinner: Bool = true) throws -> Certificate {
        let c = a.context, k = B.count, n = m.remaining.count, u = m.unitRows.count, dimension = m.dimension
        // All arithmetic uses prechecked k<=64, D<=512 and either n<=16
        // or the bounded non-unit block operation/cell envelope above.
        // Partition a single flat array into fixed/free/rhs/Gram/L/pivot/y/w/mu.
        let fixed = 0, free = fixed + u, rhs = free + n * dimension
        let gram = rhs + n, factor = gram + n * n, pivot = factor + n * n
        let y = pivot + n, w = y + n, mu = w + n, cellCount = mu + k
        // At most 16 owner-local interval/endpoint-equivalent cells coexist:
        // zero, coefficient/point, acc, lhs/rhs/product/sum, pivot and numerator,
        // solve operands/results, and conversion endpoint copies. Kernel calls
        // reserve their own additional transients (maximum 12) independently.
        // Newly admitted systems use the reviewed extrema helper. Reserve its
        // extra endpoint copies and output bounds as in the streamed owner;
        // old supported systems retain their exact cell accounting.
        let ownerCells = a.useBoundedExtrema ? 24 + 2 * k : 16
        return try c.withCells(cellCount + ownerCells) {
            let zero = try BoundedDyadic.interval(.zero, .zero, c)
            var arena = try Arena(count: cellCount, zero: zero, accounting: a)
            func metadata<T>(_ array: [T], _ index: Int) throws -> T { try a.array(2); return array[index] }
            for s in 0..<u {
                let row = try metadata(m.unitRows, s)
                var value = try a.point(a.rhs(d, row))
                if try metadata(m.signs, s) == -1 { value = try a.negate(value) }
                try arena.put(fixed + s, value)
            }
            for i in 0..<n {
                let row = try metadata(m.remaining, i)
                for column in 0..<dimension {
                    let isFixed = try metadata(m.occupied, column)
                    if !isFixed { try arena.put(free + i * dimension + column, a.point(a.input(B, row, column))) }
                }
                var contribution = zero
                for s in 0..<u {
                    let column = try metadata(m.coordinates, s)
                    let coefficient = try a.point(a.input(B, row, column))
                    let product = try a.op(.multiply, coefficient, arena.get(fixed + s))
                    contribution = try a.op(.add, contribution, product)
                }
                try arena.put(rhs + i, a.op(.subtract, a.point(a.rhs(d, row)), contribution))
            }
            // Symmetry is exact for the supplied point rows; compute each lower
            // entry once, then store the same outward enclosure in both halves.
            for i in 0..<n {
                for j in 0...i {
                    var sum = zero
                    for column in 0..<dimension {
                        let product = try a.op(.multiply, arena.get(free + i * dimension + column),
                                               arena.get(free + j * dimension + column))
                        sum = try a.op(.add, sum, product)
                    }
                    try arena.put(gram + i * n + j, sum)
                    if i != j { try arena.put(gram + j * n + i, sum) }
                }
            }
            // Outward LDL, no square root, pivoting, tolerance, or jitter.
            for j in 0..<n {
                var sum = zero
                for t in 0..<j {
                    let l = try arena.get(factor + j * n + t)
                    let square = try a.op(.multiply, l, l)
                    sum = try a.op(.add, sum, a.op(.multiply, square, arena.get(pivot + t)))
                }
                let p = try a.op(.subtract, arena.get(gram + j * n + j), sum)
                guard p.lower.sign > 0 else { throw NumericalFailure.pivot }
                try arena.put(pivot + j, p)
                if j + 1 < n {
                    for i in (j + 1)..<n {
                        sum = zero
                        for t in 0..<j {
                            let product = try a.op(.multiply, arena.get(factor + i * n + t),
                                                   arena.get(factor + j * n + t))
                            sum = try a.op(.add, sum, a.op(.multiply, product, arena.get(pivot + t)))
                        }
                        let numerator = try a.op(.subtract, arena.get(gram + i * n + j), sum)
                        try arena.put(factor + i * n + j, a.op(.divide, numerator, p))
                    }
                }
            }
            // L*y=rhs; D*w=y; L^T*mu_remaining=w.
            for i in 0..<n {
                var sum = zero
                for j in 0..<i {
                    sum = try a.op(.add, sum, a.op(.multiply, arena.get(factor + i * n + j), arena.get(y + j)))
                }
                let value = try a.op(.subtract, arena.get(rhs + i), sum)
                try arena.put(y + i, value)
                try arena.put(w + i, a.op(.divide, value, arena.get(pivot + i)))
            }
            for i in stride(from: n - 1, through: 0, by: -1) {
                var sum = zero
                if i + 1 < n {
                    for j in (i + 1)..<n {
                        let row = try metadata(m.remaining, j)
                        sum = try a.op(.add, sum, a.op(.multiply, arena.get(factor + j * n + i), arena.get(mu + row)))
                    }
                }
                let row = try metadata(m.remaining, i)
                try arena.put(mu + row, a.op(.subtract, arena.get(w + i), sum))
            }
            // Reconstruct EVERY signed-unit multiplier, including couplings.
            for s in 0..<u {
                let column = try metadata(m.coordinates, s), row = try metadata(m.unitRows, s)
                var sum = zero
                for j in 0..<n {
                    let other = try metadata(m.remaining, j)
                    let coefficient = try a.point(a.input(B, other, column))
                    sum = try a.op(.add, sum, a.op(.multiply, coefficient, arena.get(mu + other)))
                }
                var value = try a.op(.subtract, arena.get(fixed + s), sum)
                if try metadata(m.signs, s) == -1 { value = try a.negate(value) }
                try arena.put(mu + row, value)
            }
            func convert(_ x: BoundedDyadic.Interval) throws -> Bounds {
                let lower = Double(bitPattern: try BoundedDyadic.toDoubleBits(x.lower, direction: .down, c))
                let upper = Double(bitPattern: try BoundedDyadic.toDoubleBits(x.upper, direction: .up, c))
                guard lower.isFinite, upper.isFinite, lower <= upper else { throw NumericalFailure.converted }
                return Bounds(lower: lower, upper: upper)
            }
            var pivotBounds: [Bounds] = [], multiplierBounds: [Bounds] = []
            try a.array(4 * (n + k)) // Two-Double bounds, preallocated capacity.
            pivotBounds.reserveCapacity(n); multiplierBounds.reserveCapacity(k)
            for i in 0..<n {
                let value = try convert(arena.get(pivot + i))
                guard value.lower > 0 else { throw NumericalFailure.converted }
                try a.array(4); pivotBounds.append(value)
            }
            for i in 0..<k {
                let value = try convert(arena.get(mu + i))
                try a.array(4); multiplierBounds.append(value)
            }
            // Block solves return all certified bounds, even without a local
            // negative winner. Eligibility is decided once across ALL blocks.
            if !requireWinner {
                return Certificate(activeIndex: -1, multiplierBounds: multiplierBounds,
                                   reducedPivotBounds: pivotBounds, unitRows: m.unitRows,
                                   remainingRows: m.remaining, precision: precision)
            }
            // Recheck finite shape and strict full-order predicate ONLY on the
            // outward binary64 bounds that the caller will receive.
            guard multiplierBounds.count == k, pivotBounds.count == n else { throw NumericalFailure.converted }
            var winner: Int? = nil
            for i in 0..<k {
                try a.array(4) // Conservative whole two-Double Bounds read.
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
                               reducedPivotBounds: pivotBounds, unitRows: m.unitRows,
                               remainingRows: m.remaining, precision: precision)
        }
    }
}

#else
// Source-only standalone certificate. No geometry, candidate, or solver state.
// Compile alongside the accepted, unchanged BoundedDyadic.swift.
enum RefinedNegativeDual {
    struct Bounds {
        let lower: Double
        let upper: Double
    }
    struct Certificate {
        let activeIndex: Int
        let multiplierBounds: [Bounds] // EVERY original equality, supplied order.
        let reducedPivotBounds: [Bounds] // Stable remaining-row LDL order.
        let unitRows: [Int]
        let remainingRows: [Int]
        let precision: Int
    }
    enum Refusal: String {
        case invalidShape, nonfinite, unsupportedUnitMask
        case pivotUnresolved, winnerUnresolved, convertedBoundsUnresolved
        case kernel
    }
    struct TierReport {
        let precision: Int
        let refusal: Refusal?
        let kernelRefusal: BoundedDyadic.Refusal?
        let counters: BoundedDyadic.Counters
    }
    struct Report {
        let certificate: Certificate?
        let refusal: Refusal?
        let kernelRefusal: BoundedDyadic.Refusal?
        let tiers: [TierReport]
        let counters: BoundedDyadic.Counters
        let chargedArraySteps: Int // Included in Context.limbSteps, not extra credit.
        let minimumObservedEndpointExponent: Int?
        let maximumObservedEndpointExponent: Int?
    }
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
            let value = try BoundedDyadic.binary(operation, x, y, context)
            observe(value); return value
        }
        func negate(_ x: BoundedDyadic.Interval) throws -> BoundedDyadic.Interval {
            let value = try BoundedDyadic.negate(x, context)
            observe(value); return value
        }
    }
    private struct Mask {
        let unitRows: [Int]
        let coordinates: [Int]
        let signs: [Int]
        let remaining: [Int]
        let occupied: [Bool]
        let dimension: Int
    }
    private struct Arena {
        // One freshly allocated unaliased mutable array, avoiding nested-row COW.
        // Immutable endpoint magnitudes are shared, never mutated by the owner.
        var cells: [BoundedDyadic.Interval]
        let accounting: Accounting
        init(count: Int, zero: BoundedDyadic.Interval, accounting: Accounting) throws {
            // Conservatively charge full two-endpoint (10-word) read + write,
            // including potential materialization, per stored interval cell.
            try accounting.array(count * 20)
            self.cells = [BoundedDyadic.Interval](repeating: zero, count: count)
            self.accounting = accounting
        }
        func get(_ index: Int) throws -> BoundedDyadic.Interval {
            try accounting.array(20); return cells[index]
        }
        mutating func put(_ index: Int, _ value: BoundedDyadic.Interval) throws {
            try accounting.array(20); accounting.observe(value); cells[index] = value
        }
    }
    private enum NumericalFailure: Error {
        case pivot, winner, converted
    }

    // The caller owns one Context for its entire QP. This entry point consumes
    // an attempt, never creates/replaces Context, and never resets global work.
    // Two fixed tiers only: 128, then 160 if the first proof is unresolved.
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
        // These bounds precede all dimension-controlled loops/allocation.
        guard k > 0, k <= 64, d.count == k, let dimension = B.first?.count,
              dimension > 0, dimension <= 512, k * dimension <= 32_768,
              B.allSatisfy({ $0.count == dimension }) else { return report(nil, .invalidShape) }
        var unitRows: [Int] = [], coordinates: [Int] = [], signs: [Int] = [], remaining: [Int] = []
        var occupied: [Bool]
        do {
            // Reserve bounded metadata capacity before appending: no growth copies.
            // Int/Double element reads/writes conservatively charge two UInt32
            // work units; Bool charges one. References/index metadata are not
            // magnitude accesses, but these extra units share the limb budget.
            try a.array(8 * k) // Four k-element Int buffers, two-word slots.
            unitRows.reserveCapacity(k); coordinates.reserveCapacity(k)
            signs.reserveCapacity(k); remaining.reserveCapacity(k)
            try a.array(256) // Two 64-word diagnostic records: capacity + future writes.
            tiers.reserveCapacity(2)
            try a.array(dimension) // Bool zero writes before bounded allocation.
            occupied = [Bool](repeating: false, count: dimension)
            for row in 0..<k {
                guard try a.rhs(d, row).isFinite else { return report(nil, .nonfinite) }
                var supportCount = 0, coordinate = 0, coefficient = 0.0
                for column in 0..<dimension {
                    let value = try a.input(B, row, column)
                    guard value.isFinite else { return report(nil, .nonfinite) }
                    if value != 0 { supportCount += 1; coordinate = column; coefficient = value }
                }
                if supportCount == 1 && (coefficient == 1 || coefficient == -1) {
                    try a.array(1)
                    guard !occupied[coordinate] else { return report(nil, .unsupportedUnitMask) }
                    try a.array(7) // Three two-word Int appends and one Bool write.
                    occupied[coordinate] = true
                    unitRows.append(row); coordinates.append(coordinate); signs.append(coefficient == 1 ? 1 : -1)
                } else { try a.array(2); remaining.append(row) }
            }
        } catch let e as BoundedDyadic.Refusal { return report(nil, .kernel, e) }
        catch { return report(nil, .kernel, .contextUnknown) }
        // The signed-unit family may be empty: u=0 makes the fixed
        // contribution zero and the reduced system exactly B*B^T. The same
        // positive-pivot and full-order negative-dual proof remains required.
        guard !remaining.isEmpty else {
            return report(nil, .unsupportedUnitMask)
        }
        let mask = Mask(unitRows: unitRows, coordinates: coordinates, signs: signs,
                        remaining: remaining, occupied: occupied, dimension: dimension)
        // Only extend the previously unsupported >16 reduced-row case.
        // Existing supported inputs retain their exact path and accounting.
        var blocks: [[Int]]? = nil
        if remaining.count > 16 {
            do {
                blocks = try supportBlocks(B: B, accounting: a)
                guard let blocks, blocks.count > 1 else { return report(nil, .unsupportedUnitMask) }
                for rows in blocks {
                    try a.array(4 * k * rows.count)
                    guard rows.filter({ remaining.contains($0) }).count <= 16 else {
                        return report(nil, .unsupportedUnitMask)
                    }
                }
            } catch let e as BoundedDyadic.Refusal { return report(nil, .kernel, e) }
            catch { return report(nil, .kernel, .contextUnknown) }
        }
        var last: Refusal = .pivotUnresolved
        for precision in [128, 160] {
            var certificate: Certificate? = nil
            var refusal: Refusal? = nil
            var kernel: BoundedDyadic.Refusal? = nil
            do {
                try c.beginTier(precision)
                // solveTier reserves all retained interval arrays + bounded owner
                // locals; unwinding releases them BEFORE endTier or another tier.
                do {
                    if let blocks {
                        certificate = try solveBlocks(B: B, d: d, mask: mask, blocks: blocks,
                                                      precision: precision, accounting: a)
                    } else {
                        certificate = try solveTier(B: B, d: d, mask: mask, precision: precision, accounting: a)
                    }
                }
                catch NumericalFailure.pivot { refusal = .pivotUnresolved }
                catch NumericalFailure.winner { refusal = .winnerUnresolved }
                catch NumericalFailure.converted { refusal = .convertedBoundsUnresolved }
                catch let e as BoundedDyadic.Refusal { refusal = .kernel; kernel = e }
                catch { refusal = .kernel; kernel = .contextUnknown }
                try c.endTier()
            } catch let e as BoundedDyadic.Refusal { refusal = .kernel; kernel = e }
            catch { refusal = .kernel; kernel = .contextUnknown }
            // Capacity and both possible record writes were precharged before
            // proof work. Reporting cannot replace the actual exhaustion cause.
            tiers.append(TierReport(precision: precision, refusal: refusal,
                                    kernelRefusal: kernel, counters: c.counters))
            if let certificate, refusal == nil, kernel == nil { return report(certificate) }
            last = refusal ?? .kernel
            // A tier-local interval cap may allow the next fixed tier. All
            // cumulative exhaustion or other kernel failures stop immediately.
            if let kernel {
                if kernel == .intervalBudget && c.counters.intervalOperations < c.limits.intervalOperations
                    && c.counters.tierIntervalOperations >= c.limits.tierIntervalOperations && precision == 128 {
                    continue
                }
                return report(nil, .kernel, kernel)
            }
        }
        return report(nil, last)
    }

    // Exact binary64 support incidence: +/-zero are absent; every other
    // finite value, including subnormals, joins rows. No dot-product threshold.
    private static func supportBlocks(B: [[Double]], accounting a: Accounting) throws -> [[Int]] {
        let k = B.count, dimension = B[0].count
        try a.array(8 * k + 2 * dimension)
        var label = Array(0..<k)
        var owner = [Int](repeating: -1, count: dimension)
        for row in 0..<k {
            for column in 0..<dimension {
                let value = try a.input(B, row, column)
                if value != 0 {
                    try a.array(4)
                    let prior = owner[column]
                    if prior < 0 { owner[column] = row }
                    else {
                        try a.array(4)
                        let from = label[row], to = label[prior]
                        if from != to {
                            for i in 0..<k {
                                try a.array(4)
                                if label[i] == from { label[i] = to }
                            }
                        }
                    }
                }
            }
        }
        var result: [[Int]] = []
        result.reserveCapacity(k)
        for row in 0..<k {
            // Stable first-occurrence component order and original row order.
            try a.array(8 * k)
            if (0..<row).contains(where: { label[$0] == label[row] }) { continue }
            var rows: [Int] = []
            rows.reserveCapacity(k)
            try a.array(6 * k)
            for i in 0..<k where label[i] == label[row] { rows.append(i) }
            result.append(rows)
        }
        return result
    }

    private static func solveBlocks(B: [[Double]], d: [Double], mask m: Mask, blocks: [[Int]],
                                    precision: Int, accounting a: Accounting) throws -> Certificate {
        let k = B.count, dimension = m.dimension
        try a.array(8 * k + 8 * m.remaining.count)
        var multipliers = [Bounds](repeating: Bounds(lower: 0, upper: 0), count: k)
        var pivots = [Bounds](repeating: Bounds(lower: 0, upper: 0), count: m.remaining.count)
        // Retained global bounds are conservatively charged as interval cells
        // plus the returned block bounds during reassembly. No context/attempt/tier resets here.
        return try a.context.withCells(2 * (k + m.remaining.count)) {
            for rows in blocks {
                try a.array(3 * dimension + 12 * k)
                var used = [Bool](repeating: false, count: dimension)
                var columns: [Int] = []
                columns.reserveCapacity(dimension)
                for row in rows {
                    try a.array(2)
                    for column in 0..<dimension {
                        if try a.input(B, row, column) != 0 { try a.array(1); used[column] = true }
                    }
                }
                for column in 0..<dimension {
                    try a.array(3)
                    if used[column] { columns.append(column) }
                }
                // An all-zero row is singular; never silently discard it.
                guard !columns.isEmpty else { throw NumericalFailure.pivot }
                let width = columns.count
                try a.array(8 * rows.count * width + 20 * rows.count + width)
                var localB: [[Double]] = [], localD: [Double] = []
                var units: [Int] = [], coordinates: [Int] = [], signs: [Int] = [], remaining: [Int] = []
                var occupied = [Bool](repeating: false, count: width)
                localB.reserveCapacity(rows.count); localD.reserveCapacity(rows.count)
                units.reserveCapacity(rows.count); coordinates.reserveCapacity(rows.count)
                signs.reserveCapacity(rows.count); remaining.reserveCapacity(rows.count)
                for (local, row) in rows.enumerated() {
                    try a.array(8 * width + 6 * k)
                    var values: [Double] = []; values.reserveCapacity(width)
                    for column in columns { values.append(try a.input(B, row, column)) }
                    localB.append(values); localD.append(try a.rhs(d, row))
                    if let s = m.unitRows.firstIndex(of: row) {
                        guard let column = columns.firstIndex(of: m.coordinates[s]) else { throw NumericalFailure.pivot }
                        units.append(local); coordinates.append(column); signs.append(m.signs[s]); occupied[column] = true
                    } else { remaining.append(local) }
                }
                guard remaining.count <= 16 else { throw NumericalFailure.pivot }
                let localMask = Mask(unitRows: units, coordinates: coordinates, signs: signs,
                                     remaining: remaining, occupied: occupied, dimension: width)
                let proof = try solveTier(B: localB, d: localD, mask: localMask, precision: precision,
                                          accounting: a, requireWinner: false)
                for (local, row) in rows.enumerated() {
                    try a.array(10); multipliers[row] = proof.multiplierBounds[local]
                }
                for (i, local) in remaining.enumerated() {
                    try a.array(6 * k + 12)
                    guard let global = m.remaining.firstIndex(of: rows[local]) else { throw NumericalFailure.pivot }
                    pivots[global] = proof.reducedPivotBounds[i]
                }
            }
            var winner: Int? = nil
            for i in 0..<k {
                try a.array(4)
                guard multipliers[i].upper < 0 else { continue }
                var unique = true
                for j in 0..<k where i != j {
                    try a.array(8)
                    if !(multipliers[i].upper < multipliers[j].lower) { unique = false; break }
                }
                if unique { guard winner == nil else { throw NumericalFailure.winner }; winner = i }
            }
            guard let winner else { throw NumericalFailure.winner }
            return Certificate(activeIndex: winner, multiplierBounds: multipliers,
                               reducedPivotBounds: pivots, unitRows: m.unitRows,
                               remainingRows: m.remaining, precision: precision)
        }
    }

    private static func solveTier(B: [[Double]], d: [Double], mask m: Mask, precision: Int,
                                  accounting a: Accounting, requireWinner: Bool = true) throws -> Certificate {
        let c = a.context, k = B.count, n = m.remaining.count, u = m.unitRows.count, dimension = m.dimension
        // All arithmetic below uses prechecked k<=64, D<=512, n<=16.
        // Partition a single flat array into fixed/free/rhs/Gram/L/pivot/y/w/mu.
        let fixed = 0, free = fixed + u, rhs = free + n * dimension
        let gram = rhs + n, factor = gram + n * n, pivot = factor + n * n
        let y = pivot + n, w = y + n, mu = w + n, cellCount = mu + k
        // At most 16 owner-local interval/endpoint-equivalent cells coexist:
        // zero, coefficient/point, acc, lhs/rhs/product/sum, pivot and numerator,
        // solve operands/results, and conversion endpoint copies. Kernel calls
        // reserve their own additional transients (maximum 12) independently.
        return try c.withCells(cellCount + 16) {
            let zero = try BoundedDyadic.interval(.zero, .zero, c)
            var arena = try Arena(count: cellCount, zero: zero, accounting: a)
            func metadata<T>(_ array: [T], _ index: Int) throws -> T { try a.array(2); return array[index] }
            for s in 0..<u {
                let row = try metadata(m.unitRows, s)
                var value = try a.point(a.rhs(d, row))
                if try metadata(m.signs, s) == -1 { value = try a.negate(value) }
                try arena.put(fixed + s, value)
            }
            for i in 0..<n {
                let row = try metadata(m.remaining, i)
                for column in 0..<dimension {
                    let isFixed = try metadata(m.occupied, column)
                    if !isFixed { try arena.put(free + i * dimension + column, a.point(a.input(B, row, column))) }
                }
                var contribution = zero
                for s in 0..<u {
                    let column = try metadata(m.coordinates, s)
                    let coefficient = try a.point(a.input(B, row, column))
                    let product = try a.op(.multiply, coefficient, arena.get(fixed + s))
                    contribution = try a.op(.add, contribution, product)
                }
                try arena.put(rhs + i, a.op(.subtract, a.point(a.rhs(d, row)), contribution))
            }
            // Symmetry is exact for the supplied point rows; compute each lower
            // entry once, then store the same outward enclosure in both halves.
            for i in 0..<n {
                for j in 0...i {
                    var sum = zero
                    for column in 0..<dimension {
                        let product = try a.op(.multiply, arena.get(free + i * dimension + column),
                                               arena.get(free + j * dimension + column))
                        sum = try a.op(.add, sum, product)
                    }
                    try arena.put(gram + i * n + j, sum)
                    if i != j { try arena.put(gram + j * n + i, sum) }
                }
            }
            // Outward LDL, no square root, pivoting, tolerance, or jitter.
            for j in 0..<n {
                var sum = zero
                for t in 0..<j {
                    let l = try arena.get(factor + j * n + t)
                    let square = try a.op(.multiply, l, l)
                    sum = try a.op(.add, sum, a.op(.multiply, square, arena.get(pivot + t)))
                }
                let p = try a.op(.subtract, arena.get(gram + j * n + j), sum)
                guard p.lower.sign > 0 else { throw NumericalFailure.pivot }
                try arena.put(pivot + j, p)
                if j + 1 < n {
                    for i in (j + 1)..<n {
                        sum = zero
                        for t in 0..<j {
                            let product = try a.op(.multiply, arena.get(factor + i * n + t),
                                                   arena.get(factor + j * n + t))
                            sum = try a.op(.add, sum, a.op(.multiply, product, arena.get(pivot + t)))
                        }
                        let numerator = try a.op(.subtract, arena.get(gram + i * n + j), sum)
                        try arena.put(factor + i * n + j, a.op(.divide, numerator, p))
                    }
                }
            }
            // L*y=rhs; D*w=y; L^T*mu_remaining=w.
            for i in 0..<n {
                var sum = zero
                for j in 0..<i {
                    sum = try a.op(.add, sum, a.op(.multiply, arena.get(factor + i * n + j), arena.get(y + j)))
                }
                let value = try a.op(.subtract, arena.get(rhs + i), sum)
                try arena.put(y + i, value)
                try arena.put(w + i, a.op(.divide, value, arena.get(pivot + i)))
            }
            for i in stride(from: n - 1, through: 0, by: -1) {
                var sum = zero
                if i + 1 < n {
                    for j in (i + 1)..<n {
                        let row = try metadata(m.remaining, j)
                        sum = try a.op(.add, sum, a.op(.multiply, arena.get(factor + j * n + i), arena.get(mu + row)))
                    }
                }
                let row = try metadata(m.remaining, i)
                try arena.put(mu + row, a.op(.subtract, arena.get(w + i), sum))
            }
            // Reconstruct EVERY signed-unit multiplier, including couplings.
            for s in 0..<u {
                let column = try metadata(m.coordinates, s), row = try metadata(m.unitRows, s)
                var sum = zero
                for j in 0..<n {
                    let other = try metadata(m.remaining, j)
                    let coefficient = try a.point(a.input(B, other, column))
                    sum = try a.op(.add, sum, a.op(.multiply, coefficient, arena.get(mu + other)))
                }
                var value = try a.op(.subtract, arena.get(fixed + s), sum)
                if try metadata(m.signs, s) == -1 { value = try a.negate(value) }
                try arena.put(mu + row, value)
            }
            func convert(_ x: BoundedDyadic.Interval) throws -> Bounds {
                let lower = Double(bitPattern: try BoundedDyadic.toDoubleBits(x.lower, direction: .down, c))
                let upper = Double(bitPattern: try BoundedDyadic.toDoubleBits(x.upper, direction: .up, c))
                guard lower.isFinite, upper.isFinite, lower <= upper else { throw NumericalFailure.converted }
                return Bounds(lower: lower, upper: upper)
            }
            var pivotBounds: [Bounds] = [], multiplierBounds: [Bounds] = []
            try a.array(4 * (n + k)) // Two-Double bounds, preallocated capacity.
            pivotBounds.reserveCapacity(n); multiplierBounds.reserveCapacity(k)
            for i in 0..<n {
                let value = try convert(arena.get(pivot + i))
                guard value.lower > 0 else { throw NumericalFailure.converted }
                try a.array(4); pivotBounds.append(value)
            }
            for i in 0..<k {
                let value = try convert(arena.get(mu + i))
                try a.array(4); multiplierBounds.append(value)
            }
            // Block solves return all certified bounds, even without a local
            // negative winner. Eligibility is decided once across ALL blocks.
            if !requireWinner {
                return Certificate(activeIndex: -1, multiplierBounds: multiplierBounds,
                                   reducedPivotBounds: pivotBounds, unitRows: m.unitRows,
                                   remainingRows: m.remaining, precision: precision)
            }
            // Recheck finite shape and strict full-order predicate ONLY on the
            // outward binary64 bounds that the caller will receive.
            guard multiplierBounds.count == k, pivotBounds.count == n else { throw NumericalFailure.converted }
            var winner: Int? = nil
            for i in 0..<k {
                try a.array(4) // Conservative whole two-Double Bounds read.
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
                               reducedPivotBounds: pivotBounds, unitRows: m.unitRows,
                               remainingRows: m.remaining, precision: precision)
        }
    }
}

#endif
