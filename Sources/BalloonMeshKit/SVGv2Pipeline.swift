import Foundation
import BalloonCore

/// Unified SVG -> `BalloonMeshAssetV2` single-contract authoring pipeline.
/// Produces Schema v2 assets directly (`balloonmesh/2.0`) with smooth arc-length grading,
/// positive-harmonic interior coordinates, and clean 6-vertex nozzle alignment for `SolverV3RuntimeWorld`.
public enum SVGv2Pipeline {
    public struct Options: Equatable, Sendable {
        public var shapeName: String
        public var targetStandardDiameterMeters: Double
        public var partition: Partitioner.Options
        public var resampler: SmoothAssetResampler.Options

        public init(
            shapeName: String = "custom",
            targetStandardDiameterMeters: Double = 0.3048,
            partition: Partitioner.Options = Partitioner.Options(),
            resampler: SmoothAssetResampler.Options = SmoothAssetResampler.Options()
        ) {
            self.shapeName = shapeName
            self.targetStandardDiameterMeters = targetStandardDiameterMeters
            self.partition = partition
            self.resampler = resampler
        }
    }

    public static func buildAssetV2(fromSVGData data: Data, options: Options = Options()) throws -> BalloonMeshAssetV2 {
        let doc = try SVGOutlineReader.read(data: data)
        let raw = doc.outline
        guard raw.outer.count >= 3 else {
            throw MeshKitError.degenerateOutline("SVG outer contour must have at least 3 vertices")
        }

        // Compute outer bounding box in SVG user coordinates and normalize into ~0.3048 m standard scale
        var loX = raw.outer[0].x, hiX = raw.outer[0].x
        var loY = raw.outer[0].y, hiY = raw.outer[0].y
        for p in raw.outer {
            loX = min(loX, p.x); hiX = max(hiX, p.x)
            loY = min(loY, p.y); hiY = max(hiY, p.y)
        }
        let extent = max(hiX - loX, hiY - loY)
        guard extent.isFinite, extent > 1e-9 else {
            throw MeshKitError.degenerateOutline("SVG outer contour has zero extent")
        }
        let targetD = options.targetStandardDiameterMeters.isFinite && options.targetStandardDiameterMeters > 0.02
            ? options.targetStandardDiameterMeters
            : 0.3048
        let scale = targetD / extent
        let center = Vector2(x: 0.5 * (loX + hiX), y: 0.5 * (loY + hiY))

        let outer = Resampler.makeCounterClockwise(raw.outer.map { ($0 - center) * scale })
        let holes: [[Vector2]] = raw.holes.compactMap { h in
            guard h.count >= 3 else { return nil }
            let scaled = h.map { ($0 - center) * scale }
            return PolygonMath.signedArea(scaled) > 0 ? Array(scaled.reversed()) : scaled
        }
        let nozzleBase = (raw.nozzleBase - center) * scale
        let nozzleDir = raw.nozzleDirection.normalized(or: Vector2(x: 0, y: -1))
        let outline = OutlineInput(
            outer: outer,
            holes: holes,
            nozzle: NozzleHint(base: nozzleBase, direction: nozzleDir)
        )
        let svgText = String(data: data, encoding: .utf8)
        return try buildAssetV2(from: outline, sourceSVG: svgText, options: options)
    }

    public static func buildAssetV2(
        from outline: OutlineInput,
        sourceSVG: String? = nil,
        options: Options = Options()
    ) throws -> BalloonMeshAssetV2 {
        guard outline.outer.count >= 3 else {
            throw MeshKitError.degenerateOutline("outer contour requires at least 3 vertices")
        }

        // Normalize to meter scale if caller passed pixel-like coordinates
        var loX = outline.outer[0].x, hiX = outline.outer[0].x
        var loY = outline.outer[0].y, hiY = outline.outer[0].y
        for p in outline.outer {
            loX = min(loX, p.x); hiX = max(hiX, p.x)
            loY = min(loY, p.y); hiY = max(hiY, p.y)
        }
        let extent = max(hiX - loX, hiY - loY)
        guard extent.isFinite, extent > 1e-9 else {
            throw MeshKitError.degenerateOutline("degenerate outline extent")
        }
        let needsRescale = extent < 0.04 || extent > 2.0
        let targetD = options.targetStandardDiameterMeters.isFinite && options.targetStandardDiameterMeters > 0.02
            ? options.targetStandardDiameterMeters
            : 0.3048
        let scale = needsRescale ? (targetD / extent) : 1.0
        let center = needsRescale ? Vector2(x: 0.5 * (loX + hiX), y: 0.5 * (loY + hiY)) : .zero

        let outer = Resampler.makeCounterClockwise(outline.outer.map { ($0 - center) * scale })
        let holes: [[Vector2]] = outline.holes.compactMap { h in
            guard h.count >= 3 else { return nil }
            let mapped = h.map { ($0 - center) * scale }
            return PolygonMath.signedArea(mapped) > 0 ? Array(mapped.reversed()) : mapped
        }
        let hint = NozzleHint(
            base: (outline.nozzle.base - center) * scale,
            direction: outline.nozzle.direction.normalized(or: Vector2(x: 0, y: -1)),
            width: outline.nozzle.width.map { $0 * scale }
        )

        let plan = try Partitioner.partition(
            OutlineInput(outer: outer, holes: holes, nozzle: hint),
            options: options.partition
        )
        return try buildAssetV2(positions: plan.positions, loops: plan.loops, nozzle: plan.nozzle,
                                sourceSVG: sourceSVG, options: options)
    }

