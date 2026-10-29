#if BALLOON_DONUT_PRODUCT_PREPARATION
import Foundation

public enum OwnedRenderDataExportFailure: Error { case indexOrFrameBinding }

/// Read-only numeric transport from a successfully completed owned frame.
/// Not Codable, not a legacy certificate and not permission to present a frame.
/// Constructors are internal. All reachable storage is detached value data.
/// Export is explicit/on-demand; no export work is added to stepOwned.
public struct OwnedDrawableRenderData {
    public static let version = "owned-render-data/2-factorized-material-gas-policy"
    /// Exact normalized rational transport, least-significant UInt32 word first.
    /// Zero has sign 0 and an empty numerator; denominator is positive/nonempty.
    /// Consumers must use checked exact arithmetic, not round rows to Float first.
    public struct Rational {
        public let sign: Int
        public let numeratorWords: [UInt32]
        public let denominatorWords: [UInt32]
        init(_ value: BoundedRational) {
            let words = value.canonicalWords
            sign = words.sign; numeratorWords = words.numeratorWords
            denominatorWords = words.denominatorWords
        }
    }
    public struct Point {
        public let x: Rational, y: Rational
        init(_ value: DirectDrawableMaterial.Point) { x = Rational(value.x); y = Rational(value.y) }
    }
    public struct AffineRow {
        public let ax: Rational, ay: Rational, constant: Rational, denominator: Rational
        init(_ value: DirectDrawableMaterial.AffineRow) {
            ax = Rational(value.ax); ay = Rational(value.ay)
            constant = Rational(value.constant); denominator = Rational(value.denominator)
        }
    }
    public struct SourceRows {
        public let ordinal: Int
        public let vertices: [Int]
        public let canonicalBarycentric: [AffineRow]
        public let originalUV: [AffineRow]
        init(_ value: DirectDrawableMaterial.SourceRows) {
            ordinal = value.ordinal; vertices = value.vertices
            canonicalBarycentric = value.canonicalBarycentric.map(AffineRow.init)
            originalUV = value.originalUV.map(AffineRow.init)
        }
    }
    public struct AtlasRecord {
        public let atlasOrdinal: Int
        public let vertices: [Int]
        public let points: [Point]
        init(_ value: DirectDrawableMaterial.AtlasRecord) {
            atlasOrdinal = value.atlasOrdinal; vertices = value.vertices
            points = value.points.map(Point.init)
        }
    }
    public struct Grid {
        public let schema: UInt64
        public let xCuts: [Rational], yCuts: [Rational]
        public let bins: [[Int]]
        public let memberships: Int, maximumOccupancy: Int
        init(_ value: DirectDrawableMaterial.Grid) {
            schema = value.schema; xCuts = value.xCuts.map(Rational.init)
            yCuts = value.yCuts.map(Rational.init); bins = value.bins
            memberships = value.memberships; maximumOccupancy = value.maximumOccupancy
        }
    }
    /// The material chain is world barycentrics -> canonical -> UV source ->
    /// original atlas barycentrics -> logical attributes. Corner UV interpolation
    /// on a repaired world triangle does not implement this chain.
    public struct Patch {
        public let ring: [Int]
        public let worldSource: [[Int]], uvSource: [[Int]]
        public let worldCanonical: [[Point]]
        public let sources: [SourceRows]
        public let atlasRecords: [AtlasRecord]
        public let grid: Grid
        public let omitted: [Int], selectedFaces: [Int]
        init(_ value: DirectDrawableMaterial.Patch) {
            ring = value.ring; worldSource = value.worldSource; uvSource = value.uvSource
            worldCanonical = value.worldCanonical.map { $0.map(Point.init) }
            sources = value.sources.map(SourceRows.init)
            atlasRecords = value.atlasRecords.map(AtlasRecord.init); grid = Grid(value.grid)
            omitted = value.omitted; selectedFaces = value.selectedFaces
        }
    }
    public enum TriangleOwner { case atlas(face: Int), patch(ordinal: Int, worldFace: Int) }
    /// Numerical provenance only. There is no live owner/World pointer or gate.
    public struct Binding {
        public static let version = "owned-render-binding/2-gas-policy"
        public let gasGeometryPolicyIdentity: String
        public let incarnation: UUID
        public let stateRevision: UInt64, materialRevision: UInt64, frame: UInt64
        public let materialIdentity: String, physicalReference: String
        init(_ value: DirectValidatedDrawable) {
            gasGeometryPolicyIdentity = value.gasGeometryPolicy.rawValue
            incarnation = value.owner.incarnation; stateRevision = value.owner.stateRevision
            materialRevision = value.owner.materialRevision; frame = value.owner.frame
            materialIdentity = value.materialIdentity; physicalReference = value.physicalReference
        }
    }
    public struct ConversionBounds {
        /// Bounds apply to Float local + Double origin, not GPU projection or Float(origin).
        public let physical: Double, logical: Double, emitted: Double
        init(_ value: DirectValidatedDrawable.ConversionBounds) {
            physical = value.physical; logical = value.logical; emitted = value.emitted
        }
    }
    public let balloonID: BalloonID
    public let binding: Binding
    public let directValidationVersion: String
    public let origin: Vector2
    public let physicalBoundary: [Vector2], worldVertices: [Vector2]
    public let localVertices: [SIMD2<Float>]
    public let loopSizes: [Int], drawToLogical: [Int]
    public let triangles: [[Int]], originalAtlas: [[Int]]
    public let triangleOwners: [TriangleOwner]
    public let logicalUV: [Vector2]
    public let logicalLambda: [Float], logicalShape: [Float], logicalBoundaryDistance: [Float]
    public let logicalOpticalMembraneStretch: [Float]
    /// Optional optical field transported with the exact same material sample.
    /// Nil keeps the legacy adapter; no physical/packet identity is changed.
    public let logicalInPlaneNormals: [SIMD2<Float>]?
    public let opticalMembraneStretchPolicyIdentity: String
    public let patches: [Patch]
    public let conversionBounds: ConversionBounds

    init(balloonID: BalloonID, drawable value: DirectValidatedDrawable, originalAtlas: [[Int]]) {
        self.balloonID = balloonID; binding = Binding(value)
        directValidationVersion = value.directValidationVersion
        origin = value.origin; physicalBoundary = value.physicalBoundary
        worldVertices = value.worldVertices; localVertices = value.localVertices
        loopSizes = value.loopSizes; drawToLogical = value.drawToLogical
        triangles = value.triangles; self.originalAtlas = originalAtlas
        triangleOwners = value.drawOwners.map {
            switch $0 {
            case .atlas(let face): return .atlas(face: face)
            case .patch(let ordinal, let worldFace): return .patch(ordinal: ordinal, worldFace: worldFace)
            }
        }
        logicalUV = value.logicalUV; logicalLambda = value.logicalLambda
        logicalShape = value.logicalShape; logicalBoundaryDistance = value.logicalBoundaryDistance
        logicalOpticalMembraneStretch = value.logicalOpticalMembraneStretch
        logicalInPlaneNormals = value.logicalInPlaneNormals
        opticalMembraneStretchPolicyIdentity = value.opticalMembraneStretchPolicyIdentity
        patches = value.patches.map(Patch.init); conversionBounds = ConversionBounds(value.conversionBounds)
    }
}
#endif
