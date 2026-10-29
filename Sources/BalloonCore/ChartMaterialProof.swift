#if (BALLOON_SELECTED_HOLE_CHART_DIAGNOSTIC_CPU_V2) || BALLOON_DONUT_PRODUCT_PREPARATION
import Foundation

// SOURCE ONLY. CPU factorized successor; no clipped cells, source-atlas product,
// captured answers, renderer wiring or GPU compatibility. The native caller must
// certify the actual complete world/UV representations and simple patch ring.
// The private prepared MaterialSource token remains the original atlas authority.
enum ChartMaterialProof {
    typealias Q = BoundedRational
    static let version = "factorized-independent-chart-original-material/1"
    static let canonicalVersion = "normalized-parabola-exact/1"
    static let gridVersion: UInt64 = 1
    static let exactConversionVersion: UInt64 = 1
    static let diagnosticWorkLimit = 500_000
    // One authoritative table serves phase issuance and capacity text census.
    static let phaseNames = [
        "original-logical-ingress",
        "normalized-parabola-and-two-canonical-partitions",
        "complete-closed-atlas-bounds-scan",
        "factorized-source-affine-records-and-exact-UV-area",
        "exact-selected-patch-and-positive-omitted-support",
        "source-token-bound-atlas-area-view",
        "closed-eight-by-eight-grid",
        "immutable-world-canonical-references",
    ]
    static let queryWorkLimit = 4096
    static let maximumRing = 96
    static let maximumSource = 94
    enum Refusal: String, Error {
        case dimensions, indices, nonfinite, sourceToken, canonicalDomain
        case canonicalTopology, canonicalCoverage, sourceWinding, atlasIncidence
        case selectedPatchBoundary, selectedPatchCoverage, omittedUnreferenced
        case affineIdentity, integerRow, workBudget, phaseBudget, encodingBudget
        case gridZeroExtent, gridOutOfDomain, gridOccupancy, gridMemberships
        case gridDeclaration, supportDeclaration, queryAdmission, materialCoverage
        case cornerWeights
    }
    struct Point: Hashable { let x: Q; let y: Q }
    struct AffineRow: Equatable {
        let ax: Q; let ay: Q; let constant: Q; let denominator: Q
    }
    struct SourceRows {
        let ordinal: Int
        let vertices: [Int]
        let canonicalBarycentric: [AffineRow]
        let originalUV: [AffineRow]
        let uvTwiceArea: Q
    }
    struct AtlasRecord {
        let atlasOrdinal: Int
        let vertices: [Int]
        let points: [Point] // references to the once-converted original source
        let twiceArea: Q
    }
    struct Grid {
        let schema: UInt64
        let xCuts: [Q]
        let yCuts: [Q]
        let bins: [[Int]] // indices of AtlasRecord, hence original-ordinal order
        let memberships: Int
        let maximumOccupancy: Int
    }
    struct Partition {
        let triangleCount: Int
        let twiceArea: Q
        let directedEdgeCount: Int
        let internalEdgeCount: Int
    }
    struct OmittedSupport: Equatable {
        let vertex: Int
        let selectedFaceIndex: Int
        let atlasFace: Int
        let localCorner: Int
        // The selectedFaceIndex references the positive selectedAreas entry.
        // Its positive-area face interior gives strictly positive basis support.
    }
    struct PhaseReport { let name: String; let reserved: Int; let spent: Int }
    struct Proof {
        let ring: [Int]
        let canonical: [Point]
        let canonicalTwiceArea: Q
        let worldSource: [[Int]]
        let uvSource: [[Int]]
        let worldCanonical: [[Point]]
        let source: SelectedHoleIndependentChartRealizer.MaterialSource
        var originalUV: [Vector2] { source.uv }
        var originalAtlas: [[Int]] { source.atlas }
        var logicalStaticDistance: [Float] { source.distance }
        let exactOriginalUV: [Point]
        let omitted: [Int]
        let selectedFaces: [Int]
        let selectedAreas: [Q]
        let selectedAtlas: [Int] // ALL closed box candidates, including collar
        let sources: [SourceRows]
        let atlasRecords: [AtlasRecord]
        let grid: Grid
        var gridCutsX: [Q] { grid.xCuts }
        var gridCutsY: [Q] { grid.yCuts }
        let worldPartition: Partition
        let canonicalUVPartition: Partition
        let selectedPatchPartition: Partition
        let uvPatchTwiceArea: Q
        let omittedSupport: [OmittedSupport]
        let worstCaseQueryWork: Int
        let phases: [PhaseReport]
        let reservedWork: Int

        fileprivate init(ring: [Int], canonical: [Point], canonicalTwiceArea: Q,
                         worldSource: [[Int]], uvSource: [[Int]], worldCanonical: [[Point]],
                         source: SelectedHoleIndependentChartRealizer.MaterialSource,
                         exactOriginalUV: [Point], omitted: [Int], selectedFaces: [Int],
                         selectedAreas: [Q], selectedAtlas: [Int], sources: [SourceRows],
                         atlasRecords: [AtlasRecord], grid: Grid, worldPartition: Partition,
                         canonicalUVPartition: Partition, selectedPatchPartition: Partition,
                         uvPatchTwiceArea: Q, omittedSupport: [OmittedSupport],
                         worstCaseQueryWork: Int, phases: [PhaseReport], reservedWork: Int) {
            self.ring = ring; self.canonical = canonical; self.canonicalTwiceArea = canonicalTwiceArea
            self.worldSource = worldSource; self.uvSource = uvSource; self.worldCanonical = worldCanonical
            self.source = source; self.exactOriginalUV = exactOriginalUV; self.omitted = omitted
            self.selectedFaces = selectedFaces; self.selectedAreas = selectedAreas
            self.selectedAtlas = selectedAtlas; self.sources = sources; self.atlasRecords = atlasRecords
            self.grid = grid; self.worldPartition = worldPartition; self.canonicalUVPartition = canonicalUVPartition
            self.selectedPatchPartition = selectedPatchPartition; self.uvPatchTwiceArea = uvPatchTwiceArea
            self.omittedSupport = omittedSupport; self.worstCaseQueryWork = worstCaseQueryWork
            self.phases = phases; self.reservedWork = reservedWork
        }
        // Separate bounded diagnostic export, never part of material authority.
        // Caller additionally enforces its final8MiB JSON serialization ceiling.
        func diagnosticJSON() throws -> [String: Any] {
            let d = DiagnosticWriter()
            try d.take(64)
            var canonicalRows: [[String: Any]] = []
            for i in ring.indices {
                try d.take(4)
                canonicalRows.append(["vertex": ring[i], "x": try d.rational(canonical[i].x), "y": try d.rational(canonical[i].y)])
            }
            var worldRows: [[[String: Any]]] = []
            for row in worldCanonical { try d.take(); worldRows.append(try d.points(row)) }
            var sourceRows: [[String: Any]] = []
            for s in sources {
                try d.take(8)
                sourceRows.append(["ordinal": s.ordinal, "vertices": s.vertices,
                                   "canonicalBarycentric": try d.rows(s.canonicalBarycentric),
                                   "originalUV": try d.rows(s.originalUV), "UVTwiceArea": try d.rational(s.uvTwiceArea)])
            }
            var atlasRows: [[String: Any]] = []
            for a in atlasRecords {
                try d.take(8)
                atlasRows.append(["atlasOrdinal": a.atlasOrdinal, "vertices": a.vertices,
                                  "points": try d.points(a.points), "twiceArea": try d.rational(a.twiceArea)])
            }
            var supportRows: [[String: Any]] = []
            for s in omittedSupport {
                try d.take(6)
                supportRows.append(["vertex": s.vertex, "selectedFaceIndex": s.selectedFaceIndex,
                                    "atlasFace": s.atlasFace, "localCorner": s.localCorner,
                                    "positiveArea": try d.rational(selectedAreas[s.selectedFaceIndex])])
            }
            var phaseRows: [[String: Any]] = []
            for p in phases { try d.take(4); phaseRows.append(["name": p.name, "reserved": p.reserved, "spent": p.spent]) }
            var selectedAreaRows: [[String: Any]] = []
            for a in selectedAreas { try d.take(); selectedAreaRows.append(try d.rational(a)) }
            var output: [String: Any] = [
                "schema": ChartMaterialProof.version, "canonicalVersion": ChartMaterialProof.canonicalVersion,
                "gridVersion": ChartMaterialProof.gridVersion, "exactConversionVersion": ChartMaterialProof.exactConversionVersion,
                "sourceResource": source.resource, "sourceReference": source.reference,
                "sourceSchema": source.schema, "sourceConversion": source.conversion,
                "logicalCount": originalUV.count, "originalAtlasCount": originalAtlas.count,
                "ring": ring, "canonical": canonicalRows, "canonicalTwiceArea": try d.rational(canonicalTwiceArea),
                "worldSource": worldSource, "UVSource": uvSource, "worldCanonical": worldRows,
                "omitted": omitted, "selectedFaces": selectedFaces, "selectedAreas": selectedAreaRows,
                "selectedAtlas": selectedAtlas, "sources": sourceRows, "atlasRecords": atlasRows,
                "grid": ["schema": grid.schema, "xCuts": try d.rationals(grid.xCuts), "yCuts": try d.rationals(grid.yCuts),
                         "bins": grid.bins, "memberships": grid.memberships, "maximumOccupancy": grid.maximumOccupancy],
                "worldPartition": try d.partition(worldPartition), "canonicalUVPartition": try d.partition(canonicalUVPartition),
                "selectedPatchPartition": try d.partition(selectedPatchPartition), "UVPatchTwiceArea": try d.rational(uvPatchTwiceArea),
                "omittedSupport": supportRows, "worstCaseQueryWork": worstCaseQueryWork,
                "phases": phaseRows, "reservedWork": reservedWork,
                "ownership": "lowest closed UV source; exact UV; lower closed bin; lowest original atlas ordinal"
            ]
            // These immutable arrays are retained by reference here. Their later
            // JSON scalar traversal is charged now, before handing them out.
            try d.take(ring.count + 4 * worldSource.count + 4 * uvSource.count + omitted.count + selectedFaces.count + selectedAtlas.count + 64 + grid.memberships)
            output["diagnosticWork"] = d.used
            return output
        }

