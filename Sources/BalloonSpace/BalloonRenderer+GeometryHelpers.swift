import AppKit
import Metal
import QuartzCore
import simd
import BalloonCore

/// Metal渲染管线（P3外围）：消费`BalloonMeshBuffers`与`BalloonRenderMesh`，把每显示器每层的气球画进对应的`CAMetalLayer`。
///
/// 口径（算法设计5.10、开发指引第6节）：顶点位置是米制世界坐标，在顶点着色器里按相机换算到NDC；
/// 逐顶点透明度由拉伸比给出（球皮厚度t = t0/λ²，越薄越透），边缘再压暗一档做出体积感；

extension BalloonRenderer {
    static let emptyLightSlots: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>,
                                 SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>) =
        (.zero, .zero, .zero, .zero, .zero, .zero, .zero, .zero)

    /// 一只气球看到的光源：最近的若干只其他气球，加上额外光源，按距离取前`maxLightsPerBalloon`个。
    /// 光源强度按对方的等效半径给出：大球照得更亮。
    func lights(for balloon: BalloonSnapshot, among others: [BalloonSnapshot], sourceRadii: [Float]? = nil)
        -> [(position: SIMD2<Float>, radius: Float, intensity: Float, color: SIMD3<Float>)] {
        guard lightingGain > 0, maxLightsPerBalloon > 0 else { return [] }
        var candidates: [(distance: Float, value: (position: SIMD2<Float>, radius: Float, intensity: Float, color: SIMD3<Float>))] = []
        for (index, other) in (interBalloonLightingEnabled ? others : []).enumerated() where other.id != balloon.id {
            // Body centres, not vertex means: a densely sampled neck pulls the vertex mean to the knot.
            let d = simd_distance(other.areaCentroid, balloon.areaCentroid)
            let radius = sourceRadii?[index] ?? BalloonRenderer.equivalentRadius(other)
            // 超过三倍半径基本看不出来，先剔掉，省得排序整张表
            if d > radius * 4 { continue }
            candidates.append((d, (other.areaCentroid, radius,
                                   Float(1.0), SIMD3(Float(other.color.red), Float(other.color.green), Float(other.color.blue)))))
        }
        for light in extraLights {
            let p = SIMD2(Float(light.position.x), Float(light.position.y))
            candidates.append((simd_distance(p, balloon.areaCentroid),
                               (p, Float(light.radius), Float(light.intensity), light.color)))
        }
        candidates.sort { $0.distance < $1.distance }
        return candidates.prefix(Swift.min(maxLightsPerBalloon, 8)).map { $0.value }
    }

    // MARK: 窗口光斑（需求4.2.3.3「窗口光照」，需求方1.0.0实机第11条「矩形块」）

    /// 光斑沿长轴与进深各切几刀。淡出曲线是四次的，顶点间线性插值的误差按格数平方下降；
    /// 16×10这一档实测（`LightingTests.testRenderedGlowHasNoHardEdge`）：峰值alpha 0.20 时，
    /// 窗口内相邻像素的最大alpha跳变是 0.00784 = **2/255**，也就是已经压到8位量化本身的量级，
    /// 再加密网格只会多画三角形、不会更平滑。
    static let spotColumns = 16
    static let spotRows = 10

    /// 光斑的衰减曲线：`s`是归一化距离（0心、1缘）。
    /// `(1 - s²)²`在`s = 1`处**值与一阶导都是0**，所以斑的外缘没有可见的收边——
    /// 这正是改前那块矩形缺的东西（它在四条边上直接从满不透明度掉到0）。
    static func spotFalloff(_ s: Double) -> Double {
        let x = Swift.max(0.0, 1.0 - Swift.min(s, 1.0) * Swift.min(s, 1.0))
        return x * x
    }

    /// 顶点着色器读的是`centerness = pow(boundaryDistance, 0.45)`，而我们要的是`alpha ∝ f`，
    /// 所以往`boundaryDistance`里写的是`f`的`1/0.45`次幂。这一行是整个修法的转译点。
    static func spotBoundaryDistance(fade: Double) -> Float {
        Float(pow(Swift.max(fade, 0.0), 1.0 / 0.45))
    }

    /// 向窗口外铺出的比例（相对`depth`，第三十批第14条「光照没有投在窗口边缘而是内部」的修法）：
    /// 改前`spotMesh`只往`+normal`方向铺（`v ∈ [0, depth]`），峰值虽然写在`v = 0`（入射点），
    /// 但那其实是斑的**起点**：整块可见面积100%落在窗口内部，从窗口外（气球那一侧）看不到任何
    /// 过渡，读出来像凭空出现在窗口内部一整块，而不是「光落在边缘」。这个常数让`v`跨过0向两侧铺，
    /// 边线本身仍是峰值所在、两侧各自归一化衰减，视觉上才读作「贴在边缘」。
    /// `WindowEdgeLighting.glows`返回的`halfWidth`字段含义没变（纯朝内的深度），这个比例只在
    /// 渲染时于本函数内部生效，不影响`glows`的返回值形状，`LayerManager`与
    /// `testGlowSpotIsFullyContainedInTheWindow`都不用跟着改。
    /// 数字来自离屏对照，`data/investigations/window-lighting-visibility/README.md`有取值过程。
    static let spotOutwardFraction = 0.5

    /// 铺一块光斑：长轴沿`tangent`、以窗口边（`center`）为心，向窗口内铺`depth`、向窗口外铺`outward`
    /// （默认0，纯朝内，与改前调用方式和既有测试`testSpotMeshPeaksAtTheIncidentEdgeAndFadesToZero`
    /// 逐位相同）。局部坐标`(u, v)`，`u ∈ [-halfLength, halfLength]`、`v ∈ [-outward, depth]`；
    /// 淡出按椭圆归一化的半径`sqrt((u/halfLength)² + (v/depth或outward)²)`算，`v`的两侧各自除以
    /// 自己那一侧的跨度归一化，于是斑仍然是圆的（不是菱形），且边线`v = 0`两侧对称过渡。
    static func spotMesh(center: Vector2, tangent: Vector2, normal: Vector2,
                         halfLength: Double, depth: Double, outward: Double = 0) -> [BalloonMeshBuffers.Vertex] {
        guard halfLength > 0, depth > 0 || outward > 0 else { return [] }
        let cols = BalloonRenderer.spotColumns, rows = BalloonRenderer.spotRows
        var grid: [BalloonMeshBuffers.Vertex] = []
        grid.reserveCapacity((cols + 1) * (rows + 1))
        for ci in 0...cols {
            let u = (Double(ci) / Double(cols) * 2.0 - 1.0) * halfLength
            for ri in 0...rows {
                // t从0到1；outward=0时v = t×depth，与改前完全一致
                let t = Double(ri) / Double(rows)
                let v = -outward + t * (depth + outward)
                let p = center + tangent * u + normal * v
                let vNorm = v >= 0 ? (depth > 1e-9 ? v / depth : 0) : (outward > 1e-9 ? v / outward : 0)
                let s = ((u / halfLength) * (u / halfLength) + vNorm * vNorm).squareRoot()
                grid.append(BalloonMeshBuffers.Vertex(position: SIMD2(Float(p.x), Float(p.y)),
                                                      uv: .zero, lambda: 1,
                                                      boundaryDistance: spotBoundaryDistance(fade: spotFalloff(s)),
                                                      regionShape: 0))
            }
        }
        var out: [BalloonMeshBuffers.Vertex] = []
        out.reserveCapacity(cols * rows * 6)
        for ci in 0..<cols {
            for ri in 0..<rows {
                let i00 = ci * (rows + 1) + ri, i01 = ci * (rows + 1) + ri + 1
                let i10 = (ci + 1) * (rows + 1) + ri, i11 = (ci + 1) * (rows + 1) + ri + 1
                out.append(contentsOf: [grid[i00], grid[i10], grid[i11], grid[i00], grid[i11], grid[i01]])
            }
        }
        return out
    }

    /// 拐角处理方案（1.1.0需求方实机反馈第7条：描边在拐角与尖角处甩出长刺、右下角甚至变成星形，
    /// 需要平滑；见`data/investigations/outline-and-silhouette-aliasing/README.md`）。
    /// 旧行为只有`miterCapped3x`一种：miter伸长量`1/cosHalf`封顶3倍带宽，锐角处这个封顶点仍会
    /// 沿角平分线冲出去一截，多个连续锐角叠加就是实机看到的「刺」与「星」。
    /// 三个候选连同旧行为一起留在这里，`cornerJoinStyle`选择生效的一种，改这个静态量就能复现
    /// 调查里的每一张对照图，不需要重新编译出四份二进制。
    enum CornerJoinStyle {
        /// 旧行为（决策148/150）：miter伸长上限3倍带宽。留作基线对照，不作为候选。
        case miterCapped3x
        /// 候选一：把上限降到1.5倍带宽，其余不变。
        case miterCapped1_5x
        /// 候选二（默认，1.1.0采用）：miter伸长量超过`roundJoinTriggerScale`时改铺圆角扇形，
        /// 扇形上每个点都精确落在半径处（不伸长），角度越尖分越多段，不会有单点甩出去的情况。
        case roundJoin
        /// 候选三：铺带前先对轮廓折线做`chaikinPreSmoothIterations`轮Chaikin角切细分，
        /// 磨掉尖角本身，再按`miterCapped3x`铺带（细分后残留的角已经很钝，旧上限足够）。
        case chaikinPreSmooth
    }
    /// 默认选`roundJoin`：三个候选的离屏对照与「顶点偏移/半带宽」数字见
    /// `data/investigations/outline-and-silhouette-aliasing/README.md`。
    static var cornerJoinStyle: CornerJoinStyle = .roundJoin
    /// miter伸长量超过这个倍数时，`roundJoin`改用圆角扇形；`miterCapped1_5x`直接拿它当封顶。
    /// 90度直角的miter伸长量是√2≈1.414，取1.5能让`SelectionOutlineTests`里那类直角矩形维持
    /// 逐位不变的旧行为（低于门限，仍走单点miter），只有更尖的角会被圆角化。
    static var roundJoinTriggerScale: Double = 1.5
    /// 圆角扇形每个尖角切成的三角形数（不含前后共用的边）。越大越圆滑，默认3段够用肉眼分辨不出棱。
    static var cornerJoinRoundSegments: Int = 3
    /// `chaikinPreSmooth`候选的细分轮数：每轮把每条边替换成1/4、3/4两个新点。
    static var chaikinPreSmoothIterations: Int = 1

    /// Chaikin角切细分（闭合折线）：新顶点`0.75a+0.25b`、`0.25a+0.75b`替代原来的`a`，
    /// 尖角被切成两个更钝的角，顶点数每轮翻倍。只用于`chaikinPreSmooth`候选。
    static func chaikinClosed(_ pts: [Vector2], iterations: Int) -> [Vector2] {
        var cur = pts
        for _ in 0..<Swift.max(0, iterations) {
            guard cur.count >= 3 else { break }
            var next: [Vector2] = []
            next.reserveCapacity(cur.count * 2)
            for k in 0..<cur.count {
                let a = cur[k], b = cur[(k + 1) % cur.count]
                next.append(a * 0.75 + b * 0.25)
                next.append(a * 0.25 + b * 0.75)
            }
            cur = next
        }
        return cur
    }

    /// 一个拐角在给定`style`下的偏移方向序列：多数情形只有一个方向（miter平分线，
    /// 配一个伸长倍数`scale`）；`roundJoin`在超过门限时返回`cornerJoinRoundSegments+1`个方向，
    /// 从`nPrev`到`nNext`按夹角均分，每个方向的`scale`恒为1（点精确落在半径处，不会甩刺）。
    /// `nPrev`／`nNext`是拐角前后两条边的材料侧单位法向；调用方把返回的`dir*scale`乘上
    /// 目标半径（`from`或`from+width`，`selectionBand`）或`halfWidth`（`polylineBand`）再用。
    static func cornerOffsets(nPrev: Vector2, nNext: Vector2,
                              style: CornerJoinStyle) -> [(dir: Vector2, scale: Double)] {
        var m = nPrev + nNext
        let mLen = m.length
        if mLen < 1e-9 { m = nNext } else { m = m * (1.0 / mLen) }
        let cosHalf = m.dot(nNext)
        let rawScale = cosHalf > 1e-3 ? 1.0 / cosHalf : Double.infinity
        switch style {
        case .miterCapped3x, .chaikinPreSmooth:
            return [(m, Swift.min(rawScale, 3.0))]
        case .miterCapped1_5x:
            return [(m, Swift.min(rawScale, roundJoinTriggerScale))]
        case .roundJoin:
            if rawScale <= roundJoinTriggerScale { return [(m, rawScale)] }
            let angPrev = atan2(nPrev.y, nPrev.x)
            let angNext0 = atan2(nNext.y, nNext.x)
            var delta = angNext0 - angPrev
            while delta > .pi { delta -= 2 * .pi }
            while delta < -.pi { delta += 2 * .pi }
            let steps = Swift.max(cornerJoinRoundSegments, 1)
            return (0...steps).map { i in
                let t = Double(i) / Double(steps)
                let ang = angPrev + delta * t
                return (Vector2(x: cos(ang), y: sin(ang)), 1.0)
            }
        }
    }

    /// 沿一条**开口折线**铺一条居中的带子（两侧各`halfWidth`），拐角处理按`cornerJoinStyle`（决策150、
    /// 1.1.0反馈第7条）。每个顶点的`uv.x`写沿弧长的归一化参数，着色器据此在两端颜色之间混合。
    /// 与`selectionBand`的区别：那条是单侧带、闭合环；这条居中、不闭合，两端点直接用相邻段法向、不参与圆角。
    static func polylineBand(_ pts: [Vector2], halfWidth: Double) -> [BalloonMeshBuffers.Vertex] {
        guard pts.count >= 2, halfWidth > 0 else { return [] }
        let style = cornerJoinStyle
        let n = pts.count
        var normal = [Vector2](repeating: .zero, count: n - 1)
        var arc = [Double](repeating: 0, count: n)
        for k in 0..<(n - 1) {
            let d = pts[k + 1] - pts[k]
            let len = d.length
            normal[k] = len < 1e-12 ? .zero : Vector2(x: -d.y / len, y: d.x / len)
            arc[k + 1] = arc[k] + len
        }
        let total = arc[n - 1]
        guard total > 1e-12 else { return [] }
        // 每个顶点的偏移方向列表：端点固定用相邻段法向（scale=1，单方向）；
        // 内部顶点按`style`可能是一个miter方向，也可能是圆角扇形的多个方向。
        var offsets: [[(dir: Vector2, scale: Double)]] = []
        offsets.reserveCapacity(n)
        offsets.append([(normal[0], 1.0)])
        for k in 1..<(n - 1) {
            offsets.append(cornerOffsets(nPrev: normal[k - 1], nNext: normal[k], style: style))
        }
        offsets.append([(normal[n - 2], 1.0)])
        var out: [BalloonMeshBuffers.Vertex] = []
        out.reserveCapacity((n - 1) * 6)
        func vertex(_ p: Vector2, _ t: Double) -> BalloonMeshBuffers.Vertex {
            BalloonMeshBuffers.Vertex(position: SIMD2(Float(p.x), Float(p.y)),
                                      uv: SIMD2(Float(t), 0), lambda: 1, boundaryDistance: 1, regionShape: 0)
        }
        func offsetVector(_ o: (dir: Vector2, scale: Double)) -> Vector2 { o.dir * (halfWidth * o.scale) }
        for k in 0..<(n - 1) {
            let t0 = arc[k] / total, t1 = arc[k + 1] / total
            let oK = offsets[k].last!, oJ = offsets[k + 1].first!
            let aOff = offsetVector(oK), bOff = offsetVector(oJ)
            let a0 = pts[k] - aOff, a1 = pts[k] + aOff
            let b0 = pts[k + 1] - bOff, b1 = pts[k + 1] + bOff
            out.append(contentsOf: [vertex(a0, t0), vertex(a1, t0), vertex(b0, t1),
                                    vertex(b0, t1), vertex(a1, t0), vertex(b1, t1)])
        }
        // 圆角扇形：只有内部顶点触发`roundJoin`时列表才会有超过一个方向，逐段铺极小的三角形
        // 填补miter留下的缺口（两侧各铺一份，因为居中带子两侧都要防甩刺）。
        for k in 1..<(n - 1) where offsets[k].count > 1 {
            let list = offsets[k]
            let t = arc[k] / total
            for i in 0..<(list.count - 1) {
                let d0 = offsetVector(list[i]), d1 = offsetVector(list[i + 1])
                out.append(contentsOf: [vertex(pts[k], t), vertex(pts[k] + d0, t), vertex(pts[k] + d1, t)])
                out.append(contentsOf: [vertex(pts[k], t), vertex(pts[k] - d1, t), vertex(pts[k] - d0, t)])
            }
        }
        return out
    }

    /// 选中描边（决策148、160）：内层白色的最终不透明度、外层（气球本色）的最终不透明度。
    /// 描边用全1材质，所以这两个数就是着色器算出来的alpha，不需要再除材质倍率。
    static var selectionInnerAlpha = 0.80
    static var selectionOuterAlpha = 0.80
    /// 外发光靠气球那一侧的不透明度（向外线性淡出到0）。
    static var selectionGlowAlpha = 0.65
    /// 内层白带相对等效半径的比例。决策148把它从单层0.028降到两层各0.018，
    /// 需求方2026-09-17实机验收后要求「白色描边还是需要宽一些」，于是内层单独加宽（决策160）。
    static var selectionInnerBandFraction = 0.032
    /// 外层本色实带的比例（决策148的值，未动）。
    static var selectionOuterBandFraction = 0.018
    /// 外发光的宽度比例：从**外层实带之外**再往外铺这么宽，一路淡出到全透明。
    static var selectionGlowFraction = 0.075

    /// 兼容旧名：单层带宽比例（= 外层实带）。
    static var selectionBandFraction: Double {
        get { selectionOuterBandFraction }
        set { selectionOuterBandFraction = newValue }
    }

    /// 单层带宽（米）。下限**逐层各自生效**，免得小气球上各层一起塌到下限、看不出层次。
    static func selectionBandWidth(_ b: BalloonSnapshot, fraction: Double, minimum: Double) -> Double {
        Swift.max(Double(BalloonRenderer.equivalentRadius(b)) * fraction, minimum)
    }

    /// 旧签名：取外层实带的宽度。
    static func selectionBandWidth(_ b: BalloonSnapshot, minimum: Double) -> Double {
        selectionBandWidth(b, fraction: selectionOuterBandFraction, minimum: minimum)
    }

    /// 沿气球的每个闭合环铺一条宽`width`的连续带。`side`为+1铺向材料侧（球内）、-1铺向球外。
    ///
    /// 方向不需要判绕向：资产约定外环逆时针、孔环顺时针（`MeshTypes`），而`(-dy, dx)`对两者
    /// 一律是材料侧法向（`Partitioner.materialNormal`），所以+1永远朝球内、-1永远朝球外。
    ///
    /// 拐角处理按`cornerJoinStyle`（1.1.0反馈第7条）：默认`roundJoin`用相邻两条边法向的角平分
    /// （miter）铺大多数拐角，超过`roundJoinTriggerScale`的尖角改铺圆角扇形，不再有单点miter那样
    /// 甩出一根长刺的可能——扇形上每个点都精确落在目标半径处。旧的`miterCapped3x`独立四边形在凸角
    /// 留楔形缺口、在凹角重叠，原来不透明度0.9856时看不出来，降到0.80之后凹角的双重混合会变成肉眼
    /// 可见的亮块，所以仍然按「同一个方向序列，近环与远环各自铺」处理，只是方向序列可能不止一个。
    /// `fadeOutward`为真时把「弧长参数」`uv.x`写成轮廓侧0、偏移侧1，
    /// 于是着色器里那条既有的`mix(color, colorB, uv.x)`（决策150的两端渐变）直接变成一条横跨带宽的淡出。
    /// 不需要新的管线或新的着色器分支；`fadeOutward`为假时`uv.x`恒为0、`mix`恒等，行为逐位不变。
    /// `from`是带子靠轮廓那一侧离轮廓的距离（米）：0就是贴着轮廓，正数是一条悬空的环带，
    /// 外发光用它让自己整条都在实带之外，于是实带的不透明度仍然精确等于`selectionOuterAlpha`。
    static func selectionBand(_ b: BalloonSnapshot, width: Double, side: Double,
                              from: Double = 0, fadeOutward: Bool = false) -> [BalloonMeshBuffers.Vertex] {
        let style = cornerJoinStyle
        var out: [BalloonMeshBuffers.Vertex] = []
        var start = 0
        for count in b.loopSizes {
            defer { start += count }
            guard count >= 3, start + count <= b.vertices.count else { continue }
            var pts = (0..<count).map { k -> Vector2 in
                let v = b.vertices[start + k]
                return Vector2(x: Double(v.x), y: Double(v.y))
            }
            // `chaikinPreSmooth`候选：铺带前先把这一圈轮廓做一轮角切细分，磨掉尖角本身
            // （之后仍按`miterCapped3x`铺带，见`cornerOffsets`），顶点数因此可能比原环多。
            if style == .chaikinPreSmooth { pts = chaikinClosed(pts, iterations: chaikinPreSmoothIterations) }
            let n = pts.count
            // 每条边的材料侧单位法向
            var edgeNormal = [Vector2](repeating: .zero, count: n)
            for k in 0..<n {
                let d = pts[(k + 1) % n] - pts[k]
                let len = d.length
                edgeNormal[k] = len < 1e-12 ? .zero : Vector2(x: -d.y / len, y: d.x / len)
            }
            // 每个顶点的偏移方向列表：通常只有一个（miter平分线，带一个伸长倍数）；
            // `roundJoin`触发时是从`nPrev`到`nNext`的圆角扇形，逐段铺两侧的近／远环。
            var offsets: [[(dir: Vector2, scale: Double)]] = []
            offsets.reserveCapacity(n)
            for k in 0..<n {
                let nPrev = edgeNormal[(k + n - 1) % n]
                let nNext = edgeNormal[k]
                offsets.append(cornerOffsets(nPrev: nPrev, nNext: nNext, style: style))
            }
            func nearFar(_ p: Vector2, _ o: (dir: Vector2, scale: Double)) -> (Vector2, Vector2) {
                (p + o.dir * (from * o.scale * side), p + o.dir * ((from + width) * o.scale * side))
            }
            func vtx(_ p: Vector2, _ t: Float) -> BalloonMeshBuffers.Vertex {
                BalloonMeshBuffers.Vertex(position: SIMD2(Float(p.x), Float(p.y)), uv: SIMD2(t, 0),
                                          lambda: 1, boundaryDistance: 1, regionShape: 0)
            }
            func quad(_ near0: Vector2, _ far0: Vector2, _ near1: Vector2, _ far1: Vector2) {
                let farT: Float = fadeOutward ? 1 : 0
                let a0 = vtx(near0, 0), a1 = vtx(far0, farT), b0 = vtx(near1, 0), b1 = vtx(far1, farT)
                out.append(contentsOf: [a0, a1, b0, b0, a1, b1])
            }
            out.reserveCapacity(out.count + n * 6)
            for k in 0..<n {
                let j = (k + 1) % n
                let (nearK, farK) = nearFar(pts[k], offsets[k].last!)
                let (nearJ, farJ) = nearFar(pts[j], offsets[j].first!)
                quad(nearK, farK, nearJ, farJ)
            }
            // 圆角扇形：只有触发`roundJoin`的顶点才会有超过一个方向，逐段铺极小的梯形
            // 填补miter留下的缺口（近环与远环同时铺，两环之间不会露出缝）。
            for k in 0..<n where offsets[k].count > 1 {
                let list = offsets[k]
                for i in 0..<(list.count - 1) {
                    let (near0, far0) = nearFar(pts[k], list[i])
                    let (near1, far1) = nearFar(pts[k], list[i + 1])
                    quad(near0, far0, near1, far1)
                }
            }
        }
        return out
    }

    /// 等效半径：顶点到质心的平均距离，够用且是O(n)。
    /// A size scale only (selection band width, light falloff), tuned against this reading; it stays
    /// on the vertex mean. On the NC7 Round it reads 127 mm (sqrt(area/pi) 160 mm; from the area
    /// centroid 177 mm), because the densely sampled neck biases any per-vertex mean.
    static func equivalentRadius(_ b: BalloonSnapshot) -> Float {
        guard !b.vertices.isEmpty else { return 0.1 }
        var sum: Float = 0
        for v in b.vertices { sum += simd_distance(v, b.centroid) }
        return sum / Float(b.vertices.count)
    }

    /// 一种表面处理的全部着色参数（决策162）。
    ///
    /// **材质与花纹是两个正交的轴**：这里只管表面处理（水晶、珠光、哑光、金属），
    /// 玛瑙与彩云是花纹、走`patternParameters`。工艺上是不同工序，
    /// 市面上确实有「哑光玛瑙」，所以两者必须能自由组合。
    struct MaterialSurface {
        /// 对应着色器的`material`：x不透明度倍率、y**轮廓处**倍率、z**中心**倍率、w用户透明度。
        /// y与z的差就是体积感的全部来源；越不透明的材质，这两个越接近。
        var opacity: SIMD4<Float>
        /// 对应`surfaceA`：窄瓣指数、窄瓣增益、宽瓣指数、宽瓣增益。
        var surfaceA: SIMD4<Float>
        /// 对应`surfaceB`：轮廓光指数、轮廓光增益、掺白量、色偏增益。
        var surfaceB: SIMD4<Float>
        /// 乘在`extra.x`（镜面高光增益）上。
        var specularScale: Float
    }

    /// 取值依据见`docs/research/balloon-materials-2026-09-17.md`（中英双语调研加实物图判读）。
    /// **水晶这一档与决策124到132的数值逐位相同**，所以不选材质的既有气球观感不变。
    static func materialSurface(_ material: String, alpha: Double) -> MaterialSurface {
        let a = Float(min(max(alpha, 0), 1))
        switch material {
        case "pearl":
            // 珠光：不透明的底色罩一层更亮的绸缎柔光。**宽瓣是主角**，窄瓣同时降指数与降增益，
            // 否则会变成一个锐利白核（那是水晶）。中心倍率抬到接近轮廓，珠光球背面不该透出来。
            // 干涉色只给0.10：乳胶球做强彩虹立刻不像乳胶，那是铝箔球的观感。
            return MaterialSurface(opacity: SIMD4(1.15, 1.16, 1.05, a),
                                   surfaceA: SIMD4(30, 0.42, 5, 0.26),
                                   surfaceB: SIMD4(2.2, 0.30, 0.08, 0.10),
                                   specularScale: 1.15)
        case "matte":
            // 哑光：磨砂雾面，没有刺眼反光点但有一层天鹅绒微光。两个坑都避开了——
            // (一)指数与增益**一起**降（只降指数会得到一坨发灰的大亮斑，像塑料）；
            // (二)**保留轮廓光**（Fresnel在掠射角升高与粗糙度无关，粗糙只是把它摊平）。
            // 掺白0.14是必须的：哑光的物理是往球皮里掺散射粉体，不掺白会像「暗的塑料」。
            return MaterialSurface(opacity: SIMD4(1.20, 1.10, 1.12, a),
                                   surfaceA: SIMD4(8, 0.07, 2.5, 0.05),
                                   surfaceB: SIMD4(1.8, 0.06, 0.14, 0),
                                   specularScale: 1.0)
        case "metal":
            // 金属：完全不透明、反光紧凑锐利。**2D无环境贴图下这一档做不好**，
            // 真金属的观感一多半来自它照出来的环境；这里只能给「很亮很紧的一个点加一圈强轮廓光」。
            return MaterialSurface(opacity: SIMD4(1.25, 1.15, 1.15, a),
                                   surfaceA: SIMD4(90, 1.10, 16, 0.30),
                                   surfaceB: SIMD4(4.5, 0.55, 0, 0.06),
                                   specularScale: 1.30)
        default:
            // 水晶：现状，一个数都没动
            return MaterialSurface(opacity: SIMD4(1.00, 1.22, 0.66, a),
                                   surfaceA: SIMD4(40, 0.62, 8, 0.13),
                                   surfaceB: SIMD4(3, 0.18, 0, 0),
                                   specularScale: 1.0)
        }
    }

    /// 旧签名：只取不透明度那四个分量。描边与辉光还在用它。
    static func materialParameters(_ material: String, alpha: Double) -> SIMD4<Float> {
        materialSurface(material, alpha: alpha).opacity
    }

    /// 一种花纹的全部着色参数（决策162）。
    struct PatternSurface {
        /// 对应`patternA`：xy条带频率向量、z噪声频率、w域扭曲强度。
        var patternA: SIMD4<Float>
        /// 对应`patternB`：xy种子、z条带锐度、w类型（0无、1玛瑙、2彩云）。
        var patternB: SIMD4<Float>
        /// 对应`patternC`：xy花纹的uv中心、z弧面映射强度。
        var patternC: SIMD4<Float>
        /// 三段色带。玛瑙是「同色系更深、本色、接近白」，彩云是三个色相不同的兄弟色。
        var tints: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>)
        var isPatterned: Bool { patternB.w > 0.5 }
    }

    /// 条带频率给成**向量**而不是标量：实物照片里玛瑙的纹路沿**经线**走（从结口往上越过球冠），
    /// 因为色素是随浸胶的流体拖曳出来的，再被充气沿拉伸方向拉长。
    /// `uv`是资产参考几何的包围盒归一化坐标、气嘴在下方，所以沿x取高频、沿y取低频就得到这个走向。
    static var agateBandFrequency = SIMD2<Float>(2.2, 0.35)
    static var agateNoiseFrequency: Float = 1.35
    static var agateWarp: Float = 2.4
    static var agateSharpness: Float = 0.78

    /// 逐**气球**给种子，不是逐颜色预设：真实玛瑙球每一只的花纹都不一样，
    /// 同一个预设出生的两只球长得一模一样会立刻露馅。用气球编号做确定性散列，
    /// 于是同一只球在重启与存档恢复后花纹不变。
    static func patternSeed(for id: BalloonID) -> SIMD2<Float> {
        hashToPatternSeed(UInt64(bitPattern: Int64(id)))
    }

    /// 图案批次4：`decor.seed`随世界快照持久化，不再靠`BalloonID`现算（`BalloonID`单调递增、不落盘，
    /// 决策162遗留的隐患见`BalloonDecor.seed`的文档）。同一套散列，只是喂进去的原始值换了来源。
    static func patternSeed(fromDecorSeed raw: UInt32) -> SIMD2<Float> {
        hashToPatternSeed(UInt64(raw))
    }

    static func hashToPatternSeed(_ raw: UInt64) -> SIMD2<Float> {
        var h = raw &* 0x9E3779B97F4A7C15
        h ^= h >> 30; h = h &* 0xBF58476D1CE4E5B9
        h ^= h >> 27; h = h &* 0x94D049BB133111EB
        h ^= h >> 31
        let x = Float(h & 0xFFFF) / Float(0xFFFF) * 64.0
        let y = Float((h >> 16) & 0xFFFF) / Float(0xFFFF) * 64.0
        return SIMD2(x, y)
    }

    /// 弧面映射强度（决策167）：1为完整的θ/sin(θ)，0退回决策162那种平面平铺。
    /// 批次5起由`AppDelegate.applyOverlaySettings`按`AppSettings.patternCurvature`同步（与
    /// `lightingGain`/`specularGain`那两个实例属性不同，这三个仍是**静态**量——`patternSurface`
    /// 与花纹共用它们，且是在`draw`之外的纯函数里读取，改成实例属性要牵一批调用点，留到真正
    /// 需要多渲染器实例各自独立取值时再做）。
    static var patternCurvature: Float = 1.0
    /// 墨的遮盖力（需求方对Q50的定案：初值0.75，实机再看）。同上由设置同步。
    static var overlayInkCoverage: Float = 0.75
    /// 墨随拉伸淡出的系数，与花纹同口径（需求方对Q50的定案）。同上由设置同步。
    static var overlayStretchFade: Float = 0.35

    /// `uvCentre`是该形状在材料坐标系里的重心，弧面映射沿「离开它」的方向拉开采样点。
    /// 由`register(asset:)`算好存起来，团块形状约在(0.5, 0.5)附近。
    /// 保留原签名不变（`id:`标签）：批次4之前的调用点与测试直接按`BalloonID`现算种子，不能破。
    /// 内部转发到按`seed:`取值的版本——两个重载的唯一差别是种子的来源。
    static func patternSurface(_ pattern: String, base: SIMD4<Float>, id: BalloonID,
                               uvCentre: SIMD2<Float> = SIMD2(0.5, 0.5)) -> PatternSurface {
        patternSurface(pattern, base: base, seed: patternSeed(for: id), uvCentre: uvCentre)
    }

    /// 图案批次4新增：种子由调用方给定，而不是从`BalloonID`现算。
    /// 渲染路径按`decor == .none`二选一喂哪个种子进来，见`draw(...)`里的调用点。
    static func patternSurface(_ pattern: String, base: SIMD4<Float>, seed: SIMD2<Float>,
                               uvCentre: SIMD2<Float> = SIMD2(0.5, 0.5)) -> PatternSurface {
        // **`patternC` 与有没有花纹无关**（决策178）：uv重心与弧面映射强度是**图案也要用**的，
        // 只在有花纹时才填的话，无花纹的球拿到的重心是(0,0)、曲率是0，
        // 图案就会按「以uv原点为中心、不做弧面映射」采样——离屏出图时表现为
        // 「平铺与弧面两张一模一样」，而且图案的弧面压缩方向是错的。
        let centre = SIMD4(uvCentre.x, uvCentre.y, patternCurvature, 0)
        let none = PatternSurface(patternA: .zero, patternB: .zero, patternC: centre,
                                  tints: (.zero, .zero, .zero))
        guard pattern == "agate" || pattern == "cloud" else { return none }
        let kind: Float = pattern == "agate" ? 1 : 2
        let a = SIMD4(agateBandFrequency.x, agateBandFrequency.y, agateNoiseFrequency, agateWarp)
        let b = SIMD4(seed.x, seed.y, agateSharpness, kind)
        let c = centre
        let rgb = SIMD3(base.x, base.y, base.z)
        func lighten(_ c: SIMD3<Float>, _ t: Float) -> SIMD4<Float> {
            let m = c + (SIMD3<Float>(1, 1, 1) - c) * t
            return SIMD4(m.x, m.y, m.z, 1)
        }
        if pattern == "agate" {
            // 玛瑙：同一颜色的深浅。实物是「底色 + 白／同色系更深」的宽带夹细丝，
            // 主色与纹路色是同色系而不是对比色，所以只动明度不动色相。
            return PatternSurface(patternA: a, patternB: b, patternC: c,
                                  tints: (SIMD4(rgb.x * 0.78, rgb.y * 0.78, rgb.z * 0.78, 1),
                                          SIMD4(rgb.x, rgb.y, rgb.z, 1),
                                          lighten(rgb, 0.72)))
        }
        // 彩云（多色玛瑙）：颜色从**用户选的那一个色**推出来，不另外要一张配色表——
        // 与决策153给预设配色用的是同一招（固定饱和度明度、只转色相）。
        let h0 = BalloonRenderer.hue(rgb)
        func sibling(_ delta: Float, _ light: Float) -> SIMD4<Float> {
            let c = BalloonRenderer.rotateHue(rgb, to: h0 + delta)
            return lighten(c, light)
        }
        return PatternSurface(patternA: a, patternB: b, patternC: c,
                              tints: (sibling(-0.08, 0.22), sibling(0.07, 0.42), sibling(0.17, 0.62)))
    }

    /// HSB的色相（0到1）。只为彩云推兄弟色用，够用且不引入AppKit依赖。
    static func hue(_ c: SIMD3<Float>) -> Float {
        let mx = max(c.x, max(c.y, c.z)), mn = min(c.x, min(c.y, c.z))
        let d = mx - mn
        guard d > 1e-6 else { return 0 }
        var h: Float
        if mx == c.x { h = (c.y - c.z) / d + (c.y < c.z ? 6 : 0) }
        else if mx == c.y { h = (c.z - c.x) / d + 2 }
        else { h = (c.x - c.y) / d + 4 }
        return h / 6
    }

    /// 保持饱和度与明度、只把色相转到`h`。
    static func rotateHue(_ c: SIMD3<Float>, to h: Float) -> SIMD3<Float> {
        let mx = max(c.x, max(c.y, c.z)), mn = min(c.x, min(c.y, c.z))
        let v = mx, sat = mx > 1e-6 ? (mx - mn) / mx : 0
        let hh = (h - floor(h)) * 6
        let i = Int(floor(hh)), f = hh - floor(hh)
        let p = v * (1 - sat), q = v * (1 - sat * f), t = v * (1 - sat * (1 - f))
        switch i % 6 {
        case 0: return SIMD3(v, t, p)
        case 1: return SIMD3(q, v, p)
        case 2: return SIMD3(p, v, t)
        case 3: return SIMD3(p, q, v)
        case 4: return SIMD3(t, p, v)
        default: return SIMD3(v, p, q)
        }
    }

}


