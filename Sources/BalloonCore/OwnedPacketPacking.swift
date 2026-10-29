#if BALLOON_DONUT_PRODUCT_PREPARATION
import Foundation

// Mechanical extraction from reviewed NativePacket. Exact owner/filter/value
// packing and refusal order are retained. New query-work binding and membership
// addressability changes are explicit in EXTRACTION-PROVENANCE.json.
enum OwnedPacketPacking {
    typealias Q = BoundedRational
    typealias Row = OwnedPacketRowNormalization.Row
    typealias Limits = OwnedNumericPacketProfile
    struct Refusal: Error, CustomStringConvertible {
        let reason: String
        var description: String { "OwnedPacketPacking/" + reason }
    }
    private static func require(_ admitted: Bool, _ reason: String) throws {
        if !admitted { throw Refusal(reason: reason) }
    }

    // Can also be used by an ordinary-only command without inventing a Patch.
    static func makeParents(_ originalAtlas: [[Int]], logicalVertexCount: Int) throws -> [SIMD4<UInt32>] {
        try require((1...Limits.logicalVertices).contains(logicalVertexCount), "logical-count")
        try require((1...Limits.originalAtlas).contains(originalAtlas.count), "original-atlas-count")
        return try originalAtlas.enumerated().map { ordinal, vertices in
            try require(vertices.count == 3, "original-atlas-triangle")
            try require(vertices.allSatisfy { $0 >= 0 && $0 < logicalVertexCount }, "original-parent-range")
            try require(vertices[0] != vertices[1] && vertices[1] != vertices[2] && vertices[0] != vertices[2], "original-parent-distinct")
            return SIMD4(UInt32(vertices[0]), UInt32(vertices[1]), UInt32(vertices[2]), UInt32(ordinal))
        }
    }

