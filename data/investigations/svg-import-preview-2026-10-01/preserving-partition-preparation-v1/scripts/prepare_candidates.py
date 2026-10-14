from pathlib import Path
import difflib, hashlib
root=Path('~/Documents/Dev/BalloonSpace')
out=root/'data/investigations/svg-import-preview-2026-10-01/preserving-partition-preparation-v1'
s=(root/'Sources/BalloonMeshKit/Partitioner.swift').read_text()
core=s[s.index('        let loopTuples ='):s.index('    // MARK: - 喉道检测')]
core=core.replace('input.nozzle.direction', 'axis')
core=core.replace('let axis = axis.normalized(or: Vector2(x: 0, y: -1))','')
core=core.replace('overrides.lambdaStdByRegion["nozzle"] ?? options.nozzleLambdaStd','options.nozzleLambdaStd')
core=core.replace('let forced = overrides.forceSectorPartition\n            if forced ?? (ringness >= options.ringHoleVisibility)', 'if ringness >= options.ringHoleVisibility')
core=core.replace('sectorPartition(positions:', 'sectorPartition(positions:')
core=core.replace('overrides: overrides, options: options, feet:', 'options: options, feet:')
a=core.index('        var sides: [[ClosedRange<Int>]] = []')
b=core.index('        // 喉道每侧膜边数检查',a)
core=core[:a]+'''        let sides = try detectThroats(positions: positions, widths: widths, hitEdge: hitEdge,
                                     excluded: excluded, options: options)
        guard sides.count <= (options.maximumRegions - 2) / 3 else { throw MeshKitError.partitionFailed("preserving region limit") }
'''+core[b:]
core=core.replace('overrides.lambdaStdByRegion[name] ?? options.defaultLambdaStd','options.defaultLambdaStd').replace('overrides.lambdaStdByRegion[name] != nil','true')
# no appendage merge: preserve two real chambers instead of replacing geometry with an assumed contiguous block.
a=core.index('        // 末端附肢')
b=core.index('        // 气嘴邻腔',a)
core=core[:a]+core[b:]
core=core.replace('var seen = 0, hitsHole = 0', 'var seen = 0.0, hitsHole = 0.0')
core=core.replace('for i in 0..<n where hitEdge[i] >= 0 {','for i in 0..<n where hitEdge[i] >= 0 && !excluded.contains(i) {')
core=core.replace('                seen += 1\n                if hitEdge[i] >= holeStart { hitsHole += 1 }', '                let weight = (positions[i].distance(to: positions[(i - 1 + n) % n]) + positions[i].distance(to: positions[(i + 1) % n])) / 2\n                seen += weight\n                if hitEdge[i] >= holeStart { hitsHole += weight }')
core=core.replace('Double(hitsHole) / Double(seen)', 'hitsHole / seen')
core=core.replace('                return plan','                return plan')
# visible keyhole bridge candidates, not merely nearest vertices.
core=core.replace('                            if d < bestDistance {','                            if d < bestDistance && pointInside((positions[v] + positions[h]) / 2, indices: ch.vertexIDs, positions: positions) && visible(v, h, positions: positions, loops: loops, paths: chambers.map(\\.vertexIDs), epsilon: options.geometryToleranceMeters) {')
core=core.replace('                // 孔环从桥接点', '                guard bestDistance.isFinite else { throw MeshKitError.partitionFailed("no visible hole bridge") }\n                // 孔环从桥接点')
# Complete nozzle adjacency is required by Builder.
core=core.replace('        throats.append(nozzleThroatFinal)','''        guard let neighbor = nozzleThroatFinal.neighbors.first,
              let ci = chambers.firstIndex(where: { $0.name == neighbor }) else {
            throw MeshKitError.partitionFailed("missing actual nozzle neighbor")
        }
        chambers[ci].adjacentThroats.append("nozzle")
        throats.append(nozzleThroatFinal)''')
