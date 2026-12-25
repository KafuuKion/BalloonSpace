import Testing
import Foundation
@testable import BalloonCore
@testable import BalloonMeshKit

/// P2核心验收：划分（腔、喉道、气嘴、扇区）、三帧形态、面积表单调、三角化与均值坐标、资产加载后60 s稳定悬停。
@Suite final class MeshKitTests {
    /// 在闭合逆时针轮廓的某个顶点处加一个向外的小尖（气嘴基点）。
    static func addTip(_ pts: [Vector2], at index: Int, direction: Vector2, length: Double, halfWidth: Double) -> ([Vector2], Vector2) {
        let n = pts.count
        let d = direction.normalized()
        let side = Vector2(x: -d.y, y: d.x)
        let base = pts[index]
        let tip = base + d * length
        var out: [Vector2] = []
        for i in 0..<n {
            if i == index {
                out.append(base - side * halfWidth)
                out.append(tip - side * (halfWidth * 0.3))
                out.append(tip + side * (halfWidth * 0.3))
                out.append(base + side * halfWidth)
            } else {
                out.append(pts[i])
            }
        }
        return (Resampler.makeCounterClockwise(out), tip)
    }

    static func roundInput() -> OutlineInput {
        let circle = ShapeBuilders.circle(vertexCount: 180, radius: 0.1524)
        // 底部（角度270°）顶点索引 = 135
        let (pts, tip) = addTip(circle, at: 135, direction: Vector2(x: 0, y: -1), length: 0.03, halfWidth: 0.008)
        return OutlineInput(outer: pts, holes: [], nozzle: NozzleHint(base: tip, direction: Vector2(x: 0, y: -1)))
    }

    static func dumbbellInput() -> OutlineInput {
        let d = ShapeBuilders.dumbbell(verticesPerLobe: 60, radius: 0.09, neckHalfWidth: 0.025, gap: 0.05, neckSubdivisions: 6)
        // 右叶最右点
        let idx = d.points.indices.max(by: { d.points[$0].x < d.points[$1].x })!
        let (pts, tip) = addTip(d.points, at: idx, direction: Vector2(x: 1, y: 0), length: 0.025, halfWidth: 0.007)
        return OutlineInput(outer: pts, holes: [], nozzle: NozzleHint(base: tip, direction: Vector2(x: 1, y: 0)))
    }

    static func annulusInput() -> OutlineInput {
        let outer = ShapeBuilders.circle(vertexCount: 180, radius: 0.15)
        let (pts, tip) = addTip(outer, at: 135, direction: Vector2(x: 0, y: -1), length: 0.03, halfWidth: 0.008)
        let hole = Array(ShapeBuilders.circle(vertexCount: 90, radius: 0.05).reversed())
        return OutlineInput(outer: pts, holes: [hole], nozzle: NozzleHint(base: tip, direction: Vector2(x: 0, y: -1)))
    }

    func edgeCoverage(_ plan: RegionPlan) -> Int {
        let (regions, _) = MeshInstantiation.makeRegions(chambers: plan.chambers, throats: plan.throats,
                                                         nozzle: plan.nozzle, positions: plan.positions)
        _ = MeshInstantiation.buildEdgeTopology(positions: plan.positions, loops: plan.loops, regions: regions)
        return regions.reduce(0) { $0 + $1.edgeIDs.count }
    }

    // MARK: 划分

    @Test func testRoundPartition() throws {
        let plan = try Partitioner.partition(Self.roundInput())
        #expect(plan.positions.count == 96)
        #expect(plan.chambers.count == 1)
        #expect(plan.throats.count == 1)
        #expect(plan.throats[0].isNozzle)
        #expect(plan.nozzle.vertices == ([93, 94, 95, 0, 1, 2]))
        #expect(plan.nozzle.lips == ([95, 0]))
        #expect(plan.nozzle.knot == ([94, 1]))
        #expect(edgeCoverage(plan) == 96, "chamber edges + nozzle edges cover the ring")
        let a = PolygonMath.signedArea(of: plan.positions, indices: plan.chambers[0].vertexIDs)
        #expect(abs(a - (Double.pi * 0.1524 * 0.1524)) <= 0.004)
        // 唇顶点位于尖端附近、结在唇上方
        let lipMid = (plan.positions[95] + plan.positions[0]) * 0.5
        #expect(lipMid.y < (-0.17))
        #expect(plan.positions[94].y > plan.positions[95].y)
        #expect(plan.warnings.isEmpty, "\(plan.warnings)")
    }

