import Foundation

/// Presentation-only conversion of one World-accepted shared-cavity surface.
/// This does not evaluate liquid physics, allocate water to material regions,
/// grant wet ownership, persist inventory, or advertise a liquid capability.
struct SharedLiquidSurfaceProjection {
    struct Slot: Equatable {
        let region: Int
        let origin: SIMD2<Float>
        let normal: SIMD2<Float>
        let fillFraction: Float
    }
    enum Failure: Error { case invalidSurface, unsupportedMaterialSlot }

    // `level` is the absolute world projection dot(up, point), not a local y.
    // Regions are rendering labels of the SAME cavity, including the neck.
    // Six slots are the existing renderer ABI, not a physical region limit.
    static func slots(level: Double, up: SIMD2<Double>, liquidVolume: Double,
                      cavityVolume: Double, materialRegions: [Int]) throws -> [Slot] {
        guard level.isFinite, up.x.isFinite, up.y.isFinite,
              liquidVolume.isFinite, liquidVolume >= 0,
              cavityVolume.isFinite, cavityVolume >= 0, liquidVolume <= cavityVolume else {
            throw Failure.invalidSurface
        }
        guard materialRegions.allSatisfy({(0..<6).contains($0)}),
              Set(materialRegions).count == materialRegions.count else {
            throw Failure.unsupportedMaterialSlot
        }
        let lengthSquared = up.x*up.x + up.y*up.y
        guard lengthSquared.isFinite, abs(lengthSquared-1) < 1e-10 else { throw Failure.invalidSurface }
        if liquidVolume == 0 { return [] }
        // Closest point to world origin on dot(up,p)=level. No invented wave.
        let p = up * (level/lengthSquared)
        let origin=SIMD2<Float>(Float(p.x),Float(p.y))
        let normal=SIMD2<Float>(Float(up.x),Float(up.y))
        let fraction=Float(liquidVolume/cavityVolume)
        guard origin.x.isFinite,origin.y.isFinite,normal.x.isFinite,normal.y.isFinite,fraction.isFinite else {
            throw Failure.invalidSurface
        }
        return materialRegions.map { Slot(region:$0,origin:origin,normal:normal,fillFraction:fraction) }
    }
}