    // All counts, ordering and index-space joins are checked before constructing
    // rational rows or allocating output banks. This is not a replacement for
    // Core's topology, coverage, material, owner/state or capability proof.
    private static func admit(_ p: DirectDrawableMaterial.Patch) throws {
        let s = p.sources.count, a = p.atlasRecords.count, w = p.worldCanonical.count
        let n = p.originalUV.count
        try require((1...Limits.sources).contains(s), "source-count")
        try require((1...Limits.localAtlas).contains(a), "local-atlas-count")
        try require((1...Limits.worldFaces).contains(w), "world-face-count")
        try require((1...Limits.logicalVertices).contains(n), "logical-count")
        try require((1...Limits.originalAtlas).contains(p.originalAtlas.count), "original-atlas-count")
        try require(p.exactOriginalUV.count == n && p.logicalStaticDistance.count == n, "original-logical-dimensions")
        try require(p.worldSource.count == w && p.uvSource.count == s, "world-source-dimensions")
        try require((3...DirectDrawableMaterial.maximumRing).contains(p.ring.count)
            && p.canonical.count == p.ring.count, "ring-dimensions")
        try require(p.ring.allSatisfy { $0 >= 0 && $0 < n }
            && Set(p.ring).count == p.ring.count, "ring-indices")
        for (face, triangle) in p.worldSource.enumerated() {
            try require(triangle.count == 3 && triangle.allSatisfy { p.ring.contains($0) }, "world-source-triangle")
            try require(p.worldCanonical[face].count == 3, "world-canonical-triangle")
            for corner in 0..<3 {
                guard let ringSlot = p.ring.firstIndex(of: triangle[corner]) else {
                    throw Refusal(reason: "world-ring-binding")
                }
                try require(p.worldCanonical[face][corner] == p.canonical[ringSlot], "world-canonical-binding")
            }
        }
        for (slot, source) in p.sources.enumerated() {
            // Core assigns ordinal ui in original uvSource order. Check this
            // existing contract; never sort rows or renumber on the host.
            try require(source.ordinal == slot && source.vertices == p.uvSource[slot], "source-order-binding")
            try require(source.vertices.count == 3 && source.vertices.allSatisfy { p.ring.contains($0) }, "source-vertices")
            try require(source.canonicalBarycentric.count == 3 && source.originalUV.count == 2
                && source.uvTwiceArea.sign > 0, "source-row-dimensions")
        }
        try require(p.selectedAtlas.count == a, "selected-atlas-count")
        var previousOrdinal = -1
        for (slot, record) in p.atlasRecords.enumerated() {
            try require(record.atlasOrdinal > previousOrdinal && record.atlasOrdinal < p.originalAtlas.count,
                        "selected-atlas-order")
            try require(p.selectedAtlas[slot] == record.atlasOrdinal, "selected-atlas-binding")
            try require(record.vertices.count == 3 && record.points.count == 3 && record.twiceArea.sign > 0,
                        "atlas-domain")
            try require(record.vertices == p.originalAtlas[record.atlasOrdinal]
                && record.vertices.allSatisfy { $0 >= 0 && $0 < n }, "atlas-parent-binding")
            for corner in 0..<3 {
                try require(record.points[corner] == p.exactOriginalUV[record.vertices[corner]], "atlas-point-binding")
            }
            previousOrdinal = record.atlasOrdinal
        }
        try require(p.grid.schema == DirectDrawableMaterial.gridVersion
            && p.grid.xCuts.count == Limits.cutsPerAxis && p.grid.yCuts.count == Limits.cutsPerAxis
            && p.grid.bins.count == Limits.bins, "grid-dimensions-schema")
        for cuts in [p.grid.xCuts, p.grid.yCuts] {
            for i in 0..<8 { try require(try cuts[i].compared(to: cuts[i + 1]) < 0, "grid-cut-order") }
        }
        var memberships = 0, maximumOccupancy = 0
        for bin in p.grid.bins {
            try require(bin.count <= Limits.occupancy, "grid-occupancy")
            // Subtraction avoids an unchecked cumulative addition, even for a
            // malformed Patch. Lengths are admitted before indices allocation.
            try require(bin.count <= Limits.memberships - memberships, "shader-membership-cap-2048")
            memberships += bin.count
            maximumOccupancy = max(maximumOccupancy, bin.count)
            var previous = -1
            for slot in bin {
                try require(slot > previous && slot < a, "grid-atlas-order-range")
                previous = slot
            }
        }
        try require(memberships > 0 && memberships == p.grid.memberships
            && maximumOccupancy == p.grid.maximumOccupancy, "grid-declaration")
        // The existing Core query work policy is unchanged. Counts are bounded
        // above, so this integer expression cannot overflow before comparison.
        let queryBound = 426 + 32 * s + 51 * maximumOccupancy
        try require(queryBound <= Limits.queryScore && p.legacyStructuralScore == queryBound,
                    "query-work-binding")
    }

    private struct Rows {
        let ownership: [[[Q]]], uv: [[[Q]]], edges: [[[Q]]], cuts: [[[Q]]], maps: [[[Q]]]
        let maximumCoefficientBits: Int
    }