    @Test func testDumbbellPartitionFindsNeck() throws {
        let plan = try Partitioner.partition(Self.dumbbellInput(), options: { var o = Partitioner.Options(); o.vertexCount = 128; return o }())
        #expect(plan.chambers.count == 2, "\(plan.warnings)")
        #expect(plan.throats.count == 2)
        let neck = try #require(plan.throats.first { !$0.isNozzle })
        #expect(neck.neighbors.count == 2)
        for side in neck.sideRanges { #expect((side.count - 1) >= 3, "each throat side needs at least 3 membrane edges") }
        #expect(edgeCoverage(plan) == 128)
        for ch in plan.chambers {
            #expect(ch.adjacentThroats.contains(neck.name))
            #expect(PolygonMath.signedArea(of: plan.positions, indices: ch.vertexIDs) > 0.015)
        }
        // 四个角点共享
        let shared = Set(neck.vertexIDs).intersection(Set(plan.chambers.flatMap { $0.vertexIDs }))
        #expect(shared.count == 4)
        // 气嘴只连右叶
        let nozzle = try #require(plan.throats.first { $0.isNozzle })
        #expect(nozzle.neighbors.count == 1)
    }

    @Test func testAnnulusSectors() throws {
        let plan = try Partitioner.partition(Self.annulusInput())
        #expect(plan.loops.count == 2)
        #expect(plan.loops[1].kind == .hole)
        #expect(plan.chambers.count == 6, "\(plan.warnings)")
        for ch in plan.chambers {
            #expect(ch.kind == .ringSector)
            #expect(ch.adjacentChambers.count == 2)
            #expect(PolygonMath.signedArea(of: plan.positions, indices: ch.vertexIDs) > 0)
        }
        #expect(edgeCoverage(plan) == (96 + 48), "outer and hole membranes are all owned by regions")
        let (regions, _) = MeshInstantiation.makeRegions(chambers: plan.chambers, throats: plan.throats,
                                                         nozzle: plan.nozzle, positions: plan.positions)
        #expect(regions.count >= 6, "ring sectors are directly partitioned")
    }

    // MARK: 三角化与均值坐标

    @Test func testTriangulationCoversPolygonAndMeanValueCoordinatesReproducePoints() throws {
        for input in [Self.roundInput(), Self.annulusInput()] {
            let plan = try Partitioner.partition(input)
            let mesh = try Triangulator.build(positions: plan.positions, loops: plan.loops)
            let all = plan.positions + mesh.interiorPoints
            var triArea = 0.0
            for t in mesh.triangles {
                let a = PolygonMath.signedArea([all[t[0]], all[t[1]], all[t[2]]])
                #expect(a > 0, "triangles are counter-clockwise")
                triArea += a
            }
            var material = PolygonMath.signedArea(of: plan.positions, indices: Array(0..<plan.loops[0].count))
            for lp in plan.loops.dropFirst() {
                material += PolygonMath.signedArea(of: plan.positions, indices: Array(lp.start..<(lp.start + lp.count)))  // 孔顺时针，为负
            }
            #expect(abs(triArea - material) <= material * 0.01, "triangles tile the material")
            // 每条边界边都在三角化中
            var edgeSet = Set<Int64>()
            for t in mesh.triangles {
                for (u, v) in [(t[0], t[1]), (t[1], t[2]), (t[2], t[0])] { edgeSet.insert(Int64(min(u, v)) << 32 | Int64(max(u, v))) }
            }
            for lp in plan.loops {
                for k in 0..<lp.count {
                    let u = lp.start + k, v = lp.start + (k + 1) % lp.count
                    #expect(edgeSet.contains(Int64(min(u, v)) << 32 | Int64(max(u, v))), "boundary edge \(u)-\(v) missing")
                }
            }
            #expect(mesh.interiorPoints.count > 20)
            for (k, w) in mesh.meanValueWeights.enumerated() {
                var sum = 0.0
                var p = Vector2.zero
                for (i, wi) in zip(w.indices, w.weights) { sum += wi; p += plan.positions[i] * wi }
                #expect(abs(sum - 1.0) <= 1e-9)
                #expect(p.distance(to: mesh.interiorPoints[k]) < (1e-6), "mean value coordinates reproduce interior point \(k)")
            }
            #expect(mesh.boundaryDistance.count == all.count)
            #expect(mesh.uv.count == all.count)
        }
    }
}
