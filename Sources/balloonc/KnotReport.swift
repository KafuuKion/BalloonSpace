import Foundation
import BalloonCore
import BalloonMeshKit

/// 结口小三角的量化（需求方 1.0.0 实机反馈「结口小三角仍不可见」）。
///
/// 只读：加载 `Resources/meshes/*.balloonmesh`，在同一套离屏口径下量三层几何，
/// 用来分辨「看不见」是几何本来就没有三角、还是渲染预平滑把它抹掉了。
///   (一) 资产标准帧（`keyframes.standard`）——`NozzleSynthesis` 合成的剖面经重采样之后的实际落点；
///   (二) 运行时标准态（`PhysicsWorld` 稳定 240 帧，出生即打结）——`projectKnot` 把两个结顶点撑开之后的位形；
///   (三) 渲染顶点（`BalloonRenderMesh` 细分级 2 + `smoothBoundary(passes:2, weight:0.35)`）——
///        分「跳过气嘴顶点」（产品现状）与「不跳过」两档，两者相减就是预平滑对小三角的削减量。
///
/// 产品尺度换算按决策183：`pointsPerMeter` 450，retina 2 倍，即 **900 px/m**。
enum KnotReport {
    /// 结口区的一组宽度（米）。
    struct Geo {
        var rootW = 0.0
        var knotW = 0.0
        var lipW = 0.0
        /// 根中点到唇中点的轴向距离。
        var length = 0.0
        /// 结中点在颈长上的位置（0 根、1 唇）。
        var knotAt = 0.0
        /// 主体宽（垂直于颈轴，不含气嘴顶点）。
        var bodyW = 0.0
        /// 主体高（沿颈轴，不含气嘴顶点）。
        var bodyH = 0.0
    }

    static let pxPerMeter = 900.0     // pointsPerMeter 450 × retina 2
    static let ptPerMeter = 450.0

    static func measure(_ p: [Vector2], asset: BalloonMeshAsset) -> Geo {
        var g = Geo()
        let ids = asset.nozzle.vertices
        guard ids.count == 6, asset.nozzle.knot.count == 2, asset.nozzle.lips.count == 2 else { return g }
        let rootA = ids[0], rootB = ids[5]
        let kA = asset.nozzle.knot[0], kB = asset.nozzle.knot[1]
        let lA = asset.nozzle.lips[0], lB = asset.nozzle.lips[1]
        g.rootW = p[rootA].distance(to: p[rootB])
        g.knotW = p[kA].distance(to: p[kB])
        g.lipW = p[lA].distance(to: p[lB])
        let rootMid = (p[rootA] + p[rootB]) * 0.5
        let lipMid = (p[lA] + p[lB]) * 0.5
        let knotMid = (p[kA] + p[kB]) * 0.5
        let axis = (lipMid - rootMid).normalized(or: Vector2(x: 0, y: -1))
        g.length = (lipMid - rootMid).length
        g.knotAt = g.length > 1e-9 ? (knotMid - rootMid).dot(axis) / g.length : 0
        let perp = Vector2(x: -axis.y, y: axis.x)
        let skip = Set(ids)
        var minU = Double.infinity, maxU = -Double.infinity, minV = Double.infinity, maxV = -Double.infinity
        for i in 0..<asset.vertexCount where !skip.contains(i) {
            let d = p[i] - rootMid
            let u = d.dot(perp), v = d.dot(axis)
            minU = min(minU, u); maxU = max(maxU, u)
            minV = min(minV, v); maxV = max(maxV, v)
        }
        g.bodyW = maxU - minU
        g.bodyH = maxV - minV
        return g
    }

    /// 结口区的对称顶点对宽度序列，从颈根往唇尖数。
    /// 六个气嘴顶点之外再各带 `extra` 个主体顶点：**主体那几个顶点不在 `skipping` 里**，
    /// 预平滑照样削它们，颈的腰身与折痕要连它们一起看才对。
    struct Waist {
        /// (标签, 宽度 m, 轴向位置 m)
        var pairs: [(String, Double, Double)] = []
        /// 腰（宽度最小的一对）之后最宽的一对，减去腰宽——这就是「小三角」的宽度差。
        var flare = 0.0
        var waistLabel = ""
        var flareLabel = ""
        /// 腰到最宽处的轴向距离（三角的高）。
        var height = 0.0
    }