    // Arithmetic/order is the direct:true path from DirectOwnerRowCopyControl.
    // Only instrumentation and dimensions admission are local to this bridge.
    private static func construct(_ p: DirectDrawableMaterial.Patch) throws -> Rows {
        var maximumCoefficientBits = 0
        func width(_ q: Q) -> Int {
            let a = q.canonicalWords.numeratorWords
            return a.isEmpty ? 0 : 32 * (a.count - 1) + 32 - a.last!.leadingZeroBitCount
        }
        func norm(_ r: Row) throws -> [Q] {
            let a = try OwnedPacketRowNormalization.normalized(r)
            try require(a.count == 4 && a[3].sign > 0, "row-domain")
            maximumCoefficientBits = max(maximumCoefficientBits, a.map(width).max() ?? 0)
            try require(maximumCoefficientBits <= Limits.coefficientBits, "coefficient-admission")
            return a
        }
        func copy(_ r: DirectDrawableMaterial.AffineRow) throws -> [Q] {
            let values = [r.ax, r.ay, r.constant, r.denominator]
            try require(values.allSatisfy { $0.canonicalWords.denominatorWords == [1] }
                && r.denominator.sign > 0, "copy-integer-positive-domain")
            maximumCoefficientBits = max(maximumCoefficientBits, values.map(width).max() ?? 0)
            try require(maximumCoefficientBits <= Limits.coefficientBits, "copy-width-admission")
            return values
        }
        let own = try p.sources.map { try $0.canonicalBarycentric.map { try copy($0) } }
        let uv = try p.sources.map { try $0.originalUV.map { try copy($0) } }
        // Only atlas edges. No source UV composition and no area division.
        let edges = try p.atlasRecords.map { a -> [[Q]] in
            try require(a.twiceArea.sign > 0 && a.points.count == 3, "atlas-domain")
            return try (0..<3).map { j in
                let u = a.points[(j + 1) % 3], v = a.points[(j + 2) % 3]
                return try norm(Row(x: u.y.subtracting(v.y), y: v.x.subtracting(u.x),
                    c: u.x.multiplied(by: v.y).subtracting(u.y.multiplied(by: v.x))))
            }
        }
        let cuts = try [p.grid.xCuts, p.grid.yCuts].enumerated().map { axis, list in
            try list.map { cut in
                try norm(Row(x: Q(axis == 0 ? 1 : 0), y: Q(axis == 1 ? 1 : 0), c: Q(0).subtracting(cut)))
            }
        }
        let maps = try p.worldCanonical.map { c in
            try [norm(Row(x: c[1].x.subtracting(c[0].x), y: c[2].x.subtracting(c[0].x), c: c[0].x)),
                 norm(Row(x: c[1].y.subtracting(c[0].y), y: c[2].y.subtracting(c[0].y), c: c[0].y))]
        }
        return Rows(ownership: own, uv: uv, edges: edges, cuts: cuts, maps: maps,
                    maximumCoefficientBits: maximumCoefficientBits)
    }

    // Old native exporter rowWords layout, with explicit malformed-row checks.
    private static func rowWords(_ r: [Q]) throws -> [UInt32] {
        try require(r.count == 4 && r[3].sign > 0, "export-row-domain")
        var out = [UInt32](), flags: UInt32 = 0
        out.reserveCapacity(20)
        for j in 0..<4 {
            let w = r[j].canonicalWords
            try require(w.denominatorWords == [1] && w.numeratorWords.count <= 4, "export-integer-width")
            try require([-1, 0, 1].contains(r[j].sign)
                && (w.numeratorWords.isEmpty == (r[j].sign == 0))
                && (w.numeratorWords.isEmpty || w.numeratorWords.last! != 0), "export-canonical-sign")
            out += w.numeratorWords + Array(repeating: 0, count: 4 - w.numeratorWords.count)
            if j < 3 && r[j].sign < 0 { flags |= UInt32(1) << j }
        }
        return out + [flags, 0, 0, 0]
    }