        // Complete UNIQUE state, or explicit typed derivation references, is bound.
        // Header fields1/2 bind resource/reference. Source schema/conversion and
        // exact conversion1 are encoded; no separate source hash or free scan.
        // Cached exact UV is Q(exactly:source.uv); AtlasRecord points/vertices are
        // the indexed source triple. worldCanonical references canonical by the
        // already-bound worldSource. Private issuance is essential to this schema.
        func appendEncoding(to e: inout SelectedHoleMappedMeshV5.Encoding, sharedUsed: inout Int,
                            capacity: ChartComputationalCapacity.Capacity, hashEscrow: inout Int) throws {
            // Fixed setup/binding is included in the issuance bootstrap grant.
            guard capacity.authenticates(N: source.uv.count, P: source.physicalCount, A: source.atlas.count),
                  e.data.count <= ChartComputationalCapacity.provenanceByteLimit,
                  hashEscrow == (e.data.count + 7) / 8 else { throw Refusal.encodingBudget }
            let w = try Writer(initial: sharedUsed, capacity: capacity, hashEscrow: hashEscrow)
            defer { sharedUsed = w.used; hashEscrow = w.hashEscrow }
            try w.string(ChartMaterialProof.version, &e)
            try w.string(ChartMaterialProof.canonicalVersion, &e)
            try w.word(ChartMaterialProof.gridVersion, &e)
            try w.word(ChartMaterialProof.exactConversionVersion, &e)
            try w.word(1, &e); try w.word(2, &e)
            try w.word(source.schema, &e); try w.word(source.conversion, &e)
            try w.count(originalUV.count, &e); try w.count(originalAtlas.count, &e)
            try w.count(logicalStaticDistance.count, &e)
            try w.ints(ring, &e); try w.points(canonical, &e); try w.rational(canonicalTwiceArea, &e)
            try w.triangles(worldSource, &e); try w.triangles(uvSource, &e)
            try w.word(1, &e); try w.count(worldCanonical.count, &e) // indexed canonical derivation1
            try w.ints(omitted, &e); try w.ints(selectedFaces, &e); try w.rationals(selectedAreas, &e)
            try w.ints(selectedAtlas, &e)
            try w.count(sources.count, &e)
            for s in sources {
                try w.count(s.ordinal, &e); try w.ints(s.vertices, &e)
                try w.rows(s.canonicalBarycentric, &e); try w.rows(s.originalUV, &e)
                try w.rational(s.uvTwiceArea, &e)
            }
            try w.count(atlasRecords.count, &e)
            for a in atlasRecords { try w.count(a.atlasOrdinal, &e); try w.rational(a.twiceArea, &e) }
            try w.word(grid.schema, &e); try w.rationals(grid.xCuts, &e); try w.rationals(grid.yCuts, &e)
            try w.count(grid.bins.count, &e)
            for bin in grid.bins { try w.ints(bin, &e) }
            try w.count(grid.memberships, &e); try w.count(grid.maximumOccupancy, &e)
            for p in [worldPartition, canonicalUVPartition, selectedPatchPartition] {
                try w.count(p.triangleCount, &e); try w.rational(p.twiceArea, &e)
                try w.count(p.directedEdgeCount, &e); try w.count(p.internalEdgeCount, &e)
            }
            try w.rational(uvPatchTwiceArea, &e); try w.count(omittedSupport.count, &e)
            for s in omittedSupport {
                try w.count(s.vertex, &e); try w.count(s.selectedFaceIndex, &e)
                try w.count(s.atlasFace, &e); try w.count(s.localCorner, &e)
            }
            try w.count(worstCaseQueryWork, &e); try w.count(phases.count, &e)
            for p in phases { try w.string(p.name, &e); try w.count(p.reserved, &e); try w.count(p.spent, &e) }
            try w.count(reservedWork, &e)
        }
    }
    // Source-operation ledger: explicit take(n) calls account fixed-arity
    // integer/index/control/append source steps; a word write costs one.
    // A source step is bounded bookkeeping, not every machine instruction.
    // Exact rational ingress costs one; add,
    // subtract and multiply cost two (operation + normalized-result check),
    // divide costs three; rational comparison/equality costs one. A rational
    // primitive includes the EXISTING bounded bigint algorithm, not one CPU
    // cycle. Its 4096/8193-bit and Euclid/temporary allocation caps remain intact.
    // Each loop below charges its body before work. Counts are bounded before
    // multiplication, array allocation, dictionary insertion or index lookup.
    // Reservations are never refunded, including throws and unused allowance.
    private final class Ledger {
        var used: Int
        var phases: [Phase] = []
        let limit: Int
        init(_ used: Int, capacity: ChartComputationalCapacity.Capacity) throws {
            guard used >= capacity.bookkeepingWork && used <= capacity.limit else { throw Refusal.workBudget }
            self.used = used; limit = capacity.limit
        }
        func extend(_ phase: Phase, by amount: Int) throws {
            guard amount >= 0 && amount <= limit && used <= limit - amount,
                  phase.allowance <= limit - amount else { throw Refusal.workBudget }
            used += amount; phase.allowance += amount
        }
        func phase(_ name: String, _ allowance: Int) throws -> Phase {
            guard allowance >= 0 && allowance <= limit && used <= limit - allowance else { throw Refusal.workBudget }
            used += allowance
            let p = Phase(name, allowance); phases.append(p); return p
        }
    }
    private final class Phase {
        let name: String
        var allowance: Int
        var spent = 0
        init(_ name: String, _ allowance: Int) { self.name = name; self.allowance = allowance }
        func take(_ n: Int = 1) throws {
            guard n >= 0 && n <= allowance && spent <= allowance - n else { throw Refusal.phaseBudget }
            spent += n
        }
    }
    private static func product(_ a: Int, _ b: Int) throws -> Int {
        guard a >= 0 && b >= 0 else { throw Refusal.workBudget }
        let value = a.multipliedReportingOverflow(by: b)
        guard !value.overflow else { throw Refusal.workBudget }
        return value.partialValue
    }
    private static func plus(_ a: Int, _ b: Int) throws -> Int {
        guard a >= 0 && b >= 0 else { throw Refusal.workBudget }
        let value = a.addingReportingOverflow(b)
        guard !value.overflow else { throw Refusal.workBudget }
        return value.partialValue
    }
    private static func q(_ d: Double, _ p: Phase) throws -> Q { try p.take(); return try Q(exactly: d) }
    private static func add(_ a: Q, _ b: Q, _ p: Phase) throws -> Q { try p.take(2); return try a.adding(b) }
    private static func sub(_ a: Q, _ b: Q, _ p: Phase) throws -> Q { try p.take(2); return try a.subtracting(b) }
    private static func mul(_ a: Q, _ b: Q, _ p: Phase) throws -> Q { try p.take(2); return try a.multiplied(by: b) }
    private static func div(_ a: Q, _ b: Q, _ p: Phase) throws -> Q { try p.take(3); return try a.divided(by: b) }
    private static func cmp(_ a: Q, _ b: Q, _ p: Phase) throws -> Int { try p.take(); return try a.compared(to: b) }
    private static func equal(_ a: Q, _ b: Q, _ p: Phase) throws -> Bool { try p.take(); return a == b }
    private static func equal(_ a: Point, _ b: Point, _ p: Phase) throws -> Bool { try p.take(2); return a == b }
    private static func det(_ a: Point, _ b: Point, _ c: Point, _ p: Phase) throws -> Q {
        let x = try mul(sub(b.x, a.x, p), sub(c.y, a.y, p), p)
        let y = try mul(sub(b.y, a.y, p), sub(c.x, a.x, p), p)
        return try sub(x, y, p)
    }
    private static func area(_ polygon: [Point], _ p: Phase) throws -> Q {
        guard polygon.count <= maximumRing else { throw Refusal.dimensions }
        var sum = Q(0)
        if polygon.count >= 3 {
            for i in 1..<(polygon.count - 1) { try p.take(); sum = try add(sum, det(polygon[0], polygon[i], polygon[i + 1], p), p) }
        }
        return sum
    }
    private static func sum(_ values: [Q], _ p: Phase) throws -> Q {
        guard values.count <= 12 else { throw Refusal.dimensions }
        var out = Q(0)
        for value in values { try p.take(); out = try add(out, value, p) }
        return out
    }
    private static func affine(_ w: [Q], _ t: [Point], _ p: Phase) throws -> Point {
        guard w.count == 3 && t.count == 3 else { throw Refusal.dimensions }
        let x = try add(add(mul(w[0], t[0].x, p), mul(w[1], t[1].x, p), p), mul(w[2], t[2].x, p), p)
        let y = try add(add(mul(w[0], t[0].y, p), mul(w[1], t[1].y, p), p), mul(w[2], t[2].y, p), p)
        return Point(x: x, y: y)
    }
    private static func weights(_ x: Point, _ t: [Point], _ p: Phase) throws -> [Q] {
        guard t.count == 3 else { throw Refusal.dimensions }
        let d = try det(t[0], t[1], t[2], p)
        guard d.sign > 0 else { throw Refusal.sourceWinding }
        return try [div(det(x, t[1], t[2], p), d, p), div(det(t[0], x, t[2], p), d, p), div(det(t[0], t[1], x, p), d, p)]
    }
    private struct Bounds { let minX: Q; let maxX: Q; let minY: Q; let maxY: Q }
    private static func bounds(_ t: [Point], _ p: Phase) throws -> Bounds {
        guard !t.isEmpty && t.count <= maximumRing else { throw Refusal.dimensions }
        var minX = t[0].x, maxX = t[0].x, minY = t[0].y, maxY = t[0].y
        for v in t.dropFirst() {
            try p.take()
            if try cmp(v.x, minX, p) < 0 { minX = v.x }
            if try cmp(v.x, maxX, p) > 0 { maxX = v.x }
            if try cmp(v.y, minY, p) < 0 { minY = v.y }
            if try cmp(v.y, maxY, p) > 0 { maxY = v.y }
        }
        return Bounds(minX: minX, maxX: maxX, minY: minY, maxY: maxY)
    }
    private static func overlap(_ a: Bounds, _ b: Bounds, _ p: Phase) throws -> Bool {
        let c0 = try cmp(a.minX, b.maxX, p), c1 = try cmp(b.minX, a.maxX, p)
        let c2 = try cmp(a.minY, b.maxY, p), c3 = try cmp(b.minY, a.maxY, p)
        return c0 <= 0 && c1 <= 0 && c2 <= 0 && c3 <= 0
    }
    private static func indexed(_ ids: [Int], _ points: [Point], _ p: Phase) throws -> [Point] {
        guard ids.count <= maximumRing else { throw Refusal.dimensions }
        var result: [Point] = []
        for i in ids { try p.take(2); guard i >= 0 && i < points.count else { throw Refusal.indices }; result.append(points[i]) }
        return result
    }
    private static func chartPoints(_ ids: [Int], _ map: [Int: Point], _ p: Phase) throws -> [Point] {
        guard ids.count <= maximumRing else { throw Refusal.dimensions }
        var result: [Point] = []
        for i in ids { try p.take(2); guard let v = map[i] else { throw Refusal.indices }; result.append(v) }
        return result
    }
    private struct Directed: Hashable { let a: Int; let b: Int }
    private struct Edge: Hashable { let a: Int; let b: Int }
    private struct RawRow { let x: Q; let y: Q; let c: Q }
    private static func barycentricRows(_ t: [Point], _ p: Phase) throws -> [RawRow] {
        guard t.count == 3 else { throw Refusal.dimensions }
        let d = try det(t[0], t[1], t[2], p)
        guard d.sign > 0 else { throw Refusal.sourceWinding }
        var rows: [RawRow] = []
        for i in 0..<3 {
            try p.take(2)
            let a = t[(i + 1) % 3], b = t[(i + 2) % 3]
            let x = try div(sub(a.y, b.y, p), d, p)
            let y = try div(sub(b.x, a.x, p), d, p)
            let c = try div(sub(mul(a.x, b.y, p), mul(a.y, b.x, p), p), d, p)
            rows.append(RawRow(x: x, y: y, c: c))
        }
        return rows
    }
    private static func valueRow(_ rows: [RawRow], _ values: [Q], _ p: Phase) throws -> RawRow {
        guard rows.count == 3 && values.count == 3 else { throw Refusal.dimensions }
        var x = Q(0), y = Q(0), c = Q(0)
        for i in 0..<3 {
            try p.take()
            x = try add(x, mul(rows[i].x, values[i], p), p)
            y = try add(y, mul(rows[i].y, values[i], p), p)
            c = try add(c, mul(rows[i].c, values[i], p), p)
        }
        return RawRow(x: x, y: y, c: c)
    }
    private static func equal(_ a: RawRow, _ b: RawRow, _ p: Phase) throws -> Bool {
        let x = try equal(a.x, b.x, p), y = try equal(a.y, b.y, p), c = try equal(a.c, b.c, p)
        return x && y && c
    }
    private static func identities(_ rows: [RawRow], _ values: [Point], _ expected: [RawRow], _ p: Phase) throws {
        guard rows.count == 3 && values.count == 3 && expected.count == 2 else { throw Refusal.dimensions }
        let unity = try valueRow(rows, [Q(1), Q(1), Q(1)], p)
        guard try equal(unity, RawRow(x: Q(0), y: Q(0), c: Q(1)), p) else { throw Refusal.affineIdentity }
        try p.take(6)
        let x = try valueRow(rows, [values[0].x, values[1].x, values[2].x], p)
        let y = try valueRow(rows, [values[0].y, values[1].y, values[2].y], p)
        guard try equal(x, expected[0], p), try equal(y, expected[1], p) else { throw Refusal.affineIdentity }
    }
    private static func positiveInteger(_ words: [UInt32], _ p: Phase) throws -> Q {
        try p.take(2)
        guard !words.isEmpty && words.count <= 128 else { throw Refusal.integerRow }
        return try Q(sign: 1, numeratorWords: words, denominatorWords: [1])
    }
    private static func lcm(_ a: Q, _ b: Q, _ p: Phase) throws -> Q {
        let ratio = try div(a, b, p)
        try p.take()
        // b / gcd(a,b) is the denominator of reduced a/b.
        let factor = try positiveInteger(ratio.canonicalWords.denominatorWords, p)
        return try mul(a, factor, p)
    }
    private static func normalize(_ r: RawRow, _ p: Phase) throws -> AffineRow {
        try p.take(3)
        let dx = try positiveInteger(r.x.canonicalWords.denominatorWords, p)
        let dy = try positiveInteger(r.y.canonicalWords.denominatorWords, p)
        let dc = try positiveInteger(r.c.canonicalWords.denominatorWords, p)
        let d = try lcm(lcm(dx, dy, p), dc, p)
        let ax = try mul(r.x, d, p), ay = try mul(r.y, d, p), c = try mul(r.c, d, p)
        try p.take(4)
        guard d.sign > 0, d.canonicalWords.denominatorWords == [1],
              ax.canonicalWords.denominatorWords == [1], ay.canonicalWords.denominatorWords == [1],
              c.canonicalWords.denominatorWords == [1] else { throw Refusal.integerRow }
        return AffineRow(ax: ax, ay: ay, constant: c, denominator: d)
    }
    private static func normalized(_ rows: [RawRow], _ p: Phase) throws -> [AffineRow] {
        guard rows.count <= 3 else { throw Refusal.dimensions }
        var result: [AffineRow] = []
        for row in rows { try p.take(2); result.append(try normalize(row, p)) }
        return result
    }
    private static func numerator(_ row: AffineRow, _ point: Point, _ p: Phase) throws -> Q {
        try add(add(mul(row.ax, point.x, p), mul(row.ay, point.y, p), p), row.constant, p)
    }
    private static func evaluate(_ row: AffineRow, _ point: Point, _ p: Phase) throws -> Q {
        guard row.denominator.sign > 0 else { throw Refusal.integerRow }
        return try div(numerator(row, point, p), row.denominator, p)
    }


