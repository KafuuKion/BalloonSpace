import Foundation
import BalloonCore

/// 区域划分（设计5.9第1到4步的算法部分）：重采样、以内向弦长近似骨架半径、按局部极小找喉道、
/// 弧段并查集合成腔、有孔时按角度分扇区、气嘴区取基点最近6个顶点。
public enum Partitioner {
    public struct Options: Equatable, Sendable {
        /// 外环重采样顶点数（默认96；圆形可64，复杂形状128）。
        public var vertexCount: Int = 96
        /// 每个孔环的顶点数。
        public var holeVertexCount: Int = 48
        /// 默认预拉伸比。
        public var defaultLambdaStd: Double = BalloonCalibration.lambdaStd
        /// 气嘴区预拉伸比（设计5.9第6步：1.15）。
        public var nozzleLambdaStd: Double = 1.15
        /// 喉道判定：平滑宽度低于两侧峰值中较小者的该比例。
        public var throatRatio: Double = 0.55
        /// 喉道区每侧最少膜边数（设计5.1：≥3）。
        public var minThroatEdges: Int = 3
        /// 曲率加密强度。
        public var curvatureBoost: Double = 0.5
        /// **环形度**门限（决策171）：外环顶点里有这么大比例的内向弦打在孔环上时，才按「环形体」走扇区划分。
        ///
        /// 原来的判据是`loops.count > 1`——**只要有孔就无条件走扇区，而且排在喉道检测之前**。
        /// treble是「一个带小孔的团块」而不是环形体，于是被按孔做角度均分，得到6个大小悬殊的扇区
        /// （顶点数54/20/23/13/11/31），这正是决策156 说的「各扇区大小悬殊、外接半径被非均匀膨胀放大」。
        /// 实测「内向弦打到孔环」的比例：**donut 91.7%、treble 26.0%**，0.6两边都有巨大余量。
        public var ringHoleVisibility: Double = 0.6

        public init() {}
    }

    // MARK: - 几何工具

    /// 射线与线段相交：返回射线参数t（>tMin）与线段参数u∈[0,1]。
    static func rayHitsSegment(origin o: Vector2, direction d: Vector2, a: Vector2, b: Vector2) -> Double? {
        let e = b - a
        let denom = d.cross(e)
        if abs(denom) < 1e-18 { return nil }
        let ao = a - o
        let t = ao.cross(e) / denom
        let u = ao.cross(d) / denom
        if t <= 1e-9 || u < -1e-9 || u > 1 + 1e-9 { return nil }
        return t
    }

    /// 顶点i沿环方向的「材料侧」法向（外环逆时针、孔环顺时针都为左法向）。
    static func materialNormal(_ pts: [Vector2], loop: (start: Int, count: Int), index i: Int) -> Vector2 {
        let k = i - loop.start
        let prev = pts[loop.start + (k - 1 + loop.count) % loop.count]
        let next = pts[loop.start + (k + 1) % loop.count]
        let d = next - prev
        return Vector2(x: -d.y, y: d.x).normalized(or: Vector2(x: 0, y: 1))
    }

    /// 内向弦：从顶点沿材料侧法向射线到最近的非邻边；返回弦长与命中点及命中边（环内起点编号）。
    static func inwardChord(_ pts: [Vector2], loops: [(start: Int, count: Int)], index i: Int) -> (width: Double, hit: Vector2, edge: Int)? {
        let li = loops.firstIndex { i >= $0.start && i < $0.start + $0.count }!
        let loop = loops[li]
        let n = materialNormal(pts, loop: loop, index: i)
        let o = pts[i]
        var best: (Double, Int)? = nil
        for lp in loops {
            for k in 0..<lp.count {
                let a = lp.start + k
                let b = lp.start + (k + 1) % lp.count
                if a == i || b == i { continue }
                // 排除与i相邻的两条边的邻边（避免尖角处击中自身邻近）
                if lp.start == loop.start {
                    let ka = (a - loop.start - (i - loop.start) + loop.count) % loop.count
                    if ka <= 1 || ka >= loop.count - 2 { continue }
                }
                if let t = rayHitsSegment(origin: o, direction: n, a: pts[a], b: pts[b]) {
                    if best == nil || t < best!.0 { best = (t, a) }
                }
            }
        }
        guard let (t, e) = best else { return nil }
        return (t, o + n * t, e)
    }

