// Types shared by the SSF generator and the independent certifier (decision 274 Swift port): the loop descriptor of a
// .balloonmesh asset and the replica of the Swift balloonc AreaTableBuilder (Python shares areatable_replica.py the same
// way). Nothing else of the generator is visible to the certifier; both files depend only on this file, SSFJSON.swift
// and SSFMath.swift.

import Foundation

struct LoopInfo {
    let kind: String
    let start: Int
    let count: Int
}

// MARK: - area tables (Sources/BalloonMeshKit/KeyframeGenerator.swift AreaTableBuilder, 65 samples)

enum AreaTables {
    static let sampleCount = 65
    static let chamberTol = 2e-3
    static let throatTol = 0.1

    static func blend(_ D: [V2], _ N: [V2], _ M: [V2], _ sIn: Double) -> [V2] {
        let s = min(max(sIn, -1.0), 1.0)
        if s <= 0 {
            let t = s + 1.0
            return (0..<N.count).map { V2(D[$0].x + (N[$0].x - D[$0].x) * t, D[$0].y + (N[$0].y - D[$0].y) * t) }
        }
        return (0..<N.count).map { V2(N[$0].x + (M[$0].x - N[$0].x) * s, N[$0].y + (M[$0].y - N[$0].y) * s) }
    }

    static func signedArea(_ P: [V2], _ ids: [Int]) -> Double {
        let n = ids.count
        if n < 3 { return 0 }
        var a = 0.0
        for k in 0..<n {
            let p = P[ids[k]], q = P[ids[(k + 1) % n]]
            a += p.x * q.y - q.x * p.y
        }
        return 0.5 * a
    }

    struct Table { let name: String; let values: [Double]; let worstRelDrop: Double }
    struct Failure { let region: String; let index: Int; let relDrop: Double; let tol: Double }

    /// regions: chambers then throats, as (name, vertexIDs, isThroat). On the first drop above the tolerance the
    /// builder fails (balloonc behaviour); continueOnFailure (diagnostics only, generator `--ignore-area-table`) keeps
    /// clamping as below the tolerance, still returns that first failure and returns the clamped tables.
    static func build(_ regions: [(String, [Int], Bool)], _ D: [V2], _ N: [V2], _ M: [V2],
                      continueOnFailure: Bool = false) -> ([Table]?, Failure?) {
        var blends: [[V2]] = []
        for k in 0..<sampleCount {
            blends.append(blend(D, N, M, -1.0 + 2.0 * Double(k) / Double(sampleCount - 1)))
        }
        var tables: [Table] = []
        var first: Failure? = nil
        for (name, ids, isThroat) in regions {
            let tol = isThroat ? throatTol : chamberTol
            var values = blends.map { signedArea($0, ids) }
            let scale = max(abs(signedArea(N, ids)), 1e-9)
            var worst = 0.0
            for k in 1..<sampleCount where values[k] < values[k - 1] {
                let drop = values[k - 1] - values[k]
                worst = max(worst, drop / scale)
                if drop > tol * scale {
                    let f = Failure(region: name, index: k, relDrop: drop / scale, tol: tol)
                    if !continueOnFailure { return (nil, f) }
                    if first == nil { first = f }
                }
                values[k] = values[k - 1]
            }
            tables.append(Table(name: name, values: values, worstRelDrop: worst))
        }
        return (tables, first)
    }

    static func regions(_ d: JSON) -> [(String, [Int], Bool)] {
        d["chambers"]!.array.map { ($0["name"]!.string!, $0["vertexIDs"]!.array.map { $0.int }, false) }
            + d["throats"]!.array.map { ($0["name"]!.string!, $0["vertexIDs"]!.array.map { $0.int }, true) }
    }
}