    // Positive oriented triangles + exact cancellation + the simple native ring
    // give winding one inside and zero outside. Convex canonical triangles are
    // inside the canonical ring. No intersection enumeration is needed.
    private static func canonicalTopology(_ ts: [[Int]], _ cp: [Int: Point],
                                          _ ring: [Int], _ boundary: [Directed: Int],
                                          _ expectedArea: Q, _ p: Phase) throws -> Partition {
        guard ts.count == ring.count - 2 else { throw Refusal.canonicalTopology }
        var incidence: [Directed: Int] = [:], order: [Directed] = []
        var total = Q(0)
        for t in ts {
            try p.take(4)
            guard t.count == 3 && t[0] != t[1] && t[1] != t[2] && t[0] != t[2] else { throw Refusal.indices }
            let points = try chartPoints(t, cp, p)
            let a = try det(points[0], points[1], points[2], p)
            guard a.sign > 0 else { throw Refusal.canonicalTopology }
            total = try add(total, a, p)
            for i in 0..<3 {
                try p.take(4)
                let e = Directed(a: t[i], b: t[(i + 1) % 3])
                guard incidence[e] == nil else { throw Refusal.canonicalTopology }
                incidence[e] = 1; order.append(e)
            }
        }
        for e in order {
            try p.take(5)
            let reverse = Directed(a: e.b, b: e.a)
            guard 1 - (incidence[reverse] ?? 0) == (boundary[e] ?? 0) - (boundary[reverse] ?? 0) else { throw Refusal.canonicalTopology }
        }
        for i in ring.indices {
            try p.take(4)
            let a = ring[i], b = ring[(i + 1) % ring.count]
            guard incidence[Directed(a: a, b: b)] == 1 && incidence[Directed(a: b, b: a)] == nil else { throw Refusal.canonicalTopology }
        }
        guard try equal(total, expectedArea, p) else { throw Refusal.canonicalCoverage }
        return Partition(triangleCount: ts.count, twiceArea: total, directedEdgeCount: order.count,
                         internalEdgeCount: (order.count - ring.count) / 2)
    }

