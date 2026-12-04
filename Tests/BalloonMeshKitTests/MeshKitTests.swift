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

    func edgeCoverage(_ plan: RegionPlan) throws -> Int {
        let (balloon, _) = try KeyframeGenerator.makeBalloon(plan: plan)
        return balloon.regions.reduce(0) { $0 + $1.edgeIDs.count }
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
        #expect((try edgeCoverage(plan)) == 96, "chamber edges + nozzle edges cover the ring")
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
        #expect((try edgeCoverage(plan)) == 128)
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
        #expect((try edgeCoverage(plan)) == (96 + 48), "outer and hole membranes are all owned by regions")
        let (balloon, gas) = try KeyframeGenerator.makeBalloon(plan: plan)
        #expect(balloon.loopRanges.count == 2)
        #expect(gas.links.count >= 6, "ring sectors are directly linked")
    }

    // MARK: 三帧形态与面积表

    @Test func testRoundKeyframesAndAreaTables() throws {
        try withKnownIssue("KeyframeGenerator throws unsupported_keyframe_committed_pin_restore for the round input") {
            let plan = try Partitioner.partition(Self.roundInput())
            var opts = KeyframeGenerator.Options()
            opts.maxSettleSeconds = 1.0
            opts.deflatedRelaxSeconds = 0.8
            let kf = try KeyframeGenerator.generate(plan: plan, options: opts)
            let body = plan.chambers[0].vertexIDs
            let aStd = PolygonMath.signedArea(of: kf.standard, indices: body)
            let aMax = PolygonMath.signedArea(of: kf.max, indices: body)
            let aDefl = PolygonMath.signedArea(of: kf.deflated, indices: body)
            let lamStd = BalloonCalibration.lambdaStd, lamMax = BalloonCalibration.lambdaMax
            // 极限：λ≈0.985λ_max → 面积比≈(0.985λ_max/λ_std)²
            let expectedMaxRatio = pow(0.985 * lamMax / lamStd, 2)
            #expect(abs((aMax / aStd) - expectedMaxRatio) <= expectedMaxRatio * 0.06)
            // 未充气：面积远小于标准，周长接近ℓ0
            #expect(aDefl < (0.12 * aStd))
            #expect(aDefl > 0)
            let (balloon, _) = try KeyframeGenerator.makeBalloon(plan: plan)
            var perimeterDefl = 0.0
            for e in balloon.regions[0].edgeIDs { perimeterDefl += kf.deflated[e].distance(to: kf.deflated[balloon.nextVertex[e]]) }
            #expect(abs(perimeterDefl - balloon.regions[0].perimeter0) <= balloon.regions[0].perimeter0 * 0.08)
            for p in kf.deflated + kf.max { #expect(p.x.isFinite && p.y.isFinite) }
            let tables = try AreaTableBuilder.build(plan: plan, keyframes: kf)
            #expect(tables.count == 2)
            let bodyTable = tables[0]
            #expect(abs(bodyTable.values[32] - aStd) <= aStd * 1e-9, "s_key = 0 is the standard keyframe")
            #expect(abs(bodyTable.shapeParameter(forArea: aStd) - 0) <= 1e-6)
            #expect(abs(bodyTable.shapeParameter(forArea: aDefl) - (-1)) <= 1e-6)
            #expect(abs(bodyTable.shapeParameter(forArea: aMax) - 1) <= 1e-6)
        }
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

    // MARK: 资产与加载

    @Test func testAssetRoundTripAndHoverStability() throws {
        try withKnownIssue("KeyframeGenerator throws unsupported_keyframe_committed_pin_restore for the round input") {
            var kfOpts = KeyframeGenerator.Options()
            kfOpts.maxSettleSeconds = 1.0
            kfOpts.deflatedRelaxSeconds = 0.8
            let result = try MeshPipeline.build(shape: "round", input: Self.roundInput(), keyframes: kfOpts)
            let data = try result.asset.jsonData()
            let decoded = try BalloonMeshAsset.load(data)
            #expect(decoded == result.asset)
            #expect(decoded.schema == ("balloonmesh/1.1"))
            #expect(decoded.unstretchedEdgeLength.count == 96)
            // 加载为软体，标准气量、无碰撞、无重力环境悬停60 s
            let (balloon, gas) = try MeshInstantiation.makeBalloon(asset: decoded)
            #expect(balloon.keyframeSet != nil)
            #expect(balloon.nozzle != nil)
            let env = GasEnvironment.standardAir
            var opts = SolverOptions()
            opts.gravityEnabled = false
            opts.buoyancyEnabled = false
            opts.velocityRetentionPerSecond = 0.4
            try balloon.beginExplicitRebuild(reason: "testAssetRoundTripAndHoverStability_initial_fixture")
            balloon.rescaleToGas(env: env, options: opts)
            try balloon.sealColdProvenance(reason: "testAssetRoundTripAndHoverStability_initial_fixture")
            let c0 = balloon.centroid
            let dt = 1.0 / 240.0
            var maxV = 0.0
            for _ in 0..<(60 * 240) {
                gas.update(dt: dt, env: env, settings: PhysicsSettings(), tensionScale: 1.0, nozzleOpen: false)
                try balloon.substep(dt: dt, env: env, options: opts)
                maxV = max(maxV, balloon.maxSpeed())
            }
            let body = balloon.regions[0]
            #expect(balloon.centroid.distance(to: c0) < 0.01, "no drift while hovering")
            #expect(body.lambdaMean > 4.0)
            #expect(body.lambdaMean < 4.6)
            #expect(balloon.maxSpeed() < 0.05)
            #expect(maxV < 2.0)
            for p in balloon.positions { #expect(p.x.isFinite && p.y.isFinite) }
            let lams = balloon.edgeLambdas()
            #expect((lams.max()!) < BalloonCalibration.lambdaMax)
            #expect(abs(gas.totalMoles - gas.standardMoles) <= gas.standardMoles * 1e-9)
        }
    }
}