/// Match the existing owned renderer's gradient-coherence normal for the
/// unsubdivided reference mesh. Only normals change; positions, UVs, distances
/// and the physical boundary retain the accepted snapshot values.
func r141ApplyCoherentReferenceNormals(to vertices: inout [BalloonMeshBuffers.Vertex],
                                              triangles: [[Int]], boundary: [SIMD2<Float>],
                                              loopSizes: [Int]) {
    let positions = vertices.map { Vector2(x: Double($0.position.x), y: Double($0.position.y)) }
    // Material boundaryDistance remains untouched for opacity/UV mapping.
    // The lighting direction must follow this frame's actual surface, rather
    // than an authored distance field carried through a folded reference grid.
    let distance = r141CurrentReferenceDistances(positions: positions, boundary: boundary, loopSizes: loopSizes)
    r141ApplyCoherentNormals(to: &vertices, positions: positions, triangles: triangles, distance: distance)
}

func r141ApplyCoherentNormals(to vertices: inout [BalloonMeshBuffers.Vertex], positions: [Vector2],
                                      triangles: [[Int]], distance: [Double]) {
    var sum = [Vector2](repeating: .zero, count: positions.count)
    var magnitude = [Double](repeating: 0, count: positions.count)
    for t in triangles {
        let a = t[0], b = t[1], c = t[2]
        let e1 = positions[b] - positions[a], e2 = positions[c] - positions[a]
        let det = e1.cross(e2)
        guard abs(det) >= 1e-12 else { continue }
        let d1 = distance[b] - distance[a]
        let d2 = distance[c] - distance[a]
        let weight = abs(det) * 0.5
        let contribution = Vector2(x: (d1 * e2.y - d2 * e1.y) / det * weight,
                                   y: (d2 * e1.x - d1 * e2.x) / det * weight)
        for i in t { sum[i] += contribution; magnitude[i] += contribution.length }
    }
    for i in vertices.indices {
        vertices[i].inPlaneNormal = magnitude[i] > 0
            ? SIMD2(Float(-sum[i].x / magnitude[i]), Float(-sum[i].y / magnitude[i]))
            : .zero
    }
}