    // Least bin k whose upper cut is >= x. Coordinates outside the grid are
    // rejected by the query entry; construction may search an overlapping face
    // box whose minimum lies below the outer minimum, which naturally gives0.
    private static func firstBin(_ x: Q, _ cuts: [Q], _ p: Phase) throws -> Int {
        try p.take(2)
        guard cuts.count == 9 else { throw Refusal.gridDeclaration }
        var lo = 0, hi = 8
        while lo < hi {
            try p.take(2)
            let mid = lo + (hi - lo) / 2
            if try cmp(x, cuts[mid + 1], p) <= 0 { hi = mid } else { lo = mid + 1 }
        }
        guard lo < 8 else { throw Refusal.gridOutOfDomain }
        return lo
    }
    // Greatest bin k whose lower cut is <= x. Closed cut ownership therefore
    // inserts a touching face on BOTH sides, while queries choose the lower bin.
    private static func lastBin(_ x: Q, _ cuts: [Q], _ p: Phase) throws -> Int {
        try p.take(2)
        guard cuts.count == 9 else { throw Refusal.gridDeclaration }
        var lo = 0, hi = 8
        while lo < hi {
            try p.take(2)
            let mid = lo + (hi - lo) / 2
            if try cmp(cuts[mid], x, p) <= 0 { lo = mid + 1 } else { hi = mid }
        }
        guard lo > 0 else { throw Refusal.gridOutOfDomain }
        return lo - 1
    }
    private static func queryBin(_ x: Point, _ grid: Grid, _ p: Phase) throws -> Int {
        try p.take(8)
        guard grid.schema == gridVersion && grid.xCuts.count == 9 && grid.yCuts.count == 9 && grid.bins.count == 64 else { throw Refusal.gridDeclaration }
        let x0 = try cmp(x.x, grid.xCuts[0], p), x1 = try cmp(x.x, grid.xCuts[8], p)
        let y0 = try cmp(x.y, grid.yCuts[0], p), y1 = try cmp(x.y, grid.yCuts[8], p)
        guard x0 >= 0 && x1 <= 0 && y0 >= 0 && y1 <= 0 else { throw Refusal.gridOutOfDomain }
        let i = try firstBin(x.x, grid.xCuts, p), j = try firstBin(x.y, grid.yCuts, p)
        return j * 8 + i
    }