    static func waist(_ p: [Vector2], asset: BalloonMeshAsset, extra: Int = 3) -> Waist {
        var w = Waist()
        // **外环顶点数**，不是 `asset.vertexCount`：donut 与 treble 的孔环接在外环后面，
        // 用总数去取「气嘴之外第 k 个主体顶点」会绕到孔上去（实测配对宽度 191 到 354 mm）。
        let n = asset.loops.first?.count ?? asset.vertexCount
        guard asset.nozzle.vertices.count == 6 else { return w }
        let rootA = n - 3, rootB = 2
        let rootMid = (p[rootA] + p[rootB]) * 0.5
        let lipMid = (p[n - 1] + p[0]) * 0.5
        let axis = (lipMid - rootMid).normalized(or: Vector2(x: 0, y: -1))
        // 从主体往唇尖：(n-3-extra, 2+extra) … (n-3, 2) … (n-1, 0)
        var pairs: [(Int, Int, String)] = []
        for k in stride(from: extra, through: 1, by: -1) {
            pairs.append(((n - 3 - k + n) % n, (2 + k) % n, "体-\(k)"))
        }
        pairs.append((n - 3, 2, "root"))
        pairs.append((n - 2, 1, "knot"))
        pairs.append((n - 1, 0, "lip"))
        // 主体侧的顶点对在 donut（有孔）与 treble（S 形笔画）上不是「颈的两侧」——
        // 它们绕到形状另一头去了，配对宽度会到 200 到 400 mm。超过颈根宽 2 倍就当它不是颈的一部分，丢掉。
        let rootWidth = p[n - 3].distance(to: p[2])
        for (a, b, name) in pairs {
            let width = p[a].distance(to: p[b])
            if name.hasPrefix("体") && width > rootWidth * 2 { w.pairs.append((name, .nan, .nan)); continue }
            let u = ((p[a] + p[b]) * 0.5 - rootMid).dot(axis)
            w.pairs.append((name, width, u))
        }
        // 腰：宽度最小的一对（从主体侧起算）；三角：腰之后最宽的一对
        // 「小三角」= 从颈往唇尖走时宽度的**最大一次回升**：先收窄（结口勒紧）再外张（翻出的唇边）。
        // 取所有 i<j 里 w[j]-w[i] 最大的一对，而不是「全局最小到其后最大」——
        // 最窄的一对常常就是最末端的唇，那样算出来恒为 0，看不出唇之前有没有腰。
        let valid = w.pairs.indices.filter { w.pairs[$0].1.isFinite }
        guard let first = valid.first else { return w }
        var wi = first, fi = first, best = -Double.infinity
        for a in valid {
            for b in valid where b > a {
                let rise = w.pairs[b].1 - w.pairs[a].1
                if rise > best { best = rise; wi = a; fi = b }
            }
        }
        w.waistLabel = w.pairs[wi].0
        w.flareLabel = w.pairs[fi].0
        w.flare = w.pairs[fi].1 - w.pairs[wi].1
        w.height = w.pairs[fi].2 - w.pairs[wi].2
        return w
    }

    /// 渲染顶点表（边界 + 内部 + Catmull-Rom 插入点）里，气嘴那一段的轮廓折线。
    /// 顺序：rootA → knotA → lipA → lipB → knotB → rootB，每条边之间插 `perEdge` 个插入点。
    static func nozzleOutline(mesh: BalloonRenderMesh, vertices: [BalloonMeshBuffers.Vertex],
                              asset: BalloonMeshAsset) -> [Vector2] {
        let n = asset.vertexCount
        let ids = asset.nozzle.vertices
        guard let loop = mesh.loops.first else { return [] }
        let perEdge = mesh.level == 0 ? 0 : (mesh.level == 1 ? 1 : 3)
        // 插入点按「环序逐边、每边 perEdge 个」生成，外环是第一个环，因此边 k 的插入点是 base + k*perEdge…
        let insertedBase = n + mesh.interiorCount
        var out: [Vector2] = []
        func pt(_ i: Int) -> Vector2 {
            Vector2(x: Double(vertices[i].position.x), y: Double(vertices[i].position.y))
        }
        for (s, v) in ids.enumerated() {
            out.append(pt(v))
            guard s + 1 < ids.count, perEdge > 0 else { continue }
            let k = (v - loop.start + loop.count) % loop.count   // 这条边在环里的序号
            for t in 0..<perEdge { out.append(pt(insertedBase + k * perEdge + t)) }
        }
        return out
    }

