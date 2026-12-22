import Foundation

/// 1D skeleton centerline node for Hagen-Poiseuille pressure diffusion on elongated shapes (e.g. `notes`).
public struct CenterlineNode: Equatable, Codable, Sendable {
    public var position: Vector2
    public var restRadius: Double
    public var vertexIndices: [Int]
    public var neighbors: [Int]

    public init(position: Vector2, restRadius: Double, vertexIndices: [Int], neighbors: [Int]) {
        self.position = position
        self.restRadius = restRadius
        self.vertexIndices = vertexIndices
        self.neighbors = neighbors
    }
}

/// Unified 2D soft-body balloon mesh asset (`balloonmesh/2.0`).
/// Replaces dual NC7/R141 tracks, non-monotonic area tables, and legacy edge floors with
/// smooth arc-length graded rest geometry, intrinsic rest curvature, body-only soft mold weights,
/// hole-aware positive harmonic interior coordinates, and area-weighted `uvCentroid`.
public struct BalloonMeshAssetV2: Equatable, Codable, Sendable {
    public static let schemaVersion = "balloonmesh/2.0"
    public static let defaultLambdaMax = BalloonCalibration.lambdaMax

    public var schema: String = BalloonMeshAssetV2.schemaVersion
    public var shape: String
    public var units: String = "meters"
    public var vertexCount: Int
    public var loops: [LoopInfo]
    /// Smoothly resampled unstretched contour (true physical rest configuration).
    public var restPositions: [Vector2]
    /// Exact Euclidean edge lengths along each loop of `restPositions`.
    public var restEdgeLengths: [Double]
    /// Scale-invariant discrete turning-angle curvature kappa0_i = theta_i / lBar_i on `restPositions`.
    public var restCurvature: [Double]
    /// Body-only co-rotational soft mold weight (strictly 0.0 on nozzle/neck/shoulder and holes).
    public var moldWeight: [Double]
    /// Per-edge relative wall thickness multiplier (knot thicker, tapering smoothly across neck).
    public var thicknessProfile: [Double]
    /// Explicit artistic corner & knot mask exempt from curvature smoothing.
    public var designCornerMask: [Bool]
    /// Fixed 6-vertex nozzle cluster `[O-3, O-2, O-1, 0, 1, 2]`.
    public var nozzle: NozzleIndices
    public var lambdaMax: Double
    /// Area-weighted centroid of `referenceOutlines.standard` normalized to `[0, 1]^2` UV space.
    public var uvCentroid: Vector2
    /// Optional 1D medial-axis pressure diffusion skeleton (8-16 nodes on elongated multi-lobe shapes).
    public var centerlineNodes: [CenterlineNode]
    /// Visual reference outlines (`deflated`, `standard`, `max`) sharing the unified v2 vertex parameterization.
    public var referenceOutlines: Keyframes
    /// Atomically regenerated constrained triangulation + positive harmonic weights + exact boundaryDistance.
    public var interior: InteriorMesh

    public init(
        shape: String,
        units: String = "meters",
        vertexCount: Int,
        loops: [LoopInfo],
        restPositions: [Vector2],
        restEdgeLengths: [Double],
        restCurvature: [Double],
        moldWeight: [Double],
        thicknessProfile: [Double],
        designCornerMask: [Bool],
        nozzle: NozzleIndices,
        lambdaMax: Double = BalloonMeshAssetV2.defaultLambdaMax,
        uvCentroid: Vector2,
        centerlineNodes: [CenterlineNode] = [],
        referenceOutlines: Keyframes,
        interior: InteriorMesh
    ) {
        self.schema = BalloonMeshAssetV2.schemaVersion
        self.shape = shape
        self.units = units
        self.vertexCount = vertexCount
        self.loops = loops
        self.restPositions = restPositions
        self.restEdgeLengths = restEdgeLengths
        self.restCurvature = restCurvature
        self.moldWeight = moldWeight
        self.thicknessProfile = thicknessProfile
        self.designCornerMask = designCornerMask
        self.nozzle = nozzle
        self.lambdaMax = lambdaMax
        self.uvCentroid = uvCentroid
        self.centerlineNodes = centerlineNodes
        self.referenceOutlines = referenceOutlines
        self.interior = interior
    }