    static func prepare(_ p: DirectDrawableMaterial.Patch) throws -> OwnedPatchNumericPacket {
        try admit(p)
        let parents = try makeParents(p.originalAtlas, logicalVertexCount: p.originalUV.count)
        let s = p.sources.count, a = p.atlasRecords.count, w = p.worldCanonical.count
        // Safe integer arithmetic follows the explicit shape caps above.
        let rowCount = 5 * s + 3 * a + 18 + 2 * w
        let valueCount = 2 * w + 2 * s + 3 * a
        try require(rowCount <= Limits.exactRows && valueCount <= Limits.appearanceRows, "row-count-cap")
        let packet = try construct(p)
        let rows = packet.ownership.flatMap { $0 } + packet.uv.flatMap { $0 }
            + packet.edges.flatMap { $0 } + packet.cuts.flatMap { $0 } + packet.maps.flatMap { $0 }
        try require(rows.count == rowCount, "exact-row-count")
        var exact = [UInt32](), filters = [UInt32]()
        exact.reserveCapacity(rowCount * 20); filters.reserveCapacity(rowCount * 8)
        let intervals = OwnedPacketCoefficientIntervals()
        for (index, row) in rows.enumerated() {
            exact += try rowWords(row)
            guard let c = intervals.coefficients(normalized: row), c.count == 4 else {
                throw Refusal(reason: "filter-coefficient-export-row-\(index)")
            }
            filters += c.map { $0.lo.bitPattern } + c.map { $0.hi.bitPattern }
        }
        let sources = p.sources.enumerated().map { slot, source in
            SIMD4(UInt32(3 * slot), UInt32(3 * s + 2 * slot), UInt32(source.ordinal), UInt32(0))
        }
        let atlas = p.atlasRecords.enumerated().map { slot, record in
            SIMD4(UInt32(5 * s + 3 * slot), UInt32(record.atlasOrdinal), UInt32(slot), UInt32(0))
        }
        var bins = [SIMD2<UInt32>](), indices = [UInt32]()
        bins.reserveCapacity(Limits.bins); indices.reserveCapacity(p.grid.memberships)
        for bin in p.grid.bins {
            bins.append(SIMD2(UInt32(indices.count), UInt32(bin.count)))
            indices += bin.map { UInt32($0) }
        }
        var appearanceRows = [UInt32](), scales = [Int32]()
        appearanceRows.reserveCapacity(valueCount * 8); scales.reserveCapacity(valueCount)
        func appendAppearance(_ rows: [[Q]], area: Double = 1) throws {
            for row in rows {
                let result = try OwnedPacketAppearancePacking.convert(OwnedPacketAppearancePacking.extract(row), area: area)
                guard let pair = result.row, let exponent = result.scaleExponent,
                      let scale = Int32(exactly: exponent), pair.hi.count == 4, pair.lo.count == 4 else {
                    throw Refusal(reason: "appearance-row-\(scales.count)/\(result.reason ?? "missing-row-scale")")
                }
                appearanceRows += pair.hi.map { $0.bitPattern } + pair.lo.map { $0.bitPattern }
                scales.append(scale)
            }
        }
        try appendAppearance(packet.maps.flatMap { $0 } + packet.uv.flatMap { $0 })
        for (slot, edges) in packet.edges.enumerated() {
            guard let area = OwnedPacketAppearancePacking.area(OwnedPacketAppearancePacking.extractArea(p.atlasRecords[slot].twiceArea)) else {
                throw Refusal(reason: "atlas-appearance-area-\(slot)")
            }
            try appendAppearance(edges, area: area)
        }
        try require(exact.count == rowCount * 20 && filters.count == rowCount * 8,
                    "exact-filter-buffer-length")
        try require(sources.count == s && atlas.count == a && bins.count == Limits.bins
            && indices.count == p.grid.memberships, "owner-metadata-buffer-length")
        try require(appearanceRows.count == valueCount * 8 && scales.count == valueCount,
                    "appearance-buffer-length")
        var worldCanonicalCornerWords = [SIMD2<UInt32>]()
        worldCanonicalCornerWords.reserveCapacity(3 * w)
        for face in p.worldCanonical {
            let canonical = try face.map { p in
                SIMD2<Float>(Float(try p.x.toDouble()),Float(try p.y.toDouble()))
            }
            try require(canonical.count == 3 && canonical.allSatisfy { $0.x.isFinite && $0.y.isFinite },
                        "canonical-corner-attribute")
            worldCanonicalCornerWords += canonical.map { SIMD2($0.x.bitPattern, $0.y.bitPattern) }
        }
        try require(worldCanonicalCornerWords.count == 3 * w, "canonical-corner-buffer-length")
        return OwnedPatchNumericPacket(exactRows: exact, filters: filters, sources: sources, atlas: atlas,
            bins: bins, indices: indices, appearanceRows: appearanceRows, scales: scales, parents: parents,
            worldCanonicalCornerWords: worldCanonicalCornerWords,
            shape: SIMD4(UInt32(s), UInt32(a), UInt32(w), UInt32(rowCount)),
            appearance: SIMD4(0, UInt32(2 * w), UInt32(2 * w + 2 * s), UInt32(valueCount)),
            logicalVertexCount: p.originalUV.count, maximumCoefficientBits: packet.maximumCoefficientBits,
            maximumBinOccupancy: p.grid.maximumOccupancy)
    }

}
#endif