    /// `RenderMeshTests.testSmoothingReducesKinks` 的两条判据，原样复刻在这里。
    ///
    /// **为什么要在报告里重算一遍**：那条用例只跑 donut，而 donut 的结口参数是本轮逐档扫出来的；
    /// 「哪一档能过判据」必须在改资产之前就能看到，否则只能靠反复跑测试去试，
    /// 而且试出来的数字留不下证据。这里在放气帧、细分级 1 上算：
    ///   `turnBefore/turnAfter` = 边界折线的最大转角（弧度），判据是 after < before × 0.85；
    ///   `radiusRatio` = 平滑前后「排除气嘴顶点后的外接半径」之比，判据是 |r1/r0 - 1| ≤ 0.01。
    struct SmoothCheck {
        var turnBefore = 0.0
        var turnAfter = 0.0
        var radiusRatio = 1.0
    }

    static func smoothCheck(asset: BalloonMeshAsset) -> SmoothCheck {
        var out = SmoothCheck()
        let mesh = BalloonRenderMesh.build(asset: asset, level: 1)
        var vertices = frameVertices(asset: asset, positions: asset.keyframes.deflated)
        let r0 = radius(vertices, count: asset.vertexCount, excluding: Set(asset.nozzle.vertices))
        out.turnBefore = maxTurnAngle(vertices, mesh: mesh)
        mesh.smoothBoundary(&vertices, passes: 2, weight: 0.35)
        out.turnAfter = maxTurnAngle(vertices, mesh: mesh)
        let r1 = radius(vertices, count: asset.vertexCount, excluding: Set(asset.nozzle.vertices))
        out.radiusRatio = r0 > 0 ? r1 / r0 : 1
        return out
    }

    /// 与 `RenderMeshTests.make` 同构：边界点直接取帧，内部点按均值坐标权重插出来。
    private static func frameVertices(asset: BalloonMeshAsset, positions: [Vector2]) -> [BalloonMeshBuffers.Vertex] {
        var out: [BalloonMeshBuffers.Vertex] = []
        for i in 0..<asset.vertexCount {
            out.append(BalloonMeshBuffers.Vertex(position: SIMD2(Float(positions[i].x), Float(positions[i].y)),
                                                 uv: SIMD2(0, 0), lambda: 4.35, boundaryDistance: 0, regionShape: 0))
        }
        for w in asset.interior.meanValueWeights {
            var p = SIMD2<Float>(0, 0)
            for (idx, wt) in zip(w.indices, w.weights) {
                p += SIMD2(Float(positions[idx].x), Float(positions[idx].y)) * Float(wt)
            }
            out.append(BalloonMeshBuffers.Vertex(position: p, uv: SIMD2(0, 0), lambda: 4.35, boundaryDistance: 1, regionShape: 0))
        }
        return out
    }

    private static func maxTurnAngle(_ vertices: [BalloonMeshBuffers.Vertex], mesh: BalloonRenderMesh) -> Double {
        var worst = 0.0
        for loop in mesh.loops where loop.count >= 3 {
            for k in 0..<loop.count {
                let i = loop.start + k
                let p = loop.start + (k - 1 + loop.count) % loop.count
                let q = loop.start + (k + 1) % loop.count
                let a = vertices[i].position - vertices[p].position
                let b = vertices[q].position - vertices[i].position
                let la = Double((a.x * a.x + a.y * a.y).squareRoot()), lb = Double((b.x * b.x + b.y * b.y).squareRoot())
                if la < 1e-9 || lb < 1e-9 { continue }
                let cosTheta = Double(a.x * b.x + a.y * b.y) / (la * lb)
                worst = Swift.max(worst, acos(Swift.min(Swift.max(cosTheta, -1), 1)))
            }
        }
        return worst
    }

