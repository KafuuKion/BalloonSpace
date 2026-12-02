import Foundation

/// Explicit per-shape opt-in. Compiling material support does not change App births.
public enum OrdinaryBirthMaterialPolicy {
    case ordinary
    case authenticatedLocalNeck(LocalNeckMaterialRecipe)
}