    // MARK: - 主流程

    public static func partition(_ input: OutlineInput, overrides: PartitionOverrides = .none, options: Options = Options()) throws -> RegionPlan {
        guard input.outer.count >= 3 else { throw MeshKitError.degenerateOutline("outer loop needs at least 3 points") }
        let n = options.vertexCount
        let outer = Resampler.resample(Resampler.makeCounterClockwise(input.outer), count: n, anchor: input.nozzle.base,
                                       curvatureBoost: options.curvatureBoost, anchorSpan: input.nozzle.width)
        var positions = outer
        var loops: [LoopInfo] = [LoopInfo(kind: .outer, start: 0, count: n)]
        for hole in input.holes where hole.count >= 3 {
            let h = Resampler.resample(Resampler.makeClockwise(hole), count: options.holeVertexCount, anchor: nil,
                                       curvatureBoost: options.curvatureBoost)
            loops.append(LoopInfo(kind: .hole, start: positions.count, count: h.count))
            positions.append(contentsOf: h)
        }
        if PolygonMath.signedArea(outer) <= 0 { throw MeshKitError.degenerateOutline("outer loop has non-positive area") }
        let loopTuples = loops.map { (start: $0.start, count: $0.count) }
        var warnings: [String] = []

        // 气嘴：基点在顶点n-1与0之间（重采样锚定），唇 = [n-1, 0]，结 = [n-2, 1]，角点 = [n-3, 2]
        let nozzleIDs = [n - 3, n - 2, n - 1, 0, 1, 2]
        let axis = input.nozzle.direction.normalized(or: Vector2(x: 0, y: -1))
        let nozzle = NozzleIndices(regionName: "nozzle", vertices: nozzleIDs, lips: [n - 1, 0], knot: [n - 2, 1], axis: axis)
        let nozzleLambda = overrides.lambdaStdByRegion["nozzle"] ?? options.nozzleLambdaStd
        let nozzleThroat = PlannedThroat(name: "nozzle", vertexIDs: nozzleIDs, sideRanges: [(n - 3)...(n - 1), 0...2],
                                         neighbors: [], lambdaStd: nozzleLambda, isNozzle: true)

        // 局部宽度与骨架脚点（外环）
        var widths = [Double](repeating: 0, count: n)
        var feet = [Vector2](repeating: .zero, count: n)
        var hitEdge = [Int](repeating: -1, count: n)
        var fallbackWidth = 0.0
        for i in 0..<n {
            if let c = inwardChord(positions, loops: loopTuples, index: i) {
                widths[i] = c.width
                feet[i] = (positions[i] + c.hit) * 0.5
                hitEdge[i] = c.edge
                fallbackWidth = max(fallbackWidth, c.width)
            }
        }
        for i in 0..<n where hitEdge[i] < 0 {
            widths[i] = fallbackWidth
            feet[i] = positions[i]
        }

        // 有孔**且确实是环形体**才走扇区模式（决策171）。判据是「环形度」而不是「有没有孔」：
        // 环形体的每个外环顶点向内看过去都是孔，团块上的小孔只有它附近那一小段看得见。
        // `hitEdge[i]`记的正是内向弦打在哪条边上，直接拿它统计即可，不需要额外几何计算。
        if loops.count > 1 {
            let holeStart = loops.first(where: { $0.kind == .hole })?.start ?? Int.max
            var seen = 0, hitsHole = 0
            for i in 0..<n where hitEdge[i] >= 0 {
                seen += 1
                if hitEdge[i] >= holeStart { hitsHole += 1 }
            }
            let ringness = seen > 0 ? Double(hitsHole) / Double(seen) : 0
            let forced = overrides.forceSectorPartition
            if forced ?? (ringness >= options.ringHoleVisibility) {
                let plan = try sectorPartition(positions: positions, loops: loops, nozzle: nozzle, nozzleThroat: nozzleThroat,
                                               overrides: overrides, options: options, feet: feet, widths: widths, warnings: &warnings)
                return plan
            }
            warnings.append(String(format: "ringness %.3f < %.3f: 按团块划分，孔顶点归入最近的腔",
                                   ringness, options.ringHoleVisibility))
        }

        // 喉道检测
        var sides: [[ClosedRange<Int>]] = []
        if let explicit = overrides.throatSides {
            sides = explicit
        } else {
            sides = detectThroats(widths: widths, hitEdge: hitEdge, n: n, nozzle: Set(nozzleIDs), options: options, warnings: &warnings)
        }
        // 喉道每侧膜边数检查
        for (ti, pair) in sides.enumerated() {
            for r in pair where r.count - 1 < options.minThroatEdges {
                warnings.append("throat t\(ti): side \(r) has \(r.count - 1) membrane edges (< \(options.minThroatEdges))")
            }
        }

        // 块：气嘴块（环上连续区间，跨过0）+ 喉道各侧
        struct Block { var start: Int; var count: Int; var throat: Int; var side: Int }  // throat -1 = 气嘴
        var blocks: [Block] = [Block(start: n - 3, count: 6, throat: -1, side: 0)]
        for (ti, pair) in sides.enumerated() {
            for (si, r) in pair.enumerated() { blocks.append(Block(start: r.lowerBound, count: r.count, throat: ti, side: si)) }
        }
        // 以气嘴块末端后的顶点3为原点排序（环坐标）
        func ringPos(_ i: Int) -> Int { positiveModulo(i - 3, n) }
        blocks.sort { ringPos($0.start) < ringPos($1.start) }
        // 重叠检查
        for k in 0..<blocks.count {
            let a = blocks[k], b = blocks[(k + 1) % blocks.count]
            let aEnd = ringPos(a.start) + a.count - 1
            let bStart = k + 1 < blocks.count ? ringPos(b.start) : ringPos(b.start) + n
            if bStart <= aEnd { throw MeshKitError.partitionFailed("throat sides overlap near vertex \(b.start)") }
        }
        // 弧：块k末端角点 → 块k+1起始角点（含两端角点）
        var arcs: [[Int]] = []
        for k in 0..<blocks.count {
            let a = blocks[k], b = blocks[(k + 1) % blocks.count]
            let from = positiveModulo(a.start + a.count - 1, n)
            let to = b.start
            var arc: [Int] = []
            var v = from
            arc.append(v)
            var guardCount = 0
            while v != to && guardCount <= n {
                v = (v + 1) % n
                arc.append(v)
                guardCount += 1
            }
            arcs.append(arc)
        }
        // 并查集：喉道两侧把弧连成腔
        var parent = Array(0..<arcs.count)
        func find(_ x: Int) -> Int {
            var x = x
            while parent[x] != x { parent[x] = parent[parent[x]]; x = parent[x] }
            return x
        }
        func union(_ a: Int, _ b: Int) { let ra = find(a), rb = find(b); if ra != rb { parent[max(ra, rb)] = min(ra, rb) } }
        func arcBefore(_ blockIndex: Int) -> Int { positiveModulo(blockIndex - 1, arcs.count) }
        func arcAfter(_ blockIndex: Int) -> Int { blockIndex }
        for (bi, blk) in blocks.enumerated() where blk.throat == -1 {
            union(arcBefore(bi), arcAfter(bi))
        }
        for ti in 0..<sides.count {
            guard let ba = blocks.firstIndex(where: { $0.throat == ti && $0.side == 0 }),
                  let bb = blocks.firstIndex(where: { $0.throat == ti && $0.side == 1 }) else { continue }
            union(arcBefore(ba), arcAfter(bb))
            union(arcAfter(ba), arcBefore(bb))
        }
        // 腔：按并查集类汇总弧（环序）
        var classArcs: [Int: [Int]] = [:]
        for ai in 0..<arcs.count { classArcs[find(ai), default: []].append(ai) }
        let classKeys = classArcs.keys.sorted()
        var chambers: [PlannedChamber] = []
        var chamberNameOfArc = [String](repeating: "", count: arcs.count)
        for (ci, key) in classKeys.enumerated() {
            let name = "c\(ci)"
            var ids: [Int] = []
            for ai in classArcs[key]!.sorted() {
                chamberNameOfArc[ai] = name
                let arc = arcs[ai]
                if ids.isEmpty {
                    ids.append(contentsOf: arc)
                } else {
                    ids.append(contentsOf: arc)
                }
            }
            // 去掉因块相邻而重复的顶点
            var dedup: [Int] = []
            for v in ids where dedup.last != v { dedup.append(v) }
            if dedup.count > 1 && dedup.first == dedup.last { dedup.removeLast() }
            let lam = overrides.lambdaStdByRegion[name] ?? options.defaultLambdaStd
            chambers.append(PlannedChamber(name: name, kind: .blob, vertexIDs: dedup, lambdaStd: lam, adjacentThroats: [], adjacentChambers: []))
            chambers[chambers.count - 1].lambdaStdExplicit = overrides.lambdaStdByRegion[name] != nil
        }
        // 孔环顶点归属（决策171、177）：团块上的小孔走到这条路径上来，而上面的弧只来自**外环**，
        // 孔顶点因此一个腔都不属于。整环归给离它最近的那个腔——**整环一起归**而不是逐点归：
        // 孔是一条闭合边界，拆给两个腔会让它们各自的面积账本都不闭合。
        //
        // **接法是「钥匙孔」：桥接边要走两遍、方向相反**（决策177）。
        // `Region.area` 是对 `vertexIDs` 顺序做 shoelace，直接把孔环**追加到末尾**的话，
        // 「外环末→孔首」与「孔末→外环首」是两条**不同**的边，它们夹出一小块楔形：
        // 面积多算了那一块，`balloonc` 的预览把腔当一条闭合路径填充时还会露出一条白楔
        // （离屏出图可见，旧的扇区版本没有）。
        // 把孔环插在「离孔最近的那个外环顶点」处、并让入口顶点首尾各出现一次，
        // 桥接边就被正反各走一遍、面积精确抵消，孔也仍然被减掉（孔环是顺时针）。
        if loops.count > 1 && !chambers.isEmpty {
            for hole in loops where hole.kind == .hole {
                let holeIDs = (0..<hole.count).map { hole.start + $0 }
                // 找「哪个腔的哪个顶点」离孔最近，作为桥接点
                var bestChamber = 0, bestOuterIndex = 0, bestHoleIndex = 0
                var bestDistance = Double.infinity
                for (ci, ch) in chambers.enumerated() {
                    for (oi, v) in ch.vertexIDs.enumerated() {
                        for (hi, h) in holeIDs.enumerated() {
                            let d = (positions[h] - positions[v]).lengthSquared
                            if d < bestDistance {
                                bestDistance = d; bestChamber = ci; bestOuterIndex = oi; bestHoleIndex = hi
                            }
                        }
                    }
                }
                // 孔环从桥接点起绕一圈再回到桥接点；外环那一侧的桥接顶点也重复一次
                var ring: [Int] = []
                for k in 0...hole.count { ring.append(holeIDs[(bestHoleIndex + k) % hole.count]) }
                var ids = chambers[bestChamber].vertexIDs
                let bridge = ids[bestOuterIndex]
                ids.insert(contentsOf: ring + [bridge], at: bestOuterIndex + 1)
                chambers[bestChamber].vertexIDs = ids
            }
        }
        // 喉道区：sideA(环序) + sideB(环序)，邻腔 = arcBefore(a)所在腔与arcAfter(a)所在腔
        var throats: [PlannedThroat] = []
        for ti in 0..<sides.count {
            guard let ba = blocks.firstIndex(where: { $0.throat == ti && $0.side == 0 }),
                  let bb = blocks.firstIndex(where: { $0.throat == ti && $0.side == 1 }) else { continue }
            let a = blocks[ba], b = blocks[bb]
            let sideA = (0..<a.count).map { positiveModulo(a.start + $0, n) }
            let sideB = (0..<b.count).map { positiveModulo(b.start + $0, n) }
            let ids = sideA + sideB
            let neighbors = Array(Set([chamberNameOfArc[arcBefore(ba)], chamberNameOfArc[arcAfter(ba)]])).sorted()
            let name = "t\(ti)"
            let lam = overrides.lambdaStdByRegion[name] ?? options.defaultLambdaStd
            let area = PolygonMath.signedArea(of: positions, indices: ids)
            if area <= 0 { throw MeshKitError.partitionFailed("throat \(name) polygon is not counter-clockwise") }
            throats.append(PlannedThroat(name: name, vertexIDs: ids, sideRanges: [a.start...(a.start + a.count - 1), b.start...(b.start + b.count - 1)],
                                         neighbors: neighbors, lambdaStd: lam, isNozzle: false))
            for nb in neighbors {
                if let ci = chambers.firstIndex(where: { $0.name == nb }) { chambers[ci].adjacentThroats.append(name) }
            }
        }
        // 末端附肢（兔耳、音符柄）：喉道一侧的「腔」只是针尖大的末端时，把它并进喉道成为单邻腔的末端喉道（与气嘴区同类）
        if let largest = chambers.map({ PolygonMath.signedArea(of: positions, indices: $0.vertexIDs) }).max() {
            var removed = Set<String>()
            for ti in throats.indices {
                var th = throats[ti]
                guard th.neighbors.count == 2 else { continue }
                for nb in th.neighbors {
                    guard let ci = chambers.firstIndex(where: { $0.name == nb }) else { continue }
                    let ch = chambers[ci]
                    let area = PolygonMath.signedArea(of: positions, indices: ch.vertexIDs)
                    // 只与本喉道相邻、面积不到最大腔的8%
                    if area < 0.08 * largest && ch.adjacentThroats == [th.name] {
                        // 末端块 = 环上从A侧起点连续到B侧终点（经过末端弧）
                        let a = th.sideRanges[0], b = th.sideRanges[1]
                        var block: [Int] = []
                        var v = a.lowerBound
                        var guardCount = 0
                        while v != b.upperBound && guardCount <= n {
                            block.append(v)
                            v = (v + 1) % n
                            guardCount += 1
                        }
                        block.append(b.upperBound)
                        th.vertexIDs = block
                        th.neighbors = th.neighbors.filter { $0 != nb }
                        removed.insert(nb)
                        warnings.append("throat \(th.name): tip chamber \(nb) merged into it as an end throat (appendage)")
                    }
                }
                throats[ti] = th
            }
            chambers.removeAll { removed.contains($0.name) }
        }
        // 气嘴邻腔
        var nozzleThroatFinal = nozzleThroat
        if let bn = blocks.firstIndex(where: { $0.throat == -1 }) {
            nozzleThroatFinal.neighbors = [chamberNameOfArc[arcBefore(bn)]]
        }
        throats.append(nozzleThroatFinal)
        for ch in chambers where PolygonMath.signedArea(of: positions, indices: ch.vertexIDs) <= 0 {
            throw MeshKitError.partitionFailed("chamber \(ch.name) polygon is not counter-clockwise")
        }
        return RegionPlan(positions: positions, loops: loops, chambers: chambers, throats: throats, nozzle: nozzle,
                          skeletonFeet: feet, localWidths: widths, warnings: warnings)
    }

