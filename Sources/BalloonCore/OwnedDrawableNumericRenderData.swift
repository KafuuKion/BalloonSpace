#if BALLOON_DONUT_PRODUCT_PREPARATION
import Foundation

/// Versioned numeric layout and admission only, never presentation authority.
public enum OwnedNumericPacketProfile {
    public static let version = "owned-numeric-packet/1-factorized-2048"
    public static let bindingVersion = "owned-numeric-binding/1-render-data-v2"
    public static let renderDataVersion = OwnedDrawableRenderData.version
    public static let renderBindingVersion = OwnedDrawableRenderData.Binding.version
    public static let queryScore = 4096
    public static let exactRowWords = 20
    public static let filterRowWords = 8
    public static let appearanceRowWords = 8
    public static let sources = 94
    public static let localAtlas = 4096
    public static let worldFaces = 8192
    public static let logicalVertices = 4096
    public static let originalAtlas = 4096
    public static let bins = 64
    public static let cutsPerAxis = 9
    public static let occupancy = 32
    public static let memberships = 2048
    public static let coefficientBits = 128
    public static let primitives = 8192
    public static let exactRows = 5 * sources + 3 * localAtlas + 18 + 2 * worldFaces
    public static let appearanceRows = 2 * worldFaces + 2 * sources + 3 * localAtlas
 }

/// Detached immutable bank data. Implicit memberwise construction is internal.
/// Exact row/ordinal/word/appearance semantics match the reviewed donor packet.
public struct OwnedPatchNumericPacket {
    // Flat little-limb-first coefficient magnitudes. Each exact row is 20 uints:
    // [x:4, y:4, constant:4, positiveDenominator:4, signFlags, 0, 0, 0].
    // signFlags bits 0,1,2 negate x,y,constant. No denominator sign bit.
    // Row order: source ownership(3S), source UV(2S), atlas edges(3A),
    // x cuts(9), y cuts(9), world-to-canonical maps(2W).
    public let exactRows: [UInt32]
    // Eight uint Float bit patterns per exact row: four lows, then four highs.
    public let filters: [UInt32]
    // ownership row base, UV row base, ORIGINAL source ordinal, reserved zero.
    public let sources: [SIMD4<UInt32>]
    // edge row base, ORIGINAL atlas ordinal, local selected atlas slot, zero.
    public let atlas: [SIMD4<UInt32>]
    // Offset/count into indices, preserving original row-major 8x8 cell order.
    public let bins: [SIMD2<UInt32>]
    // Local selected atlas slots, strictly increasing inside each original bin.
    public let indices: [UInt32]
    // Eight uint Float bit patterns per OFValue::Row: hi.xyzw then lo.xyzw.
    // Order is maps(2W), UV(2S), atlas weights(3A), independently of exactRows.
    // Atlas-edge denominator is multiplied by that record's twiceArea using
    // the unchanged tested DirectAppearancePacking Double conversion.
    public let appearanceRows: [UInt32]
    public let scales: [Int32]
    // ORIGINAL atlas order; xyz are logical IDs, w is original atlas ordinal.
    public let parents: [SIMD4<UInt32>]

    /// Float bit patterns of canonical corners in original world-face order.
    /// Flat index is 3 * worldFace + corner; no source reordering or arithmetic in App.
    public let worldCanonicalCornerWords: [SIMD2<UInt32>]

    public let shape: SIMD4<UInt32>       // S, A, W, exact row count
    public let appearance: SIMD4<UInt32>  // mapBase=0, uvBase=2W, atlasBase=2W+2S, count
    public let logicalVertexCount: Int
    public let maximumCoefficientBits: Int
    public let maximumBinOccupancy: Int

    public var exactRowCount: Int { Int(shape.w) }
    public var appearanceRowCount: Int { Int(appearance.w) }
    public var payloadByteCount: Int {
        4 * (exactRows.count + filters.count + indices.count + appearanceRows.count + scales.count)
            + 16 * (sources.count + atlas.count + parents.count) + 8 * (bins.count + worldCanonicalCornerWords.count)
    }
    // Actual Array capacities, not merely payload lengths. Does not include
    // temporary rationals, object/runtime overhead, Metal buffers or process RSS.
    public var retainedArrayCapacityBytes: Int {
        4 * (exactRows.capacity + filters.capacity + indices.capacity + appearanceRows.capacity + scales.capacity)
            + 16 * (sources.capacity + atlas.capacity + parents.capacity) + 8 * (bins.capacity + worldCanonicalCornerWords.capacity)
    }

}

/// Complete drawable export. Ordinary-only drawables have an empty patches array.
/// Binding is numerical provenance; a retained App session supplies publication authority.
public struct OwnedDrawableNumericRenderData {
    public let balloonID: BalloonID
    public let binding: OwnedDrawableRenderData.Binding
    public let directValidationVersion: String
    public let packetProfileVersion: String
    public let packetBindingVersion: String
    public let parents: [SIMD4<UInt32>]
    public let patches: [OwnedPatchNumericPacket]

    init(balloonID: BalloonID, drawable: DirectValidatedDrawable, originalAtlas: [[Int]]) throws {
        self.balloonID = balloonID
        binding = OwnedDrawableRenderData.Binding(drawable)
        directValidationVersion = drawable.directValidationVersion
        packetProfileVersion = OwnedNumericPacketProfile.version
        packetBindingVersion = OwnedNumericPacketProfile.bindingVersion
        parents = try OwnedPacketPacking.makeParents(originalAtlas, logicalVertexCount: drawable.logicalUV.count)
        patches = try drawable.patches.map { try OwnedPacketPacking.prepare($0) }
    }
}
#endif
