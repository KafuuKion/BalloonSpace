import Foundation

/// Preparation is deliberately independent from live World and renderer authority.
public enum NC7DonutProductPreparationCapabilities {
    public static let profileIdentifier = "donut-gas-product-preparation-v1"
    public static let sourceIdentity = NC7DonutProductPreparationBuildIdentity.sourceIdentity
    public static let compiled = true
    public static let liveHoleOwners = compiled
    public static let coldRestoration = compiled
    public static let normalChartRendering = false
}
