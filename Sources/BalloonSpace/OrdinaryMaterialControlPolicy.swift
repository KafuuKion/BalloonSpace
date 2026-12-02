import BalloonCore

/// Capability follows the target's captured recipe, including legacy same-shape bodies.
enum OrdinaryMaterialControlPolicy {
    static func permitsNeckEditing(_ target: BalloonSnapshot?) -> Bool {
        guard let target else { return false }
        return target.ordinaryMaterialArchive?.hasAdjustableNeckMaterial ?? true
    }
    static func permitsNeckOverride(_ target: BalloonSnapshot?, value: Double?) -> Bool {
        guard let target else { return false }
        guard !permitsNeckEditing(target) else { return true }
        return (value ?? target.neckSoftnessDefault) == 50
    }
}
