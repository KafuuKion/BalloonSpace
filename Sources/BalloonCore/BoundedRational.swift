#if (BALLOON_SELECTED_HOLE_FINAL_CONSUMER_EXPERIMENT) || BALLOON_DONUT_PRODUCT_PREPARATION
// Detached V5 geometry-only dependency. NOT_VISUALLY_ACCEPTED; no production wiring.
// UInt32 algorithms locally adapted from BoundedDyadic.swift. No floating arithmetic
// participates in rational arithmetic or conversion rounding decisions.
struct BoundedRational: Hashable {
    enum Refusal: String, Error { case rationalBudget, rationalDivisionByZero, rationalNonfinite, rationalOverflow, rationalInvariant }
    static let resultBits = 4096
    private static let temporaryBits = 8193
    private static let storageWords = 258 // ceil(8193/32), plus unused carry slot
    private typealias Words = [UInt32] // normalized little endian; [] is zero
    let sign: Int
    private let numerator: Words
    private let denominator: Words
    // Readonly exact transport. Arithmetic and normalization are unchanged.
    struct CanonicalWords: Equatable {
        let sign: Int
        let numeratorWords: [UInt32]
        let denominatorWords: [UInt32]
    }
    var canonicalWords: CanonicalWords {
        CanonicalWords(sign: sign, numeratorWords: numerator, denominatorWords: denominator)
    }
    var isZero: Bool { sign == 0 }
    init(_ value: Int) {
        let m = UInt64(value.magnitude)
        self.sign = value == 0 ? 0 : (value < 0 ? -1 : 1)
        self.numerator = Self.words(m)
        self.denominator = [1]
    }
    private init(sign: Int, numerator: Words, denominator: Words) {
        self.sign = sign; self.numerator = numerator; self.denominator = denominator
    }
    private static func words(_ x: UInt64) -> Words {
        if x == 0 { return [] }
        let lo = UInt32(truncatingIfNeeded: x), hi = UInt32(x >> 32)
        return hi == 0 ? [lo] : [lo, hi]
    }
    private static func trim(_ a: Words) -> Words {
        var n = a.count
        while n > 0 && a[n - 1] == 0 { n -= 1 }
        return Array(a.prefix(n))
    }
    private static func bits(_ a: Words) -> Int {
        a.isEmpty ? 0 : (a.count - 1) * 32 + 32 - a[a.count - 1].leadingZeroBitCount
    }
    private static func checked(_ a: Words) throws -> Words {
        let r = trim(a)
        guard bits(r) <= temporaryBits else { throw Refusal.rationalBudget }
        return r
    }
    private static func allocate(_ n: Int) throws -> Words {
        guard n >= 0 && n <= storageWords else { throw Refusal.rationalBudget }
        return Words(repeating: 0, count: n)
    }
    private static func cmp(_ a: Words, _ b: Words) -> Int {
        if a.count != b.count { return a.count < b.count ? -1 : 1 }
        for i in a.indices.reversed() { if a[i] != b[i] { return a[i] < b[i] ? -1 : 1 } }
        return 0
    }
    private static func shift(_ a: Words, _ count: Int) throws -> Words {
        guard count >= 0 && count <= temporaryBits else { throw Refusal.rationalBudget }
        if a.isEmpty { return [] }
        let b = bits(a) + count // operands bounded <=8193, cannot overflow Int
        guard b <= temporaryBits else { throw Refusal.rationalBudget }
        var r = try allocate((b + 31) / 32)
        let whole = count / 32, part = count % 32
        for i in a.indices {
            let x = UInt64(a[i]) << part
            r[i + whole] |= UInt32(truncatingIfNeeded: x)
            if part != 0 && i + whole + 1 < r.count { r[i + whole + 1] |= UInt32(x >> 32) }
        }
        return trim(r)
    }
    private static func add(_ a: Words, _ b: Words) throws -> Words {
        let n = max(a.count, b.count)
        if n == 0 { return [] }
        var r = try allocate(n + 1), carry: UInt64 = 0
        for i in 0..<n {
            let x = i < a.count ? UInt64(a[i]) : 0, y = i < b.count ? UInt64(b[i]) : 0
            let z = x + y + carry // <=2^33-1
            r[i] = UInt32(truncatingIfNeeded: z); carry = z >> 32
        }
        r[n] = UInt32(carry)
        return try checked(r)
    }
    private static func sub(_ a: Words, _ b: Words) throws -> Words {
        guard cmp(a,b) >= 0 else { throw Refusal.rationalInvariant }
        var r = try allocate(a.count), borrow: UInt64 = 0
        for i in a.indices {
            let x = UInt64(a[i]), y = (i < b.count ? UInt64(b[i]) : 0) + borrow
            if x >= y { r[i] = UInt32(x-y); borrow = 0 }
            else { r[i] = UInt32((UInt64(1)<<32)+x-y); borrow = 1 }
        }
        guard borrow == 0 else { throw Refusal.rationalInvariant }
        return trim(r)
    }
    private static func mul(_ a: Words, _ b: Words) throws -> Words {
        if a.isEmpty || b.isEmpty { return [] }
        guard bits(a) + bits(b) - 1 <= temporaryBits else { throw Refusal.rationalBudget }
        var r = try allocate(a.count+b.count)
        for i in a.indices {
            var carry: UInt64 = 0
            for j in b.indices {
                // (2^32-1)^2 + 2*(2^32-1) = 2^64-1, no overflow.
                let z = UInt64(a[i])*UInt64(b[j]) + UInt64(r[i+j]) + carry
                r[i+j] = UInt32(truncatingIfNeeded:z); carry = z >> 32
            }
            r[i+b.count] = UInt32(carry)
        }
        return try checked(r)
    }
    private static func divmod(_ a: Words, _ b: Words) throws -> (Words, Words) {
        guard !b.isEmpty else { throw Refusal.rationalDivisionByZero }
        if cmp(a,b) < 0 { return ([],a) }
        let n = bits(a)-bits(b)
        guard n < temporaryBits else { throw Refusal.rationalBudget }
        var q = try allocate((n+32)/32), r = a
        // BEGIN exact power-of-two divmod specialization
        // Preserve all prior guards and quotient allocation. Oversized private
        // operands retain the generic shift path and its original refusal.
        if bits(a) <= temporaryBits, let high = a.last, high != 0,
           let k = powerOfTwoExponent(b) {
            let whole = k / 32, part = k % 32
            for i in q.indices {
                let source = i + whole
                if source < a.count {
                    q[i] = a[source] >> part
                    if part != 0 && source + 1 < a.count {
                        q[i] |= a[source + 1] << (32 - part)
                    }
                }
            }
            r = Array(a.prefix(whole))
            if part != 0 { r.append(a[whole] & (UInt32.max >> (32 - part))) }
            return (trim(q), trim(r))
        }
        // END exact power-of-two divmod specialization
        // Align the divisor rather than replaying every numerator bit. This is
        // essential for bounded-width Euclid with similarly sized operands.
        for bit in (0...n).reversed() {
            let divisor = try shift(b,bit)
            if cmp(r,divisor) >= 0 {
                r = try sub(r,divisor); q[bit/32] |= UInt32(1) << (bit%32)
            }
        }
        return (trim(q),r)
    }
    private static func gcd(_ x: Words, _ y: Words) throws -> Words {
        var a = x, b = y, steps = 0
        while !b.isEmpty {
            // Euclid reduces the larger operand by >= one bit every two steps.
            guard steps < 2 * temporaryBits + 2 else { throw Refusal.rationalInvariant }
            let r = try divmod(a,b).1; a = b; b = r; steps += 1
        }
        return a
    }
    private static func exactDivide(_ a: Words, _ b: Words) throws -> Words {
        let (q,r) = try divmod(a,b)
        guard r.isEmpty else { throw Refusal.rationalInvariant }
        return q
    }
    // Exact dyadic normalization. Non-dyadic denominators retain Euclid below.
    private static func powerOfTwoExponent(_ a: Words) -> Int? {
        guard let high = a.last, high.nonzeroBitCount == 1,
              a.dropLast().allSatisfy({ $0 == 0 }) else { return nil }
        return (a.count - 1) * 32 + high.trailingZeroBitCount
    }
    private static func trailingZeroBits(_ a: Words) -> Int {
        for i in a.indices where a[i] != 0 { return i * 32 + a[i].trailingZeroBitCount }
        return 0 // reduced() handles zero before this helper is used.
    }
    private static func shiftRightExact(_ a: Words, _ count: Int) -> Words {
        let whole = count / 32, part = count % 32
        var out = Words(repeating: 0, count: a.count - whole)
        for i in out.indices {
            let source = i + whole
            out[i] = a[source] >> part
            if part != 0 && source + 1 < a.count { out[i] |= a[source + 1] << (32 - part) }
        }
        return trim(out)
    }
    private static func reduced(_ sign: Int, _ n: Words, _ d: Words) throws -> Self {
        guard !d.isEmpty else { throw Refusal.rationalDivisionByZero }
        if n.isEmpty { return Self(0) }
        if let exponent = powerOfTwoExponent(d) {
            let cancellation = min(trailingZeroBits(n), exponent)
            let nn = shiftRightExact(n, cancellation), dd = shiftRightExact(d, cancellation)
            guard bits(nn) <= resultBits && bits(dd) <= resultBits else { throw Refusal.rationalBudget }
            return Self(sign:sign,numerator:nn,denominator:dd)
        }
        let g = try gcd(n,d), nn = try exactDivide(n,g), dd = try exactDivide(d,g)
        guard bits(nn) <= resultBits && bits(dd) <= resultBits else { throw Refusal.rationalBudget }
        return Self(sign:sign,numerator:nn,denominator:dd)
    }
    // Explicit bounded word ingress also supports independently generated test vectors.
    // Ingress checks sizes BEFORE copying/normalizing/reducing supplied arrays.
    init(sign: Int, numeratorWords: [UInt32], denominatorWords: [UInt32]) throws {
        guard [-1,0,1].contains(sign), numeratorWords.count <= 128, denominatorWords.count <= 128 else { throw Refusal.rationalBudget }
        let n = Self.trim(numeratorWords), d = Self.trim(denominatorWords)
        guard n.isEmpty || sign != 0 else { throw Refusal.rationalInvariant }
        self = try Self.reduced(sign,n,d)
    }
    init(exactly value: Double) throws {
        let raw = value.bitPattern, exponent = Int((raw >> 52) & 0x7ff), fraction = raw & 0x000f_ffff_ffff_ffff
        guard exponent != 2047 else { throw Refusal.rationalNonfinite }
        let m = exponent == 0 ? fraction : fraction | (UInt64(1)<<52)
        if m == 0 { self = Self(0); return } // exact rational has only one zero
        let e = exponent == 0 ? -1074 : exponent-1023-52
        let n = e >= 0 ? try Self.shift(Self.words(m),e) : Self.words(m)
        let d: Words = e >= 0 ? [1] : try Self.shift([1],-e)
        self = try Self.reduced(raw >> 63 == 0 ? 1 : -1,n,d)
    }
    func negated() -> Self { Self(sign:-sign,numerator:numerator,denominator:denominator) }
    func adding(_ other: Self) throws -> Self {
        if isZero { return other }; if other.isZero { return self }
        let a = try Self.mul(numerator,other.denominator), b = try Self.mul(other.numerator,denominator)
        let d = try Self.mul(denominator,other.denominator)
        if sign == other.sign { return try Self.reduced(sign,Self.add(a,b),d) }
        let order = Self.cmp(a,b)
        if order == 0 { return Self(0) }
        return try Self.reduced(order > 0 ? sign : other.sign, order > 0 ? Self.sub(a,b) : Self.sub(b,a),d)
    }
    func subtracting(_ other: Self) throws -> Self { try adding(other.negated()) }
    func multiplied(by other: Self) throws -> Self {
        try Self.reduced(sign*other.sign,Self.mul(numerator,other.numerator),Self.mul(denominator,other.denominator))
    }
    func divided(by other: Self) throws -> Self {
        guard !other.isZero else { throw Refusal.rationalDivisionByZero }
        return try Self.reduced(sign*other.sign,Self.mul(numerator,other.denominator),Self.mul(denominator,other.numerator))
    }
    func compared(to other: Self) throws -> Int {
        if sign != other.sign { return sign < other.sign ? -1 : 1 }
        if isZero { return 0 }
        return try sign * Self.cmp(Self.mul(numerator,other.denominator),Self.mul(other.numerator,denominator))
    }
    private static func uint64(_ a: Words) throws -> UInt64 {
        guard a.count <= 2 else { throw Refusal.rationalInvariant }
        return (a.isEmpty ? 0 : UInt64(a[0])) | (a.count < 2 ? 0 : UInt64(a[1]) << 32)
    }
    func toDoubleBits() throws -> UInt64 {
        if isZero { return 0 }
        let signBit: UInt64 = sign < 0 ? UInt64(1)<<63 : 0
        var e = Self.bits(numerator)-Self.bits(denominator)
        let order = e >= 0 ? Self.cmp(numerator,try Self.shift(denominator,e)) : Self.cmp(try Self.shift(numerator,-e),denominator)
        if order < 0 { e -= 1 }
        // Values strictly below half the least subnormal round to signed zero.
        if e < -1075 { return signBit }
        if e > 1023 { throw Refusal.rationalOverflow }
        let scale = e < -1022 ? 1074 : 52-e
        let n = scale >= 0 ? try Self.shift(numerator,scale) : numerator
        let d = scale >= 0 ? denominator : try Self.shift(denominator,-scale)
        let (q,r) = try Self.divmod(n,d)
        var significand = try Self.uint64(q)
        let half = Self.cmp(try Self.shift(r,1),d)
        if half > 0 || (half == 0 && (significand & 1) != 0) { significand += 1 }
        if e < -1022 {
            guard significand <= UInt64(1)<<52 else { throw Refusal.rationalInvariant }
            return signBit | significand // includes carry into minimum normal
        }
        if significand == UInt64(1)<<53 { significand >>= 1; e += 1 }
        guard e <= 1023 else { throw Refusal.rationalOverflow }
        guard significand >= UInt64(1)<<52 && significand < UInt64(1)<<53 else { throw Refusal.rationalInvariant }
        return signBit | (UInt64(e+1023)<<52) | (significand-(UInt64(1)<<52))
    }
    func toDouble() throws -> Double { Double(bitPattern:try toDoubleBits()) }
}

