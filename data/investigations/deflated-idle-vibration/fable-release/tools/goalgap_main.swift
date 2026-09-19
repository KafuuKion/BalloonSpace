import Foundation

// a3 只读量具：在三个关键形态上逐顶点对逐边量「目标形状间距 g」，按环距分桶。
// 目的只有一个：回答 C2 修法 r_eff = min(r_环距, max(g/2, r_floor)) 在标准态与极限态改了谁。
// 不修改 Sources，不跑求解器，只读资产几何。
//
// 编译（在 90fa600 快照目录下运行）：
//   python3 scripts/dev/amalgamate.py --harness /private/tmp/balloon-c2-fable/a3/goalgap_main.swift \
//     -o /private/tmp/balloon-c2-fable/a3/gg.swift
//   swiftc -O /private/tmp/balloon-c2-fable/a3/gg.swift -o /private/tmp/balloon-c2-fable/a3/gg
// 运行：必须在含 Resources/meshes 的目录下。

let ggPair = 0.003              // ContactSolver.capsuleRadius 产品默认（PhysicsWorld.diagnosticsCapsuleRadius）
let ggSelf = 0.016              // PhysicsWorld.selfCapsuleRadius 产品默认
let ggNear = 12.0               // selfRadiusNearRing
let ggFar = 26.0                // selfRadiusFarRing
let ggFloor = 2.0 * BalloonCalibration.unstretchedThickness   // 编排者的 r_floor

func ggRingRadius(_ ring: Int) -> Double {
    if ring == Int.max { return ggSelf }     // 不同环：ringDistance 返回 Int.max，Double(Int.max) 让 k=1
    let k = Swift.min(Swift.max((Double(ring) - ggNear) / Swift.max(ggFar - ggNear, 1), 0), 1)
    return ggPair + (ggSelf - ggPair) * k
}

func ggBucket(_ ring: Int) -> Int {
    if ring == Int.max { return 4 }
    if ring <= 7 { return 0 }
    if ring <= 11 { return 1 }
    if ring <= 25 { return 2 }
    return 3
}

let ggBucketNames = ["环距4到7", "环距8到11", "环距12到25", "环距>=26", "跨环(Int.max)"]

struct GGStat {
    var pairs = 0
    var minG = Double.infinity
    var minGRing = -1
    var minGV = -1
    var minGE = -1
    var shrunk = 0          // g/2 < r_ring，也就是修法真的把 r 调小了
    var atFloor = 0         // g/2 <= r_floor，r_eff 被压到物理下限
    var belowPair = 0       // r_eff < 3 mm（球间胶囊半径），进入从未单独验证过的区间
    var goalViolates = 0    // g < r_ring：目标形状自身就违反现行屏障（编排者说的「目标冲突」）
}

func ggAssets() -> [(String, BalloonMeshAsset)] {
    let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Resources/meshes")
    guard let names = try? FileManager.default.contentsOfDirectory(atPath: root.path) else { return [] }
    return names.sorted().compactMap { name in
        guard name.hasSuffix(".balloonmesh"), let data = try? Data(contentsOf: root.appendingPathComponent(name)),
              let asset = try? BalloonMeshAsset.load(data) else { return nil }
        return (String(name.dropLast(".balloonmesh".count)), asset)
    }
}

struct GGWorst {
    var v = 0, e = 0, ring = 0
    var g = 0.0, rRing = 0.0, rEff = 0.0
    var nozzle = false
}

print("# a3 目标形状间距 g 的分桶表")
print("# r_pair=\(ggPair) m, r_self=\(ggSelf) m, 过渡\(Int(ggNear))到\(Int(ggFar))")
print(String(format: "# t0 = %.6f mm, r_floor = 2*t0 = %.6f mm, selfCCDMinSkin = 0.5 mm",
             BalloonCalibration.unstretchedThickness * 1000, ggFloor * 1000))
print("# g 为目标形状上「顶点到同球那条边」的距离；r_eff = min(r_环距, max(g/2, r_floor))")
print("")