/// Signed distance to the current ordered material loops, for reference
/// lighting only. Boundary slots stay exactly zero; all other attributes and
/// the World geometry retain their existing values. Winding includes holes.
func r141CurrentReferenceDistances(positions: [Vector2], boundary: [SIMD2<Float>],
                                           loopSizes: [Int]) -> [Double] {
    let points = boundary.map { Vector2(x: Double($0.x), y: Double($0.y)) }
    var edges: [(a: Vector2, e: Vector2, lengthSquared: Double)] = []
    edges.reserveCapacity(points.count)
    var start = 0
    for count in loopSizes {
        for j in 0..<count {
            let a = points[start + j], b = points[start + (j + 1) % count]
            let e = b - a
            edges.append((a, e, e.x * e.x + e.y * e.y))
        }
        start += count
    }
    var distances = [Double](repeating: 0, count: positions.count)
    // Same values as the all-edge loop below, without testing every edge for every vertex.
    if let index = R141ReferenceEdgeIndex(edges: edges, positions: positions, from: points.count) {
        index.signedDistances(positions, from: points.count, into: &distances)
        return distances
    }
    for i in points.count..<positions.count {
        let p = positions[i]
        var minimumSquared = Double.infinity, winding = 0
        for edge in edges {
            let delta = p - edge.a
            let t = edge.lengthSquared > 0
                ? min(1, max(0, (delta.x * edge.e.x + delta.y * edge.e.y) / edge.lengthSquared)) : 0
            let residual = delta - edge.e * t
            minimumSquared = min(minimumSquared, residual.x * residual.x + residual.y * residual.y)
            let bY = edge.a.y + edge.e.y, side = edge.e.cross(delta)
            if edge.a.y <= p.y && bY > p.y && side > 0 { winding += 1 }
            if edge.a.y > p.y && bY <= p.y && side < 0 { winding -= 1 }
        }
        distances[i] = minimumSquared.squareRoot() * (winding == 0 ? -1 : 1)
    }
    return distances
}