    struct FailureReceipt: Error, CustomStringConvertible, CustomDebugStringConvertible {
        let underlying: Error
        let reason: String
        let sharedUsed: Int
        let phases: [PhaseReport]
        var description: String { "factorized_chart_material_refusal(\(reason), shared=\(sharedUsed))" }
        var debugDescription: String { description }
    }
    static func build(ring: [Int], worldSource: [[Int]], uvSource: [[Int]],
                      source: SelectedHoleIndependentChartRealizer.MaterialSource,
                      selectedFaces: [Int], omitted: [Int], sharedUsed: inout Int,
                      capacity: ChartComputationalCapacity.Capacity) throws -> Proof {
        // One fixed binding check and one actual-ring conservative preflight are
        // prepaid in the issuance bootstrap; future phases are not charged here.
        guard capacity.authenticates(N: source.uv.count, P: source.physicalCount, A: source.atlas.count) else {
            throw Refusal.sourceToken
        }
        _ = try capacity.validateMaterial(r: ring.count, omitted: omitted.count,
                                          selectedFaces: selectedFaces.count, sharedUsed: sharedUsed)
        let originalUV = source.uv, atlas = source.atlas, distance = source.distance
        guard (3...maximumRing).contains(ring.count),
              worldSource.count == ring.count - 2, uvSource.count == ring.count - 2,
              worldSource.count <= maximumSource && uvSource.count <= maximumSource,
              (1...4096).contains(originalUV.count), distance.count == originalUV.count,
              (1...4096).contains(atlas.count), omitted.count <= 128,
              selectedFaces.count <= 384,
              selectedFaces.count == ring.count - 2 + 2 * omitted.count else { throw Refusal.dimensions }
        let ledger = try Ledger(sharedUsed, capacity: capacity), initial = sharedUsed
        defer { sharedUsed = ledger.used }
        do {
            let ingressSize = try plus(plus(product(originalUV.count, 12), product(ring.count, 16)), plus(product(omitted.count, 16), 64))
            let ingress = try ledger.phase(phaseNames[0], ingressSize)
            try ingress.take(32) // token checks8 + fixed <=9-record refusal metadata24
            guard source.schema == 1 && source.conversion == 1 else { throw Refusal.sourceToken }
            var allUV: [Point] = []
            for i in originalUV.indices {
                try ingress.take(7)
                let uv = originalUV[i], d = distance[i]
                guard uv.x.isFinite && uv.y.isFinite && d.isFinite && d >= 0 && d <= 1 else { throw Refusal.nonfinite }
                allUV.append(try Point(x: q(uv.x, ingress), y: q(uv.y, ingress)))
            }
            var positions: [Int: Int] = [:], boundary: [Directed: Int] = [:], omittedIndex: [Int: Int] = [:]
            for i in ring.indices {
                try ingress.take(8)
                let v = ring[i]
                guard v >= 0 && v < allUV.count && positions[v] == nil else { throw Refusal.canonicalDomain }
                positions[v] = i
                boundary[Directed(a: v, b: ring[(i + 1) % ring.count])] = 1
            }
            let ringUV = try indexed(ring, allUV, ingress)
            for i in omitted.indices {
                try ingress.take(6)
                let v = omitted[i]
                guard v >= 0 && v < allUV.count && positions[v] == nil && omittedIndex[v] == nil else { throw Refusal.indices }
                omittedIndex[v] = i
            }
            let perPartition = try plus(plus(product(uvSource.count, 72), product(ring.count, 12)), 64)
            let canonicalSize = try plus(plus(128, product(ring.count, 32)), product(perPartition, 2))
            let canonicalPhase = try ledger.phase(phaseNames[1], canonicalSize)
            var canonical: [Point] = [], cp: [Int: Point] = [:]
            let length = Q(ring.count - 1)
            for i in ring.indices {
                try canonicalPhase.take(4)
                let x = try div(Q(i), length, canonicalPhase), y = try mul(x, x, canonicalPhase)
                let point = Point(x: x, y: y)
                canonical.append(point); cp[ring[i]] = point
            }
            // The increasing normalized labels are constructed HERE, not accepted
            // from a caller. det(c_i,c_j,c_k)=(j-i)(k-i)(k-j)/L^3>0 for i<j<k;
            // cyclic permutation proves the closing edge orientation as well.
            // This establishes strict convexity without an r*r predicate scan.
            try canonicalPhase.take(8)
            let l2 = try mul(length, length, canonicalPhase)
            let canonicalArea = try div(sub(l2, Q(1), canonicalPhase), mul(Q(3), l2, canonicalPhase), canonicalPhase)
            guard canonicalArea.sign > 0,
                  try equal(canonical[0], Point(x: Q(0), y: Q(0)), canonicalPhase),
                  try equal(canonical[canonical.count - 1], Point(x: Q(1), y: Q(1)), canonicalPhase),
                  try equal(area(canonical, canonicalPhase), canonicalArea, canonicalPhase) else { throw Refusal.canonicalCoverage }
            let worldPartition = try canonicalTopology(worldSource, cp, ring, boundary, canonicalArea, canonicalPhase)
            let canonicalUVPartition = try canonicalTopology(uvSource, cp, ring, boundary, canonicalArea, canonicalPhase)

            let scanSize = try plus(plus(product(atlas.count, 27), product(ring.count, 7)), 64)
            let scan = try ledger.phase(phaseNames[2], scanSize)
            let box = try bounds(indexed(ring, allUV, scan), scan)
            var selectedAtlas: [Int] = [], selectedBounds: [Bounds] = []
            for ai in atlas.indices {
                try scan.take(4)
                let t = atlas[ai]
                guard t.count == 3 && t[0] != t[1] && t[1] != t[2] && t[0] != t[2] else { throw Refusal.indices }
                let vertices = try indexed(t, allUV, scan), b = try bounds(vertices, scan)
                if try overlap(box, b, scan) {
                    try scan.take(3)
                    selectedAtlas.append(ai); selectedBounds.append(b)
                }
            }
            guard !selectedAtlas.isEmpty else { throw Refusal.materialCoverage }

            let coefficientPhase = try ledger.phase(phaseNames[3], plus(product(uvSource.count, 896), 64))
            let uvPatchArea = try area(ringUV, coefficientPhase)
            guard uvPatchArea.sign > 0 else { throw Refusal.sourceWinding }
            var sources: [SourceRows] = [], totalUVArea = Q(0)
            let axes = [RawRow(x: Q(1), y: Q(0), c: Q(0)), RawRow(x: Q(0), y: Q(1), c: Q(0))]
            for ui in uvSource.indices {
                try coefficientPhase.take(10)
                let ct = try chartPoints(uvSource[ui], cp, coefficientPhase)
                let uv = try indexed(uvSource[ui], allUV, coefficientPhase)
                let raw = try barycentricRows(ct, coefficientPhase)
                try identities(raw, ct, axes, coefficientPhase)
                let uvRows = try [valueRow(raw, [uv[0].x, uv[1].x, uv[2].x], coefficientPhase), valueRow(raw, [uv[0].y, uv[1].y, uv[2].y], coefficientPhase)]
                let a = try det(uv[0], uv[1], uv[2], coefficientPhase)
                guard a.sign > 0 else { throw Refusal.sourceWinding }
                totalUVArea = try add(totalUVArea, a, coefficientPhase)
                sources.append(try SourceRows(ordinal: ui, vertices: uvSource[ui], canonicalBarycentric: normalized(raw, coefficientPhase), originalUV: normalized(uvRows, coefficientPhase), uvTwiceArea: a))
            }
            guard try equal(totalUVArea, uvPatchArea, coefficientPhase) else { throw Refusal.selectedPatchCoverage }

            let supportSize = try plus(plus(product(selectedFaces.count, 80), product(omitted.count, 32)), 64)
            let supportPhase = try ledger.phase(phaseNames[4], supportSize)
            var selectedAreas: [Q] = [], incidence: [Directed: Int] = [:], edgeOrder: [Directed] = []
            try supportPhase.take(omitted.count)
            var witnesses = [OmittedSupport?](repeating: nil, count: omitted.count)
            var selectedArea = Q(0), previousFace = -1
            for fi in selectedFaces.indices {
                try supportPhase.take(5)
                let ai = selectedFaces[fi]
                guard ai > previousFace && ai < atlas.count else { throw Refusal.indices }
                previousFace = ai
                let t = atlas[ai], points = try indexed(t, allUV, supportPhase)
                let a = try det(points[0], points[1], points[2], supportPhase)
                guard a.sign > 0 else { throw Refusal.sourceWinding }
                selectedArea = try add(selectedArea, a, supportPhase); selectedAreas.append(a)
                for j in 0..<3 {
                    try supportPhase.take(8) // edge insertion4 + incident witness4
                    let v = t[j], e = Directed(a: v, b: t[(j + 1) % 3])
                    guard incidence[e] == nil else { throw Refusal.atlasIncidence }
                    incidence[e] = 1; edgeOrder.append(e)
                    if let oi = omittedIndex[v] {
                        if witnesses[oi] == nil { witnesses[oi] = OmittedSupport(vertex: v, selectedFaceIndex: fi, atlasFace: ai, localCorner: j) }
                    } else if positions[v] == nil { throw Refusal.indices }
                }
            }
            for e in edgeOrder {
                try supportPhase.take(5)
                let reverse = Directed(a: e.b, b: e.a)
                guard 1 - (incidence[reverse] ?? 0) == (boundary[e] ?? 0) - (boundary[reverse] ?? 0) else { throw Refusal.selectedPatchBoundary }
            }
            for i in ring.indices {
                try supportPhase.take(4)
                let a = ring[i], b = ring[(i + 1) % ring.count]
                guard incidence[Directed(a: a, b: b)] == 1 && incidence[Directed(a: b, b: a)] == nil else { throw Refusal.selectedPatchBoundary }
            }
            guard try equal(selectedArea, uvPatchArea, supportPhase) else { throw Refusal.selectedPatchCoverage }
            var omittedSupport: [OmittedSupport] = []
            for oi in omitted.indices {
                try supportPhase.take(12)
                guard let witness = witnesses[oi], witness.vertex == omitted[oi],
                      witness.selectedFaceIndex >= 0 && witness.selectedFaceIndex < selectedAreas.count,
                      selectedFaces[witness.selectedFaceIndex] == witness.atlasFace,
                      selectedAreas[witness.selectedFaceIndex].sign > 0,
                      atlas[witness.atlasFace][witness.localCorner] == witness.vertex else { throw Refusal.omittedUnreferenced }
                omittedSupport.append(witness)
            }
            let selectedPartition = Partition(triangleCount: selectedFaces.count, twiceArea: selectedArea,
                                              directedEdgeCount: edgeOrder.count, internalEdgeCount: (edgeOrder.count - ring.count) / 2)

            let cachePhase = try ledger.phase(phaseNames[5], product(selectedAtlas.count, 24))
            var atlasRecords: [AtlasRecord] = []
            for ai in selectedAtlas {
                try cachePhase.take(4)
                let vertices = atlas[ai], points = try indexed(vertices, allUV, cachePhase)
                let a = try det(points[0], points[1], points[2], cachePhase)
                guard a.sign > 0 else { throw Refusal.sourceWinding }
                atlasRecords.append(AtlasRecord(atlasOrdinal: ai, vertices: vertices, points: points, twiceArea: a))
            }
            let gridPhase = try ledger.phase(phaseNames[6], plus(384, product(selectedAtlas.count, 64)))
            let dx = try sub(box.maxX, box.minX, gridPhase), dy = try sub(box.maxY, box.minY, gridPhase)
            guard dx.sign > 0 && dy.sign > 0 else { throw Refusal.gridZeroExtent }
            let sx = try div(dx, Q(8), gridPhase), sy = try div(dy, Q(8), gridPhase)
            var xCuts: [Q] = [], yCuts: [Q] = []
            for i in 0...8 {
                try gridPhase.take(4)
                xCuts.append(try add(box.minX, mul(Q(i), sx, gridPhase), gridPhase))
                yCuts.append(try add(box.minY, mul(Q(i), sy, gridPhase), gridPhase))
            }
            for i in 0..<8 {
                try gridPhase.take()
                guard try cmp(xCuts[i], xCuts[i + 1], gridPhase) < 0,
                      try cmp(yCuts[i], yCuts[i + 1], gridPhase) < 0 else { throw Refusal.gridZeroExtent }
            }
            guard try equal(xCuts[8], box.maxX, gridPhase), try equal(yCuts[8], box.maxY, gridPhase) else { throw Refusal.affineIdentity }
            var bins: [[Int]] = []
            for _ in 0..<64 { try gridPhase.take(2); bins.append([]) }
            var memberships = 0, maximumOccupancy = 0
            for si in selectedAtlas.indices {
                try gridPhase.take(8)
                let b = selectedBounds[si]
                let x0 = try firstBin(b.minX, xCuts, gridPhase), x1 = try lastBin(b.maxX, xCuts, gridPhase)
                let y0 = try firstBin(b.minY, yCuts, gridPhase), y1 = try lastBin(b.maxY, yCuts, gridPhase)
                guard x0 <= x1 && y0 <= y1 else { throw Refusal.gridDeclaration }
                for y in y0...y1 {
                    for x in x0...x1 {
                        // Grow the ONE shared reservation before any attempted
                        // membership work. Failure retains its six units.
                        try ledger.extend(gridPhase, by: 6); try gridPhase.take(6)
                        let bin = y * 8 + x
                        guard memberships < 2048 else { throw Refusal.gridMemberships }
                        guard bins[bin].count < 32 else { throw Refusal.gridOccupancy }
                        if let last = bins[bin].last { guard last < si else { throw Refusal.gridDeclaration } }
                        bins[bin].append(si); memberships += 1
                        maximumOccupancy = max(maximumOccupancy, bins[bin].count)
                    }
                }
            }
            try gridPhase.take(12)
            let queryBound = try plus(426, plus(product(uvSource.count, 32), product(maximumOccupancy, 51)))
            guard queryBound <= queryWorkLimit else { throw Refusal.queryAdmission }
            let grid = Grid(schema: gridVersion, xCuts: xCuts, yCuts: yCuts, bins: bins,
                            memberships: memberships, maximumOccupancy: maximumOccupancy)
            let refsPhase = try ledger.phase(phaseNames[7], plus(plus(product(worldSource.count, 12), product(ring.count, 8)), 64))
            var worldCanonical: [[Point]] = []
            for t in worldSource {
                try refsPhase.take(4)
                let row = try chartPoints(t, cp, refsPhase)
                for j in 0..<3 {
                    try refsPhase.take()
                    guard let position = positions[t[j]], position >= 0 && position < canonical.count,
                          try equal(row[j], canonical[position], refsPhase) else { throw Refusal.canonicalDomain }
                }
                worldCanonical.append(row)
            }
            var reports: [PhaseReport] = []
            for phase in ledger.phases { try refsPhase.take(2); reports.append(PhaseReport(name: phase.name, reserved: phase.allowance, spent: phase.spent)) }
            return Proof(ring: ring, canonical: canonical, canonicalTwiceArea: canonicalArea,
                         worldSource: worldSource, uvSource: uvSource, worldCanonical: worldCanonical,
                         source: source, exactOriginalUV: allUV, omitted: omitted, selectedFaces: selectedFaces,
                         selectedAreas: selectedAreas, selectedAtlas: selectedAtlas, sources: sources,
                         atlasRecords: atlasRecords, grid: grid, worldPartition: worldPartition,
                         canonicalUVPartition: canonicalUVPartition, selectedPatchPartition: selectedPartition,
                         uvPatchTwiceArea: uvPatchArea, omittedSupport: omittedSupport,
                         worstCaseQueryWork: queryBound, phases: reports, reservedWork: ledger.used - initial)
        } catch {
            // Diagnostic metadata is fixed<=9 phase records, retained even when
            // a later phase reservation fails. It is not numerical retry work.
            throw FailureReceipt(underlying: error, reason: String(describing: error), sharedUsed: ledger.used,
                                 phases: ledger.phases.map { PhaseReport(name: $0.name, reserved: $0.allowance, spent: $0.spent) })
        }
    }