    // MARK: - 喉道检测

    static func detectThroats(widths: [Double], hitEdge: [Int], n: Int, nozzle: Set<Int>, options: Options,
                              warnings: inout [String]) -> [[ClosedRange<Int>]] {
        var smooth = widths
        for _ in 0..<3 {
            var next = smooth
            for i in 0..<n { next[i] = (smooth[(i - 1 + n) % n] + 2 * smooth[i] + smooth[(i + 1) % n]) / 4 }
            smooth = next
        }
        let window = max(n / 6, 4)
        // 气嘴尖端本身是细的：气嘴块两侧各n/8个顶点不参与喉道判定
        var nearNozzle = nozzle
        for v in nozzle {
            for k in 1...max(n / 8, 3) {
                nearNozzle.insert((v + k) % n)
                nearNozzle.insert((v - k + n) % n)
            }
        }
        var low = [Bool](repeating: false, count: n)
        for i in 0..<n where !nearNozzle.contains(i) {
            var leftMax = 0.0, rightMax = 0.0
            for k in 1...window {
                leftMax = max(leftMax, smooth[(i - k + n) % n])
                rightMax = max(rightMax, smooth[(i + k) % n])
            }
            if smooth[i] < options.throatRatio * min(leftMax, rightMax) { low[i] = true }
        }
        // 连续低宽度顶点成段
        var runs: [[Int]] = []
        var visited = [Bool](repeating: false, count: n)
        for start in 0..<n where low[start] && !visited[start] {
            // 回退到段首
            var s = start
            while low[(s - 1 + n) % n] && (s - 1 + n) % n != start { s = (s - 1 + n) % n }
            var run: [Int] = []
            var v = s
            while low[v] && !visited[v] {
                visited[v] = true
                run.append(v)
                v = (v + 1) % n
                if run.count >= n { break }
            }
            runs.append(run)
        }
        // 配对：段中心的命中边落在另一段内
        var used = [Bool](repeating: false, count: runs.count)
        var pairs: [[ClosedRange<Int>]] = []
        func runContaining(_ vertex: Int) -> Int? { runs.firstIndex { $0.contains(vertex) } }
        for (ri, run) in runs.enumerated() where !used[ri] {
            let center = run[run.count / 2]
            let e = hitEdge[center]
            guard e >= 0, let other = runContaining(e) ?? runContaining((e + 1) % n), other != ri, !used[other] else { continue }
            used[ri] = true
            used[other] = true
            var a = run, b = runs[other]
            // 每侧至少minThroatEdges条膜边：对称向外扩
            func expand(_ r: inout [Int]) {
                while r.count - 1 < options.minThroatEdges {
                    let before = (r.first! - 1 + n) % n, after = (r.last! + 1) % n
                    if nozzle.contains(before) && nozzle.contains(after) { break }
                    if !nozzle.contains(before) { r.insert(before, at: 0) }
                    if r.count - 1 >= options.minThroatEdges { break }
                    if !nozzle.contains(after) { r.append(after) }
                }
            }
            expand(&a)
            expand(&b)
            // 两侧含角点：再各加一个角点（角点与腔共享）
            let aRange = a.first!...a.last!
            let bRange = b.first!...b.last!
            if aRange.upperBound < aRange.lowerBound || bRange.upperBound < bRange.lowerBound {
                warnings.append("throat run wraps around vertex 0; skipped")
                continue
            }
            // 环序：先出现的作为A
            if aRange.lowerBound < bRange.lowerBound { pairs.append([aRange, bRange]) } else { pairs.append([bRange, aRange]) }
        }
        if runs.contains(where: { r in !pairs.contains { $0.contains { $0.contains(r[0]) } } }) {
            warnings.append("some narrow runs were not paired into throats (tips or single-sided necks)")
        }
        return pairs
    }

