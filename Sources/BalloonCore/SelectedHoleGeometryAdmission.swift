#if (BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT && BALLOON_SINGLE_INVENTORY_DOMAIN_EXPERIMENT && BALLOON_APPROVED_HOLE_GEOMETRY_PREPARATION_EXPERIMENT) || BALLOON_DONUT_PRODUCT_PREPARATION
#if HOLE_ADMISSION_LEAF
@testable import BalloonCore
#endif
import Foundation

/// Authenticated geometry verification, deliberately independent of contact acceptance.
/// A receipt cannot authorize a transformed, edited, different-owner or stale candidate.
struct SelectedHoleGeometryAdmission {
    static let version = "selected-hole-exact-pose-publication/1"
    enum Failure: Error { case identity, geometry, staleReceipt }
    struct Receipt {
        fileprivate let owner: ObjectIdentifier
        fileprivate let incarnation: UUID
        fileprivate let fromRevision: UInt64
        fileprivate let toRevision: UInt64
        fileprivate let source: String
        fileprivate let reference: String
        fileprivate let material: String
        fileprivate let poseBits: [UInt64]
        let geometry: PreparedApprovedHoleGeometry.GeometryReceipt
    }
    let prepared: PreparedApprovedHoleGeometry
    let materialIdentity: String
    init(prepared: PreparedApprovedHoleGeometry, materialIdentity: String) throws {
        guard !materialIdentity.isEmpty else { throw Failure.identity }
        self.prepared = prepared; self.materialIdentity = materialIdentity
    }
    private func bits(_ pose: [Vector2]) -> [UInt64] { pose.flatMap { [$0.x.bitPattern, $0.y.bitPattern] } }
    func verify(_ pose: [Vector2], owner: AnyObject, incarnation: UUID,
                fromRevision: UInt64, toRevision: UInt64) throws -> Receipt {
        guard toRevision == fromRevision || (fromRevision < UInt64.max && toRevision == fromRevision + 1)
        else { throw Failure.identity }
        guard case .geometry(let geometry) = prepared.validateFinalBoundary(pose) else { throw Failure.geometry }
        return Receipt(owner: ObjectIdentifier(owner), incarnation: incarnation,
            fromRevision: fromRevision, toRevision: toRevision,
            source: prepared.preparationReceipt.resourceSHA256, reference: prepared.referenceIdentity,
            material: materialIdentity, poseBits: bits(pose), geometry: geometry)
    }
    func authorize(_ receipt: Receipt, pose: [Vector2], owner: AnyObject, incarnation: UUID,
                   revision: UInt64, committed: Bool) throws {
        guard receipt.owner == ObjectIdentifier(owner), receipt.incarnation == incarnation,
              (committed ? receipt.toRevision : receipt.fromRevision) == revision,
              receipt.source == prepared.preparationReceipt.resourceSHA256,
              receipt.reference == prepared.referenceIdentity, receipt.material == materialIdentity,
              receipt.poseBits == bits(pose) else { throw Failure.staleReceipt }
    }
}
#endif
