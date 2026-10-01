import Foundation
import BalloonCore

/// Separate preserving entry. Partitioner.partition and its resampler are unchanged.
/// Input uses a genuine consecutive six-point semantic nozzle path, not inferred row IDs.
public enum PreservingPartitioner {
    public struct Options: Equatable, Sendable {
        public let defaultLambdaStd: Double
        public let nozzleLambdaStd: Double
        public let throatRatio: Double
        public let minThroatEdges: Int
        public let throatWindowMeters: Double
        public let widthSmoothingRadiusMeters: Double
        public let ringHoleVisibility: Double
        public let sectorCount: Int
        public let geometryToleranceMeters: Double
        public let maximumVertices: Int
        public let maximumQuadraticPairs: Int
        public let maximumRegions: Int
        public let maximumRegionEdges: Int
        /// Deterministic work counter for bridge visibility edge predicates.
        public let maximumVisibilityChecks: Int
        public init(defaultLambdaStd: Double, nozzleLambdaStd: Double, throatRatio: Double,
                    minThroatEdges: Int, throatWindowMeters: Double, widthSmoothingRadiusMeters: Double,
                    ringHoleVisibility: Double, sectorCount: Int, geometryToleranceMeters: Double,
                    maximumVertices: Int, maximumQuadraticPairs: Int, maximumRegions: Int,
                    maximumRegionEdges: Int, maximumVisibilityChecks: Int) {
            self.defaultLambdaStd = defaultLambdaStd; self.nozzleLambdaStd = nozzleLambdaStd
            self.throatRatio = throatRatio; self.minThroatEdges = minThroatEdges
            self.throatWindowMeters = throatWindowMeters; self.widthSmoothingRadiusMeters = widthSmoothingRadiusMeters
            self.ringHoleVisibility = ringHoleVisibility; self.sectorCount = sectorCount
            self.geometryToleranceMeters = geometryToleranceMeters; self.maximumVertices = maximumVertices
            self.maximumQuadraticPairs = maximumQuadraticPairs; self.maximumRegions = maximumRegions
            self.maximumRegionEdges = maximumRegionEdges; self.maximumVisibilityChecks = maximumVisibilityChecks
        }
    }
    public struct Prepared {
        /// Plan ID space is normalized and cyclically rotated, never resampled.
        public let plan: RegionPlan
        public let newToOld: [Int]
        public let oldToNew: [Int]
    }
    public static func partition(outer: [Vector2], holes: [[Vector2]], nozzlePath: [Int],
                                 excludedOuterIDs: Set<Int>, outwardAxis: Vector2, options: Options) throws -> Prepared {
        guard outer.count >= 6, holes.allSatisfy({ $0.count >= 3 }),
              [options.defaultLambdaStd, options.nozzleLambdaStd, options.throatWindowMeters,
               options.geometryToleranceMeters].allSatisfy({ $0.isFinite && $0 > 0 }),
              options.widthSmoothingRadiusMeters.isFinite, options.widthSmoothingRadiusMeters >= 0,
              (options.geometryToleranceMeters * options.geometryToleranceMeters).isFinite,
              options.geometryToleranceMeters * options.geometryToleranceMeters > 0,
              options.throatRatio.isFinite, options.throatRatio > 0, options.throatRatio < 1,
              options.ringHoleVisibility.isFinite, options.ringHoleVisibility > 0, options.ringHoleVisibility <= 1,
              options.minThroatEdges >= 3, options.sectorCount >= 2,
              [options.maximumVertices, options.maximumQuadraticPairs, options.maximumRegions,
               options.maximumRegionEdges, options.maximumVisibilityChecks].allSatisfy({ $0 > 0 }),
              options.maximumRegions >= 2, options.sectorCount < options.maximumRegions, options.minThroatEdges < options.maximumVertices,
              outwardAxis.x.isFinite, outwardAxis.y.isFinite, outwardAxis.lengthSquared.isFinite,
              outwardAxis.lengthSquared > 0 else { throw MeshKitError.partitionFailed("invalid preserving parameters") }
        var total = 0
        for count in [outer.count] + holes.map(\.count) {
            guard count <= options.maximumVertices - total else { throw MeshKitError.partitionFailed("preserving vertex limit") }
            total += count
        }
        guard total <= options.maximumRegionEdges / 4, total <= options.maximumQuadraticPairs / total else { throw MeshKitError.partitionFailed("preserving quadratic limit") }
        guard options.sectorCount <= total else { throw MeshKitError.partitionFailed("preserving sector count exceeds available points") }
        let old = outer + holes.flatMap { $0 }
        guard old.allSatisfy({ $0.x.isFinite && $0.y.isFinite }), Set(nozzlePath).count == 6,
              nozzlePath.count == 6, nozzlePath.allSatisfy({ outer.indices.contains($0) }),
              excludedOuterIDs.allSatisfy({ outer.indices.contains($0) }) else { throw MeshKitError.partitionFailed("invalid preserving boundary") }
        let n = outer.count
        // Bound fourth-degree predicates and accumulation before any geometric operation.
        let magnitude = old.reduce(0.0) { max($0, abs($1.x), abs($1.y)) }
        guard magnitude > 0, (magnitude * 64).isFinite, pow(magnitude * 64, 4).isFinite else {
            throw MeshKitError.partitionFailed("preserving coordinate arithmetic limit")
        }
        let perimeter = try validateBoundary(outer: outer, holes: holes, epsilon: options.geometryToleranceMeters)
        guard options.throatWindowMeters < perimeter / 2, options.widthSmoothingRadiusMeters < perimeter / 2 else {
            throw MeshKitError.partitionFailed("width window exceeds preserving circumference")
        }
        var order = Array(outer.indices)
        if PolygonMath.signedArea(outer) < 0 { order.reverse() }
        var path = nozzlePath
        func follows(_ ids: [Int]) -> Bool {
            zip(ids, ids.dropFirst()).allSatisfy { a, b in
                guard let ai = order.firstIndex(of: a), let bi = order.firstIndex(of: b) else { return false }
                return (ai + 1) % n == bi
            }
        }
        if !follows(path) { path.reverse() }
        guard follows(path), let start = order.firstIndex(of: path[3]) else { throw MeshKitError.partitionFailed("semantic nozzle path is not consecutive") }
        order = Array(order[start...]) + Array(order[..<start])
        var loops = [LoopInfo(kind: .outer, start: 0, count: n)]
        var offset = n
        for hole in holes {
            var ids = Array(offset..<(offset + hole.count))
            if PolygonMath.signedArea(hole) > 0 { ids.reverse() }
            loops.append(LoopInfo(kind: .hole, start: order.count, count: hole.count)); order += ids
            offset += hole.count
        }
        let positions = order.map { old[$0] }
        guard PolygonMath.signedArea(of: positions, indices: Array(0..<n)) > 0 else { throw MeshKitError.partitionFailed("zero preserving outer area") }
        var inverse = Array(repeating: -1, count: total)
        for (new, oldID) in order.enumerated() { inverse[oldID] = new }
        let excluded = Set(excludedOuterIDs.map { inverse[$0] }).union([n - 3, n - 2, n - 1, 0, 1, 2])
        let axis = outwardAxis / outwardAxis.length
        let plan = try partitionRotated(positions: positions, loops: loops, excluded: excluded, axis: axis, options: options)
        guard plan.chambers.count + plan.throats.count <= options.maximumRegions else { throw MeshKitError.partitionFailed("preserving region limit") }
        var edges = 0
        for ids in plan.chambers.map(\.vertexIDs) + plan.throats.map(\.vertexIDs) {
            guard ids.count <= options.maximumRegionEdges - edges else { throw MeshKitError.partitionFailed("preserving region edge limit") }
            edges += ids.count
        }
        return Prepared(plan: plan, newToOld: order, oldToNew: inverse)
    }
    private static func partitionRotated(positions: [Vector2], loops: [LoopInfo], excluded: Set<Int>, axis: Vector2,
                                         options: Options) throws -> RegionPlan {
        let n = loops[0].count
        let loopTuples = loops.map { (start: $0.start, count: $0.count) }
        var warnings: [String] = []

        // Six actual semantic points have already been verified and cyclically rotated here.
        let nozzleIDs = [n - 3, n - 2, n - 1, 0, 1, 2]
        
        let nozzle = NozzleIndices(regionName: "nozzle", vertices: nozzleIDs, lips: [n - 1, 0], knot: [n - 2, 1], axis: axis)
        let nozzleLambda = options.nozzleLambdaStd
        let nozzleThroat = PlannedThroat(name: "nozzle", vertexIDs: nozzleIDs, sideRanges: [(n - 3)...(n - 1), 0...2],
                                         neighbors: [], lambdaStd: nozzleLambda, isNozzle: true)

        // 局部宽度与骨架脚点（外环）
        var widths = [Double](repeating: 0, count: n)
        var feet = [Vector2](repeating: .zero, count: n)
        var hitEdge = [Int](repeating: -1, count: n)
        var fallbackWidth = 0.0
        for i in 0..<n {
            if let c = try inwardChord(positions, loops: loopTuples, index: i, epsilon: options.geometryToleranceMeters) {
                widths[i] = c.width
                feet[i] = positions[i] * 0.5 + c.hit * 0.5
                hitEdge[i] = c.edge
                fallbackWidth = max(fallbackWidth, c.width)
            }
        }
        guard fallbackWidth.isFinite, fallbackWidth > 0 else { throw MeshKitError.partitionFailed("no finite preserving inward width") }
        for i in 0..<n where hitEdge[i] < 0 {
            widths[i] = fallbackWidth
            feet[i] = positions[i]
        }

        // 有孔**且确实是环形体**才走扇区模式（决策171）。判据是「环形度」而不是「有没有孔」：
        // 环形体的每个外环顶点向内看过去都是孔，团块上的小孔只有它附近那一小段看得见。
        // `hitEdge[i]`记的正是内向弦打在哪条边上，直接拿它统计即可，不需要额外几何计算。
        if loops.count > 1 {
            let holeStart = loops.first(where: { $0.kind == .hole })?.start ?? Int.max
            var seen = 0.0, hitsHole = 0.0
            for i in 0..<n where hitEdge[i] >= 0 && !excluded.contains(i) {
                let weight = (positions[i].distance(to: positions[(i - 1 + n) % n]) + positions[i].distance(to: positions[(i + 1) % n])) / 2
                seen += weight
                if hitEdge[i] >= holeStart { hitsHole += weight }
            }
            let ringness = seen > 0 ? hitsHole / seen : 0
            if ringness >= options.ringHoleVisibility {
                let plan = try sectorPartition(positions: positions, loops: loops, nozzle: nozzle, nozzleThroat: nozzleThroat,
                                               options: options, feet: feet, widths: widths, warnings: &warnings)
                return plan
            }
            warnings.append(String(format: "ringness %.3f < %.3f: 按团块划分，孔顶点归入最近的腔",
                                   ringness, options.ringHoleVisibility))
        }

        // 喉道检测
        let sides = try detectThroats(positions: positions, widths: widths, hitEdge: hitEdge,
                                     excluded: excluded, options: options)
        guard sides.count <= (options.maximumRegions - 2) / 3 else { throw MeshKitError.partitionFailed("preserving region limit") }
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
            let lam = options.defaultLambdaStd
            chambers.append(PlannedChamber(name: name, kind: .blob, vertexIDs: dedup, lambdaStd: lam, adjacentThroats: [], adjacentChambers: []))
            chambers[chambers.count - 1].lambdaStdExplicit = true
        }
        var visibilityChecks = 0, visibilityExhausted = false
        func visible(_ a: Int, _ b: Int, positions: [Vector2], loops: [LoopInfo], paths: [[Int]], epsilon: Double) -> Bool {
            let count = loops.reduce(0) { $0 + $1.count } + paths.reduce(0) { $0 + $1.count }
            guard count <= options.maximumVisibilityChecks - visibilityChecks else { visibilityExhausted = true; return false }
            visibilityChecks += count
            return chordVisible(a, b, positions: positions, loops: loops, paths: paths, epsilon: epsilon)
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
                            if d < bestDistance && pointInside((positions[v] + positions[h]) / 2, indices: ch.vertexIDs, positions: positions) && visible(v, h, positions: positions, loops: loops, paths: chambers.map(\.vertexIDs), epsilon: options.geometryToleranceMeters) {
                                bestDistance = d; bestChamber = ci; bestOuterIndex = oi; bestHoleIndex = hi
                            }
                        }
                    }
                }
                guard !visibilityExhausted else { throw MeshKitError.partitionFailed("preserving visibility check limit") }
                guard bestDistance.isFinite else { throw MeshKitError.partitionFailed("no visible hole bridge") }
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
            let lam = options.defaultLambdaStd
            let area = PolygonMath.signedArea(of: positions, indices: ids)
            if !area.isFinite || area <= 0 { throw MeshKitError.partitionFailed("throat \(name) polygon is not counter-clockwise") }
            throats.append(PlannedThroat(name: name, vertexIDs: ids, sideRanges: [a.start...(a.start + a.count - 1), b.start...(b.start + b.count - 1)],
                                         neighbors: neighbors, lambdaStd: lam, isNozzle: false))
            for nb in neighbors {
                if let ci = chambers.firstIndex(where: { $0.name == nb }) { chambers[ci].adjacentThroats.append(name) }
            }
        }
        // 气嘴邻腔
        var nozzleThroatFinal = nozzleThroat
        if let bn = blocks.firstIndex(where: { $0.throat == -1 }) {
            nozzleThroatFinal.neighbors = [chamberNameOfArc[arcBefore(bn)]]
        }
        guard let neighbor = nozzleThroatFinal.neighbors.first,
              let ci = chambers.firstIndex(where: { $0.name == neighbor }) else {
            throw MeshKitError.partitionFailed("missing actual nozzle neighbor")
        }
        chambers[ci].adjacentThroats.append("nozzle")
        throats.append(nozzleThroatFinal)
        for ch in chambers where !PolygonMath.signedArea(of: positions, indices: ch.vertexIDs).isFinite || PolygonMath.signedArea(of: positions, indices: ch.vertexIDs) <= 0 {
            throw MeshKitError.partitionFailed("chamber \(ch.name) polygon is not counter-clockwise")
        }
        return RegionPlan(positions: positions, loops: loops, chambers: chambers, throats: throats, nozzle: nozzle,
                          skeletonFeet: feet, localWidths: widths, warnings: warnings)
    }

    private static func sectorPartition(positions: [Vector2], loops: [LoopInfo], nozzle: NozzleIndices, nozzleThroat: PlannedThroat,
                                options: Options, feet: [Vector2], widths: [Double],
                                warnings: inout [String]) throws -> RegionPlan {
        let outerLoop = loops[0]
        let n = outerLoop.count
        guard let hole = loops.first(where: { $0.kind == .hole }) else { throw MeshKitError.partitionFailed("no hole") }
        guard loops.count == 2 else { throw MeshKitError.partitionFailed("preserving sectors require exactly one hole") }
        let sectors = options.sectorCount
        guard sectors <= n - 4, sectors <= hole.count else { throw MeshKitError.partitionFailed("preserving sector count exceeds available points") }
        var hc = Vector2.zero
        for k in 0..<hole.count { hc += positions[hole.start + k] / Double(hole.count) }
        guard hc.x.isFinite, hc.y.isFinite, pointInside(hc, indices: Array(hole.start..<(hole.start + hole.count)), positions: positions) else {
            throw MeshKitError.partitionFailed("preserving sector center is not inside driving hole")
        }
        func angle(_ p: Vector2) -> Double { atan2(p.y - hc.y, p.x - hc.x) }
        // 扇区边界角：让气嘴所在方向位于某扇区中央
        let nozzleAngle = angle((positions[n - 1] + positions[0]) * 0.5)
        let step = 2 * Double.pi / Double(sectors)
        let base = nozzleAngle - step / 2
        func sectorIndex(_ a: Double) throws -> Int {
            var d = a - base
            d = d - 2 * Double.pi * floor(d / (2 * Double.pi))
            let index = floor(d / step)
            guard index.isFinite, index >= 0, index < Double(Int.max) else { throw MeshKitError.partitionFailed("nonfinite preserving sector index") }
            return min(Int(index), sectors - 1)
        }
        let nozzleInterior = Set([n - 2, n - 1, 0, 1])
        // 外环：沿环行走（跳过气嘴内部顶点），按扇区切成连续弧
        let outerSectorOf = try (0..<n).map { try sectorIndex(angle(positions[$0])) }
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
        guard outerBySector.flatMap({ $0 }).count == n - nozzleInterior.count else {
            throw MeshKitError.partitionFailed("noncontiguous preserving outer sectors")
        }
        var holeBySector = [[Int]](repeating: [], count: sectors)
        for k in 0..<hole.count {
            let v = hole.start + k
            holeBySector[try sectorIndex(angle(positions[v]))].append(v)
        }
        var chambers: [PlannedChamber] = []
        for s in 0..<sectors {
            // 外环弧按环序排列（处理跨0：以扇区内最小环距为起点）
            var outerArc = outerBySector[s]
            if outerArc.isEmpty || holeBySector[s].isEmpty {
                throw MeshKitError.partitionFailed("preserving sector lacks boundary vertices")
            }
            var innerArc = Partitioner.ringOrdered(holeBySector[s], count: hole.count, start: hole.start)
            guard innerArc.count == holeBySector[s].count else { throw MeshKitError.partitionFailed("noncontiguous preserving hole sector") }
            // 与相邻扇区共享角点：外弧末端补下一扇区的首顶点（该角点两扇区共享，膜边只归前一扇区），内弧同理
            outerArc.append(nextOuter(outerArc.last!))
            let hk = { (v: Int) -> Int in hole.start + positiveModulo(v - hole.start, hole.count) }
            innerArc.append(hk(innerArc.last! + 1))
            let ids = outerArc + innerArc
            var dedup: [Int] = []
            for v in ids where dedup.last != v { dedup.append(v) }
            let name = "s\(s)"
            let area = PolygonMath.signedArea(of: positions, indices: dedup)
            if !area.isFinite || area <= 0 { throw MeshKitError.partitionFailed("sector \(name) polygon is not counter-clockwise (area \(area))") }
            let lam = options.defaultLambdaStd
            chambers.append(PlannedChamber(name: name, kind: .ringSector, vertexIDs: dedup, lambdaStd: lam,
                                           adjacentThroats: [], adjacentChambers: []))
            chambers[chambers.count - 1].lambdaStdExplicit = true
        }
        for i in 0..<chambers.count {
            let prev = chambers[(i - 1 + chambers.count) % chambers.count].name
            let next = chambers[(i + 1) % chambers.count].name
            chambers[i].adjacentChambers = Array(Set([prev, next])).sorted()
        }
        var nz = nozzleThroat
        let nozzleSector = try sectorIndex(nozzleAngle)
        nz.neighbors = [chambers.first { $0.name == "s\(nozzleSector)" }?.name ?? chambers[0].name]
        if let ci = chambers.firstIndex(where: { $0.name == nz.neighbors[0] }) { chambers[ci].adjacentThroats.append("nozzle") }
        return RegionPlan(positions: positions, loops: loops, chambers: chambers, throats: [nz], nozzle: nozzle,
                          skeletonFeet: feet, localWidths: widths, warnings: warnings)
    }


    /// Physical-distance smoothing of diagnostic widths only. No boundary point is moved or replaced.
    private static func detectThroats(positions: [Vector2], widths: [Double], hitEdge: [Int],
                                      excluded: Set<Int>, options: Options) throws -> [[ClosedRange<Int>]] {
        let n = widths.count
        var station = [Double](repeating: 0, count: n), weights = [Double](repeating: 0, count: n)
        var perimeter = 0.0
        for i in 0..<n {
            station[i] = perimeter
            let length = positions[i].distance(to: positions[(i + 1) % n])
            guard length.isFinite, length > options.geometryToleranceMeters else { throw MeshKitError.partitionFailed("short preserving boundary edge") }
            perimeter += length
            weights[i] += length / 2; weights[(i + 1) % n] += length / 2
        }
        guard perimeter.isFinite, options.throatWindowMeters < perimeter / 2,
              options.widthSmoothingRadiusMeters < perimeter / 2 else { throw MeshKitError.partitionFailed("width window exceeds preserving circumference") }
        var smooth = widths
        if options.widthSmoothingRadiusMeters > 0 {
            for i in 0..<n where !excluded.contains(i) {
                var sum = 0.0, mass = 0.0
                for j in 0..<n where !excluded.contains(j) {
                    let delta = abs(station[j] - station[i])
                    if min(delta, perimeter - delta) <= options.widthSmoothingRadiusMeters {
                        sum += widths[j] * weights[j]; mass += weights[j]
                    }
                }
                guard mass > 0, sum.isFinite else { throw MeshKitError.partitionFailed("invalid preserving width smoothing") }
                smooth[i] = sum / mass
            }
        }
        var low = [Bool](repeating: false, count: n)
        for i in 0..<n where !excluded.contains(i) {
            var left = 0.0, right = 0.0
            for j in 0..<n where j != i && !excluded.contains(j) {
                let forward = station[j] >= station[i] ? station[j] - station[i] : perimeter + station[j] - station[i]
                if forward <= options.throatWindowMeters { right = max(right, smooth[j]) }
                if perimeter - forward <= options.throatWindowMeters { left = max(left, smooth[j]) }
            }
            low[i] = smooth[i] < options.throatRatio * min(left, right)
        }
        var runs: [[Int]] = [], visited = Set<Int>()
        for start in 0..<n where low[start] && !visited.contains(start) {
            var first = start
            while low[(first - 1 + n) % n] && (first - 1 + n) % n != start { first = (first - 1 + n) % n }
            var run: [Int] = [], v = first
            while low[v] && !visited.contains(v) {
                visited.insert(v); run.append(v); v = (v + 1) % n
            }
            runs.append(run)
        }
        var used = Set<Int>(), pairs: [[ClosedRange<Int>]] = []
        for ri in runs.indices where !used.contains(ri) {
            let run = runs[ri], edge = hitEdge[run[run.count / 2]]
            guard edge >= 0, edge < n,
                  let other = runs.indices.first(where: { $0 != ri && !used.contains($0) && (runs[$0].contains(edge) || runs[$0].contains((edge + 1) % n)) }) else { continue }
            var a = run, b = runs[other]
            func expand(_ side: inout [Int]) throws {
                while side.count - 1 < options.minThroatEdges {
                    let before = (side.first! - 1 + n) % n, after = (side.last! + 1) % n
                    guard !excluded.contains(before) || !excluded.contains(after), side.count < n else { throw MeshKitError.partitionFailed("throat side cannot meet explicit edge minimum") }
                    if !excluded.contains(before) { side.insert(before, at: 0) }
                    if side.count - 1 < options.minThroatEdges && !excluded.contains(after) { side.append(after) }
                }
            }
            try expand(&a); try expand(&b)
            guard a.first! <= a.last!, b.first! <= b.last! else { throw MeshKitError.partitionFailed("preserving throat wraps semantic lip origin") }
            let ar = a.first!...a.last!, br = b.first!...b.last!
            pairs.append(ar.lowerBound < br.lowerBound ? [ar, br] : [br, ar])
            used.insert(ri); used.insert(other)
        }
        // A detected unpaired narrowing is not silently certified as a complete single chamber.
        if runs.indices.contains(where: { !used.contains($0) }) { throw MeshKitError.partitionFailed("unpaired preserving narrowing") }
        return pairs
    }
    private static func pointInside(_ p: Vector2, indices: [Int], positions: [Vector2]) -> Bool {
        var result = false
        for i in indices.indices {
            let a = positions[indices[i]], b = positions[indices[(i + 1) % indices.count]]
            if (a.y > p.y) != (b.y > p.y), p.x < a.x + (p.y - a.y) / (b.y - a.y) * (b.x - a.x) { result.toggle() }
        }
        return result
    }
    private static func chordVisible(_ a: Int, _ b: Int, positions: [Vector2], loops: [LoopInfo], paths: [[Int]], epsilon: Double) -> Bool {
        let p = positions[a], q = positions[b], midpoint = (p + q) / 2
        guard p.distance(to: q) > epsilon, Triangulator.insideMaterial(midpoint, positions, loops: loops) else { return false }
        let all = loops.map { Array($0.start..<($0.start + $0.count)) } + paths
        for ids in all {
            for i in ids.indices {
                let c = ids[i], d = ids[(i + 1) % ids.count]
                if Set([a, b]) == Set([c, d]) { continue }
                let shared = Set([a, b]).intersection([c, d])
                if !shared.isEmpty {
                    let other = shared.contains(c) ? d : c
                    if segmentDistance(positions[other], p, q) <= epsilon { return false }
                    continue
                }
                let r = positions[c], s = positions[d]
                let pq = q - p, rs = s - r
                let x = pq.cross(r - p), y = pq.cross(s - p), z = rs.cross(p - r), w = rs.cross(q - r)
                if ((x > 0 && y < 0) || (x < 0 && y > 0)) && ((z > 0 && w < 0) || (z < 0 && w > 0)) { return false }
                if segmentDistance(r, p, q) <= epsilon || segmentDistance(s, p, q) <= epsilon || segmentDistance(p, r, s) <= epsilon || segmentDistance(q, r, s) <= epsilon { return false }
            }
        }
        return true
    }


    private static func segmentDistance(_ p: Vector2, _ a: Vector2, _ b: Vector2) -> Double {
        let e = b - a, length = e.lengthSquared
        guard length.isFinite, length > 0 else { return p.distance(to: a) }
        let t = min(1, max(0, (p - a).dot(e) / length))
        return p.distance(to: a + e * t)
    }
    private static func segmentsTouch(_ a: Vector2, _ b: Vector2, _ c: Vector2, _ d: Vector2, epsilon: Double) -> Bool {
        let ab = b - a, cd = d - c
        let x = ab.cross(c - a), y = ab.cross(d - a), z = cd.cross(a - c), w = cd.cross(b - c)
        if ((x > 0 && y < 0) || (x < 0 && y > 0)) && ((z > 0 && w < 0) || (z < 0 && w > 0)) { return true }
        return min(segmentDistance(c, a, b), segmentDistance(d, a, b), segmentDistance(a, c, d), segmentDistance(b, c, d)) <= epsilon
    }
    /// Reject malformed public inputs before they can reach ray arithmetic or angular allocation.
    private static func validateBoundary(outer: [Vector2], holes: [[Vector2]], epsilon: Double) throws -> Double {
        let rings = [outer] + holes
        var outerPerimeter = 0.0
        for (ri, ring) in rings.enumerated() {
            let area = PolygonMath.signedArea(ring)
            guard area.isFinite, abs(area) > epsilon * epsilon else { throw MeshKitError.partitionFailed("degenerate preserving loop") }
            for i in ring.indices {
                let j = (i + 1) % ring.count, k = (i + 2) % ring.count
                let edge = ring[j] - ring[i], next = ring[k] - ring[j]
                guard edge.lengthSquared.isFinite, edge.length > epsilon else { throw MeshKitError.partitionFailed("short preserving boundary edge") }
                if ri == 0 { outerPerimeter += edge.length }
                if abs(edge.cross(next)) <= epsilon * (edge.length + next.length), edge.dot(next) < 0 { throw MeshKitError.partitionFailed("backtracking preserving boundary") }
                for m in ring.indices where m > i {
                    let nextM = (m + 1) % ring.count
                    if m == j || nextM == i { continue }
                    if segmentsTouch(ring[i], ring[j], ring[m], ring[nextM], epsilon: epsilon) { throw MeshKitError.partitionFailed("self touching preserving boundary") }
                }
            }
            for other in 0..<ri {
                for i in ring.indices { for j in rings[other].indices {
                    if segmentsTouch(ring[i], ring[(i + 1) % ring.count], rings[other][j], rings[other][(j + 1) % rings[other].count], epsilon: epsilon) { throw MeshKitError.partitionFailed("touching preserving loops") }
                } }
            }
        }
        let old = outer + holes.flatMap { $0 }, outerIDs = Array(outer.indices)
        var offset = outer.count, earlierHoles: [[Int]] = []
        for hole in holes {
            let ids = Array(offset..<(offset + hole.count))
            guard pointInside(hole[0], indices: outerIDs, positions: old) else { throw MeshKitError.partitionFailed("preserving hole outside outer boundary") }
            for earlier in earlierHoles {
                guard !pointInside(hole[0], indices: earlier, positions: old), !pointInside(old[earlier[0]], indices: ids, positions: old) else { throw MeshKitError.partitionFailed("nested preserving holes") }
            }
            earlierHoles.append(ids); offset += hole.count
        }
        guard outerPerimeter.isFinite, outerPerimeter > 0 else { throw MeshKitError.partitionFailed("nonfinite preserving perimeter") }
        return outerPerimeter
    }
    /// Average normalized incident tangents so source sampling density does not rotate the normal.
    /// All tolerances derive from the caller's meter tolerance; no resampling constants are reused.
    private static func inwardChord(_ pts: [Vector2], loops: [(start: Int, count: Int)], index i: Int,
                                    epsilon: Double) throws -> (width: Double, hit: Vector2, edge: Int)? {
        guard let li = loops.firstIndex(where: { i >= $0.start && i < $0.start + $0.count }) else { throw MeshKitError.partitionFailed("missing preserving ray loop") }
        let loop = loops[li], k = i - loop.start
        let before = pts[i] - pts[loop.start + (k - 1 + loop.count) % loop.count]
        let after = pts[loop.start + (k + 1) % loop.count] - pts[i]
        let tangent = before / before.length + after / after.length
        guard tangent.length.isFinite, tangent.length > epsilon / min(before.length, after.length) else { throw MeshKitError.partitionFailed("unstable preserving inward normal") }
        let direction = Vector2(x: -tangent.y, y: tangent.x) / tangent.length
        var best: (Double, Int)?
        for lp in loops {
            for edge in 0..<lp.count {
                let a = lp.start + edge, b = lp.start + (edge + 1) % lp.count
                if a == i || b == i { continue }
                if lp.start == loop.start {
                    let delta = (a - loop.start - k + loop.count) % loop.count
                    if delta <= 1 || delta >= loop.count - 2 { continue }
                }
                let e = pts[b] - pts[a], denominator = direction.cross(e)
                if abs(denominator) <= epsilon { continue }
                let displacement = pts[a] - pts[i]
                let t = displacement.cross(e) / denominator, u = displacement.cross(direction) / denominator
                guard t.isFinite, u.isFinite else { throw MeshKitError.partitionFailed("nonfinite preserving ray intersection") }
                let edgeTolerance = epsilon / e.length
                if t > epsilon && u >= -edgeTolerance && u <= 1 + edgeTolerance && (best == nil || t < best!.0) { best = (t, a) }
            }
        }
        guard let (width, edge) = best else { return nil }
        let hit = pts[i] + direction * width
        guard hit.x.isFinite, hit.y.isFinite else { throw MeshKitError.partitionFailed("nonfinite preserving ray hit") }
        return (width, hit, edge)
    }
}
