#if BALLOON_PHYSICAL_DRAWABLE_EPOCHS_R1 && BALLOON_DONUT_PRODUCT_PREPARATION
import Foundation

/// Research-only types. A pose receipt cannot be used as a drawable receipt.
struct RuntimePhysicalPoseReceipt {
    let owner: ObjectIdentifier
    let incarnation: UUID
    let revision: UInt64
    let material: String
    let boundary: [Vector2]

    func authorize(owner: AnyObject, incarnation: UUID, revision: UInt64,
                   material: String, boundary: [Vector2]) throws {
        guard self.owner == ObjectIdentifier(owner), self.incarnation == incarnation,
              self.revision == revision, self.material == material,
              RuntimePhysicalEpoch.samePoints(self.boundary, boundary) else {
            throw RuntimeEpochFailure.stalePhysical
        }
    }
}

enum RuntimeEpochFailure: Error { case stalePhysical, mismatchedDrawable, incompleteFrame }

/// Frame-end body/render projection, not a resumable physics or GasNetwork checkpoint.
/// Arrays have value semantics; no mutable body alias.
struct RuntimePhysicalEpoch {
    let pose: RuntimePhysicalPoseReceipt
    let worldFrame: UInt64
    let velocities: [Vector2]
    let previousPositions: [Vector2]
    let masses: [Double]
    let renderState: [Float]
    let regionState: [Double]
    let reference: String
    let softness: Double
    let gain: Double
    static func samePoints(_ a: [Vector2], _ b: [Vector2]) -> Bool {
        a.count == b.count && zip(a,b).allSatisfy {
            $0.x.bitPattern == $1.x.bitPattern && $0.y.bitPattern == $1.y.bitPattern
        }
    }
    static func sameScalars(_ a: [Double], _ b: [Double]) -> Bool {
        a.count == b.count && zip(a,b).allSatisfy { $0.bitPattern == $1.bitPattern }
    }
}

/// The first prototype publishes synchronously. No stale-image fallback/async queue.
struct RuntimeDrawableEpoch {
    let physical: RuntimePhysicalEpoch
    let publication: NC7DonutAuthenticatedChartPublication
    init(physical: RuntimePhysicalEpoch, publication: NC7DonutAuthenticatedChartPublication) throws {
        guard publication.ownerBinding.incarnation == physical.pose.incarnation,
              publication.ownerBinding.revision == physical.pose.revision,
              publication.ownerBinding.materialIdentity == physical.pose.material,
              publication.physicalReference == physical.reference,
              RuntimePhysicalEpoch.samePoints(publication.geometry.boundary, physical.pose.boundary) else {
            throw RuntimeEpochFailure.mismatchedDrawable
        }
        self.physical = physical; self.publication = publication
    }
}
#endif
