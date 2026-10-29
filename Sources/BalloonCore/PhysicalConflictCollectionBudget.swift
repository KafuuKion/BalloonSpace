/// Proposal-wide added-work ledger for the default-off physical conflict tail.
/// Units count named fixed kernels/traversals, not CPU instructions or Swift's
/// hidden sort moves. Existing external CPU/memory guards remain mandatory.
/// Single-owner transaction state: no callback, global storage, refund or reset.
final class PhysicalConflictCollectionBudget {
    let limit: Int = Int.max
    private(set) var usedUnits: Int = 0
    var remainingUnits: Int { limit - usedUnits }

    enum Category: String {
        case metadata
        case cycleMeasure
        case cycleWinding
        case zeroEdge
        case adjacentNarrow
        case pairNarrow
        case boxBuild
        case boxSortSetup
        case boxSortComparator
        case activeExpiry
        case activeStorage
        case activeOverlap
        case pairAdjacency
        case pairAppend
        case pairSortSetup
        case pairSortComparator
        case fallbackVisit
        case supportInitialization
        case supportInsertion
        case supportVisit
        case supportAppend
        case bindingExport
    }
    enum Failure: Error {
        case invalidDebit(Category)
        case exhausted(Category)
    }
    /// Fixed scalar diagnostic fields; no per-pair log or dynamically sized trace.
    struct Counters {
        fileprivate(set) var metadata: Int = 0
        fileprivate(set) var cycleMeasure: Int = 0
        fileprivate(set) var cycleWinding: Int = 0
        fileprivate(set) var zeroEdge: Int = 0
        fileprivate(set) var adjacentNarrow: Int = 0
        fileprivate(set) var pairNarrow: Int = 0
        fileprivate(set) var boxBuild: Int = 0
        fileprivate(set) var boxSortSetup: Int = 0
        fileprivate(set) var boxSortComparator: Int = 0
        fileprivate(set) var activeExpiry: Int = 0
        fileprivate(set) var activeStorage: Int = 0
        fileprivate(set) var activeOverlap: Int = 0
        fileprivate(set) var pairAdjacency: Int = 0
        fileprivate(set) var pairAppend: Int = 0
        fileprivate(set) var pairSortSetup: Int = 0
        fileprivate(set) var pairSortComparator: Int = 0
        fileprivate(set) var fallbackVisit: Int = 0
        fileprivate(set) var supportInitialization: Int = 0
        fileprivate(set) var supportInsertion: Int = 0
        fileprivate(set) var supportVisit: Int = 0
        fileprivate(set) var supportAppend: Int = 0
        fileprivate(set) var bindingExport: Int = 0
    }
    private(set) var counters = Counters()

    /// Bounded diagnostic export of the already recorded fixed scalar counters.
    /// This is not a per-event log and performs no geometry or reflection.
    var categoryCounts: [String: Int] {
        [
            "metadata": counters.metadata,
            "cycleMeasure": counters.cycleMeasure,
            "cycleWinding": counters.cycleWinding,
            "zeroEdge": counters.zeroEdge,
            "adjacentNarrow": counters.adjacentNarrow,
            "pairNarrow": counters.pairNarrow,
            "boxBuild": counters.boxBuild,
            "boxSortSetup": counters.boxSortSetup,
            "boxSortComparator": counters.boxSortComparator,
            "activeExpiry": counters.activeExpiry,
            "activeStorage": counters.activeStorage,
            "activeOverlap": counters.activeOverlap,
            "pairAdjacency": counters.pairAdjacency,
            "pairAppend": counters.pairAppend,
            "pairSortSetup": counters.pairSortSetup,
            "pairSortComparator": counters.pairSortComparator,
            "fallbackVisit": counters.fallbackVisit,
            "supportInitialization": counters.supportInitialization,
            "supportInsertion": counters.supportInsertion,
            "supportVisit": counters.supportVisit,
            "supportAppend": counters.supportAppend,
            "bindingExport": counters.bindingExport
        ]
    }

    /// Atomic checked pre-action reservation. Failure leaves all counters intact.
    /// A successful reservation is never refunded, including on later refusal.
    func consume(_ count: Int = 1, category: Category) throws {
        guard count >= 0 else { throw Failure.invalidDebit(category) }
        let next = usedUnits.addingReportingOverflow(count)
        guard !next.overflow, next.partialValue <= limit else { throw Failure.exhausted(category) }
        // Every category total is <= usedUnits, so the checked total also proves
        // each fixed-field increment below cannot overflow.
        switch category {
        case .metadata: counters.metadata += count
        case .cycleMeasure: counters.cycleMeasure += count
        case .cycleWinding: counters.cycleWinding += count
        case .zeroEdge: counters.zeroEdge += count
        case .adjacentNarrow: counters.adjacentNarrow += count
        case .pairNarrow: counters.pairNarrow += count
        case .boxBuild: counters.boxBuild += count
        case .boxSortSetup: counters.boxSortSetup += count
        case .boxSortComparator: counters.boxSortComparator += count
        case .activeExpiry: counters.activeExpiry += count
        case .activeStorage: counters.activeStorage += count
        case .activeOverlap: counters.activeOverlap += count
        case .pairAdjacency: counters.pairAdjacency += count
        case .pairAppend: counters.pairAppend += count
        case .pairSortSetup: counters.pairSortSetup += count
        case .pairSortComparator: counters.pairSortComparator += count
        case .fallbackVisit: counters.fallbackVisit += count
        case .supportInitialization: counters.supportInitialization += count
        case .supportInsertion: counters.supportInsertion += count
        case .supportVisit: counters.supportVisit += count
        case .supportAppend: counters.supportAppend += count
        case .bindingExport: counters.bindingExport += count
        }
        usedUnits = next.partialValue
    }

    /// One fixed record per support ID plus its original Double x/y bit pair.
    /// Reserve the whole export before allocating/copying a bound support value.
    func reserveBindingExport(count: Int) throws {
        try consume(count, category: .bindingExport)
    }
}
