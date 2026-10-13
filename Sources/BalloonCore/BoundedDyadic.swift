// Standalone candidate leaf. Not selected by any production target.
// Exact UInt32 integer arithmetic; every array is bounded before allocation.
// A limb step is one indexed UInt32-array read/write or one primitive
// integer comparison, shift, arithmetic/bitwise action, leading/trailing-bit
// count, carry/borrow update, or binary-division iteration. Register/metadata
// moves and Int sign/exponent/index bookkeeping are not limb accesses.
// Constants conservatively cover all conditional branches. A materialized
// array copy charges both read and write per word. Mutable scratch is freshly
// allocated and unaliased; immutable endpoint sharing cannot trigger a COW
// detach. These are deterministic work units, not wall-time estimates. Budgets belong to one QP and survive all retries.
enum BoundedDyadic {
    // Fixed, immutable one-word constant. No per-operation literal allocation
    // or COW detach; addWords charges every access when used for rounding.
    private static let oneMagnitude: [UInt32] = [1]
    enum Direction: String, Codable { case down, up }
    enum Refusal: String, Codable, Error {
        case invalidInput, nonfinite, precision, exponent, scratch
        case intervalBudget, limbBudget, cellBudget, attemptBudget
        case divisionSteps, overflow, zeroDivisor, noTier, contextUnknown
    }
    struct Limits: Codable {
        var intervalOperations: Int = 600_000
        var tierIntervalOperations: Int = 300_000
        var limbSteps: Int = 25_000_000
        var attempts: Int = 4
        var liveIntervalCells: Int = 10_000
        var alignmentWords: Int = 264
        var productWords: Int = 10
        var divisionWords: Int = 12
        var divisionSteps: Int = 384
        init() {}
        enum CodingKeys: String, CodingKey { case intervalOperations, tierIntervalOperations, limbSteps, attempts, liveIntervalCells, alignmentWords, productWords, divisionWords, divisionSteps }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            intervalOperations = try c.decodeIfPresent(Int.self, forKey: .intervalOperations) ?? 600_000
            tierIntervalOperations = try c.decodeIfPresent(Int.self, forKey: .tierIntervalOperations) ?? 300_000
            limbSteps = try c.decodeIfPresent(Int.self, forKey: .limbSteps) ?? 25_000_000
            attempts = try c.decodeIfPresent(Int.self, forKey: .attempts) ?? 4
            liveIntervalCells = try c.decodeIfPresent(Int.self, forKey: .liveIntervalCells) ?? 10_000
            alignmentWords = try c.decodeIfPresent(Int.self, forKey: .alignmentWords) ?? 264
            productWords = try c.decodeIfPresent(Int.self, forKey: .productWords) ?? 10
            divisionWords = try c.decodeIfPresent(Int.self, forKey: .divisionWords) ?? 12
            divisionSteps = try c.decodeIfPresent(Int.self, forKey: .divisionSteps) ?? 384
        }
        func validate() throws {
            let actual = [intervalOperations, tierIntervalOperations, limbSteps, attempts, liveIntervalCells, alignmentWords, productWords, divisionWords, divisionSteps]
            let maximum = [600_000, 300_000, 25_000_000, 4, 10_000, 264, 10, 12, 384]
            for i in 0..<actual.count { guard actual[i] >= 0 && actual[i] <= maximum[i] else { throw Refusal.invalidInput } }
        }
    }
#if BALLOON_SELECTED_HOLE_WORLD_CYCLE_FIXTURE && BALLOON_DONUT_RUNTIME_CANDIDATE
    // Only the isolated wide-support runtime generator may obtain this profile.
    // Default Limits decoding, validate(), and Context(limits:) remain unchanged.
    // Explicit diagnostic candidate only. General/default Limits remain 25M.
    // The enclosing generator permanently reserves this allowance plus 600k
    // interval operations; its overall 2B work budget is unchanged.
    static let streamedGeneratorLimbBudget: Int = {
#if SELECTED_OWNER_REFINER_75M_EXPERIMENT
        return 75_000_000
#else
        return 50_000_000
#endif
    }()
    private static func streamedGeneratorLimits() throws -> Limits {
        var limits = Limits()
        limits.limbSteps = streamedGeneratorLimbBudget
        // All other fields are constructed defaults; callers cannot supply a
        // larger budget or use decoded Limits to reach this private initializer.
        return limits
    }
