#if BALLOON_DONUT_FROZEN_PAIR_TRANSPORT && BALLOON_DONUT_PRODUCT_PREPARATION
import Foundation
#if FROZEN_PAIR_STANDALONE_TYPECHECK
import BalloonCore
#endif

// Pure source prototype only. No owner authority, mutation or publication receipt.
// The World seam must authenticate these immutable values before calling it.
enum FrozenPairTransportPrototype {
    // One attempted World-frame ledger, shared by both owners and every query.
    // Units are precharged element visits/copies/encodings, not CPU instructions.
    final class ScanLedger {
        static let limit=176640
        private(set) var used=0
        private(set) var sites:[String:Int]=[:]
        func charge(_ count:Int,passes:Int=1,site:String) throws {
            guard count>=0,passes>=0,passes<=128,count<=131072,
                  !site.isEmpty,site.utf8.count<=64 else {throw Failure.budget}
            let (n,overflow)=count.multipliedReportingOverflow(by:passes)
            guard !overflow,n<=Self.limit-used else {throw Failure.budget}
            used+=n;sites[site,default:0]+=n
        }
    }
    struct OwnerValues {
        let current: [Vector2]
        let previous: [Vector2]
        let fitted: [Vector2]
        let masses: [Double]
    }
    struct Candidate {
        let translations: [Vector2]
        let current: [[Vector2]]
        let previous: [[Vector2]]
        let predicted: [[Vector2]]
        let direction: Vector2
        let maximumTotalCorrection: Double
    }
    enum Failure: Error { case scope, values, budget, noBoundedSeparator }
    static func finite(_ p: Vector2) -> Bool { p.x.isFinite && p.y.isFinite }
    static func sameBits(_ a: Vector2, _ b: Vector2) -> Bool {
        a.x.bitPattern == b.x.bitPattern && a.y.bitPattern == b.y.bitPattern
    }
    static func canonicalDirections(_ directions:[Vector2])->[Vector2] {
        let sorted=directions.sorted {
            $0.x.bitPattern == $1.x.bitPattern ? $0.y.bitPattern < $1.y.bitPattern : $0.x.bitPattern < $1.x.bitPattern
        }
        return sorted.enumerated().filter { $0.offset == 0 || !sameBits($0.element,sorted[$0.offset-1]) }.map(\.element)
    }
    // Directions are proposal hints. Caller must establish a fresh proper crossing
    // and retain no-trigger identity for disjoint/hole/interlocking configurations.
    // All work is charged by caller BEFORE passing copied arrays to this function.
    static func construct(_ owners: [OwnerValues], directions: [Vector2],
                          radius: Double, correctionLimit: Double, scan:ScanLedger,
                          originalJointEndpoint: ([[Vector2]],[[Vector2]],Vector2) throws -> Bool) throws -> Candidate {
        guard owners.count == 2, (1...32).contains(directions.count),
              radius.isFinite, radius > 0, correctionLimit.isFinite,
              correctionLimit > 0 else { throw Failure.scope }
        for o in owners {
            try scan.charge(o.current.count,passes:4,site:"constructor_input_validation")
            guard (3...256).contains(o.current.count),
                  o.previous.count == o.current.count,
                  o.fitted.count == o.current.count, o.masses.count == o.current.count,
                  o.current.allSatisfy(finite), o.previous.allSatisfy(finite),
                  o.fitted.allSatisfy(finite),
                  o.masses.allSatisfy({ $0.isFinite && $0 > 0 }) else { throw Failure.values }
        }
        try scan.charge(directions.count,passes:4,site:"direction_validation_ordering")
        guard directions.allSatisfy({ finite($0) && $0.lengthSquared.isFinite && $0.lengthSquared > 0 }) else { throw Failure.values }
        let ns=canonicalDirections(directions)
        try scan.charge(owners.reduce(0){$0+$1.masses.count},site:"constructor_mass_sum")
        let masses = owners.map { $0.masses.reduce(0,+) }, total = masses[0] + masses[1]
        guard masses.allSatisfy({ $0.isFinite && $0 > 0 }), total.isFinite, total > 0 else { throw Failure.values }
        var candidates:[(ordinal:Int,cost:Double,value:Candidate)]=[]
        for (ordinal,n) in ns.enumerated() {
            let count=owners.reduce(0){$0+$1.current.count}
            try scan.charge(count,passes:11,site:"constructor_candidate_scans")
            let nn = n.lengthSquared, required = radius * nn.squareRoot()
            let gap = owners[0].fitted.map { $0.dot(n) }.min()! - owners[1].fitted.map { $0.dot(n) }.max()!
            let u = n * (Swift.max(0,required-gap) / nn)
            let translations = [u * (masses[1]/total), u * (-masses[0]/total)]
            let q = owners.enumerated().map { index,o in o.fitted.map { $0 + translations[index] } }
            let current = owners.enumerated().map { index,o in o.current.map { $0 + translations[index] } }
            let previous = owners.enumerated().map { index,o in o.previous.map { $0 + translations[index] } }
            guard q.allSatisfy({ $0.allSatisfy(finite) }), current.allSatisfy({ $0.allSatisfy(finite) }),
                  previous.allSatisfy({ $0.allSatisfy(finite) }) else { continue }
            var maximum = 0.0, historyMatches = true
            for owner in 0..<2 {
                for i in owners[owner].current.indices {
                    maximum = Swift.max(maximum,Swift.max((q[owner][i]-owners[owner].current[i]).length,(current[owner][i]-owners[owner].current[i]).length))
                    if !sameBits(current[owner][i]-previous[owner][i],owners[owner].current[i]-owners[owner].previous[i]) { historyMatches=false }
                }
            }
            guard maximum.isFinite, maximum <= correctionLimit, historyMatches,
                  q[0].map({ $0.dot(n) }).min()! - q[1].map({ $0.dot(n) }).max()! >= required,
                  u.lengthSquared.isFinite else { continue }
            candidates.append((ordinal:ordinal,cost:u.lengthSquared,
                value:Candidate(translations:translations,current:current,previous:previous,
                           predicted:q,direction:n,maximumTotalCorrection:maximum)))
        }
        // Fixed candidate family, same cost and original-order tie break. Exact
        // predicates are pure admission queries, so candidates that cannot beat
        // an already admitted minimum need not consume the shared numeric budget.
        try scan.charge(candidates.count,passes:2,site:"candidate_cost_order")
        candidates.sort{$0.cost==$1.cost ? $0.ordinal<$1.ordinal:$0.cost<$1.cost}
        for candidate in candidates {
            let c=candidate.value
            if try originalJointEndpoint(c.predicted,c.current,c.direction) {return c}
        }
        throw Failure.noBoundedSeparator
    }
}

#endif