/// Exact acceleration of the all-edge signed distance in `r141CurrentReferenceDistances`
/// (render main thread, every balloon, every frame). Per edge it evaluates the same
/// IEEE operations in the same order as the all-edge loop, so each tested value is
/// bit-identical. Only edges that cannot change the result are not tested:
/// - Winding: an edge contributes only if `min(a.y, bY) <= p.y < max(a.y, bY)`. Edges are
///   registered in every y bucket their span touches (monotone bucket index), so the
///   query bucket holds every contributing edge. The integer sum is order-free. In a grid
///   cell whose box meets no grown edge box, the segment between two cell vertices crosses
///   no edge, so they have the same winding number; each contributing edge is then at least
///   `margin` away from the vertex, far beyond the rounding of its side test, so every
///   computed count is that number and the cell counts it once, at `q`.
/// - Distance: vertices are grouped in small grid cells. For each cell, the exact nearest
///   edge of one vertex `q` (bounding-volume tree over runs of consecutive edges) bounds
///   every cell vertex `p`: its nearest distance is at most `d(q) + |p - q|`. Only edges whose
///   box comes within that reach of the cell box (plus margins) are candidates, and each
///   vertex tests a candidate only if its own box is within `sqrt(best) + margin`.
///   Boxes are grown by `margin`, about 1e5 times the rounding error of one edge
///   evaluation, so every skipped edge would evaluate above the final minimum; `min` over
///   the tested edges is the same Double as over all edges (order-free: no NaN, no -0).
/// `init` returns nil (the caller keeps the all-edge loop) for small or non-finite input.
struct R141ReferenceEdgeIndex {
    struct Edge { var ax, ay, ex, ey, lengthSquared, by: Double }
    struct Node { var minX, minY, maxX, maxY: Double; var left, right, low, high: Int }
    let edges: [Edge]
    /// Per-edge box grown by `margin`: (minX, minY, maxX, maxY). SIMD4 rather than a struct of
    /// four Doubles: the per-vertex candidate scan reads one box per candidate.
    let boxes: [SIMD4<Double>]
    let nodes: [Node]
    // y buckets for the winding test (CSR layout).
    let bucketLow: Double, bucketHigh: Double, bucketScale: Double, bucketCount: Int
    let bucketStart: [Int], bucketEdges: [Int]
    let margin: Double
    static let leafSize = 12
    /// Target number of vertices per grid cell.
    static let verticesPerCell = 12.0

