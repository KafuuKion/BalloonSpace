#if BALLOON_DONUT_PRODUCT_PREPARATION
import Foundation
/// Direct numerical material data, derived from ChartMaterialProof in the pinned
/// endpoint. All original exact partition, omitted-support, affine-identity and
/// closed-grid tests remain. No old proof/token, ledger, encoding or receipt is
/// issued. Source UV is converted once at builder construction.
/// A patch's material is a factorized chart, not vertex-only UV interpolation.
enum DirectDrawableMaterial {
#if BALLOON_OWNED_DRAWABLE_VALID_FRONTIER
    private static let maximumOmitted=DirectDrawableRepairLimits.maximumOmitted
    private static let maximumSelectedFaces=DirectDrawableRepairLimits.maximumDiskFaces
#else
    private static let maximumOmitted=128
    private static let maximumSelectedFaces=384
#endif
    typealias Q = BoundedRational
    static let gridVersion: UInt64 = 1
    static let extendedGridVersion: UInt64 = 2
    static let structuralScoreLimit = 4096
    static let maximumRing = DirectDrawableRepairLimits.maximumRing
    static let maximumSource = DirectDrawableRepairLimits.maximumDiskFaces
    enum Refusal: String, Error {
        case dimensions, indices, nonfinite, canonicalDomain, canonicalTopology
        case canonicalCoverage, sourceWinding, atlasIncidence, selectedPatchBoundary
        case selectedPatchCoverage, omittedUnreferenced, affineIdentity, integerRow
        case workBudget, gridZeroExtent, gridOutOfDomain, gridOccupancy
        case gridMemberships, gridDeclaration, queryAdmission, materialCoverage, cornerWeights
    }
#if BALLOON_OWNED_MATERIAL_GRID_FAILURE_OBSERVER
    /// Failure-only detached values. No owner, callback, authority, or retry is retained.
    struct GridOccupancyCapture {
        let ring: [Int], worldSource: [[Int]], uvSource: [[Int]]
        let selectedFaces: [Int], omitted: [Int]
        let sourceUV: [Vector2], originalAtlas: [[Int]], selectedAtlas: [Int]
        let failingBin: Int, currentSelectedAtlasOrdinal: Int, currentOriginalAtlasID: Int
        let existingSelectedAtlasOrdinals: [Int]
        let membershipsBeforeFailure: Int, maximumOccupancyBeforeFailure: Int
        let xCuts: [Q.CanonicalWords], yCuts: [Q.CanonicalWords]
    }
    struct GridOccupancyObservation: Error, CustomStringConvertible {
        let capture: GridOccupancyCapture?
        let captureFailure: String?
#if BALLOON_MATERIAL_GRID_QUANTILE_REFINEMENT
        var constructionRoute: String? = nil
#endif
        // Even an internal caller that only describes the diagnostic wrapper sees
        // the original reason. The owned publication boundary unwraps its type.
        var description: String { Refusal.gridOccupancy.rawValue }
    }
    private static func observeGridOccupancy(ring: [Int], worldSource: [[Int]], uvSource: [[Int]],
        source: Source, selectedFaces: [Int], omitted: [Int], selectedAtlas: [Int],
        failingBin: Int, currentOrdinal: Int, existing: [Int], memberships: Int,
        maximumOccupancy: Int, xCuts: [Q], yCuts: [Q]) -> GridOccupancyObservation {
        // Admit every container count before walking or capturing its contents.
        // These are diagnostic shape checks only; no geometry is reevaluated.
        guard (3...maximumRing).contains(ring.count), worldSource.count <= maximumSource, uvSource.count <= maximumSource,
              selectedFaces.count <= maximumSelectedFaces, omitted.count <= maximumOmitted,
              (1...4096).contains(source.uv.count), (1...4096).contains(source.atlas.count),
              (1...4096).contains(selectedAtlas.count), existing.count == 32,
              xCuts.count == yCuts.count, xCuts.count == 9 || xCuts.count == 17 else {
            return GridOccupancyObservation(capture: nil, captureFailure: "container_bounds")
        }
        guard worldSource.count == ring.count - 2, uvSource.count == ring.count - 2,
              worldSource.allSatisfy({ $0.count == 3 }), uvSource.allSatisfy({ $0.count == 3 }),
              source.atlas.allSatisfy({ $0.count == 3 }),
              (0..<((xCuts.count-1)*(xCuts.count-1))).contains(failingBin), (0..<selectedAtlas.count).contains(currentOrdinal),
              (0..<2048).contains(memberships), maximumOccupancy == 32 else {
            return GridOccupancyObservation(capture: nil, captureFailure: "shape_bounds")
        }
        let uvCount = source.uv.count, atlasCount = source.atlas.count
        guard ring.allSatisfy({ $0 >= 0 && $0 < uvCount }),
              omitted.allSatisfy({ $0 >= 0 && $0 < uvCount }),
              worldSource.allSatisfy({ $0.allSatisfy({ $0 >= 0 && $0 < uvCount }) }),
              uvSource.allSatisfy({ $0.allSatisfy({ $0 >= 0 && $0 < uvCount }) }),
              source.atlas.allSatisfy({ $0.allSatisfy({ $0 >= 0 && $0 < uvCount }) }),
              selectedFaces.allSatisfy({ $0 >= 0 && $0 < atlasCount }),
              selectedAtlas.allSatisfy({ $0 >= 0 && $0 < atlasCount }),
              existing.allSatisfy({ $0 >= 0 && $0 < currentOrdinal }) else {
            return GridOccupancyObservation(capture: nil, captureFailure: "index_bounds")
        }
        let xc = xCuts.map { $0.canonicalWords }, yc = yCuts.map { $0.canonicalWords }
        for cut in xc + yc {
            guard (-1...1).contains(cut.sign), cut.numeratorWords.count <= 128,
                  (1...128).contains(cut.denominatorWords.count) else {
                return GridOccupancyObservation(capture: nil, captureFailure: "rational_word_bounds")
            }
        }
        return GridOccupancyObservation(capture: GridOccupancyCapture(
            ring: ring, worldSource: worldSource, uvSource: uvSource,
            selectedFaces: selectedFaces, omitted: omitted, sourceUV: source.uv,
            originalAtlas: source.atlas, selectedAtlas: selectedAtlas, failingBin: failingBin,
            currentSelectedAtlasOrdinal: currentOrdinal, currentOriginalAtlasID: selectedAtlas[currentOrdinal],
            existingSelectedAtlasOrdinals: existing, membershipsBeforeFailure: memberships,
            maximumOccupancyBeforeFailure: maximumOccupancy, xCuts: xc, yCuts: yc), captureFailure: nil)
    }
#endif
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
    /// Lifetime is the immutable material source, shared by its builder/patches.
    /// No world coordinates, frame state or material-field values are cached here.
    struct Source {
        let uv: [Vector2], atlas: [[Int]], distance: [Float], exactUV: [Point]
        let atlasBounds: [Bounds], atlasRecords: [AtlasRecord]
        private let atlasBins: [[Int]]
        private let binSide: Int
        private let minX: Double, minY: Double, width: Double, height: Double
        init(_ prepared: PreparedApprovedHoleGeometry) throws {
            let c=prepared.content
            try self.init(uv:c.mapping.uv,atlas:c.mapping.triangles,distance:c.mapping.boundaryDistance.map(Float.init))
        }
        /// Current-contour render atlas: values sampled from the original material,
        /// with ordinary vertex interpolation, not an old patch certificate.
        init(uv sourceUV:[Vector2],atlas sourceAtlas:[[Int]],distance sourceDistance:[Float]) throws {
            uv=sourceUV;atlas=sourceAtlas;distance=sourceDistance
            guard (1...4096).contains(uv.count), (1...4096).contains(atlas.count),
                  distance.count == uv.count, distance.allSatisfy({ $0.isFinite && $0 >= 0 && $0 <= 1 }),
                  uv.allSatisfy(HoleGeometryKernel.finite) else { throw Refusal.dimensions }
            let points = try uv.map { try Point(x: Q(exactly: $0.x), y: Q(exactly: $0.y)) }
            exactUV = points
            var boxes: [Bounds] = [], records: [AtlasRecord] = []
            for (ai,t) in atlas.enumerated() {
                guard t.count == 3, t[0] != t[1], t[1] != t[2], t[0] != t[2] else { throw Refusal.indices }
                let vertices = try DirectDrawableMaterial.indexed(t,points)
                boxes.append(try DirectDrawableMaterial.bounds(vertices))
                records.append(AtlasRecord(atlasOrdinal:ai,vertices:t,points:vertices,
                    twiceArea:try DirectDrawableMaterial.det(vertices[0],vertices[1],vertices[2])))
            }
            atlasBounds = boxes; atlasRecords = records
            let x0=uv.map(\.x).min()!,x1=uv.map(\.x).max()!
            let y0=uv.map(\.y).min()!,y1=uv.map(\.y).max()!
            guard x1>x0,y1>y0 else {throw Refusal.gridZeroExtent}
            minX=x0;minY=y0;width=x1-x0;height=y1-y0
            // Modest derived density, not an admission/work budget. Neighbor bins
            // make the broad phase conservative; exact overlap remains below.
            let side=max(1,Int((Double(atlas.count)/8).squareRoot().rounded(.up)))
            binSide=side
            var bins=Array(repeating:[Int](),count:side*side)
            func cell(_ x:Double,_ origin:Double,_ span:Double)->Int {
                max(0,min(side-1,Int(floor((x-origin)/span*Double(side)))))
            }
            for (ai,t) in atlas.enumerated() {
                let v=t.map{sourceUV[$0]}
                let xa=cell(v.map(\.x).min()!,x0,x1-x0),xb=cell(v.map(\.x).max()!,x0,x1-x0)
                let ya=cell(v.map(\.y).min()!,y0,y1-y0),yb=cell(v.map(\.y).max()!,y0,y1-y0)
                for y in ya...yb {for x in xa...xb {bins[y*side+x].append(ai)}}
            }
            atlasBins=bins
        }
        /// Transient current-contour vertices use ordinary interpolation. They
        /// never enter exact patch construction, so do not rebuild rational UVs,
        /// overlap records or a spatial index for every accepted physics frame.
        init(renderUV:[Vector2],atlas renderAtlas:[[Int]],distance renderDistance:[Float]) throws {
            // This transient numerical draw source is consumed as dynamic GPU
            // arrays, outside the legacy exact-patch capacity contract.
            guard !renderUV.isEmpty, !renderAtlas.isEmpty,
                  renderDistance.count == renderUV.count,
                  renderUV.allSatisfy(HoleGeometryKernel.finite),
                  renderDistance.allSatisfy({$0.isFinite && $0>=0 && $0<=1}),
                  renderAtlas.allSatisfy({t in t.count==3 && t.allSatisfy{renderUV.indices.contains($0)}})
            else {throw Refusal.dimensions}
            uv=renderUV;atlas=renderAtlas;distance=renderDistance
            exactUV=[];atlasBounds=[];atlasRecords=[];atlasBins=[]
            binSide=0;minX=0;minY=0;width=0;height=0
        }
        /// Closed AABB candidates in original ordinal order. Double bins only
        /// exclude distant source triangles; cached rational bounds decide overlap.
        func candidateAtlas(for ring:[Int])->[Int] {
            let p=ring.map{uv[$0]},xs=p.map(\.x),ys=p.map(\.y)
            func cell(_ x:Double,_ origin:Double,_ span:Double)->Int {
                max(0,min(binSide-1,Int(floor((x-origin)/span*Double(binSide)))))
            }
            let xa=max(0,cell(xs.min()!.nextDown,minX,width)-1)
            let xb=min(binSide-1,cell(xs.max()!.nextUp,minX,width)+1)
            let ya=max(0,cell(ys.min()!.nextDown,minY,height)-1)
            let yb=min(binSide-1,cell(ys.max()!.nextUp,minY,height)+1)
            var ids=Set<Int>()
            for y in ya...yb {for x in xa...xb {ids.formUnion(atlasBins[y*binSide+x])}}
            return ids.sorted()
        }
    }
    struct Patch {
        let ring: [Int]
        let canonical: [Point]
        let canonicalTwiceArea: Q
        let worldSource: [[Int]]
        let uvSource: [[Int]]
        let worldCanonical: [[Point]]
        let source: Source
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
        let legacyStructuralScore: Int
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
    private static func q(_ d: Double) throws -> Q {  return try Q(exactly: d) }
    private static func add(_ a: Q, _ b: Q) throws -> Q {  return try a.adding(b) }
    private static func sub(_ a: Q, _ b: Q) throws -> Q {  return try a.subtracting(b) }
    private static func mul(_ a: Q, _ b: Q) throws -> Q {  return try a.multiplied(by: b) }
    private static func div(_ a: Q, _ b: Q) throws -> Q {  return try a.divided(by: b) }
    private static func cmp(_ a: Q, _ b: Q) throws -> Int {  return try a.compared(to: b) }
    private static func equal(_ a: Q, _ b: Q) throws -> Bool {  return a == b }
    private static func equal(_ a: Point, _ b: Point) throws -> Bool {  return a == b }
    private static func det(_ a: Point, _ b: Point, _ c: Point) throws -> Q {
        let x = try mul(sub(b.x, a.x), sub(c.y, a.y))
        let y = try mul(sub(b.y, a.y), sub(c.x, a.x))
        return try sub(x, y)
    }
    private static func area(_ polygon: [Point]) throws -> Q {
        guard polygon.count <= maximumRing else { throw Refusal.dimensions }
        var sum = Q(0)
        if polygon.count >= 3 {
            for i in 1..<(polygon.count - 1) {  sum = try add(sum, det(polygon[0], polygon[i], polygon[i + 1])) }
        }
        return sum
    }
    private static func sum(_ values: [Q]) throws -> Q {
        guard values.count <= 12 else { throw Refusal.dimensions }
        var out = Q(0)
        for value in values {  out = try add(out, value) }
        return out
    }
    private static func affine(_ w: [Q], _ t: [Point]) throws -> Point {
        guard w.count == 3 && t.count == 3 else { throw Refusal.dimensions }
        let x = try add(add(mul(w[0], t[0].x), mul(w[1], t[1].x)), mul(w[2], t[2].x))
        let y = try add(add(mul(w[0], t[0].y), mul(w[1], t[1].y)), mul(w[2], t[2].y))
        return Point(x: x, y: y)
    }
    private static func weights(_ x: Point, _ t: [Point]) throws -> [Q] {
        guard t.count == 3 else { throw Refusal.dimensions }
        let d = try det(t[0], t[1], t[2])
        guard d.sign > 0 else { throw Refusal.sourceWinding }
        return try [div(det(x, t[1], t[2]), d), div(det(t[0], x, t[2]), d), div(det(t[0], t[1], x), d)]
    }
    struct Bounds { let minX: Q; let maxX: Q; let minY: Q; let maxY: Q }
    private static func bounds(_ t: [Point]) throws -> Bounds {
        guard !t.isEmpty && t.count <= maximumRing else { throw Refusal.dimensions }
        var minX = t[0].x, maxX = t[0].x, minY = t[0].y, maxY = t[0].y
        for v in t.dropFirst() {
            if try cmp(v.x, minX) < 0 { minX = v.x }
            if try cmp(v.x, maxX) > 0 { maxX = v.x }
            if try cmp(v.y, minY) < 0 { minY = v.y }
            if try cmp(v.y, maxY) > 0 { maxY = v.y }
        }
        return Bounds(minX: minX, maxX: maxX, minY: minY, maxY: maxY)
    }
    private static func overlap(_ a: Bounds, _ b: Bounds) throws -> Bool {
        let c0 = try cmp(a.minX, b.maxX), c1 = try cmp(b.minX, a.maxX)
        let c2 = try cmp(a.minY, b.maxY), c3 = try cmp(b.minY, a.maxY)
        return c0 <= 0 && c1 <= 0 && c2 <= 0 && c3 <= 0
    }
    private static func indexed(_ ids: [Int], _ points: [Point]) throws -> [Point] {
        guard ids.count <= maximumRing else { throw Refusal.dimensions }
        var result: [Point] = []
        for i in ids {  guard i >= 0 && i < points.count else { throw Refusal.indices }; result.append(points[i]) }
        return result
    }
    private static func chartPoints(_ ids: [Int], _ map: [Int: Point]) throws -> [Point] {
        guard ids.count <= maximumRing else { throw Refusal.dimensions }
        var result: [Point] = []
        for i in ids {  guard let v = map[i] else { throw Refusal.indices }; result.append(v) }
        return result
    }
    private struct Directed: Hashable { let a: Int; let b: Int }
    private struct Edge: Hashable { let a: Int; let b: Int }
    private struct RawRow { let x: Q; let y: Q; let c: Q }
    private static func barycentricRows(_ t: [Point]) throws -> [RawRow] {
        guard t.count == 3 else { throw Refusal.dimensions }
        let d = try det(t[0], t[1], t[2])
        guard d.sign > 0 else { throw Refusal.sourceWinding }
        var rows: [RawRow] = []
        for i in 0..<3 {
            let a = t[(i + 1) % 3], b = t[(i + 2) % 3]
            let x = try div(sub(a.y, b.y), d)
            let y = try div(sub(b.x, a.x), d)
            let c = try div(sub(mul(a.x, b.y), mul(a.y, b.x)), d)
            rows.append(RawRow(x: x, y: y, c: c))
        }
        return rows
    }
    private static func valueRow(_ rows: [RawRow], _ values: [Q]) throws -> RawRow {
        guard rows.count == 3 && values.count == 3 else { throw Refusal.dimensions }
        var x = Q(0), y = Q(0), c = Q(0)
        for i in 0..<3 {
            x = try add(x, mul(rows[i].x, values[i]))
            y = try add(y, mul(rows[i].y, values[i]))
            c = try add(c, mul(rows[i].c, values[i]))
        }
        return RawRow(x: x, y: y, c: c)
    }
    private static func equal(_ a: RawRow, _ b: RawRow) throws -> Bool {
        let x = try equal(a.x, b.x), y = try equal(a.y, b.y), c = try equal(a.c, b.c)
        return x && y && c
    }
    private static func identities(_ rows: [RawRow], _ values: [Point], _ expected: [RawRow]) throws {
        guard rows.count == 3 && values.count == 3 && expected.count == 2 else { throw Refusal.dimensions }
        let unity = try valueRow(rows, [Q(1), Q(1), Q(1)])
        guard try equal(unity, RawRow(x: Q(0), y: Q(0), c: Q(1))) else { throw Refusal.affineIdentity }
        let x = try valueRow(rows, [values[0].x, values[1].x, values[2].x])
        let y = try valueRow(rows, [values[0].y, values[1].y, values[2].y])
        guard try equal(x, expected[0]), try equal(y, expected[1]) else { throw Refusal.affineIdentity }
    }
    private static func positiveInteger(_ words: [UInt32]) throws -> Q {
        guard !words.isEmpty && words.count <= 128 else { throw Refusal.integerRow }
        return try Q(sign: 1, numeratorWords: words, denominatorWords: [1])
    }
    private static func lcm(_ a: Q, _ b: Q) throws -> Q {
        let ratio = try div(a, b)
        // b / gcd(a,b) is the denominator of reduced a/b.
        let factor = try positiveInteger(ratio.canonicalWords.denominatorWords)
        return try mul(a, factor)
    }
    private static func normalize(_ r: RawRow) throws -> AffineRow {
        let dx = try positiveInteger(r.x.canonicalWords.denominatorWords)
        let dy = try positiveInteger(r.y.canonicalWords.denominatorWords)
        let dc = try positiveInteger(r.c.canonicalWords.denominatorWords)
        let d = try lcm(lcm(dx, dy), dc)
        let ax = try mul(r.x, d), ay = try mul(r.y, d), c = try mul(r.c, d)
        guard d.sign > 0, d.canonicalWords.denominatorWords == [1],
              ax.canonicalWords.denominatorWords == [1], ay.canonicalWords.denominatorWords == [1],
              c.canonicalWords.denominatorWords == [1] else { throw Refusal.integerRow }
        return AffineRow(ax: ax, ay: ay, constant: c, denominator: d)
    }
    private static func normalized(_ rows: [RawRow]) throws -> [AffineRow] {
        guard rows.count <= 3 else { throw Refusal.dimensions }
        var result: [AffineRow] = []
        for row in rows {  result.append(try normalize(row)) }
        return result
    }
    private static func numerator(_ row: AffineRow, _ point: Point) throws -> Q {
        try add(add(mul(row.ax, point.x), mul(row.ay, point.y)), row.constant)
    }
    private static func evaluate(_ row: AffineRow, _ point: Point) throws -> Q {
        guard row.denominator.sign > 0 else { throw Refusal.integerRow }
        return try div(numerator(row, point), row.denominator)
    }