    public func jsonData(prettyPrinted: Bool = false) throws -> Data {
        let enc = JSONEncoder()
        enc.outputFormatting = prettyPrinted ? [.prettyPrinted, .sortedKeys] : [.sortedKeys]
        return try enc.encode(self)
    }

    public static func load(_ data: Data) throws -> BalloonMeshAssetV2 {
        try JSONDecoder().decode(BalloonMeshAssetV2.self, from: data)
    }

    // MARK: - Geometric Invariants & Physical Queries

    /// Exact Euclidean edge lengths ordered sequentially along each loop.
    public static func computeEdgeLengths(positions: [Vector2], loops: [LoopInfo]) -> [Double] {
        var lengths = [Double](repeating: 0.0, count: positions.count)
        for lp in loops where lp.count >= 2 {
            for k in 0..<lp.count {
                let i = lp.start + k
                let j = lp.start + (k + 1) % lp.count
                lengths[i] = positions[i].distance(to: positions[j])
            }
        }
        return lengths
    }

    /// Scale-invariant discrete turning-angle curvature kappa_i = theta_i / lBar_i.
    public static func computeTurningCurvature(positions: [Vector2], loops: [LoopInfo]) -> (kappa: [Double], lBar: [Double]) {
        var kappa = [Double](repeating: 0.0, count: positions.count)
        var lBar = [Double](repeating: 0.0, count: positions.count)
        for lp in loops where lp.count >= 3 {
            for k in 0..<lp.count {
                let prev = lp.start + (k - 1 + lp.count) % lp.count
                let curr = lp.start + k
                let next = lp.start + (k + 1) % lp.count
                let em = positions[curr] - positions[prev]
                let ep = positions[next] - positions[curr]
                let lm = max(em.length, 1e-12)
                let lpLen = max(ep.length, 1e-12)
                let theta = atan2(em.cross(ep), em.dot(ep))
                let meanL = 0.5 * (lm + lpLen)
                lBar[curr] = meanL
                kappa[curr] = theta / meanL
            }
        }
        return (kappa, lBar)
    }

    /// Signed area summing outer (CCW > 0) and hole (CW < 0) loops.
    public static func netSignedArea(positions: [Vector2], loops: [LoopInfo]) -> Double {
        var total = 0.0
        for lp in loops where lp.count >= 3 {
            var a = 0.0
            for k in 0..<lp.count {
                let p = positions[lp.start + k]
                let q = positions[lp.start + (k + 1) % lp.count]
                a += p.x * q.y - q.x * p.y
            }
            total += 0.5 * a
        }
        return total
    }

    /// Exact polygon area-weighted centroid over outer + hole loops.
    public static func areaWeightedCentroid(positions: [Vector2], loops: [LoopInfo]) -> Vector2 {
        var totalArea = 0.0
        var moment = Vector2.zero
        for lp in loops where lp.count >= 3 {
            var a2 = 0.0
            var m = Vector2.zero
            for k in 0..<lp.count {
                let p = positions[lp.start + k]
                let q = positions[lp.start + (k + 1) % lp.count]
                let cr = p.x * q.y - q.x * p.y
                a2 += cr
                m += (p + q) * cr
            }
            totalArea += 0.5 * a2
            moment += m * (1.0 / 6.0)
        }
        guard abs(totalArea) > 1e-15 else {
            guard !positions.isEmpty else { return .zero }
            let sum = positions.reduce(Vector2.zero, +)
            return sum * (1.0 / Double(positions.count))
        }
        return moment * (1.0 / totalArea)
    }

