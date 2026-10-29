#if BALLOON_DONUT_PRODUCT_PREPARATION
import Foundation
/// Decoded data only; authority must be rebuilt from independently installed resources.
enum SelectedColdConstructionInventory: Equatable {
    case ordinary(SelectedDryColdInventoryArchive)
    case donut(NC7DonutColdInventoryDraft)
    var shapeFamily: String { switch self { case .ordinary(let x): return x.descriptor.mechanicalMaterialArchive?.family ?? ""; case .donut: return "donut" } }
    var descriptor: DryBodyReferenceDescriptor { switch self { case .ordinary(let x): return x.descriptor; case .donut(let x): return x.descriptor } }
    var selectedIdentity: String { switch self { case .ordinary(let x): return x.selectedIdentity; case .donut(let x): return x.selectedIdentity } }
    var emptyPolicy: String { switch self { case .ordinary(let x): return x.emptyPolicy; case .donut(let x): return x.emptyPolicy } }
    var onsetPolicy: String { switch self { case .ordinary(let x): return x.onsetPolicy; case .donut(let x): return x.onsetPolicy } }
    var sizeMultiplier: SelectedDryColdScalar { switch self { case .ordinary(let x): return x.sizeMultiplier; case .donut(let x): return x.sizeMultiplierScalar } }
    var neckDefault: SelectedDryColdScalar { switch self { case .ordinary(let x): return x.neckDefault; case .donut(let x): return x.neckDefaultScalar } }
    var neckOverride: SelectedDryColdScalar? { switch self { case .ordinary(let x): return x.neckOverride; case .donut(let x): return x.neckOverrideScalar } }
    var effectiveSoftness: Double { switch self { case .ordinary(let x): return x.effectiveSoftness; case .donut(let x): return x.effectiveSoftness } }
    var tied: Bool { switch self { case .ordinary(let x): return x.tied; case .donut(let x): return x.tied } }
    var autoInflateSpeciesID: String { switch self { case .ordinary(let x): return x.autoInflateSpeciesID; case .donut(let x): return x.autoInflateSpeciesID } }
    var autoInflateEnabled: Bool { switch self { case .ordinary(let x): return x.autoInflateEnabled; case .donut(let x): return x.autoInflateEnabled } }
}
#endif
