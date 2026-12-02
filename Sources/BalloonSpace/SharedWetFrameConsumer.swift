import Foundation
import BalloonCore

/// Presentation adapter for the explicit future wet-reference World only.
/// Reads immutable accepted values; never owns, apportions, or persists stock.
struct SharedWetFrameConsumer {
    struct Body {
        let balloonID: BalloonID
        let surfaces: [LiquidSurfaceSnapshot]
        let waterVolumeM3: Double
        let gasMoles: Double
        let cavityVolumeM3: Double
        let sealVertexIndices: [Int]
    }
    struct Frame {
        let tick: Int
        let bodies: [Body]
    }
    enum Failure: Error { case mismatchedFrame, invalidInventory, invalidSeal }

    /// The caller publishes this alongside exactly `frame`, or clears the wet
    /// presentation on failure. It must not retain last-frame water surfaces.
    static func consume(_ wet: SharedWetAcceptedFrame, with frame: OwnedWorldFrame) throws -> Frame {
        guard wet.tick == frame.metadata.tick else { throw Failure.mismatchedFrame }
        let liveIDs = Set(frame.metadata.balloons.map(\.id))
        guard Set(wet.bodies.map(\.balloonID)).count == wet.bodies.count,
              wet.bodies.allSatisfy({liveIDs.contains($0.balloonID)}) else {
            throw Failure.mismatchedFrame
        }
        func consumeBody(_ body: SharedWetAcceptedObservation) throws -> Body {
            guard body.gasMoles.isFinite, body.gasMoles >= 0 else { throw Failure.invalidInventory }
            guard let index=frame.metadata.balloons.firstIndex(where:{$0.id == body.balloonID}) else { throw Failure.mismatchedFrame }
            let points=frame.physicalBoundary(index), seal=body.sealVertexIndices
            guard seal.count == 2, seal[0] != seal[1], seal.allSatisfy({points.indices.contains($0)}) else { throw Failure.invalidSeal }
            let a=SIMD2<Float>(Float(points[seal[0]].x),Float(points[seal[0]].y))
            let b=SIMD2<Float>(Float(points[seal[1]].x),Float(points[seal[1]].y))
            let edge=b-a, lengthSquared=edge.x*edge.x+edge.y*edge.y
            guard a.x.isFinite,a.y.isFinite,b.x.isFinite,b.y.isFinite,lengthSquared.isFinite,lengthSquared>0 else { throw Failure.invalidSeal }
            let slots = try SharedLiquidSurfaceProjection.slots(
                level: body.absoluteLevelM, up: SIMD2(body.up.x,body.up.y),
                liquidVolume: body.waterVolumeM3, cavityVolume: body.cavityVolumeM3,
                materialRegions: body.materialRegionIndices)
            let surfaces = slots.map { slot in
                LiquidSurfaceSnapshot(region:slot.region,origin:slot.origin,normal:slot.normal,
                    waveAmplitude:0, waveLength:1, fillFraction:slot.fillFraction)
            }
            // wavelength is inert while amplitude is zero; no invented waves.
            // All material slots share one plane/fraction, not separate stocks.
            return Body(balloonID:body.balloonID,surfaces:surfaces,
                waterVolumeM3:body.waterVolumeM3,gasMoles:body.gasMoles,cavityVolumeM3:body.cavityVolumeM3,sealVertexIndices:seal)
        }
        // A body with unusable water data is skipped; the others still draw.
        let bodies = wet.bodies.compactMap { body -> Body? in try? consumeBody(body) }
        return Frame(tick:wet.tick,bodies:bodies)
    }
}