    struct LookupResult {
        let uvSource: Int
        let atlasFace: Int
        let logicalVertices: [Int]
        let uv: Point
        let weights: [Q]
        let lambda: Q
        let shape: Q
        let distance: Q
    }
    // Authenticate the immutable proof and full current logical fields at the
    // owner/transport boundary first. No global scan, alternate grid, rounded UV,
    // or rebuilding of a derived cache occurs in this PER-QUERY ledger.
    static func lookup(canonical point: Point, proof: Proof,
                       logicalLambda: [Float], logicalShape: [Float],
                       logicalDistance: [Float], queryUsed: inout Int) throws -> LookupResult {
        guard queryUsed >= 0 && queryUsed <= queryWorkLimit else { throw Refusal.workBudget }
        let initial = queryUsed, p = Phase("factorized-authenticated-query", queryWorkLimit - queryUsed)
        defer { queryUsed = initial + p.spent }
        try p.take(12)
        let n = proof.originalUV.count
        guard n > 0 && n <= 4096 && logicalLambda.count == n && logicalShape.count == n && logicalDistance.count == n,
              proof.logicalStaticDistance.count == n && proof.exactOriginalUV.count == n,
              !proof.sources.isEmpty && proof.sources.count <= maximumSource,
              proof.worstCaseQueryWork <= queryWorkLimit else { throw Refusal.dimensions }
        var selectedSource: SourceRows?
        for ui in proof.sources.indices {
            try p.take(5)
            let s = proof.sources[ui]
            guard s.ordinal == ui && s.vertices.count == 3 && s.canonicalBarycentric.count == 3 && s.originalUV.count == 2 else { throw Refusal.indices }
            var closed = true
            for row in s.canonicalBarycentric {
                try p.take()
                guard row.denominator.sign > 0 else { throw Refusal.integerRow }
                if try numerator(row, point, p).sign < 0 { closed = false }
            }
            if closed { selectedSource = s; break }
        }
        guard let source = selectedSource else { throw Refusal.materialCoverage }
        let uv = try Point(x: evaluate(source.originalUV[0], point, p), y: evaluate(source.originalUV[1], point, p))
        let bin = try queryBin(uv, proof.grid, p)
        let candidates = proof.grid.bins[bin]
        guard candidates.count <= 32 else { throw Refusal.gridOccupancy }
        var selected: AtlasRecord?, numerators: [Q] = [], previous = -1
        for index in candidates {
            try p.take(9)
            guard index > previous && index >= 0 && index < proof.atlasRecords.count else { throw Refusal.gridDeclaration }
            previous = index
            let record = proof.atlasRecords[index]
            guard record.points.count == 3 && record.vertices.count == 3 && record.twiceArea.sign > 0 else { throw Refusal.indices }
            let t = record.points
            let a = try det(uv, t[1], t[2], p), b = try det(t[0], uv, t[2], p), c = try det(t[0], t[1], uv, p)
            if a.sign >= 0 && b.sign >= 0 && c.sign >= 0 {
                selected = record; numerators = [a, b, c]; break
            }
        }
        guard let record = selected else { throw Refusal.materialCoverage }
        var weights: [Q] = [], lambda = Q(0), shape = Q(0), distance = Q(0)
        for j in 0..<3 {
            try p.take(24) // fixed index/word/range/result bookkeeping block
            let vertex = record.vertices[j]
            guard vertex >= 0 && vertex < n else { throw Refusal.indices }
            let l = logicalLambda[vertex], s = logicalShape[vertex], d = logicalDistance[vertex]
            guard l.isFinite && l >= 0 && s.isFinite && s >= -1 && s <= 1 && d.isFinite && d >= 0 && d <= 1,
                  d.bitPattern == proof.logicalStaticDistance[vertex].bitPattern else { throw Refusal.nonfinite }
            let w = try div(numerators[j], record.twiceArea, p)
            guard w.sign >= 0 else { throw Refusal.cornerWeights }
            weights.append(w)
            lambda = try add(lambda, mul(w, q(Double(l), p), p), p)
            shape = try add(shape, mul(w, q(Double(s), p), p), p)
            distance = try add(distance, mul(w, q(Double(d), p), p), p)
        }
        guard try equal(sum(weights, p), Q(1), p) else { throw Refusal.affineIdentity }
        return LookupResult(uvSource: source.ordinal, atlasFace: record.atlasOrdinal, logicalVertices: record.vertices,
                            uv: uv, weights: weights, lambda: lambda, shape: shape, distance: distance)
    }

