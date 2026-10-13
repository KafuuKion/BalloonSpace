import Foundation

/// Explicit per-shape opt-in. Compiling material support does not change App births.
public enum OrdinaryBirthMaterialPolicy {
    case ordinary
    #if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT
    case authenticatedLocalNeck(LocalNeckMaterialRecipe)
    #endif
}