for (shapeName, asset) in ggAssets() {
    let (balloon, _) = MeshInstantiation.makeBalloon(asset: asset)
    guard let kf = balloon.keyframeSet else { continue }
    let n = balloon.vertexCount
    // 区域面积表缺失时 keyframeGoalPositions 会跳过该区、其顶点停留在 restPositions（标准帧）
    var missingTables: [String] = []
    for (ci, r) in balloon.regions.enumerated() {
        if ci >= kf.areaTables.count || kf.areaTables[ci].count < 2 { missingTables.append(r.name) }
    }
    var nozzleVertex = [Bool](repeating: false, count: n)
    for (ci, r) in balloon.regions.enumerated() where r.name == "nozzle" {
        _ = ci
        for v in r.vertexIDs where v >= 0 && v < n { nozzleVertex[v] = true }
    }
    print("## \(shapeName)  顶点\(n)  环数\(balloon.loopRanges.count)  区域\(balloon.regions.count)"
          + "  无面积表的区域: \(missingTables.isEmpty ? "无" : missingTables.joined(separator: ","))")

    for (morphName, P) in [("deflated", kf.deflated), ("standard", kf.standard), ("max", kf.max)] {
        var stats = [GGStat](repeating: GGStat(), count: 5)
        var worst: [GGWorst] = []
        for v in 0..<n {
            let pv = P[v]
            for e in 0..<n {
                let e1 = balloon.nextVertex[e]
                if v == e || v == e1 { continue }
                let ring = balloon.ringDistance(v, e)
                if ring != Int.max && ring <= 3 { continue }
                let g = pv.distance(to: PolygonMath.closestPoint(on: P[e], P[e1], to: pv))
                let rRing = ggRingRadius(ring)
                let rEff = Swift.min(rRing, Swift.max(g * 0.5, ggFloor))
                let b = ggBucket(ring)
                stats[b].pairs += 1
                if g < stats[b].minG {
                    stats[b].minG = g; stats[b].minGRing = ring; stats[b].minGV = v; stats[b].minGE = e
                }
                if rEff < rRing - 1e-12 { stats[b].shrunk += 1 }
                if g * 0.5 <= ggFloor { stats[b].atFloor += 1 }
                if rEff < ggPair - 1e-12 { stats[b].belowPair += 1 }
                if g < rRing { stats[b].goalViolates += 1 }
                if rEff < rRing - 1e-12 {
                    worst.append(GGWorst(v: v, e: e, ring: ring == Int.max ? -1 : ring,
                                         g: g, rRing: rRing, rEff: rEff,
                                         nozzle: nozzleVertex[v] || nozzleVertex[e] || nozzleVertex[e1]))
                }
            }
        }
        print("### \(shapeName) / \(morphName)")
        print("桶,对数,最小g_mm,最小g处环距,最小g处v,最小g处e,r_eff<r_ring对数,g/2<=r_floor对数,r_eff<3mm对数,g<r_ring对数")
        for b in 0..<5 {
            let s = stats[b]
            if s.pairs == 0 { print("\(ggBucketNames[b]),0,-,-,-,-,0,0,0,0"); continue }
            print(String(format: "%@,%d,%.4f,%@,%d,%d,%d,%d,%d,%d", ggBucketNames[b], s.pairs,
                         s.minG * 1000, s.minGRing == Int.max ? "跨环" : "\(s.minGRing)",
                         s.minGV, s.minGE, s.shrunk, s.atFloor, s.belowPair, s.goalViolates))
        }
        // 被改动的对里最极端的若干条（按 r_eff 从小到大），看是不是都落在气嘴或尖端
        worst.sort { $0.rEff < $1.rEff }
        let head = worst.prefix(8)
        if !head.isEmpty {
            print("被调小的对里 r_eff 最小的\(head.count)条: v,e,环距,g_mm,r_ring_mm,r_eff_mm,是否气嘴")
            for w in head {
                print(String(format: "  %d,%d,%@,%.4f,%.3f,%.4f,%@", w.v, w.e,
                             w.ring < 0 ? "跨环" : "\(w.ring)", w.g * 1000, w.rRing * 1000, w.rEff * 1000,
                             w.nozzle ? "是" : "否"))
            }
        }
        print("")
    }
}