    // Bounded diagnostic declaration authentication. It compares an alternate
    // declaration to ONE already-issued proof, never creates another Proof and
    // never constructs geometry. Source/resource/conversion declarations remain
    // checked by the native source-token authentication entry point.
    static func authenticateGridAndSupportDeclaration(proof: Proof, grid: Grid,
                                                      omittedSupport: [OmittedSupport],
                                                      diagnosticUsed: inout Int) throws {
        let limit = 16_384
        guard diagnosticUsed >= 0 && diagnosticUsed <= limit else { throw Refusal.workBudget }
        let initial = diagnosticUsed, p = Phase("grid-support-declaration-authentication", limit - diagnosticUsed)
        defer { diagnosticUsed = initial + p.spent }
        try p.take(20)
        guard grid.schema == proof.grid.schema && grid.xCuts.count == 9 && grid.yCuts.count == 9 && grid.bins.count == 64,
              grid.memberships == proof.grid.memberships && grid.maximumOccupancy == proof.grid.maximumOccupancy,
              omittedSupport.count == proof.omittedSupport.count else { throw Refusal.gridDeclaration }
        for i in 0..<9 {
            try p.take(2)
            guard try equal(grid.xCuts[i], proof.grid.xCuts[i], p), try equal(grid.yCuts[i], proof.grid.yCuts[i], p) else { throw Refusal.gridDeclaration }
        }
        for i in 0..<64 {
            try p.take(3)
            guard grid.bins[i].count <= 32 && grid.bins[i].count == proof.grid.bins[i].count else { throw Refusal.gridDeclaration }
            var previous = -1
            for j in grid.bins[i].indices {
                try p.take(3)
                let value = grid.bins[i][j]
                guard value > previous && value == proof.grid.bins[i][j] else { throw Refusal.gridDeclaration }
                previous = value
            }
        }
        for i in omittedSupport.indices {
            try p.take(5)
            guard omittedSupport[i] == proof.omittedSupport[i] else { throw Refusal.supportDeclaration }
        }
    }
    private final class DiagnosticWriter {
        var used = 0
        func take(_ n: Int = 1) throws {
            guard n >= 0 && n <= diagnosticWorkLimit && used <= diagnosticWorkLimit - n else { throw Refusal.encodingBudget }
            used += n
        }
        func rational(_ q: Q) throws -> [String: Any] {
            try take()
            let words = q.canonicalWords
            try take(4 + words.numeratorWords.count + words.denominatorWords.count)
            return ["sign": words.sign, "numeratorWords": words.numeratorWords, "denominatorWords": words.denominatorWords]
        }
        func rationals(_ values: [Q]) throws -> [[String: Any]] {
            guard values.count <= 4096 else { throw Refusal.encodingBudget }
            var out: [[String: Any]] = []
            for v in values { try take(); out.append(try rational(v)) }
            return out
        }
        func points(_ values: [Point]) throws -> [[String: Any]] {
            guard values.count <= 4096 else { throw Refusal.encodingBudget }
            var out: [[String: Any]] = []
            for v in values { try take(3); out.append(["x": try rational(v.x), "y": try rational(v.y)]) }
            return out
        }
        func rows(_ values: [AffineRow]) throws -> [[String: Any]] {
            guard values.count <= 3 else { throw Refusal.encodingBudget }
            var out: [[String: Any]] = []
            for r in values {
                try take(5)
                out.append(["ax": try rational(r.ax), "ay": try rational(r.ay), "constant": try rational(r.constant), "denominator": try rational(r.denominator)])
            }
            return out
        }
        func partition(_ p: Partition) throws -> [String: Any] {
            try take(4)
            return ["triangleCount": p.triangleCount, "twiceArea": try rational(p.twiceArea),
                    "directedEdgeCount": p.directedEdgeCount, "internalEdgeCount": p.internalEdgeCount]
        }
    }
    private final class Writer {
        var used: Int
        var hashEscrow: Int
        let limit: Int
        init(initial: Int, capacity: ChartComputationalCapacity.Capacity, hashEscrow: Int) throws {
            guard initial >= capacity.bookkeepingWork && initial <= capacity.limit,
                  hashEscrow >= 0 && hashEscrow <= initial else { throw Refusal.encodingBudget }
            used = initial; self.hashEscrow = hashEscrow; limit = capacity.limit
        }
        func charge(_ n: Int = 1) throws {
            guard n >= 0 && n <= limit && used <= limit - n else { throw Refusal.encodingBudget }
            used += n
        }
        func word(_ word: UInt64, _ e: inout SelectedHoleMappedMeshV5.Encoding) throws {
            // Original writer1 + final-SHA1 + explicit new bookkeeping6.
            // Charge BEFORE byte-count read/checks and escrow counter update.
            try charge(2 + ChartComputationalCapacity.wordBookkeepingWork)
            guard e.data.count <= ChartComputationalCapacity.provenanceByteLimit - 8,
                  hashEscrow < limit else { throw Refusal.encodingBudget }
            hashEscrow += 1
            e.u(word)
        }
        func count(_ count: Int, _ e: inout SelectedHoleMappedMeshV5.Encoding) throws {
            guard count >= 0 && count <= limit else { throw Refusal.encodingBudget }
            try word(UInt64(count), &e)
        }
        func string(_ string: String, _ e: inout SelectedHoleMappedMeshV5.Encoding) throws {
            var bytes: [UInt8] = []
            for byte in string.utf8 {
                try charge(2) // bounded traversal + append, before either
                guard bytes.count < 256 else { throw Refusal.encodingBudget }
                bytes.append(byte)
            }
            // Use counted scalar bytes through the same eight-byte primitive;
            // this schema is intentionally independent of Encoding.string.
            try count(bytes.count, &e)
            for byte in bytes { try word(UInt64(byte), &e) }
        }
        func ints(_ values: [Int], _ e: inout SelectedHoleMappedMeshV5.Encoding) throws {
            guard values.count <= 4096 else { throw Refusal.encodingBudget }
            try count(values.count, &e)
            for value in values { try count(value, &e) }
        }
        func triangles(_ values: [[Int]], _ e: inout SelectedHoleMappedMeshV5.Encoding) throws {
            guard values.count <= 4096 else { throw Refusal.encodingBudget }
            try count(values.count, &e)
            for value in values { guard value.count == 3 else { throw Refusal.indices }; try ints(value, &e) }
        }
        func rational(_ value: Q, _ e: inout SelectedHoleMappedMeshV5.Encoding) throws {
            try charge() // canonicalWords ingress, BEFORE reading the limb views
            let q = value.canonicalWords
            guard q.sign >= -1 && q.sign <= 1 && q.numeratorWords.count <= 128,
                  !q.denominatorWords.isEmpty && q.denominatorWords.count <= 128 else { throw Refusal.integerRow }
            // sign is encoded as 0,1,2 for -1,0,+1; no signed cast ambiguity.
            try word(UInt64(q.sign + 1), &e)
            try count(q.numeratorWords.count, &e)
            for w in q.numeratorWords { try word(UInt64(w), &e) }
            try count(q.denominatorWords.count, &e)
            for w in q.denominatorWords { try word(UInt64(w), &e) }
        }
        func rationals(_ values: [Q], _ e: inout SelectedHoleMappedMeshV5.Encoding) throws {
            guard values.count <= 4096 else { throw Refusal.encodingBudget }
            try count(values.count, &e)
            for value in values { try rational(value, &e) }
        }
        func point(_ value: Point, _ e: inout SelectedHoleMappedMeshV5.Encoding) throws {
            try rational(value.x, &e); try rational(value.y, &e)
        }
        func points(_ values: [Point], _ e: inout SelectedHoleMappedMeshV5.Encoding) throws {
            guard values.count <= 4096 else { throw Refusal.encodingBudget }
            try count(values.count, &e)
            for value in values { try point(value, &e) }
        }
        func rows(_ values: [AffineRow], _ e: inout SelectedHoleMappedMeshV5.Encoding) throws {
            guard values.count <= 3 else { throw Refusal.encodingBudget }
            try count(values.count, &e)
            for value in values {
                try rational(value.ax, &e); try rational(value.ay, &e)
                try rational(value.constant, &e); try rational(value.denominator, &e)
            }
        }
    }
}
#endif