    init?(edges source: [(a: Vector2, e: Vector2, lengthSquared: Double)], positions: [Vector2], from first: Int) {
        let count = source.count
        guard count >= 32, first < positions.count else { return nil }
        var edges = [Edge]()
        edges.reserveCapacity(count)
        var largest = 1.0, finite = true
        for edge in source {
            let bY = edge.a.y + edge.e.y, bX = edge.a.x + edge.e.x
            edges.append(Edge(ax: edge.a.x, ay: edge.a.y, ex: edge.e.x, ey: edge.e.y,
                              lengthSquared: edge.lengthSquared, by: bY))
            if !(edge.a.x.isFinite && edge.a.y.isFinite && edge.e.x.isFinite && edge.e.y.isFinite
                 && edge.lengthSquared.isFinite && bX.isFinite && bY.isFinite) { finite = false }
            largest = max(largest, abs(edge.a.x), abs(edge.a.y), abs(edge.e.x), abs(edge.e.y), abs(bX), abs(bY))
        }
        for i in first..<positions.count {
            let p = positions[i]
            if !p.x.isFinite || !p.y.isFinite { finite = false }
            largest = max(largest, abs(p.x), abs(p.y))
        }
        guard finite, largest < 1e12 else { return nil }
        self.edges = edges
        let margin = 1e-9 * largest
        self.margin = margin
        boxes = edges.map { edge in
            let bX = edge.ax + edge.ex
            return SIMD4(min(edge.ax, bX) - margin, min(edge.ay, edge.by) - margin,
                         max(edge.ax, bX) + margin, max(edge.ay, edge.by) + margin)
        }

        // Winding buckets over the edges' y spans.
        var low = Double.infinity, high = -Double.infinity
        for edge in edges { low = min(low, edge.ay, edge.by); high = max(high, edge.ay, edge.by) }
        let buckets = max(8, min(256, count / 4))
        let scale = high > low ? Double(buckets) / (high - low) : 0
        bucketLow = low; bucketHigh = high; bucketCount = buckets; bucketScale = scale
        func bucket(_ y: Double) -> Int {
            min(buckets - 1, max(0, Int(((y - low) * scale).rounded(.down))))
        }
        var start = [Int](repeating: 0, count: buckets + 1)
        if scale > 0 {
            for edge in edges where edge.ay != edge.by {
                for b in bucket(min(edge.ay, edge.by))...bucket(max(edge.ay, edge.by)) { start[b + 1] += 1 }
            }
        }
        for b in 0..<buckets { start[b + 1] += start[b] }
        var fill = start, flat = [Int](repeating: 0, count: start[buckets])
        if scale > 0 {
            for (k, edge) in edges.enumerated() where edge.ay != edge.by {
                for b in bucket(min(edge.ay, edge.by))...bucket(max(edge.ay, edge.by)) { flat[fill[b]] = k; fill[b] += 1 }
            }
        }
        bucketStart = start; bucketEdges = flat

        // Tree over consecutive boundary edges (each loop is a connected chain).
        var nodes = [Node]()
        nodes.reserveCapacity(2 * (count / Self.leafSize + 1))
        @discardableResult
        func build(_ lo: Int, _ hi: Int) -> Int {
            var x0 = Double.infinity, y0 = Double.infinity, x1 = -Double.infinity, y1 = -Double.infinity
            for k in lo..<hi {
                let edge = edges[k], bX = edge.ax + edge.ex
                x0 = min(x0, edge.ax, bX); x1 = max(x1, edge.ax, bX)
                y0 = min(y0, edge.ay, edge.by); y1 = max(y1, edge.ay, edge.by)
            }
            let node = nodes.count
            nodes.append(Node(minX: x0 - margin, minY: y0 - margin, maxX: x1 + margin, maxY: y1 + margin,
                              left: -1, right: -1, low: lo, high: hi))
            if hi - lo > Self.leafSize {
                let mid = (lo + hi) / 2
                let l = build(lo, mid), r = build(mid, hi)
                nodes[node].left = l; nodes[node].right = r
            }
            return node
        }
        build(0, count)
        self.nodes = nodes
    }

