#if (BALLOON_SELECTED_HOLE_CHART_DIAGNOSTIC_CPU_V2) || BALLOON_DONUT_PRODUCT_PREPARATION
import Foundation

// One immutable source-count grant. This is computational admission, not a
// geometry certificate or a promise that every proof fits the global byte cap.
enum ChartComputationalCapacity {
    static let version = "authenticated-count-capacity-multipatch-Q4096-v2"
    static let constructionVersion = "selected-hole-independent-chart/6-multipatch-count-capacity-CPU-grid8"
    static let constructionIdentity = "selected-hole-independent-chart/6-multipatch-count-capacity-CPU-grid8|native-cavities16-ring96-selected384-interior128|patch-local-source94-grid8-bin32|native-C1-preparation|authenticated-count-capacity-multipatch-Q4096-v2|no-shared-UV-no-reinsertion-no-fallback"
    static let provenanceByteLimit = 8 * 1024 * 1024
    static let maximumBytes = provenanceByteLimit
    static let wordBookkeepingWork = 6 // Writer1 + SHA1 + bookkeeping6 remains8.
    // 768 setup/finish; bounded UTF8 census;16 count cases; global integration;
    //16*(1536 material preflight +128 Writer setup +256 patch association).
    // Charged once before input validation, never refunded or reset per patch.
    static let bootstrapReservation = 768 + 4 * (256 + 512 + 10 * 256 + 12)
        + 16 * 2048 + 2048 + 16 * 1920 //79664
    enum Refusal: String, Error { case dimensions, schema, overflow, bookkeeping, binding, workBudget, encodingBudget }

    struct PatchCounts {
        let ring: Int
        let omitted: Int
        let selectedFaces: Int
        init(ring: Int, omitted: Int, selectedFaces: Int) {
            self.ring = ring; self.omitted = omitted; self.selectedFaces = selectedFaces
        }
    }
    struct AggregateDemand {
        let patchCount: Int
        let totalRing: Int
        let totalOmitted: Int
        let totalSelectedFaces: Int
        let totalSourceFaces: Int
        let finalTriangles: Int
        let metadataWords: Int
        let headerBytes: Int
        let ownershipWork: Int
    }
    struct MaterialDemand {
        let candidateCeiling: Int
        let membershipCeiling: Int
        let maximumBinOccupancy: Int
        // Remaining material phases only; no new global Writer/hash allowance.
        let remainingWork: Int
        let prospectiveWork: Int
        // Diagnostic all-Q upper bound for this proof alone. Never a byte gate.
        let provenanceBytes: Int
    }
    struct Capacity {
        let logicalCount: Int
        let physicalCount: Int
        let atlasCount: Int
        let limit: Int
        let bookkeepingWork: Int
        let issueBookkeepingSpent: Int
        let constructionUTF8Count: Int
        let identityUTF8Count: Int
        let proofStringUTF8Count: Int
        let phaseCount: Int
        // Staged admitted-output byte ceiling, not a summed all-Q proof bound.
        let maximumProvenanceBytes: Int
        let preEncodingCeiling: Int
        let ownershipWorkCeiling: Int
        let rationalIngressCeiling: Int
        let proofStringIngressCeiling: Int
        let writerHashCeiling: Int
        private let baseHeaderBytes: Int

