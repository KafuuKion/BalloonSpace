import Foundation

extension ProbeAsset {
    func makeSharedInflationReference() throws -> ReferenceShape {
        var reference = try makeLocalInflationReference()
        reference.inflationReferenceGeometry = InflationReferenceGeometry(
            deflatedPositions: materialDeflated,
            normalPositions: materialNormal,
            maxPositions: materialMax
        )
        return reference
    }
}
