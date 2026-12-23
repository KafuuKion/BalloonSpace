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
        let stdPositions = plan.positions
        let n = stdPositions.count
        guard let outerLoop = plan.loops.first, outerLoop.count >= 16, n == stdPositions.count else {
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
        let edgeLengths = BalloonMeshAssetV2.computeEdgeLengths(positions: defPositions, loops: plan.loops)

        let rawAsset = BalloonMeshAsset(
            shape: options.shapeName,
            sourceSVG: sourceSVG,
            sourceSHA256: nil,
            vertexCount: n,
            loops: plan.loops,
            keyframes: Keyframes(deflated: defPositions, standard: stdCentered, max: maxPositions),
            unstretchedEdgeLength: edgeLengths,
            lambdaMax: BalloonCalibration.lambdaMax,
            chambers: plan.chambers,
            throats: plan.throats,
            nozzle: plan.nozzle,
            areaTables: [],
            interior: emptyInterior
        )

        return try SmoothAssetResampler.resample(rawAsset: rawAsset, shapeOverride: options.shapeName, options: options.resampler)
    }
}