header='''import Foundation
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
              options.throatRatio.isFinite, options.throatRatio > 0, options.throatRatio < 1,
              options.ringHoleVisibility.isFinite, options.ringHoleVisibility > 0, options.ringHoleVisibility <= 1,
              options.minThroatEdges >= 1, options.sectorCount >= 2,
              [options.maximumVertices, options.maximumQuadraticPairs, options.maximumRegions,
               options.maximumRegionEdges, options.maximumVisibilityChecks].allSatisfy({ $0 > 0 }),
              options.maximumRegions >= 2, options.sectorCount < options.maximumRegions, options.minThroatEdges < options.maximumVertices,
              outwardAxis.x.isFinite, outwardAxis.y.isFinite, outwardAxis.lengthSquared.isFinite,
              outwardAxis.lengthSquared > 0 else { throw MeshKitError.partitionFailed("invalid preserving parameters") }
        var total = 0
        for count in [outer.count] + holes.map(\\.count) {
            guard count <= options.maximumVertices - total else { throw MeshKitError.partitionFailed("preserving vertex limit") }
            total += count
        }
        guard total <= options.maximumRegionEdges / 4, total <= options.maximumQuadraticPairs / total else { throw MeshKitError.partitionFailed("preserving quadratic limit") }
        let old = outer + holes.flatMap { $0 }
        guard old.allSatisfy({ $0.x.isFinite && $0.y.isFinite }), Set(nozzlePath).count == 6,
              nozzlePath.count == 6, nozzlePath.allSatisfy({ outer.indices.contains($0) }),
              excludedOuterIDs.allSatisfy({ outer.indices.contains($0) }) else { throw MeshKitError.partitionFailed("invalid preserving boundary") }
        let n = outer.count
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
        let plan = try partitionRotated(positions: positions, loops: loops, excluded: excluded, axis: outwardAxis, options: options)
        guard plan.chambers.count + plan.throats.count <= options.maximumRegions else { throw MeshKitError.partitionFailed("preserving region limit") }
        var edges = 0
        for ids in plan.chambers.map(\\.vertexIDs) + plan.throats.map(\\.vertexIDs) {
            guard ids.count <= options.maximumRegionEdges - edges else { throw MeshKitError.partitionFailed("preserving region edge limit") }
            edges += ids.count
        }
        return Prepared(plan: plan, newToOld: order, oldToNew: inverse)
    }
    private static func partitionRotated(positions: [Vector2], loops: [LoopInfo], excluded: Set<Int>, axis: Vector2,
                                         options: Options) throws -> RegionPlan {
        let n = loops[0].count
'''
# Invoke module internal chord; retain original geometry arithmetic.
core=core.replace('inwardChord(positions','Partitioner.inwardChord(positions')
# Count bridge checks via local throwing closure delegated to geometric helper.
core=core.replace('        // 孔环顶点归属', '''        var visibilityChecks = 0, visibilityExhausted = false
        func visible(_ a: Int, _ b: Int, positions: [Vector2], loops: [LoopInfo], paths: [[Int]], epsilon: Double) -> Bool {
            let count = loops.reduce(0) { $0 + $1.count } + paths.reduce(0) { $0 + $1.count }
            guard count <= options.maximumVisibilityChecks - visibilityChecks else { visibilityExhausted = true; return false }
            visibilityChecks += count
            return chordVisible(a, b, positions: positions, loops: loops, paths: paths, epsilon: epsilon)
        }
        // 孔环顶点归属''')
# Stop before keyhole insert if count budget is exhausted (no accidental fallback bridge).
core=core.replace('guard bestDistance.isFinite else', 'guard !visibilityExhausted, bestDistance.isFinite else')
sector=s[s.index('    static func sectorPartition'):s.index('    /// 把同一环上的一组顶点')]
sector=sector.replace('static func sectorPartition','private static func sectorPartition').replace('overrides: PartitionOverrides, options: Options','options: Options')
sector=sector.replace('if loops.count > 2 { warnings.append("multiple holes: only the first hole drives sector partition") }','guard loops.count == 2 else { throw MeshKitError.partitionFailed("preserving sectors require exactly one hole") }')
sector=sector.replace('overrides.sectorCount ?? (n >= 96 ? 6 : 4)','options.sectorCount')
sector=sector.replace('overrides.lambdaStdByRegion[name] ?? options.defaultLambdaStd','options.defaultLambdaStd').replace('overrides.lambdaStdByRegion[name] != nil','true')
sector=sector.replace('ringOrdered(holeBySector[s], count: hole.count, start: hole.start)','Partitioner.ringOrdered(holeBySector[s], count: hole.count, start: hole.start)')
sector=sector.replace('                warnings.append("sector \\(s) has no vertices on one loop; increase vertex counts")\n                continue','                throw MeshKitError.partitionFailed("preserving sector lacks boundary vertices")')
# Reject more than one run per angular sector; all original vertices must be consumed.
sector=sector.replace('        var holeBySector', '''        guard outerBySector.flatMap({ $0 }).count == n - nozzleInterior.count else {
            throw MeshKitError.partitionFailed("noncontiguous preserving outer sectors")
        }
        var holeBySector''')