    private static func radius(_ vertices: [BalloonMeshBuffers.Vertex], count: Int, excluding: Set<Int>) -> Double {
        var c = SIMD2<Float>(0, 0)
        var n = 0
        for i in 0..<count where !excluding.contains(i) { c += vertices[i].position; n += 1 }
        guard n > 0 else { return 0 }
        c /= Float(n)
        var r = 0.0
        for i in 0..<count where !excluding.contains(i) {
            let d = vertices[i].position - c
            r = Swift.max(r, Double((d.x * d.x + d.y * d.y).squareRoot()))
        }
        return r
    }

    /// 轮廓折线在颈坐标系里的 (轴向, 横向) 采样，原点取根中点。
    static func profile(_ pts: [Vector2]) -> [(u: Double, v: Double)] {
        guard pts.count >= 2 else { return [] }
        let rootMid = (pts[0] + pts[pts.count - 1]) * 0.5
        let mid = pts.count / 2
        let lipMid = (pts[mid - 1] + pts[mid]) * 0.5
        let axis = (lipMid - rootMid).normalized(or: Vector2(x: 0, y: -1))
        let perp = Vector2(x: -axis.y, y: axis.x)
        return pts.map { p in
            let d = p - rootMid
            return (u: d.dot(axis), v: d.dot(perp))
        }
    }