    /// Mesh a meter-scale SVG outline with an already constructed or recognized
    /// nozzle. Preserve the six authored nozzle points during resampling.
    public static func buildAssetV2(
        authoredOuter outer: [Vector2], holes: [[Vector2]], nozzleVertices: [Int], outwardAxis: Vector2,
        sourceSVG: String? = nil, options: Options = Options()
    ) throws -> BalloonMeshAssetV2 {
        guard outer.count >= 9, nozzleVertices.count == 6,
              nozzleVertices.allSatisfy(outer.indices.contains),
              zip(nozzleVertices, nozzleVertices.dropFirst()).allSatisfy({ ($0.0 + 1) % outer.count == $0.1 }),
              holes.allSatisfy({ $0.count >= 3 }) else {
            throw MeshKitError.degenerateOutline("invalid authored nozzle layout")
        }
        let isCCW = PolygonMath.signedArea(outer) > 0
        let oriented = isCCW ? outer : Array(outer.reversed())
        let start = isCCW ? nozzleVertices[3] : outer.count - 1 - nozzleVertices[2]
        var boundary = Array(oriented[start...]) + Array(oriented[..<start])
        // The common resampler needs an open body polyline with at least
        // ten vertices. Subdivide its longest edges without moving the lip.
        while boundary.count < 16 {
            let i = (3..<(boundary.count - 4)).max(by: {
                boundary[$0].distance(to: boundary[$0 + 1]) < boundary[$1].distance(to: boundary[$1 + 1])
            })!
            boundary.insert((boundary[i] + boundary[i + 1]) * 0.5, at: i + 1)
        }
        let n = boundary.count
        let nozzle = NozzleIndices(regionName: "nozzle", vertices: [n - 3, n - 2, n - 1, 0, 1, 2],
                                   lips: [n - 1, 0], knot: [n - 2, 1], axis: outwardAxis)
        var loops = [LoopInfo(kind: .outer, start: 0, count: n)]
        for hole in holes {
            let sampled = Resampler.resample(Resampler.makeClockwise(hole), count: options.partition.holeVertexCount)
            loops.append(.init(kind: .hole, start: boundary.count, count: sampled.count))
            boundary.append(contentsOf: sampled)
        }
        return try buildAssetV2(positions: boundary, loops: loops, nozzle: nozzle, sourceSVG: sourceSVG, options: options)
    }

    private static func buildAssetV2(
        positions stdPositions: [Vector2], loops: [LoopInfo], nozzle: NozzleIndices,
        sourceSVG: String?, options: Options
    ) throws -> BalloonMeshAssetV2 {
        let n = stdPositions.count
        guard let outerLoop = loops.first, outerLoop.count >= 16 else {
            throw MeshKitError.partitionFailed("partitioned vertex layout is incomplete")
        }

        // Compute outer area centroid so deflated/standard/max share consistent rest frame
        var aSum = 0.0
        var cSum = Vector2.zero
        for k in 0..<outerLoop.count {
            let p = stdPositions[outerLoop.start + k]
            let q = stdPositions[outerLoop.start + (k + 1) % outerLoop.count]
            let cross = p.cross(q)
            aSum += cross
            cSum = cSum + (p + q) * cross
        }
        let cent = abs(aSum) > 1e-12 ? (cSum * (1.0 / (3.0 * aSum))) : .zero

        let defScale = 1.0 / BalloonCalibration.lambdaStd
        let maxScale = (BalloonCalibration.lambdaMax * 0.96) / BalloonCalibration.lambdaStd
        let defPositions = stdPositions.map { ($0 - cent) * defScale }
        let stdCentered = stdPositions.map { $0 - cent }
        let maxPositions = stdPositions.map { ($0 - cent) * maxScale }

        let emptyInterior = InteriorMesh(triangles: [], interiorPoints: [], meanValueWeights: [], boundaryDistance: [], uv: [])
        let edgeLengths = BalloonMeshAssetV2.computeEdgeLengths(positions: defPositions, loops: loops)

        let rawAsset = BalloonMeshAsset(
            shape: options.shapeName,
            sourceSVG: sourceSVG,
            sourceSHA256: nil,
            vertexCount: n,
            loops: loops,
            keyframes: Keyframes(deflated: defPositions, standard: stdCentered, max: maxPositions),
            unstretchedEdgeLength: edgeLengths,
            lambdaMax: BalloonCalibration.lambdaMax,
            chambers: [],
            throats: [],
            nozzle: nozzle,
            areaTables: [],
            interior: emptyInterior
        )

        return try SmoothAssetResampler.resample(rawAsset: rawAsset, shapeOverride: options.shapeName, options: options.resampler)
    }
}
