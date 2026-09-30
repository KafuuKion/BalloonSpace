import Foundation

extension ProbeAsset {
    func makeLocalInflationReference() throws -> ReferenceShape {
        let localShape = try makeLocalShapeReference()
        let areaConstraints = try materialTriangles.map { triangle in
            try TriangleAreaConstraint(
                i0: triangle[0],
                i1: triangle[1],
                i2: triangle[2],
                deflatedArea: ProbeGeometry.signedArea(materialDeflated, indices: triangle),
                normalArea: ProbeGeometry.signedArea(materialNormal, indices: triangle),
                maxArea: ProbeGeometry.signedArea(materialMax, indices: triangle)
            )
        }
        let sums = areaConstraints.reduce(into: [0.0, 0.0, 0.0]) { result, constraint in
            result[0] += constraint.deflatedArea
            result[1] += constraint.normalArea
            result[2] += constraint.maxArea
        }
        let expected = [netArea(for: .deflated), netArea(for: .normal), netArea(for: .max)]
        guard zip(sums, expected).allSatisfy({ abs($0 - $1) <= 1e-10 }) else {
            throw AssetAdapterError.invalid("\(shape): triangle area targets do not sum to the three-state net areas")
        }
        return ReferenceShape(
            restPositions: localShape.restPositions,
            rings: localShape.rings,
            distanceConstraints: localShape.distanceConstraints,
            angleConstraints: [],
            fillCurve: localShape.fillCurve,
            neck: localShape.neck,
            triangleConstraints: localShape.triangleConstraints,
            triangleAreaConstraints: areaConstraints
        )
    }
}