    static func run(shapes: [String], meshDir: String) throws {
        let fm = FileManager.default
        var settings = PhysicsSettings()
        settings.skinLeakEnabled = false
        settings.nozzleLeakEnabled = false
        settings.overInflationRecoverySlider = 0
        settings.gravity = 0
        let obstacles = ObstacleSnapshot(timestamp: 0,
                                         displays: [DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 4, height: 4))],
                                         windows: [])
        let dt = 1.0 / 60.0

        print("# 结口小三角量化（\(ISO8601DateFormatter().string(from: Date()))）\n")
        print("- 产品尺度：`pointsPerMeter` 450，retina 2 倍 → 900 px/m（决策183）")
        print("- 层次：A 资产标准帧 / B 运行时标准态（240 帧，出生即打结）/ C 渲染顶点（细分 2，预平滑 2 遍 0.35，跳过气嘴）/ D 同 C 但不跳过气嘴\n")

        var wide = "| 形状 | 层 | 根宽 mm | 结宽 mm | 唇宽 mm | 结/根 % | 唇/根 % | 颈长 mm | 结口位置 | 唇-结 mm | 唇-结 px | 主体宽 mm | 主体宽 pt |\n|---|---|---|---|---|---|---|---|---|---|---|---|---|\n"
        var waistTable = "\n对称顶点对宽度（mm，从主体往唇尖；体-k 是气嘴之外第 k 个主体顶点，**不在跳过集合里**）\n\n| 形状 | 层 | 体-3 | 体-2 | 体-1 | root | knot | lip | 腰→最宽 | 三角宽度差 mm | 三角宽度差 px | 三角高 mm |\n|---|---|---|---|---|---|---|---|---|---|---|---|\n"
        var moveTable = "\n| 形状 | 顶点 | 跳过气嘴时位移 mm / px | 不跳过时位移 mm / px |\n|---|---|---|---|\n"
        var smoothTable = "\n预平滑判据（放气帧、细分级 1，与 `RenderMeshTests.testSmoothingReducesKinks` 同一套算法）\n\n| 形状 | 平滑前最大转角 rad | 平滑后 rad | 后/前（判据 < 0.85） | r1/r0（判据 1±0.01） |\n|---|---|---|---|---|\n"
        var profiles = ""
        var structure = "\n| 形状 | 顶点 | 环 | 腔 | 喉道 | 各腔顶点数 | 内部顶点 | 三角形 | 放气态长短轴比 |\n|---|---|---|---|---|---|---|---|---|\n"

        for shape in shapes {
            let url = URL(fileURLWithPath: "\(meshDir)/\(shape).balloonmesh")
            guard let data = fm.contents(atPath: url.path), let asset = try? BalloonMeshAsset.load(data),
                  let bshape = BalloonShape(rawValue: shape) else {
                print("缺资产 \(shape)"); continue
            }
            // 放气态长短轴比（决策193 的 round 椭圆化指标）：腔顶点在颈坐标系里的包围盒长/短
            var axisRatio = 0.0
            if let ch = asset.chambers.first {
                let d = asset.keyframes.deflated
                let ids0 = asset.nozzle.vertices
                let axis0 = ((d[ids0[2]] + d[ids0[3]]) * 0.5 - (d[ids0[0]] + d[ids0[5]]) * 0.5)
                    .normalized(or: Vector2(x: 0, y: -1))
                let perp0 = Vector2(x: -axis0.y, y: axis0.x)
                var lo = Vector2(x: .infinity, y: .infinity), hi = Vector2(x: -.infinity, y: -.infinity)
                for v in ch.vertexIDs {
                    let u = d[v].dot(perp0), w2 = d[v].dot(axis0)
                    lo = Vector2(x: Swift.min(lo.x, u), y: Swift.min(lo.y, w2))
                    hi = Vector2(x: Swift.max(hi.x, u), y: Swift.max(hi.y, w2))
                }
                let a = hi.x - lo.x, b = hi.y - lo.y
                axisRatio = Swift.max(a, b) / Swift.max(Swift.min(a, b), 1e-9)
            }
            // 分区指纹：决策193 的 rabbit-cookie 门槛就是靠「腔顶点数」看出来的
            structure += String(format: "| %@ | %d | %d | %d | %d | %@ | %d | %d | %.3f |\n", shape,
                                asset.vertexCount, asset.loops.count, asset.chambers.count,
                                asset.throats.count - 1, asset.chambers.map { "\($0.vertexIDs.count)" }.joined(separator: "/"),
                                asset.interior.interiorPoints.count, asset.interior.triangles.count, axisRatio)
            // A 资产标准帧
            let gA = measure(asset.keyframes.standard, asset: asset)

            // B 运行时标准态
            let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 7))
            var snap = try world.step(realElapsed: dt, obstacles: obstacles,
                                  commands: [.registerMesh(asset), .addBalloon(shape: bshape, color: .ice, count: 1)])
            for _ in 0..<240 { snap = try world.step(realElapsed: dt, obstacles: obstacles, commands: []) }
            guard let b = snap.balloons.first else { print("没出生 \(shape)"); continue }
            let runtime = b.vertices.map { Vector2(x: Double($0.x), y: Double($0.y)) }
            let gB = measure(runtime, asset: asset)

            // C / D 渲染顶点
            let mesh = BalloonRenderMesh.build(asset: asset, level: 2)
            let buffers = BalloonMeshBuffers.build(snapshot: b, asset: asset, windows: [], indices: [])
            // 与 `BalloonRenderer` 同序：先平滑边界，再追加 Catmull-Rom 插入点
            var vSkip = buffers.vertices
            mesh.smoothBoundary(&vSkip, passes: 2, weight: 0.35, skipping: Set(asset.nozzle.vertices))
            mesh.appendInserted(to: &vSkip)
            var vAll = buffers.vertices
            mesh.smoothBoundary(&vAll, passes: 2, weight: 0.35)
            mesh.appendInserted(to: &vAll)
            func positions(_ v: [BalloonMeshBuffers.Vertex]) -> [Vector2] {
                (0..<asset.vertexCount).map { Vector2(x: Double(v[$0].position.x), y: Double(v[$0].position.y)) }
            }
            let gC = measure(positions(vSkip), asset: asset)
            let gD = measure(positions(vAll), asset: asset)

            let wA = waist(asset.keyframes.standard, asset: asset)
            let wB = waist(runtime, asset: asset)
            let wC = waist(positions(vSkip), asset: asset)
            let wD = waist(positions(vAll), asset: asset)
            func waistRow(_ tag: String, _ w: Waist) {
                var cells = ""
                for e in w.pairs { cells += String(format: " %.2f |", e.1 * 1000) }
                waistTable += String(format: "| %@ | %@ |%@ %@→%@ | %+.2f | %+.2f | %.2f |\n",
                                     shape, tag, cells, w.waistLabel, w.flareLabel,
                                     w.flare * 1000, w.flare * pxPerMeter, w.height * 1000)
            }
            waistRow("A 资产", wA); waistRow("B 运行", wB)
            waistRow("C 渲染(跳过)", wC); waistRow("D 渲染(不跳)", wD)

            func row(_ tag: String, _ g: Geo) {
                wide += String(format: "| %@ | %@ | %.2f | %.2f | %.2f | %.1f | %.1f | %.2f | %.2f | %+.2f | %+.2f | %.1f | %.0f |\n",
                               shape, tag, g.rootW * 1000, g.knotW * 1000, g.lipW * 1000,
                               g.rootW > 0 ? g.knotW / g.rootW * 100 : 0,
                               g.rootW > 0 ? g.lipW / g.rootW * 100 : 0,
                               g.length * 1000, g.knotAt,
                               (g.lipW - g.knotW) * 1000, (g.lipW - g.knotW) * pxPerMeter,
                               g.bodyW * 1000, g.bodyW * ptPerMeter)
            }
            row("A 资产", gA); row("B 运行", gB); row("C 渲染(跳过)", gC); row("D 渲染(不跳)", gD)

            // 预平滑判据（与 RenderMeshTests 同一套算法，见 smoothCheck 的注释）
            let sc = smoothCheck(asset: asset)
            smoothTable += String(format: "| %@ | %.3f | %.3f | %.3f | %.5f |\n", shape,
                                  sc.turnBefore, sc.turnAfter,
                                  sc.turnBefore > 0 ? sc.turnAfter / sc.turnBefore : 0, sc.radiusRatio)

            // 六个气嘴顶点的平滑位移
            let base = positions(buffers.vertices)
            let pc = positions(vSkip), pd = positions(vAll)
            let names = ["rootA", "knotA", "lipA", "lipB", "knotB", "rootB"]
            for (k, v) in asset.nozzle.vertices.enumerated() {
                let dc = base[v].distance(to: pc[v]), dd = base[v].distance(to: pd[v])
                moveTable += String(format: "| %@ | %@ | %.3f / %.2f | %.3f / %.2f |\n", shape, names[k],
                                    dc * 1000, dc * pxPerMeter, dd * 1000, dd * pxPerMeter)
            }

            // 渲染轮廓在气嘴那一段的剖面（含 Catmull-Rom 插入点）
            let outC = profile(nozzleOutline(mesh: mesh, vertices: vSkip, asset: asset))
            let outD = profile(nozzleOutline(mesh: mesh, vertices: vAll, asset: asset))
            profiles += "\n### \(shape) 渲染轮廓剖面（轴向 mm, 横向 mm；细分 2）\n\n| # | C 跳过 u | C 跳过 v | D 不跳 u | D 不跳 v |\n|---|---|---|---|---|\n"
            for i in 0..<min(outC.count, outD.count) {
                profiles += String(format: "| %d | %.2f | %+.2f | %.2f | %+.2f |\n", i,
                                   outC[i].u * 1000, outC[i].v * 1000, outD[i].u * 1000, outD[i].v * 1000)
            }
            // 最大外张：结口轴向之外，轮廓横向绝对值的最大值 ×2，与结口宽度之差
            func flare(_ prof: [(u: Double, v: Double)], knotAt: Double, length: Double) -> (Double, Double) {
                let uKnot = knotAt * length
                var wKnot = 0.0, wMax = 0.0
                for s in prof where s.u >= uKnot - 1e-9 { wMax = max(wMax, abs(s.v) * 2) }
                // 结口宽度取剖面里最接近结口轴向的两点
                var best = Double.infinity
                for s in prof where abs(s.u - uKnot) < best { best = abs(s.u - uKnot); wKnot = abs(s.v) * 2 }
                return (wKnot, wMax)
            }
            let fC = flare(outC, knotAt: gC.knotAt, length: gC.length)
            let fD = flare(outD, knotAt: gD.knotAt, length: gD.length)
            profiles += String(format: "\n最大外张（结口之外轮廓最宽处 - 结口处宽）：C 跳过 %.2f mm（%.2f px），D 不跳 %.2f mm（%.2f px）\n",
                               (fC.1 - fC.0) * 1000, (fC.1 - fC.0) * pxPerMeter,
                               (fD.1 - fD.0) * 1000, (fD.1 - fD.0) * pxPerMeter)
        }
        print(structure)
        print(wide)
        print(waistTable)
        print(smoothTable)
        print(moveTable)
        print(profiles)
    }
}