#endif
    struct Counters: Codable {
        fileprivate(set) var intervalOperations = 0
        fileprivate(set) var tierIntervalOperations = 0
        fileprivate(set) var limbSteps = 0
        fileprivate(set) var attempts = 0
        fileprivate(set) var liveIntervalCells = 0
        fileprivate(set) var peakIntervalCells = 0
        fileprivate(set) var peakScratchWords = 0
        fileprivate(set) var maxDivisionSteps = 0
    }
    // Allocate this once outside the per-QP helper and retain across attempts.
    // beginTier is the ONLY tier-counter reset. Arithmetic never resets it.
    final class Context {
        let limits: Limits
        private(set) var counters = Counters()
        private(set) var precision: Int? = nil
#if WORLD_SMALL_QP_192_FALLBACK_EXPERIMENT
        private var permitsSmallStreamed192 = false
        var permits192Fallback: Bool { permitsSmallStreamed192 }
#endif
        var endpointWordLimit: Int {
#if WORLD_SMALL_QP_192_FALLBACK_EXPERIMENT
            if permitsSmallStreamed192 && precision == 192 { return 6 }
#endif
            return 5
        }
        var productWordLimit: Int {
#if WORLD_SMALL_QP_192_FALLBACK_EXPERIMENT
            if permitsSmallStreamed192 && precision == 192 { return 12 }
#endif
            return limits.productWords
        }
        private var attemptOpen = false
        private var tiersStarted = 0
        private var intervalExhausted = false
        private var limbExhausted = false
        private var tierExhausted = false
        init(limits: Limits = Limits()) throws { try limits.validate(); self.limits = limits }
#if BALLOON_SELECTED_HOLE_WORLD_CYCLE_FIXTURE && BALLOON_DONUT_RUNTIME_CANDIDATE
        private init(streamedGenerator: ()) throws {
            self.limits = try BoundedDyadic.streamedGeneratorLimits()
#if WORLD_SMALL_QP_192_FALLBACK_EXPERIMENT
            self.permitsSmallStreamed192 = true
#endif
        }
        static func forStreamedGenerator() throws -> Context {
            try Context(streamedGenerator: ())
        }
#endif
        func beginAttempt() throws {
            guard precision == nil else { throw Refusal.invalidInput }
            guard counters.attempts < limits.attempts else { throw Refusal.attemptBudget }
            counters.attempts = try checkedAdd(counters.attempts, 1, .attemptBudget)
            attemptOpen = true; tiersStarted = 0
        }
        func beginTier(_ p: Int) throws {
            guard attemptOpen && precision == nil else { throw Refusal.noTier }
#if WORLD_SMALL_QP_192_FALLBACK_EXPERIMENT
            let extendedTier = permitsSmallStreamed192 && tiersStarted == 2 && p == 192
#else
            let extendedTier = false
#endif
            guard (tiersStarted == 0 && p == 128) || (tiersStarted == 1 && p == 160) || extendedTier else { throw Refusal.precision }
            precision = p; tiersStarted += 1
            counters.tierIntervalOperations = 0; tierExhausted = false
        }
        func endTier() throws { guard precision != nil else { throw Refusal.noTier }; precision = nil }
        func requirePrecision() throws -> Int { guard let p = precision else { throw Refusal.noTier }; return p }
        func chargeOperation() throws {
            _ = try requirePrecision()
            guard !intervalExhausted && counters.intervalOperations < limits.intervalOperations else { intervalExhausted = true; throw Refusal.intervalBudget }
            guard !tierExhausted && counters.tierIntervalOperations < limits.tierIntervalOperations else { tierExhausted = true; throw Refusal.intervalBudget }
            counters.intervalOperations += 1; counters.tierIntervalOperations += 1
        }
        func charge(_ units: Int) throws {
            guard units >= 0 else { throw Refusal.invalidInput }
            let next = counters.limbSteps.addingReportingOverflow(units)
            guard !limbExhausted && !next.overflow && next.partialValue <= limits.limbSteps else { limbExhausted = true; throw Refusal.limbBudget }
            counters.limbSteps = next.partialValue
        }
        // A future matrix owner reserves its persistent interval arrays here.
        // Primitives reserve additional transient cells, conservatively including
        // arguments/results. Reservations survive until explicitly released.
        func reserveCells(_ count: Int) throws {
            guard count >= 0 else { throw Refusal.invalidInput }
            let next = counters.liveIntervalCells.addingReportingOverflow(count)
            guard !next.overflow && next.partialValue <= limits.liveIntervalCells else { throw Refusal.cellBudget }
            counters.liveIntervalCells = next.partialValue
            counters.peakIntervalCells = max(counters.peakIntervalCells, next.partialValue)
        }
        func releaseCells(_ count: Int) {
            precondition(count >= 0 && count <= counters.liveIntervalCells)
            counters.liveIntervalCells -= count
        }
        func withCells<T>(_ count: Int, _ body: () throws -> T) throws -> T {
            try reserveCells(count); defer { releaseCells(count) }; return try body()
        }
        fileprivate func scratch(_ words: Int, cap: Int) throws {
            guard words >= 0 && words <= cap else { throw Refusal.scratch }
            counters.peakScratchWords = max(counters.peakScratchWords, words)
        }
        fileprivate func divisionStep(_ step: Int) throws {
            guard step <= limits.divisionSteps else { throw Refusal.divisionSteps }
            counters.maxDivisionSteps = max(counters.maxDivisionSteps, step)
            try charge(1)
        }
    }
    struct Endpoint: Equatable {
        let sign: Int
        fileprivate let magnitude: [UInt32] // little-endian, normalized; 5 words normally, 6 only in explicit private192 tier
        let exponent: Int
        fileprivate init(_ sign: Int, _ magnitude: [UInt32], _ exponent: Int) {
            self.sign = sign; self.magnitude = magnitude; self.exponent = exponent
        }
        static let zero = Endpoint(0, [], 0)
    }
    struct Interval {
        let lower: Endpoint
        let upper: Endpoint
        fileprivate init(_ lower: Endpoint, _ upper: Endpoint) { self.lower = lower; self.upper = upper }
    }
    fileprivate static func checkedAdd(_ a: Int, _ b: Int, _ refusal: Refusal = .exponent) throws -> Int {
        let r = a.addingReportingOverflow(b); guard !r.overflow else { throw refusal }; return r.partialValue
    }
    fileprivate static func checkedSubtract(_ a: Int, _ b: Int, _ refusal: Refusal = .exponent) throws -> Int {
        let r = a.subtractingReportingOverflow(b); guard !r.overflow else { throw refusal }; return r.partialValue
    }
    private static func wordsForBits(_ bits: Int) throws -> Int {
        guard bits >= 0 else { throw Refusal.scratch }; return try checkedAdd(bits, 31, .scratch) / 32
    }
    private static func allocate(_ count: Int, cap: Int, _ c: Context) throws -> [UInt32] {
        try c.scratch(count, cap: cap); try c.charge(count) // zero writes
        return [UInt32](repeating: 0, count: count)
    }
    private static func trim(_ a: [UInt32], _ c: Context) throws -> [UInt32] {
        var n = a.count
        while n > 0 { try c.charge(2); if a[n - 1] != 0 { break }; n -= 1 }
        // Conservatively account for a possible COW/slice copy.
        try c.charge(checkedAdd(n, n, .scratch)); return Array(a.prefix(n))
    }
    private static func bitLength(_ a: [UInt32], _ c: Context) throws -> Int {
        guard !a.isEmpty else { return 0 }; try c.charge(2)
        let words = a.count - 1
        let mul = words.multipliedReportingOverflow(by: 32); guard !mul.overflow else { throw Refusal.scratch }
        return try checkedAdd(mul.partialValue, 32 - a[words].leadingZeroBitCount, .scratch)
    }
    private static func compareWords(_ a: [UInt32], _ b: [UInt32], _ c: Context) throws -> Int {
        if a.count != b.count { return a.count < b.count ? -1 : 1 }
        for i in a.indices.reversed() { try c.charge(6); if a[i] != b[i] { return a[i] < b[i] ? -1 : 1 } }
        return 0
    }
    private static func shiftedLeft(_ a: [UInt32], _ shift: Int, cap: Int, _ c: Context) throws -> [UInt32] {
        guard shift >= 0 else { throw Refusal.scratch }; guard !a.isEmpty else { return [] }
        let b = try checkedAdd(bitLength(a, c), shift, .scratch)
        let n = try wordsForBits(b); var result = try allocate(n, cap: cap, c)
        let whole = shift / 32; let part = shift % 32
        for i in a.indices {
            try c.charge(9) // one input read, two shifts, two output read/or/write halves
            let value = UInt64(a[i]) << part
            result[i + whole] |= UInt32(truncatingIfNeeded: value)
            if part > 0 && i + whole + 1 < n { result[i + whole + 1] |= UInt32(value >> 32) }
        }
        return try trim(result, c)
    }
    // The bool is an EXACT nonzero remainder, including every discarded word.
    private static func shiftedRight(_ a: [UInt32], _ shift: Int, _ c: Context) throws -> ([UInt32], Bool) {
        guard shift >= 0 else { throw Refusal.scratch }; if a.isEmpty { return ([], false) }
        let whole = shift / 32; let part = shift % 32
        var remainder = false
        for i in 0..<min(whole, a.count) { try c.charge(2); if a[i] != 0 { remainder = true } }
        if whole >= a.count { return ([], remainder) }
        if part > 0 {
            try c.charge(5); let mask = (UInt32(1) << part) - 1
            if a[whole] & mask != 0 { remainder = true }
        }
        var result = try allocate(a.count - whole, cap: c.limits.alignmentWords, c)
        for i in result.indices {
            try c.charge(8)
            result[i] = a[i + whole] >> part
            if part > 0 && i + whole + 1 < a.count { result[i] |= a[i + whole + 1] << (32 - part) }
        }
        return (try trim(result, c), remainder)
    }
    private static func addWords(_ a: [UInt32], _ b: [UInt32], cap: Int, _ c: Context) throws -> [UInt32] {
        let n = max(a.count, b.count); if n == 0 { return [] }
        // Reserve the carry word before the loop, even when it proves unused.
        var result = try allocate(checkedAdd(n, 1, .scratch), cap: cap, c)
        var carry: UInt64 = 0
        for i in 0..<n {
            try c.charge(8) // two reads, two adds, write, carry extraction/update
            let x = i < a.count ? UInt64(a[i]) : 0; let y = i < b.count ? UInt64(b[i]) : 0
            let sum = x + y + carry // <= 2^33-1
            result[i] = UInt32(truncatingIfNeeded: sum); carry = sum >> 32
        }
        try c.charge(1); result[n] = UInt32(carry)
        return try trim(result, c)
    }
    private static func subtractWords(_ a: [UInt32], _ b: [UInt32], _ c: Context) throws -> [UInt32] {
        guard try compareWords(a, b, c) >= 0 else { throw Refusal.invalidInput }
        var result = try allocate(a.count, cap: c.limits.alignmentWords, c); var borrow: UInt64 = 0
        for i in a.indices {
            try c.charge(10) // reads, borrow update, comparison, base shift, arithmetic, write
            let x = UInt64(a[i]); let y = (i < b.count ? UInt64(b[i]) : 0) + borrow
            if x >= y { result[i] = UInt32(x - y); borrow = 0 }
            else { result[i] = UInt32((UInt64(1) << 32) + x - y); borrow = 1 }
        }
        guard borrow == 0 else { throw Refusal.invalidInput }; return try trim(result, c)
    }
    private static func multiplyWords(_ a: [UInt32], _ b: [UInt32], _ c: Context) throws -> [UInt32] {
        if a.isEmpty || b.isEmpty { return [] }
        var result = try allocate(checkedAdd(a.count, b.count, .scratch), cap: c.productWordLimit, c)
        for i in a.indices {
            var carry: UInt64 = 0
            for j in b.indices {
                try c.charge(10) // three reads, product/two adds, write, carry extraction/update
                // (2^32-1)^2 + (2^32-1) + (2^32-1) = 2^64-1.
                let sum = UInt64(a[i]) * UInt64(b[j]) + UInt64(result[i + j]) + carry
                result[i + j] = UInt32(truncatingIfNeeded: sum); carry = sum >> 32
            }
            // This position is not written by an earlier row's final carry;
            // earlier contributions were consumed by the inner product loop.
            try c.charge(1); result[i + b.count] = UInt32(carry)
        }
        return try trim(result, c)
    }
    private static func divideWords(_ numerator: [UInt32], _ denominator: [UInt32], _ c: Context) throws -> ([UInt32], [UInt32]) {
        guard !denominator.isEmpty else { throw Refusal.zeroDivisor }
        try c.scratch(numerator.count, cap: c.limits.divisionWords)
        try c.scratch(denominator.count, cap: c.limits.divisionWords)
        let bits = try bitLength(numerator, c)
        guard bits <= c.limits.divisionSteps else { throw Refusal.divisionSteps }
        var quotient = try allocate(wordsForBits(bits), cap: c.limits.divisionWords, c)
        var remainder: [UInt32] = []
        if bits > 0 {
            for bit in (0..<bits).reversed() {
                try c.divisionStep(bits - bit)
                remainder = try shiftedLeft(remainder, 1, cap: c.limits.divisionWords, c)
                try c.charge(4); let inputBit = (numerator[bit / 32] >> (bit % 32)) & 1
                if inputBit != 0 {
                    if remainder.isEmpty { remainder = try allocate(1, cap: c.limits.divisionWords, c) }
                    try c.charge(3); remainder[0] |= 1
                }
                if try compareWords(remainder, denominator, c) >= 0 {
                    remainder = try subtractWords(remainder, denominator, c)
                    try c.charge(4); quotient[bit / 32] |= UInt32(1) << (bit % 32)
                }
            }
        }
        return (try trim(quotient, c), remainder)
    }
    private static func canonical(_ sign: Int, _ magnitude: [UInt32], _ exponent: Int, p: Int, _ c: Context) throws -> Endpoint {
        guard sign == -1 || sign == 0 || sign == 1 else { throw Refusal.invalidInput }
        let a = try trim(magnitude, c)
        if a.isEmpty { guard sign == 0 || sign == -1 || sign == 1 else { throw Refusal.invalidInput }; return .zero }
        guard sign != 0 else { throw Refusal.invalidInput }
        var zeros = 0
        for i in a.indices { try c.charge(3); let word = a[i]; if word == 0 { zeros = try checkedAdd(zeros, 32, .scratch) } else { zeros = try checkedAdd(zeros, word.trailingZeroBitCount, .scratch); break } }
        let e = try checkedAdd(exponent, zeros)
        let normalized = try shiftedRight(a, zeros, c).0
        guard try bitLength(normalized, c) <= p else { throw Refusal.precision }
        guard e >= -4096 && e <= 4096 else { throw Refusal.exponent }
        guard normalized.count <= c.endpointWordLimit else { throw Refusal.precision }
        return Endpoint(sign, normalized, e)
    }
    private static func away(_ sign: Int, _ direction: Direction) -> Bool { (sign > 0 && direction == .up) || (sign < 0 && direction == .down) }
    private static func roundInteger(_ magnitude: [UInt32], exponent: Int, sign: Int, direction: Direction, _ c: Context) throws -> Endpoint {
        if magnitude.isEmpty { return .zero }
        let p = try c.requirePrecision(); let bits = try bitLength(magnitude, c)
        let shift = max(0, try checkedSubtract(bits, p, .scratch))
        var (q, remainder) = try shiftedRight(magnitude, shift, c)
        var e = try checkedAdd(exponent, shift)
        if remainder && away(sign, direction) { q = try addWords(q, oneMagnitude, cap: c.limits.alignmentWords, c) }
        if try bitLength(q, c) > p {
            let r = try shiftedRight(q, 1, c); guard !r.1 else { throw Refusal.invalidInput }; q = r.0; e = try checkedAdd(e, 1)
        }
        return try canonical(sign, q, e, p: p, c)
    }
    private static func validateEndpoint(_ a: Endpoint, _ c: Context) throws {
        guard try bitLength(a.magnitude, c) <= c.requirePrecision() else { throw Refusal.precision }
    }
    static func endpoint(sign: Int, words: [UInt32], exponent: Int, _ c: Context) throws -> Endpoint {
        try c.scratch(words.count, cap: c.endpointWordLimit)
        return try c.withCells(2) { try canonical(sign, words, exponent, p: c.requirePrecision(), c) }
    }
    static func words(_ a: Endpoint) -> [UInt32] { a.magnitude }
    static func interval(_ lower: Endpoint, _ upper: Endpoint, _ c: Context) throws -> Interval {
        try validateEndpoint(lower, c); try validateEndpoint(upper, c)
        guard try compare(lower, upper, c) <= 0 else { throw Refusal.invalidInput }; return Interval(lower, upper)
    }
    private static func negatedRaw(_ a: Endpoint) -> Endpoint { Endpoint(-a.sign, a.magnitude, a.exponent) }
    private static func negatedRaw(_ a: Interval) -> Interval { Interval(negatedRaw(a.upper), negatedRaw(a.lower)) }
    static func negate(_ a: Endpoint, _ c: Context) throws -> Endpoint {
        try c.chargeOperation(); return try c.withCells(2) { try validateEndpoint(a, c); try c.charge(checkedAdd(a.magnitude.count, a.magnitude.count, .scratch)); return negatedRaw(a) }
    }
    static func negate(_ a: Interval, _ c: Context) throws -> Interval {
        try c.chargeOperation(); return try c.withCells(3) { try validateEndpoint(a.lower, c); try validateEndpoint(a.upper, c); try c.charge(checkedAdd(a.lower.magnitude.count, a.upper.magnitude.count, .scratch) * 2); return negatedRaw(a) }
    }
    static func compareEndpoints(_ a: Endpoint, _ b: Endpoint, _ c: Context) throws -> Int {
        try c.chargeOperation(); return try c.withCells(3) { try validateEndpoint(a, c); try validateEndpoint(b, c); return try compare(a, b, c) }
    }
    private static func compare(_ a: Endpoint, _ b: Endpoint, _ c: Context) throws -> Int {
        _ = try c.requirePrecision()
        if a.sign != b.sign { return a.sign < b.sign ? -1 : 1 }
        if a.sign == 0 { return 0 }
        let atop = try checkedAdd(a.exponent, bitLength(a.magnitude, c))
        let btop = try checkedAdd(b.exponent, bitLength(b.magnitude, c))
        if atop != btop { return (atop < btop ? -1 : 1) * a.sign }
        let e = min(a.exponent, b.exponent)
        let x = try shiftedLeft(a.magnitude, checkedSubtract(a.exponent, e), cap: c.limits.alignmentWords, c)
        let y = try shiftedLeft(b.magnitude, checkedSubtract(b.exponent, e), cap: c.limits.alignmentWords, c)
        return try compareWords(x, y, c) * a.sign
    }
    private static func sumRaw(_ a: Endpoint, _ b: Endpoint, direction: Direction, _ c: Context) throws -> Endpoint {
        if a.sign == 0 { return b }; if b.sign == 0 { return a }
        let e = min(a.exponent, b.exponent)
        let x = try shiftedLeft(a.magnitude, checkedSubtract(a.exponent, e), cap: c.limits.alignmentWords, c)
        let y = try shiftedLeft(b.magnitude, checkedSubtract(b.exponent, e), cap: c.limits.alignmentWords, c)
        if a.sign == b.sign { return try roundInteger(addWords(x, y, cap: c.limits.alignmentWords, c), exponent: e, sign: a.sign, direction: direction, c) }
        let order = try compareWords(x, y, c)
        if order == 0 { return .zero }
        return try roundInteger(order > 0 ? subtractWords(x, y, c) : subtractWords(y, x, c), exponent: e, sign: order > 0 ? a.sign : b.sign, direction: direction, c)
    }
    private static func productRaw(_ a: Endpoint, _ b: Endpoint, direction: Direction, _ c: Context) throws -> Endpoint {
        if a.sign == 0 || b.sign == 0 { return .zero }
        return try roundInteger(multiplyWords(a.magnitude, b.magnitude, c), exponent: checkedAdd(a.exponent, b.exponent), sign: a.sign * b.sign, direction: direction, c)
    }
    private static func quotientRaw(_ a: Endpoint, _ b: Endpoint, direction: Direction, _ c: Context) throws -> Endpoint {
        guard b.sign != 0 else { throw Refusal.zeroDivisor }; if a.sign == 0 { return .zero }
        let p = try c.requirePrecision()
        var log = try checkedSubtract(bitLength(a.magnitude, c), bitLength(b.magnitude, c), .scratch)
        let order: Int
        if log >= 0 { order = try compareWords(a.magnitude, shiftedLeft(b.magnitude, log, cap: c.limits.divisionWords, c), c) }
        else { order = try compareWords(shiftedLeft(a.magnitude, -log, cap: c.limits.divisionWords, c), b.magnitude, c) }
        if order < 0 { log = try checkedSubtract(log, 1, .scratch) }
        let scale = try checkedSubtract(p - 1, log, .scratch)
        let numerator = scale >= 0 ? try shiftedLeft(a.magnitude, scale, cap: c.limits.divisionWords, c) : a.magnitude
        let denominator = scale >= 0 ? b.magnitude : try shiftedLeft(b.magnitude, -scale, cap: c.limits.divisionWords, c)
        var (q, r) = try divideWords(numerator, denominator, c)
        let sign = a.sign * b.sign
        var e = try checkedSubtract(checkedSubtract(a.exponent, b.exponent), scale)
        if !r.isEmpty && away(sign, direction) { q = try addWords(q, oneMagnitude, cap: c.limits.divisionWords, c) }
        if try bitLength(q, c) > p {
            let shift = try shiftedRight(q, 1, c); guard !shift.1 else { throw Refusal.invalidInput }; q = shift.0; e = try checkedAdd(e, 1)
        }
        return try canonical(sign, q, e, p: p, c)
    }
    enum BinaryOperation { case add, subtract, multiply, divide }
    static func binary(_ operation: BinaryOperation, _ a: Endpoint, _ b: Endpoint, direction: Direction, _ c: Context) throws -> Endpoint {
        try c.chargeOperation()
        return try c.withCells(4) {
            try validateEndpoint(a, c); try validateEndpoint(b, c)
            switch operation {
            case .add: return try sumRaw(a, b, direction: direction, c)
            case .subtract: return try sumRaw(a, negatedRaw(b), direction: direction, c)
            case .multiply: return try productRaw(a, b, direction: direction, c)
            case .divide: return try quotientRaw(a, b, direction: direction, c)
            }
        }
    }
    static func binary(_ operation: BinaryOperation, _ a: Interval, _ b: Interval, _ c: Context) throws -> Interval {
        try c.chargeOperation()
        return try c.withCells(12) {
            try validateEndpoint(a.lower, c); try validateEndpoint(a.upper, c)
            try validateEndpoint(b.lower, c); try validateEndpoint(b.upper, c)
            switch operation {
            case .add: return Interval(try sumRaw(a.lower, b.lower, direction: .down, c), try sumRaw(a.upper, b.upper, direction: .up, c))
            case .subtract: return Interval(try sumRaw(a.lower, negatedRaw(b.upper), direction: .down, c), try sumRaw(a.upper, negatedRaw(b.lower), direction: .up, c))
            case .multiply, .divide:
                if operation == .divide && b.lower.sign <= 0 && b.upper.sign >= 0 { throw Refusal.zeroDivisor }
                var lower: Endpoint? = nil; var upper: Endpoint? = nil
                for x in [a.lower, a.upper] {
                    for y in [b.lower, b.upper] {
                        let lo = try operation == .multiply ? productRaw(x, y, direction: .down, c) : quotientRaw(x, y, direction: .down, c)
                        let hi = try operation == .multiply ? productRaw(x, y, direction: .up, c) : quotientRaw(x, y, direction: .up, c)
                        if let l = lower { if try compare(lo, l, c) < 0 { lower = lo } } else { lower = lo }
                        if let u = upper { if try compare(hi, u, c) > 0 { upper = hi } } else { upper = hi }
                    }
                }
                guard let l = lower, let u = upper else { throw Refusal.invalidInput }; return Interval(l, u)
            }
        }
    }
    static func fromDoubleBits(_ bits: UInt64, _ c: Context) throws -> Endpoint {
        try c.chargeOperation()
        return try c.withCells(2) {
            try c.charge(32) // bounded binary64 bit decode and literal word writes
            let biased = (bits >> 52) & 0x7ff; let fraction = bits & 0x000f_ffff_ffff_ffff
            guard biased != 0x7ff else { throw Refusal.nonfinite }
            if biased == 0 && fraction == 0 { return .zero }
            let magnitude = biased == 0 ? fraction : fraction | (UInt64(1) << 52)
            let e = biased == 0 ? -1074 : Int(biased) - 1023 - 52
            let sign = bits >> 63 == 0 ? 1 : -1
            return try canonical(sign, [UInt32(truncatingIfNeeded: magnitude), UInt32(magnitude >> 32)], e, p: c.requirePrecision(), c)
        }
    }
    private static func asUInt64(_ a: [UInt32], _ c: Context) throws -> UInt64 {
        guard a.count <= 2 else { throw Refusal.overflow }
        var value: UInt64 = 0
        for i in a.indices { try c.charge(4); value |= UInt64(a[i]) << (32 * i) }
        return value
    }
    static func toDoubleBits(_ a: Endpoint, direction: Direction, _ c: Context) throws -> UInt64 {
        try c.chargeOperation()
        return try c.withCells(3) {
            try validateEndpoint(a, c)
            try c.charge(32) // bounded bit construction, constants, scalar sign/fields
            if a.sign == 0 { return 0 }
            let signWord: UInt64 = a.sign < 0 ? UInt64(1) << 63 : 0
            let bits = try bitLength(a.magnitude, c)
            var top = try checkedAdd(a.exponent, bits - 1)
            guard top <= 1023 else { throw Refusal.overflow }
            let maxFinite = Endpoint(1, [0xffff_ffff, 0x001f_ffff], 971)
            let absolute = Endpoint(1, a.magnitude, a.exponent)
            guard try compare(absolute, maxFinite, c) <= 0 else { throw Refusal.overflow }
            let roundAway = away(a.sign, direction)
            if top >= -1022 {
                let shift = bits - 53
                var q: [UInt32]; let remainder: Bool
                if shift >= 0 { (q, remainder) = try shiftedRight(a.magnitude, shift, c) }
                else { q = try shiftedLeft(a.magnitude, -shift, cap: c.limits.alignmentWords, c); remainder = false }
                if remainder && roundAway { q = try addWords(q, oneMagnitude, cap: c.limits.alignmentWords, c) }
                if try bitLength(q, c) > 53 { q = try shiftedRight(q, 1, c).0; top = try checkedAdd(top, 1) }
                guard top <= 1023 else { throw Refusal.overflow }
                let significand = try asUInt64(q, c)
                guard significand >= UInt64(1) << 52 && significand < UInt64(1) << 53 else { throw Refusal.invalidInput }
                return signWord | (UInt64(top + 1023) << 52) | (significand - (UInt64(1) << 52))
            }
            let shift = try checkedSubtract(-1074, a.exponent)
            var q: [UInt32]; let remainder: Bool
            if shift >= 0 { (q, remainder) = try shiftedRight(a.magnitude, shift, c) }
            else { q = try shiftedLeft(a.magnitude, -shift, cap: c.limits.alignmentWords, c); remainder = false }
            if remainder && roundAway { q = try addWords(q, oneMagnitude, cap: c.limits.alignmentWords, c) }
            let fraction = try asUInt64(q, c)
            guard fraction <= UInt64(1) << 52 else { throw Refusal.invalidInput }
            // fraction==2^52 is the minimum normal bit word; zero retains sign.
            return signWord | fraction
        }
    }
}