sector=sector.replace('            // 与相邻扇区共享角点', '''            guard innerArc.count == holeBySector[s].count else { throw MeshKitError.partitionFailed("noncontiguous preserving hole sector") }
            // 与相邻扇区共享角点''')
(out/'candidates/PreservingPartitioner.swift').write_text(header+core+sector+'\n'+(out/'scripts/helpers.swift.txt').read_text()+'\n}\n')
# Add lossless side ID path support to Builder without changing old range path.
b=(root/'Sources/BalloonSpace/CustomShapeStandardMeshBuilder.swift').read_text()
c=b.replace('        let nozzleNeighbor: String\n','        let nozzleNeighbor: String\n        var nonNozzleSideVertexIDs: [String: [[Int]]] = [:]\n')
c=c.replace('        let nb = try boundedSum', '''        _ = try boundedSum(specification.nonNozzleSideVertexIDs.values.flatMap { $0.map(\\.count) }, limit: limits.regionEdges)
        guard Set(specification.nonNozzleSideVertexIDs.keys).isSubset(of: Set(specification.nonNozzleThroats.map(\\.name))) else { throw PreparationError.invalidRegions }
        let nb = try boundedSum''')
c=c.replace('guard !throats[i].isNozzle, !throats[i].sideRanges.isEmpty else', 'guard !throats[i].isNozzle, !throats[i].sideRanges.isEmpty || specification.nonNozzleSideVertexIDs[throats[i].name] != nil else')
c=c.replace('            for oldRange in throats[i].sideRanges {','''            if let sides = specification.nonNozzleSideVertexIDs[throats[i].name] {
                guard sides.count == 2 else { throw PreparationError.invalidRegions }
                for side in sides {
                    guard side.count >= 2, Set(side).count == side.count,
                          side.allSatisfy({ $0 >= 0 && $0 < boundary.outer.count }) else { throw PreparationError.invalidRegions }
                    var mapped = side.map { oldToNew[$0] }
                    if mapped.first! > mapped.last! { mapped.reverse() }
                    guard zip(mapped, mapped.dropFirst()).allSatisfy({ $0.1 == $0.0 + 1 }),
                          mapped.allSatisfy({ throats[i].vertexIDs.contains($0) }) else { throw PreparationError.invalidRegions }
                    ranges.append(mapped.first!...mapped.last!)
                }
            } else { for oldRange in throats[i].sideRanges {''')
c=c.replace('            throats[i].sideRanges = ranges','            }\n            throats[i].sideRanges = ranges')
(out/'candidates/CustomShapeStandardMeshBuilder.diff').write_text(''.join(difflib.unified_diff(b.splitlines(True),c.splitlines(True),fromfile='a/Sources/BalloonSpace/CustomShapeStandardMeshBuilder.swift',tofile='b/Sources/BalloonSpace/CustomShapeStandardMeshBuilder.swift')))
(out/'candidates/CustomShapeStandardMeshBuilder.swift').write_text(c)
(out/'SOURCE_SHA256.txt').write_text('\n'.join(f'{hashlib.sha256((root/p).read_bytes()).hexdigest()}  {p}' for p in ['Sources/BalloonMeshKit/Partitioner.swift','Sources/BalloonSpace/CustomShapeStandardMeshBuilder.swift','Sources/BalloonSpace/CustomShapeStandardNeckBoundary.swift'])+'\n')