    /// Writes the all-edge loop's `minimumSquared.squareRoot() * (winding == 0 ? -1 : 1)`
    /// for `positions[first...]`.
    func signedDistances(_ positions: [Vector2], from first: Int, into distances: inout [Double]) {
        let count = positions.count - first
        // Grid cells over the queried vertices (counting sort; serpentine cell order keeps
        // consecutive cells adjacent, so the previous cell's nearest edge is a good seed).
        var x0 = Double.infinity, y0 = Double.infinity, x1 = -Double.infinity, y1 = -Double.infinity
        for i in first..<positions.count {
            let p = positions[i]
            x0 = min(x0, p.x); x1 = max(x1, p.x); y0 = min(y0, p.y); y1 = max(y1, p.y)
        }
        let width = max(x1 - x0, 1e-12), height = max(y1 - y0, 1e-12)
        let side = max((width * height * Self.verticesPerCell / Double(count)).squareRoot(), 1e-12)
        let gx = max(1, min(256, Int((width / side).rounded(.up))))
        let gy = max(1, min(256, Int((height / side).rounded(.up))))
        let sx = Double(gx) / width, sy = Double(gy) / height
        var cellOf = [Int](repeating: 0, count: count)
        var cellStart = [Int](repeating: 0, count: gx * gy + 1)
        for k in 0..<count {
            let p = positions[first + k]
            let cx = min(gx - 1, max(0, Int((p.x - x0) * sx))), cy = min(gy - 1, max(0, Int((p.y - y0) * sy)))
            let cell = cy * gx + (cy & 1 == 0 ? cx : gx - 1 - cx)
            cellOf[k] = cell; cellStart[cell + 1] += 1
        }
        for c in 0..<(gx * gy) { cellStart[c + 1] += cellStart[c] }
        var fill = cellStart, order = [Int](repeating: 0, count: count)
        for k in 0..<count { order[fill[cellOf[k]]] = first + k; fill[cellOf[k]] += 1 }
        var stackStore = [Int](repeating: 0, count: nodes.count + 1)
        var candidateStore = [Int](repeating: 0, count: edges.count)
        let margin = self.margin
        edges.withUnsafeBufferPointer { edges in
        boxes.withUnsafeBufferPointer { boxes in
        nodes.withUnsafeBufferPointer { nodes in
        bucketStart.withUnsafeBufferPointer { bucketStart in
        bucketEdges.withUnsafeBufferPointer { bucketEdges in
        positions.withUnsafeBufferPointer { positions in
        distances.withUnsafeMutableBufferPointer { distances in
        order.withUnsafeBufferPointer { order in
        cellStart.withUnsafeBufferPointer { cellStart in
        stackStore.withUnsafeMutableBufferPointer { stack in
        candidateStore.withUnsafeMutableBufferPointer { candidates in
            // Same operations as `p - edge.a`, the clamped `t`, `delta - edge.e * t` and the
            // squared length in the all-edge loop.
            @inline(__always) func evaluate(_ k: Int, _ px: Double, _ py: Double) -> Double {
                let edge = edges[k]
                let dx = px - edge.ax, dy = py - edge.ay
                let t = edge.lengthSquared > 0
                    ? min(1, max(0, (dx * edge.ex + dy * edge.ey) / edge.lengthSquared)) : 0
                let rx = dx - edge.ex * t, ry = dy - edge.ey * t
                return rx * rx + ry * ry
            }
            var seed = -1
            for c in 0..<(gx * gy) where cellStart[c] < cellStart[c + 1] {
                let cellVertices = cellStart[c]..<cellStart[c + 1]
                // Box of the cell's vertices; `q` is the vertex nearest its centre.
                var bx0 = Double.infinity, by0 = Double.infinity, bx1 = -Double.infinity, by1 = -Double.infinity
                for j in cellVertices {
                    let p = positions[order[j]]
                    bx0 = min(bx0, p.x); bx1 = max(bx1, p.x); by0 = min(by0, p.y); by1 = max(by1, p.y)
                }
                let mx = (bx0 + bx1) * 0.5, my = (by0 + by1) * 0.5
                var q = order[cellVertices.lowerBound], nearest = Double.infinity
                for j in cellVertices {
                    let p = positions[order[j]]
                    let d = (p.x - mx) * (p.x - mx) + (p.y - my) * (p.y - my)
                    if d < nearest { nearest = d; q = order[j] }
                }
                let qx = positions[q].x, qy = positions[q].y
                var spread = 0.0
                for j in cellVertices {
                    let p = positions[order[j]]
                    spread = max(spread, ((p.x - qx) * (p.x - qx) + (p.y - qy) * (p.y - qy)).squareRoot())
                }
                // Exact nearest edge of q, seeded with the previous cell's.
                var qBest = Double.infinity, qBound = Double.infinity, qEdge = -1
                if seed >= 0 {
                    qBest = evaluate(seed, qx, qy); qEdge = seed
                    let reach = qBest.squareRoot() + margin
                    qBound = reach * reach
                }
                var top = 1
                stack[0] = 0
                while top > 0 {
                    top -= 1
                    let node = nodes[stack[top]]
                    let ux = max(max(node.minX - qx, 0), qx - node.maxX), uy = max(max(node.minY - qy, 0), qy - node.maxY)
                    if ux * ux + uy * uy > qBound { continue }
                    if node.left >= 0 {
                        stack[top] = node.right; stack[top + 1] = node.left
                        top += 2
                        continue
                    }
                    for k in node.low..<node.high {
                        let value = evaluate(k, qx, qy)
                        if value < qBest {
                            qBest = value; qEdge = k
                            let reach = value.squareRoot() + margin
                            qBound = reach * reach
                        }
                    }
                }
                seed = qEdge
                // Candidates: every edge whose box is within the reach of the cell box; the cell is
                // clear when none of them meets the cell box (the others are farther away).
                let cellReach = qBest.squareRoot() + spread + 2 * margin
                let cellBound = cellReach * cellReach
                var candidateCount = 0
                var clear = true
                top = 1
                stack[0] = 0
                while top > 0 {
                    top -= 1
                    let node = nodes[stack[top]]
                    let ux = max(max(node.minX - bx1, 0), bx0 - node.maxX), uy = max(max(node.minY - by1, 0), by0 - node.maxY)
                    if ux * ux + uy * uy > cellBound { continue }
                    if node.left >= 0 {
                        stack[top] = node.right; stack[top + 1] = node.left
                        top += 2
                        continue
                    }
                    for k in node.low..<node.high {
                        let box = boxes[k]
                        let ux = max(max(box.x - bx1, 0), bx0 - box.z), uy = max(max(box.y - by1, 0), by0 - box.w)
                        let reach = ux * ux + uy * uy
                        if reach <= cellBound {
                            candidates[candidateCount] = k; candidateCount += 1
                            if reach == 0 { clear = false }
                        }
                    }
                }
                // Winding number of one vertex; in a clear cell (no grown edge box meets the cell
                // box) every cell vertex has the winding number of `q`.
                @inline(__always) func windingNumber(_ px: Double, _ py: Double) -> Int {
                    var winding = 0
                    if bucketScale > 0, py >= bucketLow, py < bucketHigh {
                        let b = min(bucketCount - 1, max(0, Int(((py - bucketLow) * bucketScale).rounded(.down))))
                        for e in bucketStart[b]..<bucketStart[b + 1] {
                            let edge = edges[bucketEdges[e]]
                            // Same operations as `p - edge.a`, `edge.a.y + edge.e.y` and `edge.e.cross(delta)`.
                            let dx = px - edge.ax, dy = py - edge.ay
                            let side = edge.ex * dy - edge.ey * dx
                            let up = edge.ay <= py && edge.by > py && side > 0
                            let down = edge.ay > py && edge.by <= py && side < 0
                            winding += (up ? 1 : 0) - (down ? 1 : 0)
                        }
                    }
                    return winding
                }
                let cellWinding = clear ? windingNumber(qx, qy) : 0
                var previous = qEdge
                for j in cellVertices {
                    let i = order[j]
                    let px = positions[i].x, py = positions[i].y
                    let winding = clear ? cellWinding : windingNumber(px, py)
                    // Evaluating the previous vertex's nearest edge first only tightens the bound early.
                    var minimumSquared = Double.infinity, bound = Double.infinity, best = previous
                    if previous >= 0 {
                        minimumSquared = evaluate(previous, px, py)
                        let reach = minimumSquared.squareRoot() + margin
                        bound = reach * reach
                    }
                    for e in 0..<candidateCount {
                        let k = candidates[e]
                        let box = boxes[k]
                        let ux = max(max(box.x - px, 0), px - box.z), uy = max(max(box.y - py, 0), py - box.w)
                        if ux * ux + uy * uy > bound { continue }
                        let value = evaluate(k, px, py)
                        if value < minimumSquared {   // `min(minimumSquared, value)`
                            minimumSquared = value; best = k
                            let reach = value.squareRoot() + margin
                            bound = reach * reach
                        }
                    }
                    previous = best
                    distances[i] = minimumSquared.squareRoot() * (winding == 0 ? -1 : 1)
                }
            }
        }}}}}}}}}}}
    }
}