    // Positive oriented triangles + exact cancellation + the simple native ring
    // give winding one inside and zero outside. Convex canonical triangles are
    // inside the canonical ring. No intersection enumeration is needed.
    private static func canonicalTopology(_ ts: [[Int]], _ cp: [Int: Point],
                                          _ ring: [Int], _ boundary: [Directed: Int],
                                          _ expectedArea: Q) throws -> Partition {
        guard ts.count == ring.count - 2 else { throw Refusal.canonicalTopology }
        var incidence: [Directed: Int] = [:], order: [Directed] = []
        var total = Q(0)
        for t in ts {
            guard t.count == 3 && t[0] != t[1] && t[1] != t[2] && t[0] != t[2] else { throw Refusal.indices }
            let points = try chartPoints(t, cp)
            let a = try det(points[0], points[1], points[2])
            guard a.sign > 0 else { throw Refusal.canonicalTopology }
            total = try add(total, a)
            for i in 0..<3 {
                let e = Directed(a: t[i], b: t[(i + 1) % 3])
                guard incidence[e] == nil else { throw Refusal.canonicalTopology }
                incidence[e] = 1; order.append(e)
            }
        }
        for e in order {
            let reverse = Directed(a: e.b, b: e.a)
            guard 1 - (incidence[reverse] ?? 0) == (boundary[e] ?? 0) - (boundary[reverse] ?? 0) else { throw Refusal.canonicalTopology }
        }
        for i in ring.indices {
            let a = ring[i], b = ring[(i + 1) % ring.count]
            guard incidence[Directed(a: a, b: b)] == 1 && incidence[Directed(a: b, b: a)] == nil else { throw Refusal.canonicalTopology }
        }
        guard try equal(total, expectedArea) else { throw Refusal.canonicalCoverage }
        return Partition(triangleCount: ts.count, twiceArea: total, directedEdgeCount: order.count,
                         internalEdgeCount: (order.count - ring.count) / 2)
    }
    // Least bin k whose upper cut is >= x. Coordinates outside the grid are
    // rejected by the query entry; construction may search an overlapping face
    // box whose minimum lies below the outer minimum, which naturally gives0.
    private static func firstBin(_ x: Q, _ cuts: [Q]) throws -> Int {
        guard cuts.count == 9 || cuts.count == 17 else { throw Refusal.gridDeclaration }
        let count = cuts.count - 1
        var lo = 0, hi = count
        while lo < hi {
            let mid = lo + (hi - lo) / 2
            if try cmp(x, cuts[mid + 1]) <= 0 { hi = mid } else { lo = mid + 1 }
        }
        guard lo < count else { throw Refusal.gridOutOfDomain }
        return lo
    }
    // Greatest bin k whose lower cut is <= x. Closed cut ownership therefore
    // inserts a touching face on BOTH sides, while queries choose the lower bin.
    private static func lastBin(_ x: Q, _ cuts: [Q]) throws -> Int {
        guard cuts.count == 9 || cuts.count == 17 else { throw Refusal.gridDeclaration }
        let count = cuts.count - 1
        var lo = 0, hi = count
        while lo < hi {
            let mid = lo + (hi - lo) / 2
            if try cmp(cuts[mid], x) <= 0 { lo = mid + 1 } else { hi = mid }
        }
        guard lo > 0 else { throw Refusal.gridOutOfDomain }
        return lo - 1
    }
    private static func gridDimension(_ grid: Grid) throws -> Int {
        let count: Int
        switch grid.schema { case gridVersion: count = 8; case extendedGridVersion: count = 16
        default: throw Refusal.gridDeclaration }
        guard grid.xCuts.count == count + 1, grid.yCuts.count == count + 1,
              grid.bins.count == count * count else { throw Refusal.gridDeclaration }
        return count
    }
    private static func queryBin(_ x: Point, _ grid: Grid) throws -> Int {
        let count = try gridDimension(grid)
        let x0 = try cmp(x.x, grid.xCuts[0]), x1 = try cmp(x.x, grid.xCuts[count])
        let y0 = try cmp(x.y, grid.yCuts[0]), y1 = try cmp(x.y, grid.yCuts[count])
        guard x0 >= 0 && x1 <= 0 && y0 >= 0 && y1 <= 0 else { throw Refusal.gridOutOfDomain }
        let i = try firstBin(x.x, grid.xCuts), j = try firstBin(x.y, grid.yCuts)
        return j * count + i
    }
#if BALLOON_MATERIAL_GRID_QUANTILE_REFINEMENT
    static func gridBounds(_ t: [Point]) throws -> Bounds { try bounds(t) }
    static func gridQueryBin(_ x: Point, _ grid: Grid) throws -> Int { try queryBin(x, grid) }
    /// Optional construction accounting, never a query or physical solver budget.
    /// Only lower limits are accepted by focused controls; production uses defaults.
    struct GridConstructionWork {
        let comparisonLimit: Int, arithmeticLimit: Int, visitLimit: Int
        var comparisons = 0, arithmetic = 0, visits = 0
        var attempts = 0, refined = false, selectedCount = 0, reserved = false
        var firstUniformBin: Int?, firstUniformOrdinal: Int?, firstUniformMemberships: Int?
        var refusalDetail: String?
        var sortCapacitySlots = 0
        var recordStrideBytes = MemoryLayout<GridCenter>.stride
        var coefficientCapacityWordsBound = 0, sortRecordBytesBound = 0
        init(comparisonLimit: Int = 196608, arithmeticLimit: Int = 32768,
             visitLimit: Int = 262144) {
            self.comparisonLimit = comparisonLimit; self.arithmeticLimit = arithmeticLimit
            self.visitLimit = visitLimit
        }
        mutating func spendComparisons(_ n: Int = 1) throws {
            guard n >= 0 && comparisons <= comparisonLimit && n <= comparisonLimit - comparisons else { throw Refusal.workBudget }
            comparisons += n
        }
        mutating func spendArithmetic(_ n: Int = 1) throws {
            guard n >= 0 && arithmetic <= arithmeticLimit && n <= arithmeticLimit - arithmetic else { throw Refusal.workBudget }
            arithmetic += n
        }
        mutating func spendVisits(_ n: Int = 1) throws {
            guard n >= 0 && visits <= visitLimit && n <= visitLimit - visits else { throw Refusal.workBudget }
            visits += n
        }
        mutating func reserve(_ n: Int, axisBins: Int = 8) throws {
            guard !reserved, (1...4096).contains(n), axisBins == 8 || axisBins == 16,
                  (0...196608).contains(comparisonLimit), (0...32768).contains(arithmeticLimit),
                  (0...262144).contains(visitLimit) else { throw Refusal.workBudget }
            var levels = 0, width = 1
            while width < n { width = try DirectDrawableMaterial.product(width, 2); levels = try DirectDrawableMaterial.plus(levels, 1) }
            let sorting = try DirectDrawableMaterial.product(DirectDrawableMaterial.product(2, n), levels)
            let comparisonBound = try DirectDrawableMaterial.plus(DirectDrawableMaterial.plus(DirectDrawableMaterial.product(axisBins == 8 ? 22 : 26, n), sorting), 2 * axisBins)
            let arithmeticBound = try DirectDrawableMaterial.plus(DirectDrawableMaterial.product(4, n), 4 * (axisBins - 1))
            // Includes all movement loop categories listed in RESOURCE-ACCOUNTING.md.
            let visitBound = try DirectDrawableMaterial.plus(DirectDrawableMaterial.plus(DirectDrawableMaterial.product(2, sorting), DirectDrawableMaterial.product(10, n)), axisBins == 8 ? 4290 : 4610)
            let slots = try DirectDrawableMaterial.product(2, n)
            let bytes = try DirectDrawableMaterial.product(8192, MemoryLayout<GridCenter>.stride)
            let coefficientWords = try DirectDrawableMaterial.product(8192, 256)
            guard slots <= 8192, coefficientWords <= 2097152,
                  comparisonBound <= comparisonLimit, arithmeticBound <= arithmeticLimit,
                  visitBound <= visitLimit else { throw Refusal.workBudget }
            selectedCount = n; sortRecordBytesBound = bytes
            coefficientCapacityWordsBound = coefficientWords; reserved = true
        }
    }
    struct GridCenter { let value: Q; let ordinal: Int }
    struct GridOverflow {
        let bin: Int, ordinal: Int, existing: [Int], memberships: Int, maximumOccupancy: Int
    }
    struct GridConstructionFailure: Error, CustomStringConvertible {
        let reason: String, attempt: Int, overflow: GridOverflow?
        let xCuts: [Q], yCuts: [Q]
        var description: String { Refusal.gridOccupancy.rawValue }
    }
    struct GridConstructionResult { let grid: Grid; let queryBound: Int }
    private enum GridAttempt { case admitted(Grid), occupancy(GridOverflow) }
    private static func checkedRetainedScalar(_ value: Q) throws -> Q {
        let words = value.canonicalWords
        let capacity = try plus(words.numeratorWords.capacity, words.denominatorWords.capacity)
        guard words.numeratorWords.count <= 128, words.denominatorWords.count <= 128,
              capacity <= 256 else { throw Refusal.workBudget }
        return value
    }
    private static func gridCompare(_ a: Q, _ b: Q, _ work: inout GridConstructionWork) throws -> Int {
        try work.spendComparisons(); return try cmp(a, b)
    }
    private static func gridMidpoint(_ a: Q, _ b: Q, _ work: inout GridConstructionWork) throws -> Q {
        try work.spendArithmetic(); let total = try add(a, b)
        try work.spendArithmetic(); return try checkedRetainedScalar(div(total, Q(2)))
    }
    private static func gridFirstBin(_ x: Q, _ cuts: [Q], _ work: inout GridConstructionWork) throws -> Int {
        guard cuts.count == 9 || cuts.count == 17 else { throw Refusal.gridDeclaration }
        let count = cuts.count - 1
        var lo = 0, hi = count
        while lo < hi {
            let mid = lo + (hi - lo) / 2
            if try gridCompare(x, cuts[mid + 1], &work) <= 0 { hi = mid } else { lo = mid + 1 }
        }
        guard lo < count else { throw Refusal.gridOutOfDomain }
        return lo
    }
    private static func gridLastBin(_ x: Q, _ cuts: [Q], _ work: inout GridConstructionWork) throws -> Int {
        guard cuts.count == 9 || cuts.count == 17 else { throw Refusal.gridDeclaration }
        let count = cuts.count - 1
        var lo = 0, hi = count
        while lo < hi {
            let mid = lo + (hi - lo) / 2
            if try gridCompare(cuts[mid], x, &work) <= 0 { lo = mid + 1 } else { hi = mid }
        }
        guard lo > 0 else { throw Refusal.gridOutOfDomain }
        return lo - 1
    }
    /// The same closed insertion implementation is used by BOTH attempts.
    /// An overflow retains only the final bin's <=32 indices, never the grid.
    private static func insertGrid(xCuts: [Q], yCuts: [Q], selectedAtlas: [Int],
        selectedBounds: [Bounds], work: inout GridConstructionWork) throws -> GridAttempt {
        guard xCuts.count == yCuts.count, xCuts.count == 9 || xCuts.count == 17 else { throw Refusal.gridDeclaration }
        let count = xCuts.count - 1
        var bins: [[Int]] = []
        for _ in 0..<(count * count) {
            if work.refined { try work.spendVisits() }
            bins.append([])
        }
        var memberships = 0, maximumOccupancy = 0
        for si in selectedAtlas.indices {
            if work.refined { try work.spendVisits() }
            let b = selectedBounds[si]
            let x0: Int, x1: Int, y0: Int, y1: Int
            if work.refined {
                x0 = try gridFirstBin(b.minX, xCuts, &work); x1 = try gridLastBin(b.maxX, xCuts, &work)
                y0 = try gridFirstBin(b.minY, yCuts, &work); y1 = try gridLastBin(b.maxY, yCuts, &work)
            } else {
                x0 = try firstBin(b.minX, xCuts); x1 = try lastBin(b.maxX, xCuts)
                y0 = try firstBin(b.minY, yCuts); y1 = try lastBin(b.maxY, yCuts)
            }
            guard x0 <= x1 && y0 <= y1 else { throw Refusal.gridDeclaration }
            for y in y0...y1 {
                if work.refined { try work.spendVisits() }
                for x in x0...x1 {
                    if work.refined { try work.spendVisits() }
                    let bin = y * count + x
                    if let last = bins[bin].last { guard last < si else { throw Refusal.gridDeclaration } }
                    bins[bin].append(si); memberships += 1
                    maximumOccupancy = max(maximumOccupancy, bins[bin].count)
                }
            }
        }
        return .admitted(Grid(schema: count == 8 ? gridVersion : extendedGridVersion, xCuts: xCuts, yCuts: yCuts, bins: bins,
                              memberships: memberships, maximumOccupancy: maximumOccupancy))
    }
    private static func uniformCuts(_ box: Bounds) throws -> (x: [Q], y: [Q]) {
        let dx = try sub(box.maxX, box.minX), dy = try sub(box.maxY, box.minY)
        guard dx.sign > 0 && dy.sign > 0 else { throw Refusal.gridZeroExtent }
        let sx = try div(dx, Q(8)), sy = try div(dy, Q(8))
        var xCuts: [Q] = [], yCuts: [Q] = []
        for i in 0...8 {
            xCuts.append(try add(box.minX, mul(Q(i), sx)))
            yCuts.append(try add(box.minY, mul(Q(i), sy)))
        }
        for i in 0..<8 {
            guard try cmp(xCuts[i], xCuts[i + 1]) < 0,
                  try cmp(yCuts[i], yCuts[i + 1]) < 0 else { throw Refusal.gridZeroExtent }
        }
        guard try equal(xCuts[8], box.maxX), try equal(yCuts[8], box.maxY) else { throw Refusal.affineIdentity }
        return (xCuts, yCuts)
    }
    // The original metered query charges3 per binary-search iteration. Width16
    // adds at most one iteration/axis;32 conservatively covers those6 plus
    // dimension/schema and index bookkeeping. The4096 ceiling is unchanged.
    static func gridQueryBound(_ grid: Grid, _ sourceTriangleCount: Int) throws -> Int {
        guard (1...maximumSource).contains(sourceTriangleCount) else { throw Refusal.dimensions }
        let count = try gridDimension(grid)
        return try plus(count == 8 ? 426 : 458,
            plus(product(sourceTriangleCount, 32), product(grid.maximumOccupancy, 51)))
    }
    static func refinedGridDimension(sourceTriangleCount: Int) throws -> Int {
        guard (1...maximumSource).contains(sourceTriangleCount) else { throw Refusal.dimensions }
        return try plus(426, plus(product(sourceTriangleCount, 32), product(32, 51))) <= structuralScoreLimit ? 8 : 16
    }
    private static func gridResult(_ grid: Grid, _ sourceTriangleCount: Int) throws -> GridConstructionResult {
        let queryBound = try gridQueryBound(grid, sourceTriangleCount)
        return GridConstructionResult(grid: grid, queryBound: queryBound)
    }
    private static func gridInputCounts(_ selectedAtlas: [Int], _ selectedBounds: [Bounds], _ sourceTriangleCount: Int) throws {
        guard (1...4096).contains(selectedAtlas.count), selectedBounds.count == selectedAtlas.count,
              (1...maximumSource).contains(sourceTriangleCount) else { throw Refusal.dimensions }
    }
    /// Focused baseline uses the identical production uniform cuts and insertion.
    static func uniformGrid(box: Bounds, selectedAtlas: [Int], selectedBounds: [Bounds],
        sourceTriangleCount: Int) throws -> GridConstructionResult {
        try gridInputCounts(selectedAtlas, selectedBounds, sourceTriangleCount)
        let cuts = try uniformCuts(box); var work = GridConstructionWork()
        switch try insertGrid(xCuts: cuts.x, yCuts: cuts.y, selectedAtlas: selectedAtlas, selectedBounds: selectedBounds, work: &work) {
        case .admitted(let grid): return try gridResult(grid, sourceTriangleCount)
        case .occupancy(let overflow): throw GridConstructionFailure(reason: "uniform_occupancy", attempt: 1,
            overflow: overflow, xCuts: cuts.x, yCuts: cuts.y)
        }
    }
    private static func quantileAxis(_ box: Bounds, _ selectedBounds: [Bounds], _ axis: Int,
        _ ranks: UnsafeBufferPointer<Int>, _ work: inout GridConstructionWork, axisBins: Int) throws -> [Q] {
        let n = selectedBounds.count, low = axis == 0 ? box.minX : box.minY, high = axis == 0 ? box.maxX : box.maxY
        // Exactly n initialized records per buffer; allocator padding must not
        // make a valid logical size exceed the declared 8192-slot/byte bounds.
        try work.spendVisits(try product(2, n))
        return try withUnsafeTemporaryAllocation(of: GridCenter.self, capacity: n) { first in
            first.initialize(repeating: GridCenter(value: Q(0), ordinal: 0))
            defer { first.deinitialize() }
            return try withUnsafeTemporaryAllocation(of: GridCenter.self, capacity: n) { second in
                second.initialize(repeating: GridCenter(value: Q(0), ordinal: 0))
                defer { second.deinitialize() }
                var centers = first, scratch = second
                let capacity = try plus(centers.count, scratch.count)
                guard capacity <= 8192,
                      try product(capacity, MemoryLayout<GridCenter>.stride) <= work.sortRecordBytesBound else { throw Refusal.workBudget }
                work.sortCapacitySlots = max(work.sortCapacitySlots, capacity)
                for i in 0..<n {
                    try work.spendVisits()
                    let b = selectedBounds[i], a = axis == 0 ? b.minX : b.minY, z = axis == 0 ? b.maxX : b.maxY
                    let l = try gridCompare(a, low, &work) > 0 ? a : low
                    let h = try gridCompare(z, high, &work) < 0 ? z : high
                    guard try gridCompare(l, h, &work) <= 0 else { throw Refusal.gridOutOfDomain }
                    centers[i] = GridCenter(value: try gridMidpoint(l, h, &work), ordinal: i)
                }
                var width = 1
                while width < n {
                    try work.spendVisits()
                    var start = 0
                    while start < n {
                        try work.spendVisits()
                        let middle = min(start + width, n), end = min(start + 2 * width, n)
                        var left = start, right = middle, output = start
                        while output < end {
                            // One record read + one record write. Comparisons have their
                            // own category; guard/index arithmetic is bounded by this visit.
                            try work.spendVisits(2)
                            let takeLeft: Bool
                            if right == end { takeLeft = true }
                            else if left == middle { takeLeft = false }
                            else {
                                let comparison = try gridCompare(centers[left].value, centers[right].value, &work)
                                takeLeft = comparison < 0 || (comparison == 0 && centers[left].ordinal < centers[right].ordinal)
                            }
                            if takeLeft { scratch[output] = centers[left]; left += 1 }
                            else { scratch[output] = centers[right]; right += 1 }
                            output += 1
                        }
                        start = end
                    }
                    swap(&centers, &scratch)
                    width *= 2 // n<=4096; no unbounded integer growth.
                }
                try work.spendVisits(axisBins + 1)
                var cuts = [Q](repeating: Q(0), count: axisBins + 1)
                guard cuts.capacity <= (axisBins == 8 ? 9 : 17) else { throw Refusal.workBudget }
                cuts[0] = try checkedRetainedScalar(low); cuts[axisBins] = try checkedRetainedScalar(high)
                for k in 1..<axisBins {
                    try work.spendVisits(3)
                    let rank = ranks[k - 1]
                    cuts[k] = try gridMidpoint(centers[rank - 1].value, centers[rank].value, &work)
                }
                for i in 0..<axisBins {
                    guard try gridCompare(cuts[i], cuts[i + 1], &work) < 0 else {
                        work.refusalDetail = "quantile_duplicate_or_noninterior"
                        throw GridConstructionFailure(reason: "quantile_duplicate_or_noninterior", attempt: work.attempts, overflow: nil, xCuts: [], yCuts: [])
                    }
                }
                return cuts
            }
        }
    }
    /// Directly accessible only for focused rank/arithmetic/work controls. The
    /// production caller enters this once, solely after actual uniform overflow.
    static func quantileCuts(box: Bounds, selectedBounds: [Bounds], work: inout GridConstructionWork, axisBins: Int = 8) throws -> (x: [Q], y: [Q]) {
        let n = selectedBounds.count
        try work.reserve(n, axisBins: axisBins)
        try work.spendVisits(axisBins - 1)
        return try withUnsafeTemporaryAllocation(of: Int.self, capacity: axisBins - 1) { ranks in
            ranks.initialize(repeating: 0)
            defer { ranks.deinitialize() }
            for k in 1..<axisBins {
                try work.spendVisits()
                let rank = try product(n, k) / axisBins
                guard rank >= 1 && rank < n else {
                    work.refusalDetail = "quantile_rank"
                    throw GridConstructionFailure(reason: "quantile_rank", attempt: work.attempts, overflow: nil, xCuts: [], yCuts: [])
                }
                ranks[k - 1] = rank
            }
            let rankView = UnsafeBufferPointer(ranks)
            let x = try quantileAxis(box, selectedBounds, 0, rankView, &work, axisBins: axisBins)
            // Axis calls are synchronous; rank storage and both sort buffers never escape.
            let y = try quantileAxis(box, selectedBounds, 1, rankView, &work, axisBins: axisBins)
            return (x, y)
        }
    }
    private static func uniformAttempt(box: Bounds, selectedAtlas: [Int], selectedBounds: [Bounds],
        work: inout GridConstructionWork) throws -> GridAttempt {
        let cuts = try uniformCuts(box)
        work.attempts = 1
        return try insertGrid(xCuts: cuts.x, yCuts: cuts.y, selectedAtlas: selectedAtlas,
                              selectedBounds: selectedBounds, work: &work)
    }
    static func constructGrid(box: Bounds, selectedAtlas: [Int], selectedBounds: [Bounds],
        sourceTriangleCount: Int, work: inout GridConstructionWork) throws -> GridConstructionResult {
        try gridInputCounts(selectedAtlas, selectedBounds, sourceTriangleCount)
        guard work.attempts == 0 && !work.reserved && !work.refined else { throw Refusal.workBudget }
        switch try uniformAttempt(box: box, selectedAtlas: selectedAtlas, selectedBounds: selectedBounds, work: &work) {
        case .admitted(let grid): return try gridResult(grid, sourceTriangleCount)
        case .occupancy:
            // Dynamic bin storage makes this unreachable; retain a straightforward
            // bounded fallback if a future grid builder reintroduces a soft cap.
            let x = try uniformCuts(box)
            let full = Grid(schema: gridVersion, xCuts: x.x, yCuts: x.y,
                bins: Array(repeating: selectedAtlas.indices.map { $0 }, count: 64),
                memberships: try product(selectedAtlas.count, 64), maximumOccupancy: selectedAtlas.count)
            return try gridResult(full, sourceTriangleCount)
        }
    }
    /// Exact existing owner loop, also used for focused full-atlas differential.
    static func selectAtlasOwner(uv: Point, candidates: [Int], records: [AtlasRecord]) throws -> (record: AtlasRecord, numerators: [Q]) {
        var selected: AtlasRecord?, numerators: [Q] = [], previous = -1
        for index in candidates {
            guard index > previous && index >= 0 && index < records.count else { throw Refusal.gridDeclaration }
            previous = index
            let record = records[index]
            guard record.points.count == 3 && record.vertices.count == 3 && record.twiceArea.sign > 0 else { throw Refusal.indices }
            let t = record.points
            let a = try det(uv, t[1], t[2]), b = try det(t[0], uv, t[2]), c = try det(t[0], t[1], uv)
            if a.sign >= 0 && b.sign >= 0 && c.sign >= 0 {
                selected = record; numerators = [a, b, c]; break
            }
        }
        guard let record = selected else { throw Refusal.materialCoverage }
        return (record, numerators)
    }
#endif
    static func build(ring: [Int], worldSource: [[Int]], uvSource: [[Int]],
                      source: Source, selectedFaces: [Int], omitted: [Int]) throws -> Patch {
        let originalUV = source.uv, atlas = source.atlas, distance = source.distance
        guard source.exactUV.count == originalUV.count,
              source.atlasRecords.count == atlas.count,
              (3...maximumRing).contains(ring.count),
              worldSource.count == ring.count - 2, uvSource.count == ring.count - 2,
              worldSource.count <= maximumSource && uvSource.count <= maximumSource,
              (1...4096).contains(originalUV.count), distance.count == originalUV.count,
              (1...4096).contains(atlas.count), omitted.count <= maximumOmitted,
              selectedFaces.count <= maximumSelectedFaces,
              selectedFaces.count == ring.count - 2 + 2 * omitted.count else { throw Refusal.dimensions }
            let allUV = source.exactUV
            var positions: [Int: Int] = [:], boundary: [Directed: Int] = [:], omittedIndex: [Int: Int] = [:]
            for i in ring.indices {
                let v = ring[i]
                guard v >= 0 && v < allUV.count && positions[v] == nil else { throw Refusal.canonicalDomain }
                positions[v] = i
                boundary[Directed(a: v, b: ring[(i + 1) % ring.count])] = 1
            }
            let ringUV = try indexed(ring, allUV)
            for i in omitted.indices {
                let v = omitted[i]
                guard v >= 0 && v < allUV.count && positions[v] == nil && omittedIndex[v] == nil else { throw Refusal.indices }
                omittedIndex[v] = i
            }
            var canonical: [Point] = [], cp: [Int: Point] = [:]
            let length = Q(ring.count - 1)
            for i in ring.indices {
                let x = try div(Q(i), length), y = try mul(x, x)
                let point = Point(x: x, y: y)
                canonical.append(point); cp[ring[i]] = point
            }
            // The increasing normalized labels are constructed HERE, not accepted
            // from a caller. det(c_i,c_j,c_k)=(j-i)(k-i)(k-j)/L^3>0 for i<j<k;
            // cyclic permutation proves the closing edge orientation as well.
            // This establishes strict convexity without an r*r predicate scan.
            let l2 = try mul(length, length)
            let canonicalArea = try div(sub(l2, Q(1)), mul(Q(3), l2))
            guard canonicalArea.sign > 0,
                  try equal(canonical[0], Point(x: Q(0), y: Q(0))),
                  try equal(canonical[canonical.count - 1], Point(x: Q(1), y: Q(1))),
                  try equal(area(canonical), canonicalArea) else { throw Refusal.canonicalCoverage }
            let worldPartition = try canonicalTopology(worldSource, cp, ring, boundary, canonicalArea)
            let canonicalUVPartition = try canonicalTopology(uvSource, cp, ring, boundary, canonicalArea)
            let box = try bounds(indexed(ring, allUV))
            var selectedAtlas: [Int] = [], selectedBounds: [Bounds] = []
            for ai in source.candidateAtlas(for:ring) {
                let b=source.atlasBounds[ai]
                if try overlap(box,b) {
                    selectedAtlas.append(ai);selectedBounds.append(b)
                }
            }
            guard !selectedAtlas.isEmpty else { throw Refusal.materialCoverage }
            let uvPatchArea = try area(ringUV)
            guard uvPatchArea.sign > 0 else { throw Refusal.sourceWinding }
            var sources: [SourceRows] = [], totalUVArea = Q(0)
            let axes = [RawRow(x: Q(1), y: Q(0), c: Q(0)), RawRow(x: Q(0), y: Q(1), c: Q(0))]
            for ui in uvSource.indices {
                let ct = try chartPoints(uvSource[ui], cp)
                let uv = try indexed(uvSource[ui], allUV)
                let raw = try barycentricRows(ct)
                try identities(raw, ct, axes)
                let uvRows = try [valueRow(raw, [uv[0].x, uv[1].x, uv[2].x]), valueRow(raw, [uv[0].y, uv[1].y, uv[2].y])]
                let a = try det(uv[0], uv[1], uv[2])
                guard a.sign > 0 else { throw Refusal.sourceWinding }
                totalUVArea = try add(totalUVArea, a)
                sources.append(try SourceRows(ordinal: ui, vertices: uvSource[ui], canonicalBarycentric: normalized(raw), originalUV: normalized(uvRows), uvTwiceArea: a))
            }
            guard try equal(totalUVArea, uvPatchArea) else { throw Refusal.selectedPatchCoverage }
            var selectedAreas: [Q] = [], incidence: [Directed: Int] = [:], edgeOrder: [Directed] = []
            var witnesses = [OmittedSupport?](repeating: nil, count: omitted.count)
            var selectedArea = Q(0), previousFace = -1
            for fi in selectedFaces.indices {
                let ai = selectedFaces[fi]
                guard ai > previousFace && ai < atlas.count else { throw Refusal.indices }
                previousFace = ai
                let record=source.atlasRecords[ai],t=record.vertices,a=record.twiceArea
                guard a.sign > 0 else { throw Refusal.sourceWinding }
                selectedArea = try add(selectedArea, a); selectedAreas.append(a)
                for j in 0..<3 {
                     // edge insertion4 + incident witness4
                    let v = t[j], e = Directed(a: v, b: t[(j + 1) % 3])
                    guard incidence[e] == nil else { throw Refusal.atlasIncidence }
                    incidence[e] = 1; edgeOrder.append(e)
                    if let oi = omittedIndex[v] {
                        if witnesses[oi] == nil { witnesses[oi] = OmittedSupport(vertex: v, selectedFaceIndex: fi, atlasFace: ai, localCorner: j) }
                    } else if positions[v] == nil { throw Refusal.indices }
                }
            }
            for e in edgeOrder {
                let reverse = Directed(a: e.b, b: e.a)
                guard 1 - (incidence[reverse] ?? 0) == (boundary[e] ?? 0) - (boundary[reverse] ?? 0) else { throw Refusal.selectedPatchBoundary }
            }
            for i in ring.indices {
                let a = ring[i], b = ring[(i + 1) % ring.count]
                guard incidence[Directed(a: a, b: b)] == 1 && incidence[Directed(a: b, b: a)] == nil else { throw Refusal.selectedPatchBoundary }
            }
            guard try equal(selectedArea, uvPatchArea) else { throw Refusal.selectedPatchCoverage }
            var omittedSupport: [OmittedSupport] = []
            for oi in omitted.indices {
                guard let witness = witnesses[oi], witness.vertex == omitted[oi],
                      witness.selectedFaceIndex >= 0 && witness.selectedFaceIndex < selectedAreas.count,
                      selectedFaces[witness.selectedFaceIndex] == witness.atlasFace,
                      selectedAreas[witness.selectedFaceIndex].sign > 0,
                      atlas[witness.atlasFace][witness.localCorner] == witness.vertex else { throw Refusal.omittedUnreferenced }
                omittedSupport.append(witness)
            }
            let selectedPartition = Partition(triangleCount: selectedFaces.count, twiceArea: selectedArea,
                                              directedEdgeCount: edgeOrder.count, internalEdgeCount: (edgeOrder.count - ring.count) / 2)
            var atlasRecords: [AtlasRecord] = []
            for ai in selectedAtlas {
                let record=source.atlasRecords[ai]
                guard record.twiceArea.sign > 0 else {throw Refusal.sourceWinding}
                atlasRecords.append(record)
            }
#if BALLOON_MATERIAL_GRID_QUANTILE_REFINEMENT
            var gridWork = GridConstructionWork()
            let construction: GridConstructionResult
            do {
                construction = try constructGrid(box: box, selectedAtlas: selectedAtlas,
                    selectedBounds: selectedBounds, sourceTriangleCount: uvSource.count, work: &gridWork)
            } catch let failure as GridConstructionFailure {
#if BALLOON_OWNED_MATERIAL_GRID_FAILURE_OBSERVER
                var observation: GridOccupancyObservation
                if let overflow = failure.overflow {
                    observation = observeGridOccupancy(ring: ring, worldSource: worldSource, uvSource: uvSource,
                        source: source, selectedFaces: selectedFaces, omitted: omitted,
                        selectedAtlas: selectedAtlas, failingBin: overflow.bin, currentOrdinal: overflow.ordinal,
                        existing: overflow.existing, memberships: overflow.memberships,
                        maximumOccupancy: overflow.maximumOccupancy, xCuts: failure.xCuts, yCuts: failure.yCuts)
                } else {
                    observation = GridOccupancyObservation(capture: nil, captureFailure: failure.reason)
                }
                observation.constructionRoute = failure.reason
                throw observation
#else
                throw Refusal.gridOccupancy
#endif
            }
            let grid = construction.grid, queryBound = construction.queryBound
#else
            let dx = try sub(box.maxX, box.minX), dy = try sub(box.maxY, box.minY)
            guard dx.sign > 0 && dy.sign > 0 else { throw Refusal.gridZeroExtent }
            let sx = try div(dx, Q(8)), sy = try div(dy, Q(8))
            var xCuts: [Q] = [], yCuts: [Q] = []
            for i in 0...8 {
                xCuts.append(try add(box.minX, mul(Q(i), sx)))
                yCuts.append(try add(box.minY, mul(Q(i), sy)))
            }
            for i in 0..<8 {
                guard try cmp(xCuts[i], xCuts[i + 1]) < 0,
                      try cmp(yCuts[i], yCuts[i + 1]) < 0 else { throw Refusal.gridZeroExtent }
            }
            guard try equal(xCuts[8], box.maxX), try equal(yCuts[8], box.maxY) else { throw Refusal.affineIdentity }
            var bins: [[Int]] = []
            for _ in 0..<64 {  bins.append([]) }
            var memberships = 0, maximumOccupancy = 0
            for si in selectedAtlas.indices {
                let b = selectedBounds[si]
                let x0 = try firstBin(b.minX, xCuts), x1 = try lastBin(b.maxX, xCuts)
                let y0 = try firstBin(b.minY, yCuts), y1 = try lastBin(b.maxY, yCuts)
                guard x0 <= x1 && y0 <= y1 else { throw Refusal.gridDeclaration }
                for y in y0...y1 {
                    for x in x0...x1 {
                        let bin = y * 8 + x
                            if let last = bins[bin].last { guard last < si else { throw Refusal.gridDeclaration } }
                        bins[bin].append(si); memberships += 1
                        maximumOccupancy = max(maximumOccupancy, bins[bin].count)
                    }
                }
            }
            let queryBound = try plus(426, plus(product(uvSource.count, 32), product(maximumOccupancy, 51)))
            let grid = Grid(schema: gridVersion, xCuts: xCuts, yCuts: yCuts, bins: bins,
                            memberships: memberships, maximumOccupancy: maximumOccupancy)
#endif
            var worldCanonical: [[Point]] = []
            for t in worldSource {
                let row = try chartPoints(t, cp)
                for j in 0..<3 {
                    guard let position = positions[t[j]], position >= 0 && position < canonical.count,
                          try equal(row[j], canonical[position]) else { throw Refusal.canonicalDomain }
                }
                worldCanonical.append(row)
            }
            return Patch(ring: ring, canonical: canonical, canonicalTwiceArea: canonicalArea,
                         worldSource: worldSource, uvSource: uvSource, worldCanonical: worldCanonical,
                         source: source, exactOriginalUV: allUV, omitted: omitted, selectedFaces: selectedFaces,
                         selectedAreas: selectedAreas, selectedAtlas: selectedAtlas, sources: sources,
                         atlasRecords: atlasRecords, grid: grid, worldPartition: worldPartition,
                         canonicalUVPartition: canonicalUVPartition, selectedPatchPartition: selectedPartition,
                         uvPatchTwiceArea: uvPatchArea, omittedSupport: omittedSupport,
                         legacyStructuralScore: queryBound)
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
        let opticalMembraneStretch: Q
    }
    static func lookup(canonical point: Point, patch: Patch,
                       logicalLambda: [Float], logicalShape: [Float],
                       logicalDistance: [Float], logicalOptical: [Float]) throws -> LookupResult {
        let n = patch.originalUV.count
        guard n > 0 && n <= 4096 && logicalLambda.count == n && logicalShape.count == n && logicalDistance.count == n, logicalOptical.count == n,
              patch.logicalStaticDistance.count == n && patch.exactOriginalUV.count == n,
              !patch.sources.isEmpty && patch.sources.count <= maximumSource else { throw Refusal.dimensions }
        var selectedSource: SourceRows?
        for ui in patch.sources.indices {
            let s = patch.sources[ui]
            guard s.ordinal == ui && s.vertices.count == 3 && s.canonicalBarycentric.count == 3 && s.originalUV.count == 2 else { throw Refusal.indices }
            var closed = true
            for row in s.canonicalBarycentric {
                guard row.denominator.sign > 0 else { throw Refusal.integerRow }
                if try numerator(row, point).sign < 0 { closed = false }
            }
            if closed { selectedSource = s; break }
        }
        guard let source = selectedSource else { throw Refusal.materialCoverage }
        let uv = try Point(x: evaluate(source.originalUV[0], point), y: evaluate(source.originalUV[1], point))
        let bin = try queryBin(uv, patch.grid)
        let indexedCandidates = patch.grid.bins[bin]
        // The bin is a fast path only. Dense bins scan the finite selected atlas exactly.
        let candidates = indexedCandidates.count <= 32
            ? indexedCandidates : Array(patch.atlasRecords.indices)
#if BALLOON_MATERIAL_GRID_QUANTILE_REFINEMENT
        let selection = try selectAtlasOwner(uv: uv, candidates: candidates, records: patch.atlasRecords)
        let record = selection.record, numerators = selection.numerators
#else
        var selected: AtlasRecord?, numerators: [Q] = [], previous = -1
        for index in candidates {
            guard index > previous && index >= 0 && index < patch.atlasRecords.count else { throw Refusal.gridDeclaration }
            previous = index
            let record = patch.atlasRecords[index]
            guard record.points.count == 3 && record.vertices.count == 3 && record.twiceArea.sign > 0 else { throw Refusal.indices }
            let t = record.points
            let a = try det(uv, t[1], t[2]), b = try det(t[0], uv, t[2]), c = try det(t[0], t[1], uv)
            if a.sign >= 0 && b.sign >= 0 && c.sign >= 0 {
                selected = record; numerators = [a, b, c]; break
            }
        }
        guard let record = selected else { throw Refusal.materialCoverage }
#endif
        var weights: [Q] = [], lambda = Q(0), shape = Q(0), distance = Q(0), optical = Q(0)
        for j in 0..<3 {
            let vertex = record.vertices[j]
            guard vertex >= 0 && vertex < n else { throw Refusal.indices }
            let l = logicalLambda[vertex], s = logicalShape[vertex], d = logicalDistance[vertex], o = logicalOptical[vertex]
            guard l.isFinite && l >= 0 && s.isFinite && s >= -1 && s <= 1 && d.isFinite && d >= 0 && d <= 1, o.isFinite && o >= 0,
                  d.bitPattern == patch.logicalStaticDistance[vertex].bitPattern else { throw Refusal.nonfinite }
            let w = try div(numerators[j], record.twiceArea)
            guard w.sign >= 0 else { throw Refusal.cornerWeights }
            weights.append(w)
            lambda = try add(lambda, mul(w, q(Double(l))))
            shape = try add(shape, mul(w, q(Double(s))))
            distance = try add(distance, mul(w, q(Double(d))))
            optical = try add(optical, mul(w, q(Double(o))))
        }
        guard try equal(sum(weights), Q(1)) else { throw Refusal.affineIdentity }
        return LookupResult(uvSource: source.ordinal, atlasFace: record.atlasOrdinal, logicalVertices: record.vertices,
                            uv: uv, weights: weights, lambda: lambda, shape: shape, distance: distance, opticalMembraneStretch: optical)
    }
    static func canonicalPoint(_ barycentric: [Q], triangle: [Point]) throws -> Point {
        guard barycentric.count == 3, barycentric.allSatisfy({ $0.sign >= 0 }),
              try sum(barycentric) == Q(1) else { throw Refusal.cornerWeights }
        return try affine(barycentric, triangle)
    }
    static func atlasSample(face: Int, barycentric: [Q], source: Source,
                            lambda: [Float], shape: [Float], distance: [Float], optical: [Float]) throws -> LookupResult {
        guard source.atlas.indices.contains(face), barycentric.count == 3,
              barycentric.allSatisfy({ $0.sign >= 0 }), try sum(barycentric) == Q(1),
              [lambda.count, shape.count, distance.count, optical.count].allSatisfy({ $0 == source.uv.count }) else { throw Refusal.cornerWeights }
        let ids = source.atlas[face]
        // The diagnostic oracle remains available for numerical drawables, but
        // converts only the requested face, on demand, not an entire live mesh.
        let points: [Point]
        if source.atlasRecords.indices.contains(face) {points=source.atlasRecords[face].points}
        else {points=try ids.map{try Point(x:Q(exactly:source.uv[$0].x),y:Q(exactly:source.uv[$0].y))}}
        let uv = try affine(barycentric,points)
        func field(_ values: [Float]) throws -> Q {
            var result = Q(0)
            for j in 0..<3 { result = try result.adding(barycentric[j].multiplied(by: Q(exactly: Double(values[ids[j]])))) }
            return result
        }
        return try LookupResult(uvSource: -1, atlasFace: face, logicalVertices: ids, uv: uv,
                                weights: barycentric, lambda: field(lambda), shape: field(shape),
                                distance: field(distance), opticalMembraneStretch: field(optical))
    }
}
#endif