#else
#if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT && BALLOON_SINGLE_INVENTORY_DOMAIN_EXPERIMENT && BALLOON_APPROVED_HOLE_GEOMETRY_PREPARATION_EXPERIMENT
// Detached V5 geometry-only dependency. NOT_VISUALLY_ACCEPTED; no production wiring.
// UInt32 algorithms locally adapted from BoundedDyadic.swift. No floating arithmetic
// participates in rational arithmetic or conversion rounding decisions.
struct BoundedRational: Hashable {
    enum Refusal: String, Error { case rationalBudget, rationalDivisionByZero, rationalNonfinite, rationalOverflow, rationalInvariant }
    static let resultBits = 4096
    private static let temporaryBits = 8193
    private static let storageWords = 258 // ceil(8193/32), plus unused carry slot
    private typealias Words = [UInt32] // normalized little endian; [] is zero
    let sign: Int
    private let numerator: Words
    private let denominator: Words
    var isZero: Bool { sign == 0 }
    init(_ value: Int) {
        let m = UInt64(value.magnitude)
        self.sign = value == 0 ? 0 : (value < 0 ? -1 : 1)
        self.numerator = Self.words(m)
        self.denominator = [1]
    }
    private init(sign: Int, numerator: Words, denominator: Words) {
        self.sign = sign; self.numerator = numerator; self.denominator = denominator
    }
    private static func words(_ x: UInt64) -> Words {
        if x == 0 { return [] }
        let lo = UInt32(truncatingIfNeeded: x), hi = UInt32(x >> 32)
        return hi == 0 ? [lo] : [lo, hi]
    }
    private static func trim(_ a: Words) -> Words {
        var n = a.count
        while n > 0 && a[n - 1] == 0 { n -= 1 }
        return Array(a.prefix(n))
    }
    private static func bits(_ a: Words) -> Int {
        a.isEmpty ? 0 : (a.count - 1) * 32 + 32 - a[a.count - 1].leadingZeroBitCount
    }
    private static func checked(_ a: Words) throws -> Words {
        let r = trim(a)
        guard bits(r) <= temporaryBits else { throw Refusal.rationalBudget }
        return r
    }
    private static func allocate(_ n: Int) throws -> Words {
        guard n >= 0 && n <= storageWords else { throw Refusal.rationalBudget }
        return Words(repeating: 0, count: n)
    }
    private static func cmp(_ a: Words, _ b: Words) -> Int {
        if a.count != b.count { return a.count < b.count ? -1 : 1 }
        for i in a.indices.reversed() { if a[i] != b[i] { return a[i] < b[i] ? -1 : 1 } }
        return 0
    }
    private static func shift(_ a: Words, _ count: Int) throws -> Words {
        guard count >= 0 && count <= temporaryBits else { throw Refusal.rationalBudget }
        if a.isEmpty { return [] }
        let b = bits(a) + count // operands bounded <=8193, cannot overflow Int
        guard b <= temporaryBits else { throw Refusal.rationalBudget }
        var r = try allocate((b + 31) / 32)
        let whole = count / 32, part = count % 32
        for i in a.indices {
            let x = UInt64(a[i]) << part
            r[i + whole] |= UInt32(truncatingIfNeeded: x)
            if part != 0 && i + whole + 1 < r.count { r[i + whole + 1] |= UInt32(x >> 32) }
        }
        return trim(r)
    }
    private static func add(_ a: Words, _ b: Words) throws -> Words {
        let n = max(a.count, b.count)
        if n == 0 { return [] }
        var r = try allocate(n + 1), carry: UInt64 = 0
        for i in 0..<n {
            let x = i < a.count ? UInt64(a[i]) : 0, y = i < b.count ? UInt64(b[i]) : 0
            let z = x + y + carry // <=2^33-1
            r[i] = UInt32(truncatingIfNeeded: z); carry = z >> 32
        }
        r[n] = UInt32(carry)
        return try checked(r)
    }
    private static func sub(_ a: Words, _ b: Words) throws -> Words {
        guard cmp(a,b) >= 0 else { throw Refusal.rationalInvariant }
        var r = try allocate(a.count), borrow: UInt64 = 0
        for i in a.indices {
            let x = UInt64(a[i]), y = (i < b.count ? UInt64(b[i]) : 0) + borrow
            if x >= y { r[i] = UInt32(x-y); borrow = 0 }
            else { r[i] = UInt32((UInt64(1)<<32)+x-y); borrow = 1 }
        }
        guard borrow == 0 else { throw Refusal.rationalInvariant }
        return trim(r)
    }
    private static func mul(_ a: Words, _ b: Words) throws -> Words {
        if a.isEmpty || b.isEmpty { return [] }
        guard bits(a) + bits(b) - 1 <= temporaryBits else { throw Refusal.rationalBudget }
        var r = try allocate(a.count+b.count)
        for i in a.indices {
            var carry: UInt64 = 0
            for j in b.indices {
                // (2^32-1)^2 + 2*(2^32-1) = 2^64-1, no overflow.
                let z = UInt64(a[i])*UInt64(b[j]) + UInt64(r[i+j]) + carry
                r[i+j] = UInt32(truncatingIfNeeded:z); carry = z >> 32
            }
            r[i+b.count] = UInt32(carry)
        }
        return try checked(r)
    }
    private static func divmod(_ a: Words, _ b: Words) throws -> (Words, Words) {
        guard !b.isEmpty else { throw Refusal.rationalDivisionByZero }
        if cmp(a,b) < 0 { return ([],a) }
        let n = bits(a)-bits(b)
        guard n < temporaryBits else { throw Refusal.rationalBudget }
        var q = try allocate((n+32)/32), r = a
        // BEGIN exact power-of-two divmod specialization
        // Preserve all prior guards and quotient allocation. Oversized private
        // operands retain the generic shift path and its original refusal.
        if bits(a) <= temporaryBits, let high = a.last, high != 0,
           let k = powerOfTwoExponent(b) {
            let whole = k / 32, part = k % 32
            for i in q.indices {
                let source = i + whole
                if source < a.count {
                    q[i] = a[source] >> part
                    if part != 0 && source + 1 < a.count {
                        q[i] |= a[source + 1] << (32 - part)
                    }
                }
            }
            r = Array(a.prefix(whole))
            if part != 0 { r.append(a[whole] & (UInt32.max >> (32 - part))) }
            return (trim(q), trim(r))
        }
        // END exact power-of-two divmod specialization
        // Align the divisor rather than replaying every numerator bit. This is
        // essential for bounded-width Euclid with similarly sized operands.
        for bit in (0...n).reversed() {
            let divisor = try shift(b,bit)
            if cmp(r,divisor) >= 0 {
                r = try sub(r,divisor); q[bit/32] |= UInt32(1) << (bit%32)
            }
        }
        return (trim(q),r)
    }
    private static func gcd(_ x: Words, _ y: Words) throws -> Words {
        var a = x, b = y, steps = 0
        while !b.isEmpty {
            // Euclid reduces the larger operand by >= one bit every two steps.
            guard steps < 2 * temporaryBits + 2 else { throw Refusal.rationalInvariant }
            let r = try divmod(a,b).1; a = b; b = r; steps += 1
        }
        return a
    }
    private static func exactDivide(_ a: Words, _ b: Words) throws -> Words {
        let (q,r) = try divmod(a,b)
        guard r.isEmpty else { throw Refusal.rationalInvariant }
        return q
    }
    // Exact dyadic normalization. Non-dyadic denominators retain Euclid below.
    private static func powerOfTwoExponent(_ a: Words) -> Int? {
        guard let high = a.last, high.nonzeroBitCount == 1,
              a.dropLast().allSatisfy({ $0 == 0 }) else { return nil }
        return (a.count - 1) * 32 + high.trailingZeroBitCount
    }
    private static func trailingZeroBits(_ a: Words) -> Int {
        for i in a.indices where a[i] != 0 { return i * 32 + a[i].trailingZeroBitCount }
        return 0 // reduced() handles zero before this helper is used.
    }
    private static func shiftRightExact(_ a: Words, _ count: Int) -> Words {
        let whole = count / 32, part = count % 32
        var out = Words(repeating: 0, count: a.count - whole)
        for i in out.indices {
            let source = i + whole
            out[i] = a[source] >> part
            if part != 0 && source + 1 < a.count { out[i] |= a[source + 1] << (32 - part) }
        }
        return trim(out)
    }
    private static func reduced(_ sign: Int, _ n: Words, _ d: Words) throws -> Self {
        guard !d.isEmpty else { throw Refusal.rationalDivisionByZero }
        if n.isEmpty { return Self(0) }
        if let exponent = powerOfTwoExponent(d) {
            let cancellation = min(trailingZeroBits(n), exponent)
            let nn = shiftRightExact(n, cancellation), dd = shiftRightExact(d, cancellation)
            guard bits(nn) <= resultBits && bits(dd) <= resultBits else { throw Refusal.rationalBudget }
            return Self(sign:sign,numerator:nn,denominator:dd)
        }
        let g = try gcd(n,d), nn = try exactDivide(n,g), dd = try exactDivide(d,g)
        guard bits(nn) <= resultBits && bits(dd) <= resultBits else { throw Refusal.rationalBudget }
        return Self(sign:sign,numerator:nn,denominator:dd)
    }
    // Explicit bounded word ingress also supports independently generated test vectors.
    // Ingress checks sizes BEFORE copying/normalizing/reducing supplied arrays.
    init(sign: Int, numeratorWords: [UInt32], denominatorWords: [UInt32]) throws {
        guard [-1,0,1].contains(sign), numeratorWords.count <= 128, denominatorWords.count <= 128 else { throw Refusal.rationalBudget }
        let n = Self.trim(numeratorWords), d = Self.trim(denominatorWords)
        guard n.isEmpty || sign != 0 else { throw Refusal.rationalInvariant }
        self = try Self.reduced(sign,n,d)
    }
    init(exactly value: Double) throws {
        let raw = value.bitPattern, exponent = Int((raw >> 52) & 0x7ff), fraction = raw & 0x000f_ffff_ffff_ffff
        guard exponent != 2047 else { throw Refusal.rationalNonfinite }
        let m = exponent == 0 ? fraction : fraction | (UInt64(1)<<52)
        if m == 0 { self = Self(0); return } // exact rational has only one zero
        let e = exponent == 0 ? -1074 : exponent-1023-52
        let n = e >= 0 ? try Self.shift(Self.words(m),e) : Self.words(m)
        let d: Words = e >= 0 ? [1] : try Self.shift([1],-e)
        self = try Self.reduced(raw >> 63 == 0 ? 1 : -1,n,d)
    }
    func negated() -> Self { Self(sign:-sign,numerator:numerator,denominator:denominator) }
    func adding(_ other: Self) throws -> Self {
        if isZero { return other }; if other.isZero { return self }
        let a = try Self.mul(numerator,other.denominator), b = try Self.mul(other.numerator,denominator)
        let d = try Self.mul(denominator,other.denominator)
        if sign == other.sign { return try Self.reduced(sign,Self.add(a,b),d) }
        let order = Self.cmp(a,b)
        if order == 0 { return Self(0) }
        return try Self.reduced(order > 0 ? sign : other.sign, order > 0 ? Self.sub(a,b) : Self.sub(b,a),d)
    }
    func subtracting(_ other: Self) throws -> Self { try adding(other.negated()) }
    func multiplied(by other: Self) throws -> Self {
        try Self.reduced(sign*other.sign,Self.mul(numerator,other.numerator),Self.mul(denominator,other.denominator))
    }
    func divided(by other: Self) throws -> Self {
        guard !other.isZero else { throw Refusal.rationalDivisionByZero }
        return try Self.reduced(sign*other.sign,Self.mul(numerator,other.denominator),Self.mul(denominator,other.numerator))
    }
    func compared(to other: Self) throws -> Int {
        if sign != other.sign { return sign < other.sign ? -1 : 1 }
        if isZero { return 0 }
        return try sign * Self.cmp(Self.mul(numerator,other.denominator),Self.mul(other.numerator,denominator))
    }
    private static func uint64(_ a: Words) throws -> UInt64 {
        guard a.count <= 2 else { throw Refusal.rationalInvariant }
        return (a.isEmpty ? 0 : UInt64(a[0])) | (a.count < 2 ? 0 : UInt64(a[1]) << 32)
    }
    func toDoubleBits() throws -> UInt64 {
        if isZero { return 0 }
        let signBit: UInt64 = sign < 0 ? UInt64(1)<<63 : 0
        var e = Self.bits(numerator)-Self.bits(denominator)
        let order = e >= 0 ? Self.cmp(numerator,try Self.shift(denominator,e)) : Self.cmp(try Self.shift(numerator,-e),denominator)
        if order < 0 { e -= 1 }
        // Values strictly below half the least subnormal round to signed zero.
        if e < -1075 { return signBit }
        if e > 1023 { throw Refusal.rationalOverflow }
        let scale = e < -1022 ? 1074 : 52-e
        let n = scale >= 0 ? try Self.shift(numerator,scale) : numerator
        let d = scale >= 0 ? denominator : try Self.shift(denominator,-scale)
        let (q,r) = try Self.divmod(n,d)
        var significand = try Self.uint64(q)
        let half = Self.cmp(try Self.shift(r,1),d)
        if half > 0 || (half == 0 && (significand & 1) != 0) { significand += 1 }
        if e < -1022 {
            guard significand <= UInt64(1)<<52 else { throw Refusal.rationalInvariant }
            return signBit | significand // includes carry into minimum normal
        }
        if significand == UInt64(1)<<53 { significand >>= 1; e += 1 }
        guard e <= 1023 else { throw Refusal.rationalOverflow }
        guard significand >= UInt64(1)<<52 && significand < UInt64(1)<<53 else { throw Refusal.rationalInvariant }
        return signBit | (UInt64(e+1023)<<52) | (significand-(UInt64(1)<<52))
    }
    func toDouble() throws -> Double { Double(bitPattern:try toDoubleBits()) }
}
#endif

#endif