        fileprivate init(N: Int, P: Int, A: Int, limit: Int, spent: Int,
                         V: Int, I: Int, K: Int, H: Int, baseHeader: Int,
                         before: Int, ownership: Int, rational: Int,
                         strings: Int, writer: Int, bytes: Int) {
            logicalCount = N; physicalCount = P; atlasCount = A
            self.limit = limit; bookkeepingWork = bootstrapReservation
            issueBookkeepingSpent = spent; constructionUTF8Count = V
            identityUTF8Count = I; proofStringUTF8Count = K; phaseCount = H
            baseHeaderBytes = baseHeader; preEncodingCeiling = before
            ownershipWorkCeiling = ownership; rationalIngressCeiling = rational
            proofStringIngressCeiling = strings; writerHashCeiling = writer
            maximumProvenanceBytes = bytes
        }
        func authenticates(N: Int, P: Int, A: Int) -> Bool {
            N == logicalCount && P == physicalCount && A == atlasCount
        }
        // Call exactly once after native preparation, before NEW ownership/maps/
        // metadata passes. Scalar admission uses the prepaid512 remaining
        // global units and16*256 blocks. Later identity/array scans are charged
        // inside the returned ownership reservation; counts alone prove no IDs.
        // Retain sharedUsed on throw. This method cannot mint or reset capacity.
        func admitAggregate(_ patches: [PatchCounts], sharedUsed: inout Int) throws -> AggregateDemand {
            guard sharedUsed >= bookkeepingWork && sharedUsed <= limit,
                  patches.count <= 16 else { throw Refusal.binding }
            var R = 0, O = 0, F = 0
            for p in patches {
                try checkPatch(p)
                R = try ChartComputationalCapacity.add(R, p.ring)
                O = try ChartComputationalCapacity.add(O, p.omitted)
                F = try ChartComputationalCapacity.add(F, p.selectedFaces)
            }
            let m = patches.count
            guard F <= min(384, atlasCount), O <= min(128, logicalCount - physicalCount),
                  R <= 416 else { throw Refusal.dimensions }
            let U = try ChartComputationalCapacity.subtract(R, ChartComputationalCapacity.multiply(2, m))
            guard F == (try ChartComputationalCapacity.add(U, ChartComputationalCapacity.multiply(2, O))) else {
                throw Refusal.binding
            }
            let T = try ChartComputationalCapacity.subtract(atlasCount, ChartComputationalCapacity.multiply(2, O))
            let meta = try ChartComputationalCapacity.add(ChartComputationalCapacity.multiply(9, m), F, O)
            // Same global header; patch count replaces proof-present. Exact
            // extra words are seven scalars +two list lengths +F+O elements.
            let header = try ChartComputationalCapacity.add(
                ChartComputationalCapacity.subtract(baseHeaderBytes, ChartComputationalCapacity.multiply(80, O)),
                ChartComputationalCapacity.multiply(8, F), ChartComputationalCapacity.multiply(8, R),
                ChartComputationalCapacity.multiply(64, U), ChartComputationalCapacity.multiply(8, meta))
            let own = try ChartComputationalCapacity.ownership(N: logicalCount, A: atlasCount,
                m: m, R: R, O: O, F: F, V: constructionUTF8Count, I: identityUTF8Count)
            guard header <= provenanceByteLimit else { throw Refusal.encodingBudget }
            guard own <= ownershipWorkCeiling, own <= limit, sharedUsed <= limit - own else { throw Refusal.workBudget }
            sharedUsed += own // BEFORE any new cross-patch identity/array work.
            return AggregateDemand(patchCount: m, totalRing: R, totalOmitted: O,
                totalSelectedFaces: F, totalSourceFaces: U, finalTriangles: T,
                metadataWords: meta, headerBytes: header, ownershipWork: own)
        }
        private func checkPatch(_ p: PatchCounts) throws {
            guard atlasCount <= 4096, p.ring >= 3, p.ring <= 96,
                  p.omitted >= 0, p.omitted <= 128,
                  p.selectedFaces >= 1, p.selectedFaces <= min(384, atlasCount),
                  p.omitted <= logicalCount - physicalCount else { throw Refusal.dimensions }
            let vertices = try ChartComputationalCapacity.add(p.ring, p.omitted)
            let faces = try ChartComputationalCapacity.add(
                ChartComputationalCapacity.subtract(p.ring, 2),
                ChartComputationalCapacity.multiply(2, p.omitted))
            guard vertices <= logicalCount, p.selectedFaces == faces else { throw Refusal.binding }
        }
        // Exactly once per admitted proof, covered by its prepaid1536 block.
        // This checks material phase demand against the SAME current ledger.
        // All-Q bytes are descriptive only. Actual Writer guards every append.
        func validateMaterial(r: Int, omitted: Int, selectedFaces: Int,
                              sharedUsed: Int) throws -> MaterialDemand {
            guard sharedUsed >= bookkeepingWork && sharedUsed <= limit else { throw Refusal.binding }
            try checkPatch(PatchCounts(ring: r, omitted: omitted, selectedFaces: selectedFaces))
            let U = try ChartComputationalCapacity.subtract(r, 2)
            let L = min(32, try ChartComputationalCapacity.subtract(3670, ChartComputationalCapacity.multiply(32, U)) / 51)
            let E = try ChartComputationalCapacity.multiply(64, L), S = min(atlasCount, E)
            guard L > 0, selectedFaces <= S else { throw Refusal.dimensions }
            let remaining = try ChartComputationalCapacity.add(
                ChartComputationalCapacity.multiply(12, logicalCount), ChartComputationalCapacity.multiply(27, atlasCount),
                ChartComputationalCapacity.multiply(87, r), ChartComputationalCapacity.multiply(1052, U),
                ChartComputationalCapacity.multiply(48, omitted), ChartComputationalCapacity.multiply(80, selectedFaces),
                ChartComputationalCapacity.multiply(88, S), ChartComputationalCapacity.multiply(6, E), 960)
            let prospective = try ChartComputationalCapacity.add(sharedUsed, remaining)
            guard prospective <= limit else { throw Refusal.workBudget }
            let Q = try ChartComputationalCapacity.subtract(
                ChartComputationalCapacity.add(ChartComputationalCapacity.multiply(24, r), ChartComputationalCapacity.multiply(2, omitted), S), 21)
            let B = try ChartComputationalCapacity.add(106, ChartComputationalCapacity.multiply(3, phaseCount), proofStringUTF8Count,
                r, ChartComputationalCapacity.multiply(15, U), ChartComputationalCapacity.multiply(5, omitted),
                selectedFaces, ChartComputationalCapacity.multiply(2, S), E)
            let bytes = try ChartComputationalCapacity.multiply(8,
                ChartComputationalCapacity.add(B, ChartComputationalCapacity.multiply(259, Q)))
            return MaterialDemand(candidateCeiling: S, membershipCeiling: E,
                maximumBinOccupancy: L, remainingWork: remaining,
                prospectiveWork: prospective, provenanceBytes: bytes)
        }
    }
    private struct Bookkeeping {
        var spent = 0
        mutating func take(_ n: Int) throws {
            guard n >= 0, n <= bootstrapReservation, spent <= bootstrapReservation - n else { throw Refusal.bookkeeping }
            spent += n
        }
    }
    private static func add(_ values: Int...) throws -> Int {
        var result = 0
        for value in values {
            guard value >= 0 else { throw Refusal.overflow }
            let next = result.addingReportingOverflow(value)
            guard !next.overflow else { throw Refusal.overflow }
            result = next.partialValue
        }
        return result
    }
    private static func multiply(_ a: Int, _ b: Int) throws -> Int {
        guard a >= 0, b >= 0 else { throw Refusal.overflow }
        let result = a.multipliedReportingOverflow(by: b)
        guard !result.overflow else { throw Refusal.overflow }
        return result.partialValue
    }
    private static func subtract(_ a: Int, _ b: Int) throws -> Int {
        guard a >= 0, b >= 0, b <= a else { throw Refusal.overflow }
        return a - b
    }
    private static func utf8Count(_ value: String, maximum: Int, _ work: inout Bookkeeping) throws -> Int {
        var iterator = value.utf8.makeIterator(), count = 0
        while true {
            try work.take(4)
            guard iterator.next() != nil else { return count }
            guard count < maximum else { throw Refusal.schema }
            count += 1
        }
    }
    // Exact byte equality, no Unicode-normalizing String comparison or hidden
    // token conversion. Both calls share one1536-unit integration slice.
    private static func requireBytes(_ actual: String, _ expected: String,
                                     count: Int, remaining: inout Int) throws {
        var a = actual.utf8.makeIterator(), b = expected.utf8.makeIterator()
        for _ in 0..<count {
            guard remaining >= 4 else { throw Refusal.bookkeeping }; remaining -= 4
            guard let av = a.next(), let bv = b.next(), av == bv else { throw Refusal.schema }
        }
        guard remaining >= 4 else { throw Refusal.bookkeeping }; remaining -= 4
        guard a.next() == nil, b.next() == nil else { throw Refusal.schema }
    }
    // The fixed ownership formula is charged by issuance or aggregate admission.
    // New work must honor its explicit guarded operation census, not merely fit
    // a timing estimate. Repeated old per-proof ingress remains in Cpre.
    private static func ownership(N: Int, A: Int, m: Int, R: Int, O: Int,
                                  F: Int, V: Int, I: Int) throws -> Int {
        let U = try subtract(R, multiply(2, m))
        let D = try add(N, A, R, O, F, U, m)
        let meta = try add(multiply(9, m), F, O)
        return try add(8192, multiply(128, D), multiply(16, meta), multiply(512, m),
                       multiply(4, add(V, I, 132)))
    }
    private static func ringCost(_ r: Int) throws -> Int {
        let dp = try multiply(multiply(r, subtract(r, 1)), subtract(r, 2)) / 3
        return try add(multiply(32, multiply(r, r)), dp)
    }
    private struct CountCase { let before: Int; let ownership: Int }
    // No array construction and no DP: convex ring moments use full/minimum
    // rings and at most one remainder. This is a safe count relaxation only.
    private static func countCase(N: Int, A: Int, m: Int, O: Int, B: Int,
                                  c: Int, base: Int, V: Int, I: Int) throws -> CountCase {
        let R = min(try multiply(m, c), try subtract(add(B, multiply(2, m)), multiply(2, O)))
        let extra = try subtract(R, multiply(3, m)), width = try subtract(c, 3)
        guard width > 0 else { throw Refusal.dimensions }
        let full = extra / width, remainder = extra % width, middle = remainder == 0 ? 0 : 1
        let small = try subtract(subtract(m, full), middle)
        var moments = try add(multiply(full, ringCost(c)), multiply(small, ringCost(3)))
        if middle != 0 { moments = try add(moments, ringCost(add(3, remainder))) }
        let positive = try add(base, multiply(m, add(multiply(12, N), multiply(27, A))), moments,
            multiply(1347, R), multiply(216, O), multiply(88, multiply(m, min(A, 2048))), multiply(6, multiply(m, 2048)))
        let before = try subtract(positive, multiply(1384, m))
        let F = try add(subtract(R, multiply(2, m)), multiply(2, O))
        return CountCase(before: before, ownership: try ownership(N: N, A: A, m: m, R: R, O: O, F: F, V: V, I: I))
    }
    // Exactly one issuance from prepared source dimensions, initial shared0.
    // The caller preserves this one ledger through native/material/encoding.
    static func issue(N: Int, P: Int, A: Int, constructionVersion: String,
                      identity: String, sharedUsed: inout Int) throws -> Capacity {
        guard sharedUsed == 0 else { throw Refusal.bookkeeping }
        sharedUsed = bootstrapReservation
        var work = Bookkeeping()
        try work.take(512) // fixed setup, dimension checks and scalar base assembly
        guard N >= 6, N <= 4096, P >= 6, P <= N, A > 0, A <= 8192 else { throw Refusal.dimensions }
        guard A == (try subtract(multiply(2, N), P)) else { throw Refusal.dimensions }
        let V = try utf8Count(constructionVersion, maximum: 256, &work)
        let I = try utf8Count(identity, maximum: 512, &work)
        //1536 of the prepaid2048 integration units cover exact bounded byte
        //comparisons;512 plus16*256 remain for aggregate/header scalar checks.
        try work.take(1536)
        guard V == 69, I == 262, ChartMaterialProof.phaseNames.count == 8 else { throw Refusal.schema }
        var schemaRemaining = 1536
        try requireBytes(constructionVersion, Self.constructionVersion, count: V, remaining: &schemaRemaining)
        try requireBytes(identity, Self.constructionIdentity, count: I, remaining: &schemaRemaining)
        var K = 0
        for value in [ChartMaterialProof.version, ChartMaterialProof.canonicalVersion] + ChartMaterialProof.phaseNames {
            K = try add(K, utf8Count(value, maximum: 256, &work))
        }
        let H = ChartMaterialProof.phaseNames.count
        let header = try add(296, V, I, multiply(16, P), multiply(64, N), multiply(40, A))
        let base = try add(multiply(81, N), multiply(32, P), multiply(12, A), 1864)
        var before = base, own = try ownership(N: N, A: A, m: 0, R: 0, O: 0, F: 0, V: V, I: I)
        var rational = 0, strings = 0, writer = try add(header, 7) / 8, bytes = header
        if A <= 4096 {
            let B = min(384, A), M = min(16, B), c = min(96, N)
            for m in 1...M {
                try work.take(2048) // BEFORE fixed-arity counts and two breakpoint cases
                let Omax = min(128, min(try subtract(N, P), try subtract(B, m) / 2))
                let faceRing = try add(B, multiply(2, m)), fullRing = try multiply(m, c)
                let saturation: Int
                if faceRing >= fullRing { saturation = try subtract(faceRing, fullRing) / 2 } else { saturation = 0 }
                let Ostar = min(Omax, saturation)
                let first = try countCase(N: N, A: A, m: m, O: Ostar, B: B, c: c, base: base, V: V, I: I)
                // At an odd saturation breakpoint ownership's linear term can
                // prefer one more omission; Cpre is maximal at Ostar itself.
                let second = try countCase(N: N, A: A, m: m, O: min(Omax, try add(Ostar, 1)), B: B, c: c, base: base, V: V, I: I)
                before = max(before, first.before); own = max(own, max(first.ownership, second.ownership))
            }
            rational = try add(multiply(24, B), multiply(27, M), multiply(M, min(A, 2048)))
            strings = try multiply(multiply(2, K), M)
            writer = try add(provenanceByteLimit, 8) // includes one charged refused append
            bytes = provenanceByteLimit
        }
        try work.take(256)
        let limit = try add(bootstrapReservation, before, own, rational, strings, writer)
        guard sharedUsed <= limit, header <= provenanceByteLimit else { throw Refusal.bookkeeping }
        return Capacity(N: N, P: P, A: A, limit: limit, spent: work.spent,
            V: V, I: I, K: K, H: H, baseHeader: header, before: before,
            ownership: own, rational: rational, strings: strings, writer: writer, bytes: bytes)
    }
}
#endif
