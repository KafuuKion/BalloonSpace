import Testing
@testable import BalloonCore

/// Copy of BalloonCoreTests/TestRegionView.swift. Read-only stand-in for the old `SoftBalloon.regions` array, which Core now keeps private.
/// Reference-backend bodies expose their live `Region`s through `legacyRegionReferences()`;
/// owned-production bodies expose detached `regionSnapshots()` instead.
struct TestRegionView {
    let live: Region?
    let snapshot: OwnedRegionSnapshot?

    var name: String { live?.name ?? snapshot!.construction.name }
    var kind: RegionKind { live?.kind ?? snapshot!.construction.kind }
    var isThroat: Bool { kind == .throat }
    var vertexIDs: [Int] { live?.vertexIDs ?? snapshot!.construction.vertexIDs }
    var clusterIDs: [Int] { live?.clusterIDs ?? snapshot!.construction.clusterIDs }
    var area: Double { live?.area ?? snapshot!.state.area }
    var targetArea: Double? { live != nil ? live!.targetArea : snapshot!.state.targetArea }
    var standardArea: Double { live?.standardArea ?? snapshot!.construction.standardArea }
    var standardVolume: Double { live?.standardVolume ?? snapshot!.construction.standardVolume }
    var deflatedArea: Double { live?.deflatedArea ?? snapshot!.construction.deflatedArea }
    var lambdaStd: Double { live?.lambdaStd ?? snapshot!.construction.lambdaStd }
    var maxLambdaFraction: Double { live?.maxLambdaFraction ?? snapshot!.construction.maxLambdaFraction }
    var edgeIDs: [Int] { live?.edgeIDs ?? snapshot!.construction.edgeIDs }
    var perimeter0: Double { live?.perimeter0 ?? snapshot!.construction.perimeter0 }
    var branchLambda: Double? { live != nil ? live!.branchLambda : snapshot!.construction.branchLambda }
    var lambdaMean: Double { live?.lambdaMean ?? snapshot!.state.lambdaMean }
    var meanMolarMass: Double { live?.meanMolarMass ?? snapshot!.state.meanMolarMass }
    var liquidVolume: Double { live?.liquidVolume ?? snapshot!.state.liquidVolume }
    var imposedPressure: Double { live?.imposedPressure ?? snapshot!.state.imposedPressure }

    /// Owned bodies have no live region to ask, so this needs the reference backend.
    func volume(area: Double? = nil) -> Double {
        guard let live else {
            Issue.record("Region volume needs a reference-backend body")
            return .nan
        }
        return live.volume(area: area)
    }
}

extension SoftBalloon {
    var regions: [TestRegionView] {
        if let live = try? legacyRegionReferences() {
            return live.map { TestRegionView(live: $0, snapshot: nil) }
        }
        do {
            return try regionSnapshots().map { TestRegionView(live: nil, snapshot: $0) }
        } catch {
            Issue.record("regionSnapshots() failed: \(error)")
            return []
        }
    }
}