    /// Area-weighted centroid normalized into the `[0, 1]^2` `standardBoundingBox` UV space
    /// matching `Triangulator` UV coordinates (`x` left-to-right, `y` top-to-bottom).
    public static func areaWeightedUVCentroid(standardPositions: [Vector2], loops: [LoopInfo]) -> Vector2 {
        guard !standardPositions.isEmpty else { return Vector2(x: 0.5, y: 0.5) }
        var lo = standardPositions[0], hi = standardPositions[0]
        for p in standardPositions {
            lo.x = min(lo.x, p.x); lo.y = min(lo.y, p.y)
            hi.x = max(hi.x, p.x); hi.y = max(hi.y, p.y)
        }
        let w = max(hi.x - lo.x, 1e-12)
        let h = max(hi.y - lo.y, 1e-12)
        let c = areaWeightedCentroid(positions: standardPositions, loops: loops)
        return Vector2(x: (c.x - lo.x) / w, y: 1.0 - (c.y - lo.y) / h)
    }

    // MARK: - Phase 1-2 Compatibility Bridge

    /// Bridges `BalloonMeshAssetV2` to a `BalloonMeshAsset` with strictly monotonic `areaTables`
    /// and pinned `explicitUVCentroid` for existing render/UI consumers during Phases 1-2.
    public func toLegacyAsset() -> BalloonMeshAsset {
        let oc = loops.first?.count ?? vertexCount
        let outerIDs = Array(0..<oc)
        let nozIDs = nozzle.vertices
        let rootA = nozIDs.first ?? max(0, oc - 3)
        let rootB = nozIDs.last ?? min(oc - 1, 2)
        let nozSide = PlannedThroat(
            name: nozzle.regionName,
            vertexIDs: nozIDs,
            sideRanges: [0...2, max(0, oc - 3)...max(0, oc - 1)],
            neighbors: ["body"],
            lambdaStd: 1.15,
            isNozzle: true
        )
        let chamber = PlannedChamber(
            name: "body",
            kind: .blob,
            vertexIDs: outerIDs,
            lambdaStd: BalloonCalibration.lambdaStd,
            adjacentThroats: [nozzle.regionName],
            adjacentChambers: []
        )

        let nSamples = AreaTable.sampleCount
        var bodyValues = [Double](repeating: 0.0, count: nSamples)
        var nozValues = [Double](repeating: 0.0, count: nSamples)

        func interpolatePose(_ s: Double) -> [Vector2] {
            let a = s < 0 ? referenceOutlines.deflated : referenceOutlines.standard
            let b = s < 0 ? referenceOutlines.standard : referenceOutlines.max
            let t = s < 0 ? (s + 1.0) : s
            var out = [Vector2]()
            out.reserveCapacity(vertexCount)
            for i in 0..<min(a.count, b.count) {
                out.append(a[i] * (1.0 - t) + b[i] * t)
            }
            return out
        }

        for k in 0..<nSamples {
            let s = -1.0 + 2.0 * Double(k) / Double(nSamples - 1)
            let pose = interpolatePose(s)
            let nozArea = nozIDs.count >= 3 ? abs(PolygonMath.signedArea(of: pose, indices: nozIDs)) : 0.0
            let netArea = abs(BalloonMeshAssetV2.netSignedArea(positions: pose, loops: loops))
            nozValues[k] = nozArea
            bodyValues[k] = max(1e-8, netArea - nozArea)
        }
        // Enforce strict monotonicity on legacy area tables so binary search never jumps.
        for k in 1..<nSamples {
            if bodyValues[k] <= bodyValues[k - 1] {
                bodyValues[k] = bodyValues[k - 1] + 1e-9
            }
            if nozValues[k] <= nozValues[k - 1] {
                nozValues[k] = nozValues[k - 1] + 1e-10
            }
        }
        _ = (rootA, rootB)

        var legacy = BalloonMeshAsset(
            shape: shape,
            sourceSVG: nil,
            sourceSHA256: nil,
            vertexCount: vertexCount,
            loops: loops,
            keyframes: referenceOutlines,
            unstretchedEdgeLength: restEdgeLengths,
            lambdaMax: lambdaMax,
            chambers: [chamber],
            throats: [nozSide],
            nozzle: nozzle,
            areaTables: [
                AreaTable(regionName: "body", values: bodyValues),
                AreaTable(regionName: nozzle.regionName, values: nozValues),
            ],
            interior: interior
        )
        legacy.explicitUVCentroid = uvCentroid
        return legacy
    }
}