    // MARK: - 扇区模式（有孔）

    static func sectorPartition(positions: [Vector2], loops: [LoopInfo], nozzle: NozzleIndices, nozzleThroat: PlannedThroat,
                                overrides: PartitionOverrides, options: Options, feet: [Vector2], widths: [Double],
                                warnings: inout [String]) throws -> RegionPlan {
        let outerLoop = loops[0]
        let n = outerLoop.count
        guard let hole = loops.first(where: { $0.kind == .hole }) else { throw MeshKitError.partitionFailed("no hole") }
        if loops.count > 2 { warnings.append("multiple holes: only the first hole drives sector partition") }
        var hc = Vector2.zero
        for k in 0..<hole.count { hc += positions[hole.start + k] }
        hc *= 1.0 / Double(hole.count)
        let sectors = overrides.sectorCount ?? (n >= 96 ? 6 : 4)
        func angle(_ p: Vector2) -> Double { atan2(p.y - hc.y, p.x - hc.x) }
        // 扇区边界角：让气嘴所在方向位于某扇区中央
        let nozzleAngle = angle((positions[n - 1] + positions[0]) * 0.5)
        let step = 2 * Double.pi / Double(sectors)
        let base = nozzleAngle - step / 2
        func sectorIndex(_ a: Double) -> Int {
            var d = a - base
            d = d - 2 * Double.pi * floor(d / (2 * Double.pi))
            return min(Int(d / step), sectors - 1)
        }
        let nozzleInterior = Set([n - 2, n - 1, 0, 1])
        // 外环：沿环行走（跳过气嘴内部顶点），按扇区切成连续弧
        let outerSectorOf = (0..<n).map { sectorIndex(angle(positions[$0])) }
        func nextOuter(_ v: Int) -> Int {
            var w = (v + 1) % n
            while nozzleInterior.contains(w) { w = (w + 1) % n }
            return w
        }
        func prevOuter(_ v: Int) -> Int {
            var w = (v - 1 + n) % n
            while nozzleInterior.contains(w) { w = (w - 1 + n) % n }
            return w
        }
        var outerBySector = [[Int]](repeating: [], count: sectors)
        for s in 0..<sectors {
            // 起点：扇区内且前一个（跳过气嘴）不在扇区内的顶点
            guard let start = (0..<n).first(where: { !nozzleInterior.contains($0) && outerSectorOf[$0] == s && outerSectorOf[prevOuter($0)] != s }) else { continue }
            var arc: [Int] = []
            var v = start
            var guardCount = 0
            while outerSectorOf[v] == s && guardCount <= n {
                arc.append(v)
                v = nextOuter(v)
                guardCount += 1
            }
            outerBySector[s] = arc
        }
        var holeBySector = [[Int]](repeating: [], count: sectors)
        for k in 0..<hole.count {
            let v = hole.start + k
            holeBySector[sectorIndex(angle(positions[v]))].append(v)
        }
        var chambers: [PlannedChamber] = []
        for s in 0..<sectors {
            // 外环弧按环序排列（处理跨0：以扇区内最小环距为起点）
            var outerArc = outerBySector[s]
            if outerArc.isEmpty || holeBySector[s].isEmpty {
                warnings.append("sector \(s) has no vertices on one loop; increase vertex counts")
                continue
            }
            var innerArc = ringOrdered(holeBySector[s], count: hole.count, start: hole.start)
            // 与相邻扇区共享角点：外弧末端补下一扇区的首顶点（该角点两扇区共享，膜边只归前一扇区），内弧同理
            outerArc.append(nextOuter(outerArc.last!))
            let hk = { (v: Int) -> Int in hole.start + positiveModulo(v - hole.start, hole.count) }
            innerArc.append(hk(innerArc.last! + 1))
            let ids = outerArc + innerArc
            var dedup: [Int] = []
            for v in ids where dedup.last != v { dedup.append(v) }
            let name = "s\(s)"
            let area = PolygonMath.signedArea(of: positions, indices: dedup)
            if area <= 0 { throw MeshKitError.partitionFailed("sector \(name) polygon is not counter-clockwise (area \(area))") }
            let lam = overrides.lambdaStdByRegion[name] ?? options.defaultLambdaStd
            chambers.append(PlannedChamber(name: name, kind: .ringSector, vertexIDs: dedup, lambdaStd: lam,
                                           adjacentThroats: [], adjacentChambers: []))
            chambers[chambers.count - 1].lambdaStdExplicit = overrides.lambdaStdByRegion[name] != nil
        }
        for i in 0..<chambers.count {
            let prev = chambers[(i - 1 + chambers.count) % chambers.count].name
            let next = chambers[(i + 1) % chambers.count].name
            chambers[i].adjacentChambers = Array(Set([prev, next])).sorted()
        }
        var nz = nozzleThroat
        let nozzleSector = sectorIndex(nozzleAngle)
        nz.neighbors = [chambers.first { $0.name == "s\(nozzleSector)" }?.name ?? chambers[0].name]
        if let ci = chambers.firstIndex(where: { $0.name == nz.neighbors[0] }) { chambers[ci].adjacentThroats.append("nozzle") }
        return RegionPlan(positions: positions, loops: loops, chambers: chambers, throats: [nz], nozzle: nozzle,
                          skeletonFeet: feet, localWidths: widths, warnings: warnings)
    }

    /// 把同一环上的一组顶点按环序排列，起点取「前一个顶点不在组内」的那个。
    static func ringOrdered(_ ids: [Int], count: Int, start: Int) -> [Int] {
        let set = Set(ids)
        guard let first = ids.first(where: { !set.contains(start + positiveModulo($0 - start - 1, count)) }) else { return ids.sorted() }
        var out = [first]
        var v = first
        while out.count < ids.count {
            v = start + positiveModulo(v - start + 1, count)
            if set.contains(v) { out.append(v) } else { break }
        }
        return out
    }
}
