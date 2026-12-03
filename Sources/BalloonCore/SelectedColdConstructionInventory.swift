import Foundation
/// Decoded data only; authority must be rebuilt from independently installed resources.
enum SelectedColdConstructionInventory: Equatable {
    case ordinary(SelectedDryColdInventoryArchive)
    var shapeFamily: String { switch self { case .ordinary(let x): return x.descriptor.mechanicalMaterialArchive?.family ?? "" } }
    var descriptor: DryBodyReferenceDescriptor { switch self { case .ordinary(let x): return x.descriptor } }
    var selectedIdentity: String { switch self { case .ordinary(let x): return x.selectedIdentity } }
    var emptyPolicy: String { switch self { case .ordinary(let x): return x.emptyPolicy } }
    var onsetPolicy: String { switch self { case .ordinary(let x): return x.onsetPolicy } }
    var sizeMultiplier: SelectedDryColdScalar { switch self { case .ordinary(let x): return x.sizeMultiplier } }
    var neckDefault: SelectedDryColdScalar { switch self { case .ordinary(let x): return x.neckDefault } }
    var neckOverride: SelectedDryColdScalar? { switch self { case .ordinary(let x): return x.neckOverride } }
    var effectiveSoftness: Double { switch self { case .ordinary(let x): return x.effectiveSoftness } }
    var tied: Bool { switch self { case .ordinary(let x): return x.tied } }
    var autoInflateSpeciesID: String { switch self { case .ordinary(let x): return x.autoInflateSpeciesID } }
    var autoInflateEnabled: Bool { switch self { case .ordinary(let x): return x.autoInflateEnabled } }
}
