import Foundation

private enum TestFailure: Error, CustomStringConvertible {
    case assertion(String)

    var description: String {
        switch self {
        case .assertion(let message): return message
        }
    }
}

private func expect(_ condition: @autoclosure () -> Bool, _ message: String) throws {
    if !condition() { throw TestFailure.assertion(message) }
}

private func expectNear(_ actual: Double, _ expected: Double, tolerance: Double, _ message: String) throws {
    try expect(abs(actual - expected) <= tolerance, "\(message): actual=\(actual), expected=\(expected), tolerance=\(tolerance)")
}

private func square(_ side: Double, center: Vec2 = .zero) -> [Vec2] {
    let h = side * 0.5
    return [
        Vec2(x: center.x - h, y: center.y - h),
        Vec2(x: center.x + h, y: center.y - h),
        Vec2(x: center.x + h, y: center.y + h),
        Vec2(x: center.x - h, y: center.y + h),
    ]
}

private func ringEdges(_ indices: [Int], rest: [Vec2], ea: Double, region: MaterialRegion = .membrane) -> [DistanceConstraint] {
    indices.indices.map { offset in
        let i = indices[offset]
        let j = indices[(offset + 1) % indices.count]
        return DistanceConstraint(i: i, j: j, restLength: (rest[j] - rest[i]).length, extensionalRigidityEA: ea, region: region)
    }
}

private func ringAngles(_ indices: [Int], rest: [Vec2], bending: Double, region: MaterialRegion = .membrane) -> [AngleConstraint] {
    indices.indices.map { offset in
        let previous = indices[(offset + indices.count - 1) % indices.count]
        let center = indices[offset]
        let next = indices[(offset + 1) % indices.count]
        let a = rest[previous] - rest[center]
        let b = rest[next] - rest[center]
        return AngleConstraint(previous: previous, center: center, next: next, referenceAngle: Vec2.signedAngle(from: a, to: b), dualLength: 0.5 * (a.length + b.length), bendingRigidity: bending, region: region)
    }
}

private func localAreaConstraints(
    triangles: [[Int]],
    rest: [Vec2],
    fillCurve: FillCurve
) throws -> [TriangleAreaConstraint] {
    let areas = triangles.map { Geometry.signedArea(positions: rest, indices: $0) }
    let total = areas.reduce(0.0, +)
    return try zip(triangles, areas).map { triangle, area in
        let weight = area / total
        return try TriangleAreaConstraint(
            i0: triangle[0],
            i1: triangle[1],
            i2: triangle[2],
            deflatedArea: fillCurve.deflatedArea * weight,
            normalArea: fillCurve.normalArea * weight,
            maxArea: fillCurve.maxArea * weight
        )
    }
}

private func makeSquareKernel(
    side: Double = 0.2,
    fillCurve: FillCurve? = nil,
    areaCompliance: Double = PrototypeDefaults.areaCompliance,
    fixed: Set<Int> = []
) throws -> Kernel {
    let rest = square(side)
    let indices = [0, 1, 2, 3]
    let curve = fillCurve ?? FillCurve(deflatedArea: side * side, normalArea: side * side, maxArea: side * side)
    let reference = ReferenceShape(
        restPositions: rest,
        rings: [Ring(indices: indices, role: .outer)],
        distanceConstraints: ringEdges(indices, rest: rest, ea: PrototypeDefaults.membraneEA),
        angleConstraints: ringAngles(indices, rest: rest, bending: PrototypeDefaults.membraneB),
        fillCurve: curve,
        neck: nil,
        triangleAreaConstraints: try localAreaConstraints(triangles: [[0, 1, 2], [0, 2, 3]], rest: rest, fillCurve: curve)
    )
    let inverseMasses = rest.indices.map { fixed.contains($0) ? 0.0 : 1.0 }
    return try Kernel(
        state: ParticleState(positions: rest, velocities: Array(repeating: .zero, count: rest.count), inverseMasses: inverseMasses),
        reference: reference,
        parameters: KernelParameters(areaCompliance: areaCompliance)
    )
}

private func makeSingleEdgeKernel(currentLength: Double, region: MaterialRegion) throws -> Kernel {
    let rest = [Vec2.zero, Vec2(x: 0.02, y: 0.0)]
    let ea: Double
    switch region {
    case .membrane: ea = PrototypeDefaults.membraneEA
    case .neck: ea = PrototypeDefaults.neckEA
    case .knot: ea = PrototypeDefaults.knotEA
    }
    let reference = ReferenceShape(
        restPositions: rest,
        rings: [],
        distanceConstraints: [DistanceConstraint(i: 0, j: 1, restLength: 0.02, extensionalRigidityEA: ea, region: region)],
        angleConstraints: [],
        fillCurve: FillCurve(deflatedArea: 0.0, normalArea: 0.0, maxArea: 0.0),
        neck: nil
    )
    return try Kernel(
        state: ParticleState(positions: [.zero, Vec2(x: currentLength, y: 0.0)], velocities: [.zero, .zero], inverseMasses: [0.0, 1.0]),
        reference: reference,
        parameters: KernelParameters(dampingRate: 0.0)
    )
}

private func testNetAreaSubtractsHoleIndependentOfWinding() throws {
    let outer = square(0.4)
    let holeCCW = square(0.2)
    let positions = outer + holeCCW
    let rings = [Ring(indices: [0, 1, 2, 3], role: .outer), Ring(indices: [4, 5, 6, 7], role: .hole)]
    try expectNear(Geometry.netArea(positions: positions, rings: rings), 0.12, tolerance: 1e-12, "outer minus hole area")

    let reversedHole = outer + holeCCW.reversed()
    try expectNear(Geometry.netArea(positions: reversedHole, rings: rings), 0.12, tolerance: 1e-12, "hole winding must not change measured area")
}

private func testBoundaryCCDMovingEdgesAnalyticTimeAndPair() throws {
    let positions = [
        Vec2(x: -1.0, y: 0.0), Vec2(x: 1.0, y: 0.0), Vec2(x: 0.0, y: -10.0),
        Vec2(x: -1.0, y: 2.0), Vec2(x: 1.0, y: 2.0), Vec2(x: 0.0, y: 12.0),
    ]
    let displacements = [
        Vec2(x: 0.0, y: 2.5), Vec2(x: 0.0, y: 2.5), Vec2(x: 0.0, y: 2.5),
        Vec2(x: 0.0, y: -2.5), Vec2(x: 0.0, y: -2.5), Vec2(x: 0.0, y: -2.5),
    ]
    let contact = BoundaryCCD.earliestContact(
        positions: positions,
        displacements: displacements,
        rings: [Ring(indices: [0, 1, 2], role: .outer), Ring(indices: [3, 4, 5], role: .hole)]
    )
    try expect(contact != nil, "moving outer and hole edges must report their first contact")
    try expectNear(contact!.fraction, 0.4, tolerance: 1e-12, "moving outer and hole edges must report analytic first-contact time")
    try expect(contact!.first == BoundaryEdgeID(ring: 0, edge: 0) && contact!.second == BoundaryEdgeID(ring: 1, edge: 0), "boundary CCD must identify the contacting rings and edge offsets")
}

private func testBoundaryCCDDetectsMidstepCrossingWithSeparatedEndpoints() throws {
    let fraction = BoundaryCCD.firstContactFraction(
        firstStart0: Vec2(x: -0.5, y: 0.0),
        firstStart1: Vec2(x: 0.5, y: 0.0),
        firstDisplacement0: .zero,
        firstDisplacement1: .zero,
        secondStart0: Vec2(x: -1.0, y: -0.25),
        secondStart1: Vec2(x: -1.0, y: 0.25),
        secondDisplacement0: Vec2(x: 2.0, y: 0.0),
        secondDisplacement1: Vec2(x: 2.0, y: 0.0)
    )
    try expectNear(fraction ?? .infinity, 0.25, tolerance: 1e-12, "CCD must find a crossing that is absent at both endpoints of the step")
}

private func testBoundaryCCDDetectsCollinearSlideIn() throws {
    let fraction = BoundaryCCD.firstContactFraction(
        firstStart0: Vec2(x: 0.0, y: 0.0),
        firstStart1: Vec2(x: 1.0, y: 0.0),
        firstDisplacement0: .zero,
        firstDisplacement1: .zero,
        secondStart0: Vec2(x: 2.0, y: 0.0),
        secondStart1: Vec2(x: 3.0, y: 0.0),
        secondDisplacement0: Vec2(x: -1.5, y: 0.0),
        secondDisplacement1: Vec2(x: -1.5, y: 0.0)
    )
    try expectNear(fraction ?? .infinity, 2.0 / 3.0, tolerance: 1e-12, "CCD must report the first overlap of collinear sliding edges")
    let initiallyOverlapping = BoundaryCCD.firstContactFraction(
        firstStart0: Vec2(x: 0.0, y: 0.0),
        firstStart1: Vec2(x: 1.0, y: 0.0),
        firstDisplacement0: .zero,
        firstDisplacement1: .zero,
        secondStart0: Vec2(x: 0.5, y: 0.0),
        secondStart1: Vec2(x: 1.5, y: 0.0),
        secondDisplacement0: .zero,
        secondDisplacement1: .zero
    )
    try expectNear(initiallyOverlapping ?? .infinity, 0.0, tolerance: 0.0, "initial overlap must report fraction zero")
}

private func testBoundaryCCDIgnoresSeparatedParallelMotion() throws {
    let fraction = BoundaryCCD.firstContactFraction(
        firstStart0: Vec2(x: 0.0, y: 0.0),
        firstStart1: Vec2(x: 1.0, y: 0.0),
        firstDisplacement0: Vec2(x: 0.2, y: 0.0),
        firstDisplacement1: Vec2(x: 0.2, y: 0.0),
        secondStart0: Vec2(x: 0.0, y: 1.0),
        secondStart1: Vec2(x: 1.0, y: 1.0),
        secondDisplacement0: Vec2(x: -0.2, y: 0.0),
        secondDisplacement1: Vec2(x: -0.2, y: 0.0)
    )
    try expect(fraction == nil, "separated parallel edges must not report contact")
}

private func testBoundaryCCDExcludesTopologicallyAdjacentEdges() throws {
    let positions = [Vec2(x: 0.0, y: 0.0), Vec2(x: 1.0, y: 0.0), Vec2(x: 0.0, y: 1.0)]
    let contact = BoundaryCCD.earliestContact(
        positions: positions,
        displacements: Array(repeating: .zero, count: 3),
        rings: [Ring(indices: [0, 1, 2], role: .outer)]
    )
    try expect(contact == nil, "ring edges sharing a topological vertex must be excluded")
}

private func testStaticSegmentIntersectionUsesDimensionedTolerance() throws {
    let a = Vec2(x: 0.1821611192747122, y: -0.34423940686659527)
    let b = Vec2(x: 0.19833084778725918, y: -0.35023800418933004)
    let c = Vec2(x: 0.19788438372875716, y: -0.3509072223942373)
    let d = Vec2(x: 0.18368237506298157, y: -0.3448037579525195)
    try expect(!Geometry.segmentsIntersect(a, b, c, d), "treble release f51 positive 1.70843e-10m gap must not be reported as a crossing")

    let crossingA = Vec2(x: 0.0, y: 0.0)
    let crossingB = Vec2(x: 0.02, y: 0.0)
    let crossingC = Vec2(x: 0.01, y: -1e-6)
    let crossingD = Vec2(x: 0.01, y: 1e-6)
    try expect(Geometry.segmentsIntersect(crossingA, crossingB, crossingC, crossingD), "a strict proper crossing must remain detected")
}

private func testSelfContactBarrierDerivativesAndBalance() throws {
    let vertex = Vec2(x: 0.005, y: 5e-6)
    let edge0 = Vec2(x: -0.01, y: 0.0)
    let edge1 = Vec2(x: 0.03, y: 0.0)
    guard let distance = SelfContactBarrier.pointEdgeDistance(vertex: vertex, edge0: edge0, edge1: edge1) else {
        throw TestFailure.assertion("point-edge fixture must have a defined distance")
    }
    let kappa = 7.0
    let barrier = SelfContactBarrier.evaluate(distance: distance.distance, stiffnessKappa: kappa)
    let epsilon = 1e-9
    let plus = SelfContactBarrier.evaluate(distance: distance.distance + epsilon, stiffnessKappa: kappa)
    let minus = SelfContactBarrier.evaluate(distance: distance.distance - epsilon, stiffnessKappa: kappa)
    try expectNear((plus.energy - minus.energy) / (2.0 * epsilon), barrier.firstDerivative, tolerance: 2e-8, "barrier first derivative must match finite difference")
    try expectNear((plus.firstDerivative - minus.firstDerivative) / (2.0 * epsilon), barrier.secondDerivative, tolerance: 2e-5, "barrier second derivative must match finite difference")

    func pointEdgeDistance(_ p: Vec2, _ a: Vec2, _ b: Vec2) -> Double {
        SelfContactBarrier.pointEdgeDistance(vertex: p, edge0: a, edge1: b)!.distance
    }
    let coordinateEpsilon = 1e-8
    let finiteDifferenceGradients = [
        Vec2(
            x: (pointEdgeDistance(vertex + Vec2(x: coordinateEpsilon, y: 0.0), edge0, edge1) - pointEdgeDistance(vertex - Vec2(x: coordinateEpsilon, y: 0.0), edge0, edge1)) / (2.0 * coordinateEpsilon),
            y: (pointEdgeDistance(vertex + Vec2(x: 0.0, y: coordinateEpsilon), edge0, edge1) - pointEdgeDistance(vertex - Vec2(x: 0.0, y: coordinateEpsilon), edge0, edge1)) / (2.0 * coordinateEpsilon)
        ),
        Vec2(
            x: (pointEdgeDistance(vertex, edge0 + Vec2(x: coordinateEpsilon, y: 0.0), edge1) - pointEdgeDistance(vertex, edge0 - Vec2(x: coordinateEpsilon, y: 0.0), edge1)) / (2.0 * coordinateEpsilon),
            y: (pointEdgeDistance(vertex, edge0 + Vec2(x: 0.0, y: coordinateEpsilon), edge1) - pointEdgeDistance(vertex, edge0 - Vec2(x: 0.0, y: coordinateEpsilon), edge1)) / (2.0 * coordinateEpsilon)
        ),
        Vec2(
            x: (pointEdgeDistance(vertex, edge0, edge1 + Vec2(x: coordinateEpsilon, y: 0.0)) - pointEdgeDistance(vertex, edge0, edge1 - Vec2(x: coordinateEpsilon, y: 0.0))) / (2.0 * coordinateEpsilon),
            y: (pointEdgeDistance(vertex, edge0, edge1 + Vec2(x: 0.0, y: coordinateEpsilon)) - pointEdgeDistance(vertex, edge0, edge1 - Vec2(x: 0.0, y: coordinateEpsilon))) / (2.0 * coordinateEpsilon)
        ),
    ]
    let analyticGradients = [distance.vertexGradient, distance.edge0Gradient, distance.edge1Gradient]
    for index in analyticGradients.indices {
        try expectNear(analyticGradients[index].x, finiteDifferenceGradients[index].x, tolerance: 2e-8, "point-edge distance x gradient")
        try expectNear(analyticGradients[index].y, finiteDifferenceGradients[index].y, tolerance: 2e-8, "point-edge distance y gradient")
    }
    let netGradient = analyticGradients.reduce(.zero, +)
    let netMoment = Vec2.cross(vertex, analyticGradients[0]) + Vec2.cross(edge0, analyticGradients[1]) + Vec2.cross(edge1, analyticGradients[2])
    try expectNear(netGradient.length, 0.0, tolerance: 1e-14, "one contact term must have zero net internal force")
    try expectNear(netMoment, 0.0, tolerance: 1e-14, "one contact term must have zero net internal moment")
}

private func testSelfContactNearZeroInteriorDistanceGradientPrecision() throws {
    let edge0 = Vec2(x: 0.2314223801620541, y: -0.3187986373289129)
    let edge1 = Vec2(x: 0.2352671235501231, y: -0.29876204542880136)
    let vertex = Vec2(x: 0.2325623223148932, y: -0.31285791435265514)
    let edge0Direction = Vec2(x: 0.004410505972563192, y: -0.001258392766715028)
    let edge1Direction = Vec2(x: 0.0035718088665421675, y: -0.0007771432126897008)
    let vertexDirection = Vec2(x: 0.002654733447661842, y: -0.008969852558358662)
    guard let evaluation = SelfContactBarrier.pointEdgeDistance(vertex: vertex, edge0: edge0, edge1: edge1) else {
        throw TestFailure.assertion("near-zero interior point-edge fixture must have a defined distance")
    }
    let edge = edge1 - edge0
    let unitEdge = edge / edge.length
    let directionalDerivative = Vec2.dot(evaluation.vertexGradient, vertexDirection)
        + Vec2.dot(evaluation.edge0Gradient, edge0Direction)
        + Vec2.dot(evaluation.edge1Gradient, edge1Direction)
    try expect(evaluation.edgeParameter > 0.0 && evaluation.edgeParameter < 1.0, "near-zero point-edge fixture must use the interior projection")
    try expectNear(Vec2.dot(evaluation.normal, unitEdge), 0.0, tolerance: 1e-14, "interior point-edge normal must remain perpendicular at near-zero gap")
    try expectNear(evaluation.normal.length, 1.0, tolerance: 1e-14, "interior point-edge normal must remain unit length at near-zero gap")
    try expectNear(evaluation.distance, 1.5824577697488414e-11, tolerance: 1e-18, "interior cross distance must match the independent high-precision fixture")
    try expectNear(directionalDerivative, -2.4354827185089086e-9, tolerance: 1e-15, "interior point-edge gradient must match the independent high-precision directional derivative")

    let endpointVertex = edge0 - edge * 0.25 + Vec2(x: 2e-7, y: -3e-7)
    let endpointDelta = endpointVertex - edge0
    guard let endpointEvaluation = SelfContactBarrier.pointEdgeDistance(vertex: endpointVertex, edge0: edge0, edge1: edge1) else {
        throw TestFailure.assertion("endpoint point-edge fixture must have a defined distance")
    }
    try expectNear(endpointEvaluation.edgeParameter, 0.0, tolerance: 0.0, "outside projection must clamp to edge0")
    try expectNear(endpointEvaluation.distance, endpointDelta.length, tolerance: 1e-16, "endpoint distance must use the direct point-point difference")
    try expectNear((endpointEvaluation.normal - endpointDelta / endpointDelta.length).length, 0.0, tolerance: 1e-14, "endpoint normal must use the direct point-point difference")
}

private struct ContactCurvatureFixtures: Decodable {
    struct Case: Decodable {
        let name: String
        let edge0: [Double]
        let edge1: [Double]
        let vertex: [Double]
        let edge0Direction: [Double]
        let edge1Direction: [Double]
        let vertexDirection: [Double]
    }
    let cases: [Case]
}

private func testContactGeometricCurvatureMatchesIndependentCrossDerivative() throws {
    let source = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appendingPathComponent("kernel/contact-distance-precision/fixtures.json")
    let fixtures = try JSONDecoder().decode(ContactCurvatureFixtures.self, from: Data(contentsOf: source))
    try expect(fixtures.cases.count == 3, "curvature regression must use all three saved real directions")
    // Independent frozen values: kernel/contact-geometric-curvature-freeze/formula-candidate-results.json.
    let expectedEigenvalues = [1.829291197141359e12, 9.644891985264421e10, 9.419495732093167e10]
    let expectedIncrements = [4.490700142721345e7, 2.364568878790152e6, 2.309939719653678e6]
    let stiffness = SelfContactBarrier.areaWeightedStiffness(
        shearModulusMu2D: 73.94816028131501, normalAreaShare: 0.0002311313909900206
    )
    func vec(_ components: [Double]) -> Vec2 { Vec2(x: components[0], y: components[1]) }
    for (caseIndex, fixture) in fixtures.cases.enumerated() {
        let edge0 = vec(fixture.edge0)
        let edge1 = vec(fixture.edge1)
        let vertex = vec(fixture.vertex)
        let da = vec(fixture.edge0Direction)
        let db = vec(fixture.edge1Direction)
        let dv = vec(fixture.vertexDirection)
        let edge = edge1 - edge0
        let relative = vertex - edge0
        let edgeMotion = db - da
        let relativeMotion = dv - da
        let length = edge.length
        let c0 = Vec2.cross(edge, relative)
        let c1 = Vec2.cross(edgeMotion, relative) + Vec2.cross(edge, relativeMotion)
        let c2 = Vec2.cross(edgeMotion, relativeMotion)
        let edgeDotMotion = Vec2.dot(edge, edgeMotion)
        let sign = c0 >= 0.0 ? 1.0 : -1.0
        let crossSecond = sign * (
            2.0 * c2 / length
            - 2.0 * c1 * edgeDotMotion / pow(length, 3.0)
            - c0 * edgeMotion.lengthSquared / pow(length, 3.0)
            + 3.0 * c0 * edgeDotMotion * edgeDotMotion / pow(length, 5.0)
        )
        guard let distance = SelfContactBarrier.pointEdgeDistance(vertex: vertex, edge0: edge0, edge1: edge1) else {
            throw TestFailure.assertion("saved contact distance must exist: \(fixture.name)")
        }
        try expect(distance.edgeParameter > 0.0 && distance.edgeParameter < 1.0, "saved contact must project into the edge: \(fixture.name)")
        let barrier = SelfContactBarrier.evaluate(distance: distance.distance, stiffnessKappa: stiffness)
        guard let row = ContactGeometricCurvature.positiveRow(
            edge0: edge0, edge1: edge1, distance: distance,
            firstDerivative: barrier.firstDerivative, free: [true, true, true]
        ) else { throw TestFailure.assertion("interior contact must add positive curvature: \(fixture.name)") }
        let tangent = edge / length
        let a = Vec2.dot(tangent, dv - da * (1.0 - distance.edgeParameter) - db * distance.edgeParameter)
        let b = Vec2.dot(distance.normal, db - da)
        let abSecond = -2.0 * a * b / length - distance.distance * b * b / (length * length)
        try expectNear(abSecond, crossSecond, tolerance: 1e-15, "A/B distance second derivative must match independent cross formula: \(fixture.name)")
        let qDirection = Vec2.dot(row.jacobian[0], dv) + Vec2.dot(row.jacobian[1], da) + Vec2.dot(row.jacobian[2], db)
        try expect(row.secondDerivative > 0.0 && row.secondDerivative * qDirection * qDirection > 0.0,
                   "saved direction must receive positive curvature: \(fixture.name)")
        try expectNear(row.secondDerivative, expectedEigenvalues[caseIndex], tolerance: 1e-9 * expectedEigenvalues[caseIndex],
                       "positive eigenvalue must match frozen independent result: \(fixture.name)")
        try expectNear(row.secondDerivative * qDirection * qDirection, expectedIncrements[caseIndex],
                       tolerance: 1e-9 * expectedIncrements[caseIndex],
                       "directional PSD increment must match frozen independent result: \(fixture.name)")
    }
}

private func testContactGeometricCurvatureRespectsFreeDOFAndEndpoints() throws {
    let edge0 = Vec2(x: -1e-4, y: 0.0)
    let edge1 = Vec2(x: 1e-4, y: 0.0)
    let vertex = Vec2(x: 0.0, y: 0.5 * SelfContactBarrier.activationDistance)
    let distance = SelfContactBarrier.pointEdgeDistance(vertex: vertex, edge0: edge0, edge1: edge1)!
    let first = SelfContactBarrier.evaluate(distance: distance.distance, stiffnessKappa: 1.0).firstDerivative
    try expect(ContactGeometricCurvature.positiveRow(
        edge0: edge0, edge1: edge1, distance: distance, firstDerivative: first, free: [true, false, false]
    ) == nil, "two fixed edge particles must leave no positive geometric curvature")
    let partial = ContactGeometricCurvature.positiveRow(
        edge0: edge0, edge1: edge1, distance: distance, firstDerivative: first, free: [true, true, false]
    )
    try expect(partial != nil && partial!.jacobian[2] == .zero, "fixed DOF must be removed before positive eigenspace projection")
    let q = partial!.jacobian
    let qNormSquared = q.reduce(0.0) { $0 + $1.lengthSquared }
    try expectNear(qNormSquared, 1.0, tolerance: 1e-14, "free-DOF positive eigenvector must be normalized")
    let tangent = (edge1 - edge0) / (edge1 - edge0).length
    let a = Vec2.dot(tangent, q[0] - q[1] * (1.0 - distance.edgeParameter))
    let b = Vec2.dot(distance.normal, -q[1])
    let length = (edge1 - edge0).length
    let qDistanceSecond = -2.0 * a * b / length - distance.distance * b * b / (length * length)
    try expectNear(first * qDistanceSecond, partial!.secondDerivative,
                   tolerance: 1e-12 * partial!.secondDerivative,
                   "free-DOF row must be the positive eigenvector of the true distance Hessian")
    let endpointVertex = Vec2(x: 1.05e-4, y: 2e-6)
    let endpoint = SelfContactBarrier.pointEdgeDistance(vertex: endpointVertex, edge0: edge0, edge1: edge1)!
    let endpointFirst = SelfContactBarrier.evaluate(distance: endpoint.distance, stiffnessKappa: 1.0).firstDerivative
    try expect(ContactGeometricCurvature.positiveRow(
        edge0: edge0, edge1: edge1, distance: endpoint, firstDerivative: endpointFirst, free: [true, true, true]
    ) == nil, "endpoint contact must not add a positive geometric row")
}

private func testAreaWeightedSelfContactBarrierScaleAndBalance() throws {
    let vertex = Vec2(x: 0.005, y: 0.6 * SelfContactBarrier.activationDistance)
    let edge0 = Vec2(x: -0.01, y: 0.0)
    let edge1 = Vec2(x: 0.03, y: 0.0)
    let shearModulus = 12.0
    let normalAreaShare = 3e-4
    let stiffness = SelfContactBarrier.areaWeightedStiffness(
        shearModulusMu2D: shearModulus,
        normalAreaShare: normalAreaShare
    )
    let expectedStiffness = shearModulus * normalAreaShare / pow(SelfContactBarrier.activationDistance, 2.0)
    try expectNear(stiffness, expectedStiffness, tolerance: 1e-8, "area-weighted barrier stiffness must use fixed normal area over dHat squared")

    guard let distance = SelfContactBarrier.pointEdgeDistance(vertex: vertex, edge0: edge0, edge1: edge1) else {
        throw TestFailure.assertion("area-weighted point-edge fixture must have a defined distance")
    }
    let weighted = SelfContactBarrier.evaluate(distance: distance.distance, stiffnessKappa: stiffness)
    let legacy = SelfContactBarrier.evaluate(distance: distance.distance, stiffnessKappa: shearModulus)
    let scale = normalAreaShare / pow(SelfContactBarrier.activationDistance, 2.0)
    try expectNear(weighted.energy / legacy.energy, scale, tolerance: 1e-8 * scale, "area-weighted exact energy must use the material area scale")
    try expectNear(weighted.firstDerivative / legacy.firstDerivative, scale, tolerance: 1e-8 * scale, "area-weighted exact gradient must use the material area scale")
    try expectNear(weighted.secondDerivative / legacy.secondDerivative, scale, tolerance: 1e-8 * scale, "area-weighted PSD coefficient must use the material area scale")

    let epsilon = 1e-10
    let plus = SelfContactBarrier.evaluate(distance: distance.distance + epsilon, stiffnessKappa: stiffness)
    let minus = SelfContactBarrier.evaluate(distance: distance.distance - epsilon, stiffnessKappa: stiffness)
    let finiteDifference = (plus.energy - minus.energy) / (2.0 * epsilon)
    try expectNear(finiteDifference, weighted.firstDerivative, tolerance: 1e-6 * abs(weighted.firstDerivative), "area-weighted exact energy and gradient must match")

    let gradients = [distance.vertexGradient, distance.edge0Gradient, distance.edge1Gradient].map { $0 * weighted.firstDerivative }
    let netGradient = gradients.reduce(Vec2.zero, +)
    let netMoment = Vec2.cross(vertex, gradients[0]) + Vec2.cross(edge0, gradients[1]) + Vec2.cross(edge1, gradients[2])
    try expectNear(netGradient.length, 0.0, tolerance: 1e-10, "area-weighted contact must have zero net internal force")
    try expectNear(netMoment, 0.0, tolerance: 1e-10, "area-weighted contact must have zero net internal moment")
}

private func makeSelfContactNotchKernel(vertexHeight: Double, vertexVelocity: Double) throws -> Kernel {
    let boundary = [
        Vec2(x: -1.0, y: 0.0), Vec2(x: 1.0, y: 0.0), Vec2(x: 1.0, y: 1.0),
        Vec2(x: 0.0, y: vertexHeight), Vec2(x: -1.0, y: 1.0),
    ]
    let fixedShape = [Vec2(x: 2.0, y: 2.0), Vec2(x: 3.0, y: 2.0), Vec2(x: 2.0, y: 3.0)]
    let positions = boundary + fixedShape
    let shape = try TriangleShapeConstraint(i0: 5, i1: 6, i2: 7, referencePositions: positions, shearModulusMu2D: 1.0)
    let reference = ReferenceShape(
        restPositions: positions,
        rings: [Ring(indices: [0, 1, 2, 3, 4], role: .outer)],
        distanceConstraints: [],
        angleConstraints: [],
        fillCurve: FillCurve(deflatedArea: 0.0, normalArea: 0.0, maxArea: 0.0),
        neck: nil,
        triangleConstraints: [shape]
    )
    var velocities = Array(repeating: Vec2.zero, count: positions.count)
    velocities[3] = Vec2(x: 0.0, y: vertexVelocity)
    var inverseMasses = Array(repeating: 0.0, count: positions.count)
    inverseMasses[3] = 1.0
    return try Kernel(
        state: ParticleState(positions: positions, velocities: velocities, inverseMasses: inverseMasses),
        reference: reference,
        parameters: KernelParameters(dampingRate: 0.0)
    )
}

private func makeAreaWeightedSelfContactNotchKernel(vertexHeight: Double) throws -> Kernel {
    let boundary = [
        Vec2(x: -1.0, y: 0.0), Vec2(x: 1.0, y: 0.0), Vec2(x: 1.0, y: 1.0),
        Vec2(x: 0.0, y: vertexHeight), Vec2(x: -1.0, y: 1.0),
    ]
    let positions = boundary + [Vec2(x: 0.0, y: 0.5)]
    let shapes = try boundary.indices.map { index in
        try TriangleShapeConstraint(i0: index, i1: (index + 1) % boundary.count, i2: 5, referencePositions: positions, shearModulusMu2D: 1.0)
    }
    let reference = ReferenceShape(
        restPositions: positions,
        rings: [Ring(indices: [0, 1, 2, 3, 4], role: .outer)],
        distanceConstraints: [],
        angleConstraints: [],
        fillCurve: FillCurve(deflatedArea: 0.0, normalArea: 0.0, maxArea: 0.0),
        neck: nil,
        triangleConstraints: shapes
    )
    var inverseMasses = Array(repeating: 0.0, count: positions.count)
    inverseMasses[3] = 1.0
    return try Kernel(
        state: ParticleState(positions: positions, velocities: Array(repeating: .zero, count: positions.count), inverseMasses: inverseMasses),
        reference: reference,
        parameters: KernelParameters(dampingRate: 0.0)
    )
}

private func testGlobalAreaWeightedSelfContactUsesScaledEnergyGradient() throws {
    let initialHeight = 0.5 * SelfContactBarrier.activationDistance
    var kernel = try makeAreaWeightedSelfContactNotchKernel(vertexHeight: initialHeight)
    let result = try kernel.stepGlobalMaterialExperiment(
        dt: 0.1,
        substeps: 1,
        gravity: .zero,
        selfContact: .areaWeightedBarrier,
        shapeEnergy: .compressionResistant
    )
    try expect(result.failure == nil, "area-weighted contact fixture must remain valid")
    try expect(kernel.state.positions[3].y - initialHeight > 0.25 * SelfContactBarrier.activationDistance, "area-weighted exact energy gradient must produce a material-scale outward response")
}

private func testGlobalSelfContactGradientMovesNearVertexOutward() throws {
    let initialHeight = 0.5 * SelfContactBarrier.activationDistance
    var kernel = try makeSelfContactNotchKernel(vertexHeight: initialHeight, vertexVelocity: 0.0)
    let result = try kernel.stepGlobalMaterialExperiment(dt: 0.1, substeps: 1, gravity: .zero, selfContact: .barrier)
    try expect(result.failure == nil, "contact-gradient fixture must remain valid")
    try expect(kernel.state.positions[3].y > initialHeight, "contact gradient must move a near vertex away from the edge")
}

private func testGlobalSelfContactActiveSetCanExit() throws {
    var kernel = try makeSelfContactNotchKernel(vertexHeight: 0.5 * SelfContactBarrier.activationDistance, vertexVelocity: 1e-3)
    let result = try kernel.stepGlobalMaterialExperiment(dt: 0.1, substeps: 1, gravity: .zero, selfContact: .barrier)
    try expect(result.failure == nil, "contact active-set exit fixture must remain valid")
    try expect(kernel.state.positions[3].y > SelfContactBarrier.activationDistance, "outward motion must leave the active contact set")
}

private func testGlobalSelfContactCCDStopsMidstepCrossing() throws {
    var kernel = try makeSelfContactNotchKernel(vertexHeight: 2.0 * SelfContactBarrier.activationDistance, vertexVelocity: -4e-4)
    let result = try kernel.stepGlobalMaterialExperiment(dt: 0.1, substeps: 1, gravity: .zero, selfContact: .barrier)
    try expect(result.failure == nil, "contact CCD fixture must not create an invalid ring crossing")
    try expect(kernel.state.positions[3].y > 0.0, "contact CCD must keep the moving notch vertex on its initial side")
}

private func testComplianceUsesDiscreteLengthNormalization() throws {
    let edge = DistanceConstraint(i: 0, j: 1, restLength: 0.01, extensionalRigidityEA: 20.0)
    let angle = AngleConstraint(previous: 0, center: 1, next: 2, referenceAngle: 1.0, dualLength: 0.012, bendingRigidity: 2e-4)
    try expectNear(edge.compliance, 0.01 / 20.0, tolerance: 1e-15, "edge compliance l0/EA")
    try expectNear(angle.compliance, 0.012 / 2e-4, tolerance: 1e-12, "angle compliance lDual/B")
}

private func testFillChangesOnlyAreaGoal() throws {
    var kernel = try makeSquareKernel(fillCurve: FillCurve(deflatedArea: 0.02, normalArea: 0.04, maxArea: 0.07))
    let restBefore = kernel.reference.restPositions
    kernel.setFill(0.75)
    try expectNear(kernel.areaGoal, 0.055, tolerance: 1e-12, "piecewise fill area")
    try expect(kernel.reference.restPositions == restBefore, "fill must not rewrite reference vertices")
}

private func testAreaPressureAndSolverMultiplierHaveSameSign() throws {
    var kernel = try makeSquareKernel(
        side: 0.2,
        fillCurve: FillCurve(deflatedArea: 0.04, normalArea: 0.05, maxArea: 0.06),
        areaCompliance: 5e-5
    )
    kernel.setFill(1.0)
    let before = kernel.currentDiagnostics()
    try expectNear(before.constitutivePressure2D, 400.0, tolerance: 1e-9, "constitutive pressure")
    let result = kernel.step(dt: 1.0 / 120.0, substeps: 2, iterations: 8, gravity: .zero, ground: nil)
    try expect(result.failure == nil, "area expansion must remain geometrically valid")
    try expect(result.diagnostics.actualNetArea > before.actualNetArea, "positive pressure must expand area")
    try expect(result.diagnostics.solverAreaPressure > 0.0, "inflation XPBD multiplier must report positive pressure")
}

private func testStaticReferenceAreaGoalStillFollowsFill() throws {
    var kernel = try makeSquareKernel(
        side: 0.2,
        fillCurve: FillCurve(deflatedArea: 0.02, normalArea: 0.04, maxArea: 0.06),
        areaCompliance: 1e-5
    )
    let before = kernel.state.positions
    kernel.setFill(1.0)
    let result = kernel.step(dt: 1.0 / 120.0, substeps: 1, iterations: 1, gravity: .zero, ground: nil)
    try expect(result.failure == nil, "static-reference nonnormal fill solve must remain valid")
    try expect(result.diagnostics.triangleAreaConstraintMultipliers.contains(where: { $0 > 0.0 }), "static-reference area rows must activate at max fill")
    try expect(zip(kernel.state.positions, before).contains(where: { ($0 - $1).length > 0.0 }), "static-reference max fill must move particles toward its area goal")
}

private func testAreaGradientMovesHoleInward() throws {
    let outer = square(0.4)
    let hole = square(0.2)
    let rest = outer + hole
    let outerIndices = [0, 1, 2, 3]
    let holeIndices = [4, 5, 6, 7]
    let curve = FillCurve(deflatedArea: 0.12, normalArea: 0.13, maxArea: 0.14)
    let materialTriangles = [[0, 1, 5], [0, 5, 4], [1, 2, 6], [1, 6, 5], [2, 3, 7], [2, 7, 6], [3, 0, 4], [3, 4, 7]]
    let reference = ReferenceShape(
        restPositions: rest,
        rings: [Ring(indices: outerIndices, role: .outer), Ring(indices: holeIndices, role: .hole)],
        distanceConstraints: ringEdges(outerIndices, rest: rest, ea: PrototypeDefaults.membraneEA) + ringEdges(holeIndices, rest: rest, ea: PrototypeDefaults.membraneEA),
        angleConstraints: [],
        fillCurve: curve,
        neck: nil,
        triangleAreaConstraints: try localAreaConstraints(triangles: materialTriangles, rest: rest, fillCurve: curve)
    )
    var kernel = try Kernel(state: ParticleState(positions: rest, velocities: Array(repeating: .zero, count: rest.count), inverseMasses: Array(repeating: 1.0, count: rest.count)), reference: reference)
    let holeBefore = abs(Geometry.signedArea(positions: kernel.state.positions, indices: holeIndices))
    kernel.setFill(1.0)
    let result = kernel.step(dt: 1.0 / 120.0, substeps: 2, iterations: 8, gravity: .zero, ground: nil)
    let holeAfter = abs(Geometry.signedArea(positions: kernel.state.positions, indices: holeIndices))
    try expect(result.failure == nil, "outer plus hole solve must remain valid")
    try expect(holeAfter < holeBefore, "positive net-area pressure must push the hole boundary inward")
}

private func testSignedAngleConstraintReducesError() throws {
    let rest = [Vec2(x: -0.1, y: 0.0), .zero, Vec2(x: 0.0, y: 0.1)]
    let referenceAngle = Vec2.signedAngle(from: rest[0] - rest[1], to: rest[2] - rest[1])
    let reference = ReferenceShape(
        restPositions: rest,
        rings: [],
        distanceConstraints: [],
        angleConstraints: [AngleConstraint(previous: 0, center: 1, next: 2, referenceAngle: referenceAngle, dualLength: 0.1, bendingRigidity: PrototypeDefaults.membraneB)],
        fillCurve: FillCurve(deflatedArea: 0.0, normalArea: 0.0, maxArea: 0.0),
        neck: nil
    )
    let displaced = [rest[0], rest[1], Vec2(x: 0.06, y: 0.08)]
    var kernel = try Kernel(state: ParticleState(positions: displaced, velocities: [.zero, .zero, .zero], inverseMasses: [1.0, 0.0, 1.0]), reference: reference)
    let before = abs(Vec2.signedAngle(from: displaced[0] - displaced[1], to: displaced[2] - displaced[1]) - referenceAngle)
    let result = kernel.step(dt: 1.0 / 120.0, substeps: 2, iterations: 8, gravity: .zero, ground: nil)
    let afterPositions = kernel.state.positions
    let after = abs(Vec2.signedAngle(from: afterPositions[0] - afterPositions[1], to: afterPositions[2] - afterPositions[1]) - referenceAngle)
    try expect(result.failure == nil, "angle-only body must solve")
    try expect(after < before, "signed angle projection must reduce angular error")
}

private func testRegularPolygonStaticPressureOracle() throws {
    let count = 12
    let restRadius = 0.1
    let boundary = (0..<count).map { index -> Vec2 in
        let angle = 2.0 * Double.pi * Double(index) / Double(count)
        return Vec2(x: restRadius * cos(angle), y: restRadius * sin(angle))
    }
    let rest = boundary + [.zero]
    let indices = Array(0..<count)
    let restArea = abs(Geometry.signedArea(positions: rest, indices: indices))
    let goalArea = restArea * 1.15
    let curve = FillCurve(deflatedArea: goalArea, normalArea: goalArea, maxArea: goalArea)
    let materialTriangles = (0..<count).map { [count, $0, ($0 + 1) % count] }
    let reference = ReferenceShape(
        restPositions: rest,
        rings: [Ring(indices: indices, role: .outer)],
        distanceConstraints: ringEdges(indices, rest: rest, ea: PrototypeDefaults.membraneEA),
        angleConstraints: [],
        fillCurve: curve,
        neck: nil,
        triangleAreaConstraints: try localAreaConstraints(triangles: materialTriangles, rest: rest, fillCurve: curve)
    )
    var kernel = try Kernel(
        state: ParticleState(positions: rest, velocities: Array(repeating: .zero, count: rest.count), inverseMasses: Array(repeating: 1.0, count: rest.count)),
        reference: reference
    )
    var result = kernel.step(dt: 1.0 / 120.0, substeps: 2, iterations: 8, gravity: .zero, ground: nil)
    for _ in 1..<600 {
        result = kernel.step(dt: 1.0 / 120.0, substeps: 2, iterations: 8, gravity: .zero, ground: nil)
    }
    try expect(result.failure == nil, "regular polygon equilibrium must remain valid")

    let c = 0.5 * Double(count) * sin(2.0 * Double.pi / Double(count))
    let radius = sqrt(result.diagnostics.actualNetArea / c)
    let edgeLength = 2.0 * radius * sin(Double.pi / Double(count))
    let restLength = 2.0 * restRadius * sin(Double.pi / Double(count))
    let elasticPressure = Double(count) * PrototypeDefaults.membraneEA * sin(Double.pi / Double(count)) * (edgeLength - restLength) / (restLength * c * radius)
    let relativeDifference = abs(result.diagnostics.constitutivePressure2D - elasticPressure) / elasticPressure
    try expect(relativeDifference < 0.02, "area pressure must match independent regular-polygon edge-energy derivative")
}

private func testNeckMetricsRotateWithBody() throws {
    let points = [
        Vec2(x: -0.02, y: 0.0), Vec2(x: 0.02, y: 0.0),
        Vec2(x: -0.03, y: -0.08), Vec2(x: 0.03, y: -0.08),
    ]
    let neck = NeckSpec(root: NeckSection(left: 0, right: 1), tip: NeckSection(left: 2, right: 3), knotPairs: [IndexPair(2, 3)])
    let m0 = neck.measure(in: points)
    let rotated = points.map { Vec2(x: -$0.y, y: $0.x) }
    let m1 = neck.measure(in: rotated)
    try expectNear(m0.axialLength, 0.08, tolerance: 1e-12, "neck axial length")
    try expectNear(m0.rootWidth, 0.04, tolerance: 1e-12, "neck root width")
    try expectNear(m0.tipWidth, 0.06, tolerance: 1e-12, "neck tip width")
    try expectNear(m1.axialLength, m0.axialLength, tolerance: 1e-12, "rotated neck axial length")
    try expectNear(m1.rootWidth, m0.rootWidth, tolerance: 1e-12, "rotated neck root width")
    try expectNear(m1.tipWidth, m0.tipWidth, tolerance: 1e-12, "rotated neck tip width")
}

private func testGrabFixedPointAndGroundShareSolveLoop() throws {
    var kernel = try makeSquareKernel(side: 0.2, fixed: [3])
    let fixedBefore = kernel.state.positions[3]
    kernel.setGrab(GrabConstraint(vertex: 1, target: Vec2(x: 0.16, y: -0.04), compliance: 2e-5))
    let grabbed = kernel.step(dt: 1.0 / 120.0, substeps: 2, iterations: 8, gravity: Vec2(x: 0.0, y: -9.81), ground: Ground(y: -0.1))
    try expect(grabbed.failure == nil, "grabbed grounded body must remain valid")
    try expect(kernel.state.positions[1].x > 0.1, "grab must move selected vertex")
    try expect(kernel.state.positions[3] == fixedBefore, "fixed vertex must not move")
    try expect(grabbed.diagnostics.maxGroundPenetration <= 1e-10, "ground must prevent penetration at substep end")
}

private func testKnotDistanceSolvedAsMaterialConstraint() throws {
    let rest = [Vec2(x: -0.01, y: 0.0), Vec2(x: 0.01, y: 0.0)]
    let reference = ReferenceShape(
        restPositions: rest,
        rings: [],
        distanceConstraints: [DistanceConstraint(i: 0, j: 1, restLength: 0.02, extensionalRigidityEA: PrototypeDefaults.knotEA, region: .knot)],
        angleConstraints: [],
        fillCurve: FillCurve(deflatedArea: 0.0, normalArea: 0.0, maxArea: 0.0),
        neck: NeckSpec(root: NeckSection(left: 0, right: 1), tip: NeckSection(left: 0, right: 1), knotPairs: [IndexPair(0, 1)])
    )
    var kernel = try Kernel(
        state: ParticleState(positions: [rest[0], Vec2(x: 0.04, y: 0.0)], velocities: [.zero, .zero], inverseMasses: [1.0, 1.0]),
        reference: reference
    )
    let before = (kernel.state.positions[1] - kernel.state.positions[0]).length
    let result = kernel.step(dt: 1.0 / 120.0, substeps: 2, iterations: 8, gravity: .zero, ground: nil)
    let after = (kernel.state.positions[1] - kernel.state.positions[0]).length
    try expect(result.failure == nil, "standalone knot pair must solve")
    try expect(after < before, "knot distance must be corrected inside the XPBD iterations")
}

private func testCrossedRingIsReportedAsFailure() throws {
    var kernel = try makeSquareKernel()
    kernel.state.positions = [
        Vec2(x: -0.1, y: -0.1), Vec2(x: 0.1, y: 0.1),
        Vec2(x: 0.1, y: -0.1), Vec2(x: -0.1, y: 0.1),
    ]
    let result = kernel.step(dt: 1.0 / 120.0, substeps: 2, iterations: 8, gravity: .zero, ground: nil)
    try expect(result.failure == .invalidTopology, "self-crossed ring must fail the whole step")
}

private func testHoleTouchingOuterIsReportedAsFailure() throws {
    let outer = square(0.4)
    let hole = square(0.1)
    let rest = outer + hole
    let outerIndices = [0, 1, 2, 3]
    let holeIndices = [4, 5, 6, 7]
    let reference = ReferenceShape(
        restPositions: rest,
        rings: [Ring(indices: outerIndices, role: .outer), Ring(indices: holeIndices, role: .hole)],
        distanceConstraints: ringEdges(outerIndices, rest: rest, ea: PrototypeDefaults.membraneEA) + ringEdges(holeIndices, rest: rest, ea: PrototypeDefaults.membraneEA),
        angleConstraints: [],
        fillCurve: FillCurve(deflatedArea: 0.15, normalArea: 0.15, maxArea: 0.15),
        neck: nil
    )
    var kernel = try Kernel(state: ParticleState(positions: rest, velocities: Array(repeating: .zero, count: rest.count), inverseMasses: Array(repeating: 1.0, count: rest.count)), reference: reference)
    for index in holeIndices { kernel.state.positions[index].x += 0.15 }
    let result = kernel.step(dt: 1.0 / 120.0, substeps: 2, iterations: 8, gravity: .zero, ground: nil)
    try expect(result.failure == .invalidTopology, "hole touching the outer boundary must fail the whole step")
}

private func testCollapsedNonRingConstraintsAreReportedAsFailure() throws {
    let knotRest = [Vec2(x: -0.01, y: 0.0), Vec2(x: 0.01, y: 0.0)]
    let knotReference = ReferenceShape(
        restPositions: knotRest,
        rings: [],
        distanceConstraints: [DistanceConstraint(i: 0, j: 1, restLength: 0.02, extensionalRigidityEA: PrototypeDefaults.knotEA, region: .knot)],
        angleConstraints: [],
        fillCurve: FillCurve(deflatedArea: 0.0, normalArea: 0.0, maxArea: 0.0),
        neck: NeckSpec(root: NeckSection(left: 0, right: 1), tip: NeckSection(left: 0, right: 1), knotPairs: [IndexPair(0, 1)])
    )
    var knotKernel = try Kernel(state: ParticleState(positions: knotRest, velocities: [.zero, .zero], inverseMasses: [1.0, 1.0]), reference: knotReference)
    knotKernel.state.positions[1] = knotKernel.state.positions[0]
    let knotResult = knotKernel.step(dt: 1.0 / 120.0, substeps: 2, iterations: 8, gravity: .zero, ground: nil)
    try expect(knotResult.failure == .invalidTopology, "collapsed non-ring knot distance must fail the whole step")

    let angleRest = [Vec2(x: -0.1, y: 0.0), .zero, Vec2(x: 0.0, y: 0.1)]
    let angleReference = ReferenceShape(
        restPositions: angleRest,
        rings: [],
        distanceConstraints: [],
        angleConstraints: [AngleConstraint(previous: 0, center: 1, next: 2, referenceAngle: Double.pi / 2.0, dualLength: 0.1, bendingRigidity: PrototypeDefaults.neckB, region: .neck)],
        fillCurve: FillCurve(deflatedArea: 0.0, normalArea: 0.0, maxArea: 0.0),
        neck: nil
    )
    var angleKernel = try Kernel(state: ParticleState(positions: angleRest, velocities: [.zero, .zero, .zero], inverseMasses: [1.0, 1.0, 1.0]), reference: angleReference)
    angleKernel.state.positions[0] = angleKernel.state.positions[1]
    let angleResult = angleKernel.step(dt: 1.0 / 120.0, substeps: 2, iterations: 8, gravity: .zero, ground: nil)
    try expect(angleResult.failure == .invalidTopology, "collapsed non-ring angle arm must fail the whole step")
}

private func testTensionOnlyMembraneAndBilateralKnotEdges() throws {
    var compressedMembrane = try makeSingleEdgeKernel(currentLength: 0.015, region: .membrane)
    let membraneBefore = compressedMembrane.state.positions[1]
    let membraneResult = compressedMembrane.step(dt: 1.0 / 120.0, substeps: 1, iterations: 8, gravity: .zero, ground: nil)
    try expect(membraneResult.failure == nil, "compressed membrane edge must remain valid")
    try expectNear(compressedMembrane.state.positions[1].x, membraneBefore.x, tolerance: 1e-12, "compressed membrane edge must not create opening force")
    try expectNear(membraneResult.diagnostics.distanceConstraintMultipliers[0], 0.0, tolerance: 1e-15, "compressed membrane multiplier must remain inactive")

    var compressedNeck = try makeSingleEdgeKernel(currentLength: 0.015, region: .neck)
    let neckBefore = compressedNeck.state.positions[1]
    let neckResult = compressedNeck.step(dt: 1.0 / 120.0, substeps: 1, iterations: 8, gravity: .zero, ground: nil)
    try expect(neckResult.failure == nil, "compressed neck edge must remain valid")
    try expectNear(compressedNeck.state.positions[1].x, neckBefore.x, tolerance: 1e-12, "compressed neck edge must not create opening force")

    var compressedKnot = try makeSingleEdgeKernel(currentLength: 0.015, region: .knot)
    let knotBefore = compressedKnot.state.positions[1].x
    let knotResult = compressedKnot.step(dt: 1.0 / 120.0, substeps: 1, iterations: 8, gravity: .zero, ground: nil)
    try expect(knotResult.failure == nil, "compressed knot edge must remain valid")
    try expect(compressedKnot.state.positions[1].x > knotBefore, "bilateral knot edge must resist compression")
    try expect(knotResult.diagnostics.distanceConstraintMultipliers[0] > 0.0, "bilateral knot compression multiplier must activate positively")

    var stretchedMembrane = try makeSingleEdgeKernel(currentLength: 0.03, region: .membrane)
    let stretchedBefore = stretchedMembrane.state.positions[1].x
    let stretchedResult = stretchedMembrane.step(dt: 1.0 / 120.0, substeps: 1, iterations: 8, gravity: .zero, ground: nil)
    try expect(stretchedResult.failure == nil, "stretched membrane edge must remain valid")
    try expect(stretchedMembrane.state.positions[1].x < stretchedBefore, "stretched membrane edge must create restoring force")
    try expect(stretchedResult.diagnostics.distanceConstraintMultipliers[0] < 0.0, "stretched membrane tension multiplier must activate negatively")

    var releasedMembrane = try makeSingleEdgeKernel(currentLength: 0.03, region: .membrane)
    releasedMembrane.setGrab(GrabConstraint(vertex: 1, target: Vec2(x: 0.015, y: 0.0), compliance: 0.0))
    let releasedResult = releasedMembrane.step(dt: 1.0 / 120.0, substeps: 1, iterations: 8, gravity: .zero, ground: nil)
    try expect(releasedResult.failure == nil, "released membrane multiplier case must remain valid")
    try expectNear(releasedResult.diagnostics.distanceConstraintMultipliers[0], 0.0, tolerance: 1e-15, "tension multiplier must release to zero after another constraint compresses the edge")
}

private func testAngleShapeForceFollowsFillSmoothstep() throws {
    let rest = [Vec2(x: -0.1, y: 0.0), .zero, Vec2(x: 0.0, y: 0.1)]
    let displaced = [rest[0], rest[1], Vec2(x: 0.06, y: 0.08)]
    let referenceAngle = Vec2.signedAngle(from: rest[0] - rest[1], to: rest[2] - rest[1])
    let reference = ReferenceShape(
        restPositions: rest,
        rings: [],
        distanceConstraints: [],
        angleConstraints: [AngleConstraint(previous: 0, center: 1, next: 2, referenceAngle: referenceAngle, dualLength: 0.1, bendingRigidity: PrototypeDefaults.membraneB)],
        fillCurve: FillCurve(deflatedArea: 0.0, normalArea: 0.0, maxArea: 0.0),
        neck: nil
    )
    func run(fill: Double) throws -> [Vec2] {
        var kernel = try Kernel(
            state: ParticleState(positions: displaced, velocities: [.zero, .zero, .zero], inverseMasses: [1.0, 0.0, 1.0]),
            reference: reference,
            parameters: KernelParameters(dampingRate: 0.0)
        )
        kernel.setFill(fill)
        let result = kernel.step(dt: 1.0 / 120.0, substeps: 1, iterations: 8, gravity: .zero, ground: nil)
        try expect(result.failure == nil, "angle fill case must remain valid")
        return kernel.state.positions
    }
    func angularError(_ positions: [Vec2]) -> Double {
        abs(Vec2.signedAngle(from: positions[0] - positions[1], to: positions[2] - positions[1]) - referenceAngle)
    }

    let atZero = try run(fill: 0.0)
    let atQuarter = try run(fill: 0.25)
    let atNormal = try run(fill: 0.5)
    let atMax = try run(fill: 1.0)
    try expect(atZero == displaced, "fill zero must apply no angle shape force")
    try expect(angularError(atQuarter) < angularError(atZero), "smoothstep midpoint must activate angle shape force")
    try expect(angularError(atQuarter) > angularError(atNormal), "smoothstep midpoint must remain softer than normal")
    for index in atNormal.indices {
        try expectNear(atMax[index].x, atNormal[index].x, tolerance: 1e-12, "normal-to-max angle x response must stay constant")
        try expectNear(atMax[index].y, atNormal[index].y, tolerance: 1e-12, "normal-to-max angle y response must stay constant")
    }
}

private func testTriangleShapeConstraintMathAndResponse() throws {
    let referencePositions = [Vec2(x: 0.0, y: 0.0), Vec2(x: 0.2, y: 0.01), Vec2(x: 0.03, y: 0.15)]
    let normalArea = abs(Geometry.signedArea(positions: referencePositions, indices: [0, 1, 2]))
    let mu2D = PrototypeDefaults.membraneEA / sqrt(normalArea)
    let constraint = try TriangleShapeConstraint(i0: 0, i1: 1, i2: 2, referencePositions: referencePositions, shearModulusMu2D: mu2D)
    let sheared = [referencePositions[0], referencePositions[1] + Vec2(x: 0.025, y: 0.018), referencePositions[2] + Vec2(x: 0.07, y: -0.012)]
    let evaluation = constraint.evaluate(positions: sheared)
    let epsilon = 1e-7
    for vertex in 0..<3 {
        for axis in 0..<2 {
            var plus = sheared
            var minus = sheared
            if axis == 0 {
                plus[vertex].x += epsilon
                minus[vertex].x -= epsilon
            } else {
                plus[vertex].y += epsilon
                minus[vertex].y -= epsilon
            }
            let plusEvaluation = constraint.evaluate(positions: plus)
            let minusEvaluation = constraint.evaluate(positions: minus)
            let finiteDifferenceC1 = (plusEvaluation.c1 - minusEvaluation.c1) / (2.0 * epsilon)
            let finiteDifferenceC2 = (plusEvaluation.c2 - minusEvaluation.c2) / (2.0 * epsilon)
            let analyticC1 = axis == 0 ? evaluation.gradientsC1[vertex].x : evaluation.gradientsC1[vertex].y
            let analyticC2 = axis == 0 ? evaluation.gradientsC2[vertex].x : evaluation.gradientsC2[vertex].y
            try expectNear(analyticC1, finiteDifferenceC1, tolerance: 2e-8, "triangle C1 analytic gradient")
            try expectNear(analyticC2, finiteDifferenceC2, tolerance: 2e-8, "triangle C2 analytic gradient")
        }
    }

    let rotation = 0.73
    let uniformScale = 2.4
    let translation = Vec2(x: 0.31, y: -0.27)
    let rigidAndScaled = referencePositions.map { point -> Vec2 in
        let rotated = Vec2(
            x: cos(rotation) * point.x - sin(rotation) * point.y,
            y: sin(rotation) * point.x + cos(rotation) * point.y
        )
        return rotated * uniformScale + translation
    }
    let invariant = constraint.evaluate(positions: rigidAndScaled)
    try expectNear(invariant.c1, 0.0, tolerance: 1e-12, "triangle shape C1 must ignore rigid motion and uniform scale")
    try expectNear(invariant.c2, 0.0, tolerance: 1e-12, "triangle shape C2 must ignore rigid motion and uniform scale")
    try expectNear(constraint.energy(positions: rigidAndScaled), 0.0, tolerance: 1e-20, "triangle shape energy must ignore rigid motion and uniform scale")
    try expect(constraint.energy(positions: sheared) > 0.0, "triangle shear must have positive shape energy")

    let homogeneityScale = 0.23
    let scaledShear = sheared.map { $0 * homogeneityScale }
    let scaledEvaluation = constraint.evaluate(positions: scaledShear)
    try expectNear(scaledEvaluation.c1, evaluation.c1 * homogeneityScale * homogeneityScale, tolerance: 1e-12, "triangle C1 quadratic homogeneity")
    try expectNear(scaledEvaluation.c2, evaluation.c2 * homogeneityScale * homogeneityScale, tolerance: 1e-12, "triangle C2 quadratic homogeneity")
    try expectNear(constraint.energy(positions: scaledShear), constraint.energy(positions: sheared) * pow(homogeneityScale, 4.0), tolerance: 1e-15, "triangle shape energy fourth-order homogeneity")
    let conformalNormal = constraint.evaluate(positions: referencePositions)
    let conformalScaled = constraint.evaluate(positions: referencePositions.map { $0 * homogeneityScale })
    let normalGradientNorm = conformalNormal.gradientsC1.i0.lengthSquared + conformalNormal.gradientsC1.i1.lengthSquared + conformalNormal.gradientsC1.i2.lengthSquared
    let scaledGradientNorm = conformalScaled.gradientsC1.i0.lengthSquared + conformalScaled.gradientsC1.i1.lengthSquared + conformalScaled.gradientsC1.i2.lengthSquared
    try expectNear(scaledGradientNorm, normalGradientNorm * homogeneityScale * homogeneityScale, tolerance: 1e-12, "triangle tangent stiffness quadratic homogeneity")

    let reference = ReferenceShape(
        restPositions: referencePositions,
        rings: [],
        distanceConstraints: [],
        angleConstraints: [],
        fillCurve: FillCurve(deflatedArea: 0.0, normalArea: 0.0, maxArea: 0.0),
        neck: nil,
        triangleConstraints: [constraint]
    )
    func run(fill: Double) throws -> (positions: [Vec2], diagnostics: KernelDiagnostics) {
        var kernel = try Kernel(
            state: ParticleState(positions: sheared, velocities: [.zero, .zero, .zero], inverseMasses: [0.0, 1.0, 1.0]),
            reference: reference,
            parameters: KernelParameters(dampingRate: 0.0)
        )
        kernel.setFill(fill)
        let result = kernel.step(dt: 1.0 / 120.0, substeps: 1, iterations: 8, gravity: .zero, ground: nil)
        try expect(result.failure == nil, "triangle shape solve must remain valid")
        return (kernel.state.positions, result.diagnostics)
    }

    let deflated = try run(fill: 0.0)
    try expect(constraint.energy(positions: deflated.positions) < constraint.energy(positions: sheared), "fill zero must retain triangle shape response")
    let normal = try run(fill: 0.5)
    try expect(constraint.energy(positions: normal.positions) < constraint.energy(positions: sheared), "triangle shape solve must reduce shear energy")
    try expect(abs(normal.diagnostics.triangleConstraintMultipliers[0].x) + abs(normal.diagnostics.triangleConstraintMultipliers[0].y) > 0.0, "sheared triangle multipliers must activate")
    for index in deflated.positions.indices {
        try expectNear(deflated.positions[index].x, normal.positions[index].x, tolerance: 1e-12, "triangle shape x response must be fill-independent")
        try expectNear(deflated.positions[index].y, normal.positions[index].y, tolerance: 1e-12, "triangle shape y response must be fill-independent")
    }
}

private func testTriangleCompressionEnergyDivergesTowardCollapse() throws {
    let reference = [Vec2.zero, Vec2(x: 1.0, y: 0.0), Vec2(x: 0.0, y: 1.0)]
    let constraint = try TriangleShapeConstraint(i0: 0, i1: 1, i2: 2, referencePositions: reference, shearModulusMu2D: 1.0)
    let compressed = [Vec2.zero, Vec2(x: 1.0, y: 0.0), Vec2(x: 0.0, y: 1e-3)]
    let nearlyCollapsed = [Vec2.zero, Vec2(x: 1.0, y: 0.0), Vec2(x: 0.0, y: 1e-6)]
    let compressedEvaluation = constraint.compressionResistantEvaluation(positions: compressed)!
    let nearlyCollapsedEvaluation = constraint.compressionResistantEvaluation(positions: nearlyCollapsed)!
    let compressedEnergy = compressedEvaluation.energy
    let nearlyCollapsedEnergy = nearlyCollapsedEvaluation.energy
    try expect(nearlyCollapsedEnergy > 2.0 * compressedEnergy, "compression-resistant energy must diverge as positive determinant approaches zero")
    try expect(compressedEvaluation.energyGradient.i2.y < 0.0, "compressed triangle energy gradient must produce an outward restoring force")
    try expect(compressedEvaluation.shearHessianWeight > 0.0 && compressedEvaluation.determinantHessianWeight > 0.0, "compression material PSD row weights must stay positive")

    let deformed = [Vec2(x: 0.2, y: -0.3), Vec2(x: 1.4, y: -0.15), Vec2(x: 0.4, y: 0.4)]
    let evaluation = constraint.compressionResistantEvaluation(positions: deformed)!
    let epsilon = 1e-7
    for vertex in 0..<3 {
        for axis in 0..<2 {
            var plus = deformed
            var minus = deformed
            if axis == 0 {
                plus[vertex].x += epsilon
                minus[vertex].x -= epsilon
            } else {
                plus[vertex].y += epsilon
                minus[vertex].y -= epsilon
            }
            let finiteDifference = (constraint.compressionResistantEvaluation(positions: plus)!.energy - constraint.compressionResistantEvaluation(positions: minus)!.energy) / (2.0 * epsilon)
            let analytic = axis == 0 ? evaluation.energyGradient[vertex].x : evaluation.energyGradient[vertex].y
            try expectNear(analytic, finiteDifference, tolerance: 2e-9, "compression material exact energy gradient")
        }
    }

    let rotation = 0.63
    let translation = Vec2(x: -0.4, y: 0.7)
    let rigid = reference.map {
        Vec2(x: cos(rotation) * $0.x - sin(rotation) * $0.y, y: sin(rotation) * $0.x + cos(rotation) * $0.y) + translation
    }
    try expectNear(constraint.compressionResistantEvaluation(positions: rigid)!.energy, 0.0, tolerance: 1e-15, "compression material must ignore rigid translation and rotation")
    let uniformScale = reference.map { $0 * 1.3 }
    try expect(constraint.compressionResistantEvaluation(positions: uniformScale)!.energy > 0.0, "compression material must resist uniform scale relative to current reference")

    let tripleMu = try TriangleShapeConstraint(i0: 0, i1: 1, i2: 2, referencePositions: reference, shearModulusMu2D: 3.0)
    let tripleEvaluation = tripleMu.compressionResistantEvaluation(positions: deformed)!
    try expectNear(tripleEvaluation.energy, 3.0 * evaluation.energy, tolerance: 1e-12, "compression material energy must scale with mu2D")
    try expectNear(tripleEvaluation.energyGradient.i2.length, 3.0 * evaluation.energyGradient.i2.length, tolerance: 1e-12, "compression material gradient must scale with mu2D")
}

private func testGlobalCompressionMaterialSelection() throws {
    let referencePositions = [Vec2.zero, Vec2(x: 1.0, y: 0.0), Vec2(x: 0.0, y: 1.0)]
    let shape = try TriangleShapeConstraint(i0: 0, i1: 1, i2: 2, referencePositions: referencePositions, shearModulusMu2D: 1.0)
    let reference = ReferenceShape(
        restPositions: referencePositions,
        rings: [],
        distanceConstraints: [],
        angleConstraints: [],
        fillCurve: FillCurve(deflatedArea: 0.0, normalArea: 0.0, maxArea: 0.0),
        neck: nil,
        triangleConstraints: [shape]
    )
    let initial = [Vec2.zero, Vec2(x: 1.0, y: 0.0), Vec2(x: 0.0, y: 1e-3)]
    func run(_ energy: GlobalMaterialShapeEnergy) throws -> GlobalMaterialStepResult {
        var kernel = try Kernel(
            state: ParticleState(positions: initial, velocities: [.zero, .zero, .zero], inverseMasses: [0.0, 0.0, 1.0]),
            reference: reference,
            parameters: KernelParameters(dampingRate: 0.0)
        )
        return try kernel.stepGlobalMaterialExperiment(dt: 0.05, substeps: 1, gravity: .zero, shapeEnergy: energy)
    }
    let old = try run(.scaleInvariantShear)
    let compression = try run(.compressionResistant)
    try expect(old.failure == nil && compression.failure == nil, "both explicit global shape energies must keep the analytic triangle valid")
    try expect(compression.positions[2].y > old.positions[2].y, "compression-resistant global material must provide stronger recovery near rank-one collapse")
}

private func testTriangleAreaGradientEnergyAndPressureIdentities() throws {
    let positions = [Vec2(x: 0.01, y: -0.02), Vec2(x: 0.21, y: 0.03), Vec2(x: 0.04, y: 0.17)]
    let constraint = try TriangleAreaConstraint(i0: 0, i1: 1, i2: 2, deflatedArea: 0.012, normalArea: 0.016, maxArea: 0.021)
    let evaluation = constraint.evaluate(positions: positions)
    let epsilon = 1e-7
    for vertex in 0..<3 {
        for axis in 0..<2 {
            var plus = positions
            var minus = positions
            if axis == 0 {
                plus[vertex].x += epsilon
                minus[vertex].x -= epsilon
            } else {
                plus[vertex].y += epsilon
                minus[vertex].y -= epsilon
            }
            let finiteDifference = (constraint.evaluate(positions: plus).signedArea - constraint.evaluate(positions: minus).signedArea) / (2.0 * epsilon)
            let analytic = axis == 0 ? evaluation.gradients[vertex].x : evaluation.gradients[vertex].y
            try expectNear(analytic, finiteDifference, tolerance: 2e-11, "triangle area analytic gradient")
        }
    }
    let netGradient = evaluation.gradients.i0 + evaluation.gradients.i1 + evaluation.gradients.i2
    try expectNear(netGradient.length, 0.0, tolerance: 1e-15, "triangle area gradients must have zero net force")
    let torque = Vec2.cross(positions[0], evaluation.gradients.i0) + Vec2.cross(positions[1], evaluation.gradients.i1) + Vec2.cross(positions[2], evaluation.gradients.i2)
    try expectNear(torque, 0.0, tolerance: 1e-15, "triangle area gradients must have zero net torque")

    let alpha = 5e-5
    let weights = [0.25, 0.75]
    let residuals = [-0.003, 0.001]
    let totalResidual = residuals.reduce(0.0, +)
    let localEnergy = zip(residuals, weights).reduce(0.0) { $0 + $1.0 * $1.0 / (2.0 * alpha * $1.1) }
    let deviationEnergy = zip(residuals, weights).reduce(0.0) { $0 + pow($1.0 - $1.1 * totalResidual, 2.0) / (2.0 * alpha * $1.1) }
    try expectNear(localEnergy, totalResidual * totalResidual / (2.0 * alpha) + deviationEnergy, tolerance: 1e-15, "local area energy decomposition")
    let pressures = zip(residuals, weights).map { -$0.0 / (alpha * $0.1) }
    let averagePressure = zip(weights, pressures).reduce(0.0) { $0 + $1.0 * $1.1 }
    try expectNear(averagePressure, -totalResidual / alpha, tolerance: 1e-12, "weighted local pressure must equal total constitutive pressure")
}

private func testFeasibleAreaStepMath() throws {
    let triangle = [Vec2(x: 0.0, y: 0.0), Vec2(x: 1.0, y: 0.0), Vec2(x: 0.0, y: 1.0)]
    let linear = FeasibleAreaStep.scale(
        positions: triangle,
        displacements: [.zero, .zero, Vec2(x: 0.0, y: -2.0)],
        orientationSign: 1.0,
        minimumOrientedArea: 0.0
    )
    try expectNear(linear, 0.45, tolerance: 1e-12, "linear crossing must stop at 0.9 of first root")

    let quadratic = FeasibleAreaStep.scale(
        positions: triangle,
        displacements: [.zero, Vec2(x: -3.0, y: 0.0), Vec2(x: 0.0, y: -2.0)],
        orientationSign: 1.0,
        minimumOrientedArea: 0.0
    )
    try expectNear(quadratic, 0.3, tolerance: 1e-12, "quadratic path must detect interior inversion despite positive endpoints")

    let translation = Vec2(x: 0.3, y: -0.2)
    let rigid = FeasibleAreaStep.scale(
        positions: triangle,
        displacements: [translation, translation, translation],
        orientationSign: 1.0,
        minimumOrientedArea: 0.0
    )
    try expectNear(rigid, 1.0, tolerance: 0.0, "rigid translation must not be limited")
}

private func testFeasibleStepScalesAreaLambdaWithPositionUpdate() throws {
    let rest = [
        Vec2(x: 0.0, y: 0.0),
        Vec2(x: -1.0, y: 0.0),
        Vec2(x: 0.0, y: -1.0),
        Vec2(x: 1.0, y: 0.0),
        Vec2(x: 0.0, y: 1.0),
    ]
    let shape = try TriangleShapeConstraint(
        i0: 0, i1: 1, i2: 2,
        referencePositions: rest,
        shearModulusMu2D: 1.0
    )
    let area = try TriangleAreaConstraint(
        i0: 0, i1: 3, i2: 4,
        deflatedArea: 0.5,
        normalArea: 2.0,
        maxArea: 2.0
    )
    let reference = ReferenceShape(
        restPositions: rest,
        rings: [],
        distanceConstraints: [],
        angleConstraints: [],
        fillCurve: FillCurve(deflatedArea: 0.5, normalArea: 2.0, maxArea: 2.0),
        neck: nil,
        triangleConstraints: [shape],
        triangleAreaConstraints: [area]
    )
    var kernel = try Kernel(
        state: ParticleState(
            positions: rest,
            velocities: Array(repeating: .zero, count: rest.count),
            inverseMasses: [1.0, 0.0, 0.0, 0.0, 0.0]
        ),
        reference: reference,
        parameters: KernelParameters(dampingRate: 0.0)
    )
    kernel.setFill(0.5)
    let result = kernel.step(dt: 1.0 / 120.0, substeps: 1, iterations: 1, gravity: .zero, ground: nil)
    try expect(result.failure == nil, "feasible step must preserve neighboring triangle orientation")
    try expect(result.diagnostics.feasibilityLimitedUpdateCount == 1, "one area row must be limited")
    try expect(result.diagnostics.minimumFeasibilityStepScale < 1.0, "limited row must report its applied scale")
    let appliedLambda = result.diagnostics.triangleAreaConstraintMultipliers[0]
    try expectNear(appliedLambda, -2.0 * kernel.state.positions[0].x, tolerance: 1e-12, "area lambda and position correction must use the same scale")
    try expect(shape.evaluate(positions: kernel.state.positions).determinantF > 0.0, "neighbor triangle must stay positive")
}

private func testInternalTriangleReflectionFailsWithUnchangedOuterBoundary() throws {
    let outer = square(0.4)
    let interior = [Vec2(x: -0.1, y: 0.0), Vec2(x: 0.1, y: 0.0), Vec2(x: 0.0, y: 0.1)]
    let referencePositions = outer + interior
    let triangle = try TriangleShapeConstraint(
        i0: 4,
        i1: 5,
        i2: 6,
        referencePositions: referencePositions,
        shearModulusMu2D: PrototypeDefaults.membraneEA / sqrt(0.01)
    )
    let reference = ReferenceShape(
        restPositions: referencePositions,
        rings: [Ring(indices: [0, 1, 2, 3], role: .outer)],
        distanceConstraints: ringEdges([0, 1, 2, 3], rest: referencePositions, ea: PrototypeDefaults.membraneEA),
        angleConstraints: [],
        fillCurve: FillCurve(deflatedArea: 0.16, normalArea: 0.16, maxArea: 0.16),
        neck: nil,
        triangleConstraints: [triangle]
    )
    var kernel = try Kernel(
        state: ParticleState(positions: referencePositions, velocities: Array(repeating: .zero, count: referencePositions.count), inverseMasses: Array(repeating: 1.0, count: referencePositions.count)),
        reference: reference
    )
    let outerBefore = Array(kernel.state.positions[0..<4])
    kernel.state.positions[6] = Vec2(x: 0.0, y: -0.1)
    let reflected = triangle.evaluate(positions: kernel.state.positions)
    try expect(reflected.determinantF < 0.0, "constructed internal triangle must be reflected")
    try expect(Array(kernel.state.positions[0..<4]) == outerBefore, "outer boundary must remain unchanged in the reflection fixture")
    let result = kernel.step(dt: 1.0 / 120.0, substeps: 1, iterations: 8, gravity: .zero, ground: nil)
    try expect(result.failure == .invalidTopology, "reflected internal triangle must fail the whole step")
}

private func testCommonInflationReferenceConsistencyAndNormalIdentity() throws {
    let normal = [Vec2(x: 0.0, y: 0.0), Vec2(x: 0.2, y: 0.0), Vec2(x: 0.0, y: 0.15)]
    let deflated = [Vec2(x: 0.0, y: 0.0), Vec2(x: 0.08, y: 0.0), Vec2(x: 0.0, y: 0.045)]
    let maximum = [Vec2(x: 0.0, y: 0.0), Vec2(x: 0.27, y: 0.015), Vec2(x: -0.01, y: 0.2)]
    let geometry = InflationReferenceGeometry(deflatedPositions: deflated, normalPositions: normal, maxPositions: maximum)
    let mu2D = 80.0
    let shape = try TriangleShapeConstraint(i0: 0, i1: 1, i2: 2, referencePositions: normal, shearModulusMu2D: mu2D)
    let areas = [deflated, normal, maximum].map { Geometry.signedArea(positions: $0, indices: [0, 1, 2]) }
    let localArea = try TriangleAreaConstraint(i0: 0, i1: 1, i2: 2, deflatedArea: areas[0], normalArea: areas[1], maxArea: areas[2])
    let curve = FillCurve(deflatedArea: areas[0], normalArea: areas[1], maxArea: areas[2])
    let dynamicReference = ReferenceShape(
        restPositions: normal,
        rings: [],
        distanceConstraints: [],
        angleConstraints: [],
        fillCurve: curve,
        neck: nil,
        triangleConstraints: [shape],
        triangleAreaConstraints: [localArea],
        inflationReferenceGeometry: geometry
    )

    let fill = 0.25
    let currentReference = geometry.positions(at: fill)
    let evaluation = shape.evaluate(positions: currentReference, referencePositions: currentReference)
    try expectNear(evaluation.c1, 0.0, tolerance: 1e-12, "common reference must have zero first shape residual")
    try expectNear(evaluation.c2, 0.0, tolerance: 1e-12, "common reference must have zero second shape residual")

    let normalMetric = shape.metric(referencePositions: normal)
    let uniformlyScaled = normal.map { $0 * 0.4 }
    let deflatedMetric = shape.metric(referencePositions: uniformlyScaled)
    let normalEvaluation = shape.evaluate(positions: normal, metric: normalMetric)
    let deflatedEvaluation = shape.evaluate(positions: uniformlyScaled, metric: deflatedMetric)
    let normalGradientNorm = normalEvaluation.gradientsC1.i0.lengthSquared + normalEvaluation.gradientsC1.i1.lengthSquared + normalEvaluation.gradientsC1.i2.lengthSquared
    let deflatedGradientNorm = deflatedEvaluation.gradientsC1.i0.lengthSquared + deflatedEvaluation.gradientsC1.i1.lengthSquared + deflatedEvaluation.gradientsC1.i2.lengthSquared
    try expectNear(
        normalMetric.referenceArea * normalGradientNorm,
        deflatedMetric.referenceArea * deflatedGradientNorm,
        tolerance: 1e-10,
        "active reference area must cancel inverse-size shape-gradient scaling"
    )

    var equilibriumKernel = try Kernel(
        state: ParticleState(positions: currentReference, velocities: Array(repeating: .zero, count: 3), inverseMasses: Array(repeating: 1.0, count: 3)),
        reference: dynamicReference,
        parameters: KernelParameters(dampingRate: 0.0)
    )
    equilibriumKernel.setFill(fill)
    try expectNear(equilibriumKernel.areaGoal, Geometry.signedArea(positions: currentReference, indices: [0, 1, 2]), tolerance: 1e-14, "area goal must come from the same active reference")
    let equilibriumResult = equilibriumKernel.step(dt: 1.0 / 120.0, substeps: 1, iterations: 1, gravity: .zero, ground: nil)
    try expect(equilibriumResult.failure == nil, "common reference equilibrium must remain valid")
    for index in currentReference.indices {
        try expectNear((equilibriumKernel.state.positions[index] - currentReference[index]).length, 0.0, tolerance: 1e-13, "solver must not move an exact common reference")
    }
    var globalEquilibriumKernel = try Kernel(
        state: ParticleState(positions: currentReference, velocities: Array(repeating: .zero, count: 3), inverseMasses: Array(repeating: 1.0, count: 3)),
        reference: dynamicReference,
        parameters: KernelParameters(dampingRate: 0.0)
    )
    globalEquilibriumKernel.setFill(fill)
    let globalEquilibriumResult = try globalEquilibriumKernel.stepGlobalMaterialExperiment(dt: 1.0 / 120.0, substeps: 1, gravity: .zero)
    try expect(globalEquilibriumResult.failure == nil, "global common-reference equilibrium must remain valid")
    try expect(globalEquilibriumResult.stopReason == .converged || globalEquilibriumResult.stopReason == .stalled, "global common-reference equilibrium must converge or report its roundoff-limited no-descent state")
    for index in currentReference.indices {
        try expectNear((globalEquilibriumKernel.state.positions[index] - currentReference[index]).length, 0.0, tolerance: 1e-13, "global solver must not move an exact common reference")
    }

    let displaced = [normal[0], normal[1] + Vec2(x: 0.012, y: 0.008), normal[2] + Vec2(x: 0.018, y: -0.006)]
    let fixedReference = ReferenceShape(
        restPositions: normal,
        rings: [],
        distanceConstraints: [],
        angleConstraints: [],
        fillCurve: curve,
        neck: nil,
        triangleConstraints: [shape],
        triangleAreaConstraints: [localArea]
    )
    let initial = ParticleState(positions: displaced, velocities: Array(repeating: .zero, count: 3), inverseMasses: Array(repeating: 1.0, count: 3))
    var dynamicNormalKernel = try Kernel(state: initial, reference: dynamicReference, parameters: KernelParameters(dampingRate: 0.0))
    var fixedNormalKernel = try Kernel(state: initial, reference: fixedReference, parameters: KernelParameters(dampingRate: 0.0))
    dynamicNormalKernel.setFill(0.5)
    fixedNormalKernel.setFill(0.5)
    let dynamicResult = dynamicNormalKernel.step(dt: 1.0 / 120.0, substeps: 1, iterations: 2, gravity: .zero, ground: nil)
    let fixedResult = fixedNormalKernel.step(dt: 1.0 / 120.0, substeps: 1, iterations: 2, gravity: .zero, ground: nil)
    try expect(dynamicResult.failure == fixedResult.failure, "normal dynamic and fixed references must have the same failure result")
    for index in displaced.indices {
        try expectNear((dynamicNormalKernel.state.positions[index] - fixedNormalKernel.state.positions[index]).length, 0.0, tolerance: 1e-14, "normal dynamic reference must preserve the previous solve")
    }
}

private func testInflationReferenceRejectsInteriorReflection() throws {
    let deflated = [Vec2(x: 0.0, y: 0.0), Vec2(x: 1.0, y: 0.0), Vec2(x: 0.0, y: 1.0)]
    let normal = [Vec2(x: 0.0, y: 0.0), Vec2(x: -2.0, y: 0.0), Vec2(x: 0.0, y: -1.0)]
    let shape = try TriangleShapeConstraint(i0: 0, i1: 1, i2: 2, referencePositions: normal, shearModulusMu2D: 1.0)
    let localArea = try TriangleAreaConstraint(i0: 0, i1: 1, i2: 2, deflatedArea: 0.5, normalArea: 1.0, maxArea: 1.0)
    let reference = ReferenceShape(
        restPositions: normal,
        rings: [],
        distanceConstraints: [],
        angleConstraints: [],
        fillCurve: FillCurve(deflatedArea: 0.5, normalArea: 1.0, maxArea: 1.0),
        neck: nil,
        triangleConstraints: [shape],
        triangleAreaConstraints: [localArea],
        inflationReferenceGeometry: InflationReferenceGeometry(deflatedPositions: deflated, normalPositions: normal, maxPositions: normal)
    )
    do {
        _ = try Kernel(
            state: ParticleState(positions: normal, velocities: Array(repeating: .zero, count: 3), inverseMasses: Array(repeating: 1.0, count: 3)),
            reference: reference
        )
        throw TestFailure.assertion("reference path with an interior reflection must be rejected")
    } catch KernelInputError.invalidReference {
        return
    }
}

private func testGlobalMaterialSpringInertiaAndFixedDOF() throws {
    let rest = [Vec2.zero, Vec2(x: 1.0, y: 0.0)]
    let reference = ReferenceShape(
        restPositions: rest,
        rings: [],
        distanceConstraints: [DistanceConstraint(i: 0, j: 1, restLength: 1.0, extensionalRigidityEA: 2.0, region: .knot)],
        angleConstraints: [],
        fillCurve: FillCurve(deflatedArea: 0.0, normalArea: 0.0, maxArea: 0.0),
        neck: nil
    )
    var kernel = try Kernel(
        state: ParticleState(
            positions: [.zero, Vec2(x: 1.2, y: 0.0)],
            velocities: [.zero, .zero],
            inverseMasses: [0.0, 0.5]
        ),
        reference: reference,
        parameters: KernelParameters(dampingRate: 0.0)
    )
    let result = try kernel.stepGlobalMaterialExperiment(dt: 0.1, substeps: 1, gravity: .zero)
    let massCoefficient = 2.0 / (0.1 * 0.1)
    let springCoefficient = 2.0 / 1.0
    let expected = (massCoefficient * 1.2 + springCoefficient * 1.0) / (massCoefficient + springCoefficient)
    try expect(result.failure == nil, "global spring solve must remain valid")
    try expect(result.stopReason == .converged || result.stopReason == .completed, "global spring solve must complete or converge")
    try expectNear(kernel.state.positions[0].x, 0.0, tolerance: 0.0, "fixed particle must be eliminated from global DOFs")
    try expectNear(kernel.state.positions[1].x, expected, tolerance: 1e-12, "global spring solve must match the analytic inertial minimizer")
    try expectNear(kernel.state.positions[1].y, 0.0, tolerance: 1e-14, "one-dimensional spring fixture must not gain transverse motion")
    try expect(!result.outerDiagnostics.isEmpty, "global solve must report outer diagnostics")
    try expect(result.outerDiagnostics[0].energyAfter < result.outerDiagnostics[0].energyBefore, "first global step must lower Phi")
    try expect(result.outerDiagnostics[0].relativeLinearResidual < 1e-12, "direct Cholesky solve must have a small linear residual")
    try expect(!result.solverAreaPressureAvailable, "XPBD solver pressure must be marked unavailable for the global solve")
}

private func testGlobalMaterialStaticStateDoesNotMove() throws {
    let rest = [Vec2.zero, Vec2(x: 1.0, y: 0.0)]
    let reference = ReferenceShape(
        restPositions: rest,
        rings: [],
        distanceConstraints: [DistanceConstraint(i: 0, j: 1, restLength: 1.0, extensionalRigidityEA: 2.0, region: .knot)],
        angleConstraints: [],
        fillCurve: FillCurve(deflatedArea: 0.0, normalArea: 0.0, maxArea: 0.0),
        neck: nil
    )
    var kernel = try Kernel(
        state: ParticleState(positions: rest, velocities: [.zero, .zero], inverseMasses: [0.0, 1.0]),
        reference: reference,
        parameters: KernelParameters(dampingRate: 0.0)
    )
    let result = try kernel.stepGlobalMaterialExperiment(dt: 0.1, substeps: 1, gravity: .zero)
    try expect(result.failure == nil, "static global solve must remain valid")
    try expect(result.stopReason == .converged, "zero-gradient global solve must report convergence")
    try expect(kernel.state.positions == rest, "zero-gradient global solve must not move particles")
    try expect(result.outerDiagnostics.count == 1, "zero-gradient global solve must stop after its diagnostic record")
    try expectNear(result.outerDiagnostics[0].energyBefore, result.outerDiagnostics[0].energyAfter, tolerance: 0.0, "static energy must stay unchanged")

    var allFixedKernel = try Kernel(
        state: ParticleState(positions: rest, velocities: [.zero, .zero], inverseMasses: [0.0, 0.0]),
        reference: reference,
        parameters: KernelParameters(dampingRate: 0.0)
    )
    let allFixedResult = try allFixedKernel.stepGlobalMaterialExperiment(dt: 0.1, substeps: 1, gravity: .zero)
    try expect(allFixedResult.failure == nil && allFixedResult.stopReason == .converged, "all-fixed zero-DOF state must converge without factorization")
    try expect(allFixedKernel.state.positions == rest, "all-fixed zero-DOF state must remain unchanged")
}

private func testGlobalMaterialSubMicronCorrectionAppliesBeforeStopping() throws {
    let rest = [Vec2.zero, Vec2(x: 1.0, y: 0.0)]
    let start = Vec2(x: 1.000005, y: 0.0)
    let reference = ReferenceShape(
        restPositions: rest,
        rings: [],
        distanceConstraints: [DistanceConstraint(i: 0, j: 1, restLength: 1.0, extensionalRigidityEA: 2.0, region: .knot)],
        angleConstraints: [],
        fillCurve: FillCurve(deflatedArea: 0.0, normalArea: 0.0, maxArea: 0.0),
        neck: nil
    )
    var kernel = try Kernel(
        state: ParticleState(positions: [.zero, start], velocities: [.zero, .zero], inverseMasses: [0.0, 0.5]),
        reference: reference,
        parameters: KernelParameters(dampingRate: 0.0)
    )
    let result = try kernel.stepGlobalMaterialExperiment(dt: 0.1, substeps: 1, gravity: .zero)
    let analyticCorrection = abs((2.0 / (2.0 / 0.01 + 2.0)) * (start.x - 1.0))
    let expectedPosition = start.x - analyticCorrection
    try expect(analyticCorrection < 1e-7, "fixture correction must be below the fixed 0.1 micrometer threshold")
    try expect(result.failure == nil && result.stopReason == .converged, "submicron correction must stop as converged")
    try expect(result.outerDiagnostics.count == 1, "submicron correction must stop on the first outer iteration")
    try expectNear(kernel.state.positions[1].x, expectedPosition, tolerance: 1e-14, "submicron correction must apply the analytic full step before stopping")
    try expectNear(result.outerDiagnostics[0].acceptedStepScale, 1.0, tolerance: 0.0, "submicron correction must record a full accepted step")
    try expectNear(result.outerDiagnostics[0].energyAfter, 0.5 * (2.0 / 0.01) * pow(kernel.state.positions[1].x - start.x, 2) + 0.5 * 2.0 * pow(kernel.state.positions[1].x - 1.0, 2), tolerance: 1e-22, "submicron correction must report the applied trial energy")
}

private func testGlobalMaterialSubMicronFreeMotionPreservesVelocity() throws {
    let rest = [Vec2.zero, Vec2(x: 1.0, y: 0.0)]
    let reference = ReferenceShape(
        restPositions: rest,
        rings: [],
        distanceConstraints: [],
        angleConstraints: [],
        fillCurve: FillCurve(deflatedArea: 0.0, normalArea: 0.0, maxArea: 0.0),
        neck: nil
    )
    let velocity = Vec2(x: 1e-5, y: -2e-6)
    let dt = 1.0 / 60.0
    var kernel = try Kernel(
        state: ParticleState(positions: rest, velocities: [velocity, Vec2(x: 3.0, y: 4.0)], inverseMasses: [1.0, 0.0]),
        reference: reference,
        parameters: KernelParameters(dampingRate: 0.0)
    )
    let result = try kernel.stepGlobalMaterialExperiment(dt: dt, substeps: 4, gravity: .zero)
    try expect(result.failure == nil && result.stopReason == .converged, "submicron free motion must converge after applying each inertial step")
    try expectNear(kernel.state.positions[0].x, velocity.x * dt, tolerance: 1e-15, "submicron free motion must accumulate horizontal displacement")
    try expectNear(kernel.state.positions[0].y, velocity.y * dt, tolerance: 1e-15, "submicron free motion must accumulate vertical displacement")
    try expectNear(kernel.state.velocities[0].x, velocity.x, tolerance: 1e-15, "submicron free motion must preserve horizontal velocity")
    try expectNear(kernel.state.velocities[0].y, velocity.y, tolerance: 1e-15, "submicron free motion must preserve vertical velocity")
    try expect(kernel.state.positions[1] == rest[1] && kernel.state.velocities[1] == .zero, "fixed particle control must remain fixed")
}

private func testGlobalMaterialExperimentRejectsUnsupportedRows() throws {
    var angleKernel = try makeSquareKernel()
    do {
        _ = try angleKernel.stepGlobalMaterialExperiment(dt: 0.1, substeps: 1, gravity: .zero)
        throw TestFailure.assertion("global experiment must reject angle rows")
    } catch GlobalMaterialExperimentError.angleConstraintsUnsupported {}

    var groundKernel = try makeSingleEdgeKernel(currentLength: 0.02, region: .knot)
    do {
        _ = try groundKernel.stepGlobalMaterialExperiment(dt: 0.1, substeps: 1, gravity: .zero, ground: Ground(y: 0.0))
        throw TestFailure.assertion("global experiment must reject ground rows")
    } catch GlobalMaterialExperimentError.groundUnsupported {}

    groundKernel.setGrab(GrabConstraint(vertex: 1, target: Vec2(x: 0.03, y: 0.0), compliance: 0.0))
    do {
        _ = try groundKernel.stepGlobalMaterialExperiment(dt: 0.1, substeps: 1, gravity: .zero)
        throw TestFailure.assertion("global experiment must reject zero-compliance grab rows")
    } catch GlobalMaterialExperimentError.zeroComplianceGrabUnsupported {}

    var noShapeKernel = try makeSingleEdgeKernel(currentLength: 0.02, region: .knot)
    do {
        _ = try noShapeKernel.stepGlobalMaterialExperiment(dt: 0.1, substeps: 1, gravity: .zero, selfContact: .barrier)
        throw TestFailure.assertion("self-contact experiment must require the existing shape modulus")
    } catch GlobalMaterialExperimentError.selfContactRequiresShapeModulus {}
}

private func testGlobalSparsePatternKeepsInactiveTensionSlots() throws {
    let rest = [Vec2.zero, Vec2(x: 1.0, y: 0.0), Vec2(x: 1.0, y: 0.0)]
    let reference = ReferenceShape(
        restPositions: rest,
        rings: [],
        distanceConstraints: [
            DistanceConstraint(i: 0, j: 1, restLength: 1.0, extensionalRigidityEA: 2.0, region: .membrane),
            DistanceConstraint(i: 0, j: 2, restLength: 1.0, extensionalRigidityEA: 2.0, region: .knot),
        ],
        angleConstraints: [],
        fillCurve: FillCurve(deflatedArea: 0.0, normalArea: 0.0, maxArea: 0.0),
        neck: nil
    )
    var kernel = try Kernel(
        state: ParticleState(
            positions: [.zero, Vec2(x: 0.5, y: 0.0), Vec2(x: 1.2, y: 0.0)],
            velocities: [.zero, .zero, .zero],
            inverseMasses: [0.0, 1.0, 0.5]
        ),
        reference: reference,
        parameters: KernelParameters(dampingRate: 0.0)
    )
    let result = try kernel.stepGlobalMaterialExperiment(dt: 0.1, substeps: 1, gravity: .zero)
    let expectedKnotX = ((2.0 / 0.01) * 1.2 + 2.0 * 1.0) / ((2.0 / 0.01) + 2.0)
    try expect(result.failure == nil, "inactive-tension sparse fixture must remain valid")
    try expectNear(kernel.state.positions[1].x, 0.5, tolerance: 1e-14, "inactive tension row must not move its particle")
    try expectNear(kernel.state.positions[2].x, expectedKnotX, tolerance: 1e-12, "later knot row must use its own cached slots")
    try expect((result.outerDiagnostics.map(\.relativeLinearResidual).max() ?? .infinity) < 1e-12, "cached row slots must preserve the direct linear residual")
}

private func testSharedCavityAreaRankOneAnalyticTriangle() throws {
    let bottomLeft = Vec2(x: 0.1, y: 0.2)
    let bottomRight = Vec2(x: 1.1, y: 0.5)
    let freeStart = Vec2(x: 0.4, y: 1.4)
    let positions = [bottomLeft, bottomRight, freeStart]
    let goal = 0.7
    let alpha = 0.05
    let triangleArea = try TriangleAreaConstraint(i0: 0, i1: 1, i2: 2, deflatedArea: goal, normalArea: goal, maxArea: goal)
    let reference = ReferenceShape(
        restPositions: positions,
        rings: [Ring(indices: [0, 1, 2], role: .outer)],
        distanceConstraints: [],
        angleConstraints: [],
        fillCurve: FillCurve(deflatedArea: goal, normalArea: goal, maxArea: goal),
        neck: nil,
        triangleAreaConstraints: [triangleArea]
    )
    var kernel = try Kernel(
        state: ParticleState(positions: positions, velocities: [.zero, .zero, .zero], inverseMasses: [0.0, 0.0, 0.5]),
        reference: reference,
        parameters: KernelParameters(areaCompliance: alpha, dampingRate: 0.0)
    )

    let h = 0.1
    let edge = bottomRight - bottomLeft
    let areaGradient = Vec2(x: -0.5 * edge.y, y: 0.5 * edge.x)
    let initialArea = Geometry.signedArea(positions: positions, indices: [0, 1, 2])
    let residual = initialArea - goal
    let massCoefficient = 2.0 / (h * h)
    let denominator = alpha * massCoefficient + areaGradient.lengthSquared
    let expected = freeStart - areaGradient * (residual / denominator)

    let result = try kernel.stepGlobalMaterialExperiment(
        dt: h,
        substeps: 1,
        gravity: .zero,
        areaCoupling: .sharedCavity
    )
    try expect(result.failure == nil, "shared cavity analytic triangle must remain valid")
    try expectNear((kernel.state.positions[2] - expected).length, 0.0, tolerance: 1e-12, "rank-one shared area solve must match the analytic inertial minimizer")
    try expect(kernel.state.positions[0] == bottomLeft && kernel.state.positions[1] == bottomRight, "fixed tilted bottom edge must remain fixed")
    try expect((result.outerDiagnostics.first?.relativeLinearResidual ?? .infinity) < 1e-12, "rank-one shared area first solve must satisfy the full linear system")
    try expect((result.outerDiagnostics.map(\.linearResidualNorm).max() ?? .infinity) < 1e-12, "rank-one shared area convergence solve must keep an absolutely small force residual")
    try expectNear(result.diagnostics.constitutivePressure2D, (goal - result.diagnostics.actualNetArea) / alpha, tolerance: 1e-12, "shared cavity pressure must use the global area residual")
}

private func testContactAndSharedAreaLowRankSolveMatchesDirectAssembly() throws {
    let contactHeight = 0.5 * SelfContactBarrier.activationDistance
    let boundary = [
        Vec2(x: -1.0, y: 0.0), Vec2(x: 1.0, y: 0.0), Vec2(x: 1.0, y: 1.2),
        Vec2(x: 0.0, y: contactHeight), Vec2(x: -1.0, y: 0.8),
    ]
    let fixedShape = [Vec2(x: 2.0, y: 2.0), Vec2(x: 3.0, y: 2.0), Vec2(x: 2.0, y: 3.0)]
    let positions = boundary + fixedShape
    let shape = try TriangleShapeConstraint(i0: 5, i1: 6, i2: 7, referencePositions: positions, shearModulusMu2D: 1.0)
    let actualArea = Geometry.netArea(positions: positions, rings: [Ring(indices: [0, 1, 2, 3, 4], role: .outer)])
    let areaGoal = actualArea - 1e-6
    let areaCompliance = 0.05
    let reference = ReferenceShape(
        restPositions: positions,
        rings: [Ring(indices: [0, 1, 2, 3, 4], role: .outer)],
        distanceConstraints: [],
        angleConstraints: [],
        fillCurve: FillCurve(deflatedArea: areaGoal, normalArea: areaGoal, maxArea: areaGoal),
        neck: nil,
        triangleConstraints: [shape]
    )
    let velocity = Vec2(x: 2e-7, y: -1e-7)
    var velocities = Array(repeating: Vec2.zero, count: positions.count)
    velocities[3] = velocity
    var inverseMasses = Array(repeating: 0.0, count: positions.count)
    inverseMasses[3] = 0.5
    var kernel = try Kernel(
        state: ParticleState(positions: positions, velocities: velocities, inverseMasses: inverseMasses),
        reference: reference,
        parameters: KernelParameters(areaCompliance: areaCompliance, dampingRate: 0.0)
    )

    let dt = 0.1
    let massCoefficient = (1.0 / inverseMasses[3]) / (dt * dt)
    let inertialGradient = velocity * (-massCoefficient * dt)
    let contact = SelfContactBarrier.pointEdgeDistance(vertex: positions[3], edge0: positions[0], edge1: positions[1])!
    let barrier = SelfContactBarrier.evaluate(distance: contact.distance, stiffnessKappa: 1.0)
    let contactJacobian = contact.vertexGradient
    let previous = positions[2]
    let next = positions[4]
    let areaJacobian = Vec2(x: 0.5 * (next.y - previous.y), y: 0.5 * (previous.x - next.x))
    let areaFirstDerivative = (actualArea - areaGoal) / areaCompliance
    let areaSecondDerivative = 1.0 / areaCompliance
    let a00 = massCoefficient
        + barrier.secondDerivative * contactJacobian.x * contactJacobian.x
        + areaSecondDerivative * areaJacobian.x * areaJacobian.x
    let a01 = barrier.secondDerivative * contactJacobian.x * contactJacobian.y
        + areaSecondDerivative * areaJacobian.x * areaJacobian.y
    let a11 = massCoefficient
        + barrier.secondDerivative * contactJacobian.y * contactJacobian.y
        + areaSecondDerivative * areaJacobian.y * areaJacobian.y
    let totalGradient = inertialGradient
        + contactJacobian * barrier.firstDerivative
        + areaJacobian * areaFirstDerivative
    let determinant = a00 * a11 - a01 * a01
    let expectedDirection = Vec2(
        x: (-a11 * totalGradient.x + a01 * totalGradient.y) / determinant,
        y: (a01 * totalGradient.x - a00 * totalGradient.y) / determinant
    )
    try expect(expectedDirection.length < 1e-7, "combined low-rank fixture must stop after applying one full submicron direction")

    let result = try kernel.stepGlobalMaterialExperiment(
        dt: dt,
        substeps: 1,
        gravity: .zero,
        areaCoupling: .sharedCavity,
        selfContact: .barrier
    )
    try expect(result.failure == nil && result.stopReason == .converged, "combined contact and shared-area solve must converge")
    try expect(result.outerDiagnostics.count == 1, "combined low-rank fixture must apply exactly one outer direction")
    try expectNear(
        (kernel.state.positions[3] - (positions[3] + expectedDirection)).length,
        0.0,
        tolerance: 1e-14,
        "contact and shared-area rows must both appear once with the Schur signs matching direct assembly"
    )
}

private func testContactCurvatureAndSharedAreaSolveMatchesDirectAssembly() throws {
    let positions = [
        Vec2(x: -1e-4, y: 0.0), Vec2(x: 1e-4, y: 0.0), Vec2(x: 1e-4, y: 1.2e-4),
        Vec2(x: 0.0, y: 0.5 * SelfContactBarrier.activationDistance), Vec2(x: -1e-4, y: 0.8e-4),
        Vec2(x: 2e-4, y: 2e-4), Vec2(x: 3e-4, y: 2e-4), Vec2(x: 2e-4, y: 3e-4),
    ]
    let ring = Ring(indices: [0, 1, 2, 3, 4], role: .outer)
    let area = Geometry.netArea(positions: positions, rings: [ring])
    let shape = try TriangleShapeConstraint(i0: 5, i1: 6, i2: 7, referencePositions: positions, shearModulusMu2D: 1.0)
    let reference = ReferenceShape(
        restPositions: positions, rings: [ring], distanceConstraints: [], angleConstraints: [],
        fillCurve: FillCurve(deflatedArea: area, normalArea: area, maxArea: area),
        neck: nil, triangleConstraints: [shape]
    )
    let dt = 0.1
    let inverseMass = 1e7
    let massCoefficient = (1.0 / inverseMass) / (dt * dt)
    let distance = SelfContactBarrier.pointEdgeDistance(vertex: positions[3], edge0: positions[0], edge1: positions[1])!
    let barrier = SelfContactBarrier.evaluate(distance: distance.distance, stiffnessKappa: 1.0)
    let contactJ = [distance.edge0Gradient.x, distance.edge0Gradient.y, distance.vertexGradient.x, distance.vertexGradient.y]
    let desiredGradient = [5e-13, -2e-13, 3e-13, 4e-13]
    var velocities = Array(repeating: Vec2.zero, count: positions.count)
    velocities[0] = Vec2(
        x: (barrier.firstDerivative * contactJ[0] - desiredGradient[0]) / (massCoefficient * dt),
        y: (barrier.firstDerivative * contactJ[1] - desiredGradient[1]) / (massCoefficient * dt)
    )
    velocities[3] = Vec2(
        x: (barrier.firstDerivative * contactJ[2] - desiredGradient[2]) / (massCoefficient * dt),
        y: (barrier.firstDerivative * contactJ[3] - desiredGradient[3]) / (massCoefficient * dt)
    )
    var inverseMasses = Array(repeating: 0.0, count: positions.count)
    inverseMasses[0] = inverseMass
    inverseMasses[3] = inverseMass
    var kernel = try Kernel(
        state: ParticleState(positions: positions, velocities: velocities, inverseMasses: inverseMasses),
        reference: reference,
        parameters: KernelParameters(areaCompliance: 1e9, dampingRate: 0.0)
    )
    guard let curvature = ContactGeometricCurvature.positiveRow(
        edge0: positions[0], edge1: positions[1], distance: distance,
        firstDerivative: barrier.firstDerivative, free: [true, true, false]
    ) else { throw TestFailure.assertion("direct solve fixture must have a positive curvature row") }
    let curvatureJ = [curvature.jacobian[1].x, curvature.jacobian[1].y,
                      curvature.jacobian[0].x, curvature.jacobian[0].y]
    func polygonAreaGradient(_ index: Int) -> Vec2 {
        let previous = positions[(index + 4) % 5]
        let next = positions[(index + 1) % 5]
        return Vec2(x: 0.5 * (next.y - previous.y), y: 0.5 * (previous.x - next.x))
    }
    let area0 = polygonAreaGradient(0)
    let area3 = polygonAreaGradient(3)
    let areaJ = [area0.x, area0.y, area3.x, area3.y]
    var matrix = (0..<4).map { row in (0..<4).map { column in row == column ? massCoefficient : 0.0 } }
    for row in 0..<4 {
        for column in 0..<4 {
            matrix[row][column] += barrier.secondDerivative * contactJ[row] * contactJ[column]
                + 1e-9 * areaJ[row] * areaJ[column]
                + curvature.secondDerivative * curvatureJ[row] * curvatureJ[column]
        }
    }
    var right = desiredGradient.map { -$0 }
    for pivot in 0..<4 {
        let largest = (pivot..<4).max { abs(matrix[$0][pivot]) < abs(matrix[$1][pivot]) }!
        matrix.swapAt(pivot, largest)
        right.swapAt(pivot, largest)
        for row in (pivot + 1)..<4 {
            let multiple = matrix[row][pivot] / matrix[pivot][pivot]
            for column in pivot..<4 { matrix[row][column] -= multiple * matrix[pivot][column] }
            right[row] -= multiple * right[pivot]
        }
    }
    var expected = Array(repeating: 0.0, count: 4)
    for row in (0..<4).reversed() {
        expected[row] = (right[row] - ((row + 1)..<4).reduce(0.0) { $0 + matrix[row][$1] * expected[$1] }) / matrix[row][row]
    }
    try expect(expected.allSatisfy { abs($0) < 1e-7 }, "direct solve fixture must take one submicron outer step")
    let result = try kernel.stepGlobalMaterialExperiment(
        dt: dt, substeps: 1, gravity: .zero, areaCoupling: .sharedCavity, selfContact: .barrier
    )
    try expect(result.failure == nil && result.stopReason == .converged && result.outerDiagnostics.count == 1,
               "curvature and shared-area fixture must converge in one outer step")
    let actual = [kernel.state.positions[0].x - positions[0].x, kernel.state.positions[0].y - positions[0].y,
                  kernel.state.positions[3].x - positions[3].x, kernel.state.positions[3].y - positions[3].y]
    for index in 0..<4 {
        try expectNear(actual[index], expected[index], tolerance: 1e-12,
                       "actual Schur solve must include positive contact curvature at DOF \(index)")
    }
}

private func testSharedCavityCompressionChangesPressureAndFarBoundaryWork() throws {
    let goal = 1.2
    let alpha = 0.05
    let normal = [Vec2(x: 0.0, y: 0.0), Vec2(x: 1.0, y: 0.0), Vec2(x: 1.0, y: 1.0), Vec2(x: 0.0, y: 1.0)]
    let compressed = [normal[0], Vec2(x: 0.8, y: 0.0), normal[2], normal[3]]
    let areaCell = try TriangleAreaConstraint(i0: 0, i1: 1, i2: 2, deflatedArea: goal, normalArea: goal, maxArea: goal)
    let reference = ReferenceShape(
        restPositions: compressed,
        rings: [Ring(indices: [0, 1, 2, 3], role: .outer)],
        distanceConstraints: [],
        angleConstraints: [],
        fillCurve: FillCurve(deflatedArea: goal, normalArea: goal, maxArea: goal),
        neck: nil,
        triangleAreaConstraints: [areaCell]
    )
    let parameters = KernelParameters(areaCompliance: alpha, dampingRate: 0.0)
    let fixedMasses = [0.0, 0.0, 0.0, 1.0]
    let normalReference = ReferenceShape(
        restPositions: normal,
        rings: reference.rings,
        distanceConstraints: [],
        angleConstraints: [],
        fillCurve: reference.fillCurve,
        neck: nil,
        triangleAreaConstraints: [areaCell]
    )
    let normalKernel = try Kernel(
        state: ParticleState(positions: normal, velocities: Array(repeating: .zero, count: 4), inverseMasses: fixedMasses),
        reference: normalReference,
        parameters: parameters
    )
    var compressedKernel = try Kernel(
        state: ParticleState(positions: compressed, velocities: Array(repeating: .zero, count: 4), inverseMasses: fixedMasses),
        reference: reference,
        parameters: parameters
    )
    let normalPressure = normalKernel.currentDiagnostics().constitutivePressure2D
    let compressedPressure = compressedKernel.currentDiagnostics().constitutivePressure2D
    try expect(compressedPressure > normalPressure, "local boundary compression must increase the shared cavity pressure")

    let farBefore = compressedKernel.state.positions[3]
    let areaBefore = compressedKernel.currentDiagnostics().actualNetArea
    let result = try compressedKernel.stepGlobalMaterialExperiment(
        dt: 0.1,
        substeps: 1,
        gravity: .zero,
        areaCoupling: .sharedCavity
    )
    let farDisplacement = compressedKernel.state.positions[3] - farBefore
    let farAreaGradient = Vec2(x: -0.5, y: 0.5)
    try expect(result.failure == nil, "shared cavity far-boundary fixture must remain valid")
    try expect(result.diagnostics.actualNetArea > areaBefore, "shared cavity pressure must increase net area")
    try expect(Vec2.dot(farAreaGradient, farDisplacement) > 0.0, "shared pressure must do positive area virtual work at a far boundary vertex outside the area cell")
}

private func testBoundaryIntegratedSplitAndInteriorIndependence() throws {
    let h = SelfContactBarrier.activationDistance
    let unsplit = [
        Vec2(x: -2, y: 0), Vec2(x: 2, y: 0), Vec2(x: 4, y: 4), Vec2(x: 4, y: 8),
        Vec2(x: 0, y: 0.5), Vec2(x: -4, y: 8), Vec2(x: -4, y: 4),
    ].map { $0 * h }
    var split = unsplit
    split.insert(Vec2.zero, at: 1)
    func query(_ positions: [Vec2], source: Int) -> BoundaryIntegratedContribution {
        BoundaryIntegratedContact.evaluate(
            positions: positions, restPositions: positions,
            rings: [Ring(indices: Array(positions.indices), role: .outer)],
            shearModulusMu2D: 1.0,
            dofByParticle: positions.indices.map { 2 * $0 }, dofCount: 2 * positions.count,
            sourceVertices: [source]
        )
    }
    let before = query(unsplit, source: 4)
    let after = query(split, source: 5)
    try expect(before.energy > 0.0, "flat query must activate boundary contact")
    try expectNear(after.energy, before.energy, tolerance: 1e-15, "shared target midpoint correction must cancel duplicate energy")
    try expectNear(after.gradient[11], before.gradient[9], tolerance: 1e-11, "fixed query normal force must survive edge split")
    for axis in 0..<2 {
        try expectNear(after.gradient[axis] + 0.5 * after.gradient[2 + axis], before.gradient[axis], tolerance: 1e-11,
                       "split target gradients must pull back to original first endpoint")
        try expectNear(after.gradient[4 + axis] + 0.5 * after.gradient[2 + axis], before.gradient[2 + axis], tolerance: 1e-11,
                       "split target gradients must pull back to original second endpoint")
    }
    var twiceSplit = unsplit
    twiceSplit.insert(Vec2(x: -0.5 * h, y: 0.0), at: 1)
    twiceSplit.insert(Vec2(x: 0.5 * h, y: 0.0), at: 2)
    let overlapping = query(twiceSplit, source: 6)
    try expectNear(overlapping.energy, before.energy, tolerance: 1e-15,
                   "two shared corrections must group three active edges without recounting the center edge")
    try expectNear(overlapping.gradient[13], before.gradient[9], tolerance: 1e-11,
                   "overlapping correction group must retain the same query normal force")
    let offset = Vec2(x: 0.25 * h, y: 0.0)
    var shifted = split
    shifted[5] = shifted[5] + offset
    let oneEndpoint = query(shifted, source: 5)
    let weight = BoundaryIntegratedContact.referenceWeights(
        restPositions: shifted, rings: [Ring(indices: Array(shifted.indices), role: .outer)], particleCount: shifted.count
    )[5]
    let expected = SelfContactBarrier.evaluate(distance: 0.5 * h, stiffnessKappa: weight / (2.0 * h)).energy
    try expectNear(oneEndpoint.energy, expected, tolerance: 1e-15, "PP+PE-PP must reduce to its PE term")

    var withInterior = unsplit
    withInterior.append(Vec2(x: 0, y: -h))
    let unchanged = BoundaryIntegratedContact.evaluate(
        positions: withInterior, restPositions: withInterior,
        rings: [Ring(indices: Array(unsplit.indices), role: .outer)],
        shearModulusMu2D: 1.0,
        dofByParticle: withInterior.indices.map { 2 * $0 }, dofCount: 2 * withInterior.count,
        sourceVertices: [4]
    )
    try expectNear(unchanged.energy, before.energy, tolerance: 0.0, "internal mesh vertex must not enter boundary contact energy")
    for dof in before.gradient.indices {
        try expectNear(unchanged.gradient[dof], before.gradient[dof], tolerance: 0.0,
                       "internal mesh vertex must not alter boundary contact gradient")
    }
}

private func testBoundaryIntegratedConcaveEnergyGradientAndCurvature() throws {
    let h = SelfContactBarrier.activationDistance
    let positions = [
        Vec2(x: -1, y: 1), Vec2(x: 0, y: 0), Vec2(x: 1, y: 1), Vec2(x: 4, y: 4),
        Vec2(x: 4, y: 8), Vec2(x: 0, y: 0.5), Vec2(x: -4, y: 8), Vec2(x: -4, y: 4),
    ].map { $0 * h }
    let ring = Ring(indices: Array(positions.indices), role: .outer)
    let allFree = positions.indices.map { 2 * $0 }
    let result = BoundaryIntegratedContact.evaluate(
        positions: positions, restPositions: positions, rings: [ring], shearModulusMu2D: 1.0,
        dofByParticle: allFree, dofCount: 2 * positions.count, sourceVertices: [5]
    )
    let weight = BoundaryIntegratedContact.referenceWeights(restPositions: positions, rings: [ring], particleCount: positions.count)[5]
    let stiffness = weight / (2.0 * h)
    let edgeBarrier = SelfContactBarrier.evaluate(distance: 0.5 * h / sqrt(2.0), stiffnessKappa: stiffness).energy
    let pointBarrier = SelfContactBarrier.evaluate(distance: 0.5 * h, stiffnessKappa: stiffness).energy
    try expectNear(result.energy, 2.0 * edgeBarrier - pointBarrier, tolerance: 1e-16,
                   "concave PE+PE-PP group must keep its shared-vertex correction")
    try expect(result.rows.count == 4, "all-free concave group must have four positive Hessian eigenmodes")
    let activeDofs = [10, 11, 0, 1, 2, 3, 4, 5]
    let step = 1e-9
    var finiteHessian = Array(repeating: Array(repeating: 0.0, count: activeDofs.count), count: activeDofs.count)
    for (column, dof) in activeDofs.enumerated() {
        var plus = positions
        var minus = positions
        let particle = dof / 2
        if dof % 2 == 0 { plus[particle].x += step; minus[particle].x -= step }
        else { plus[particle].y += step; minus[particle].y -= step }
        let p = BoundaryIntegratedContact.evaluate(
            positions: plus, restPositions: positions, rings: [ring], shearModulusMu2D: 1.0,
            dofByParticle: allFree, dofCount: 2 * positions.count, sourceVertices: [5]
        )
        let m = BoundaryIntegratedContact.evaluate(
            positions: minus, restPositions: positions, rings: [ring], shearModulusMu2D: 1.0,
            dofByParticle: allFree, dofCount: 2 * positions.count, sourceVertices: [5]
        )
        try expectNear((p.energy - m.energy) / (2.0 * step), result.gradient[dof], tolerance: 1e-8,
                       "concave exact gradient must match independent energy difference")
        for (row, otherDof) in activeDofs.enumerated() {
            finiteHessian[row][column] = (p.gradient[otherDof] - m.gradient[otherDof]) / (2.0 * step)
        }
    }
    for row in result.rows {
        let rowVector = activeDofs.map { dof in
            row.dofs.firstIndex(of: dof).map { row.values[$0] } ?? 0.0
        }
        for coordinate in activeDofs.indices {
            let actual = zip(finiteHessian[coordinate], rowVector).reduce(0.0) { $0 + $1.0 * $1.1 }
            try expectNear(actual, row.secondDerivative * rowVector[coordinate], tolerance: 1e-3,
                           "positive row must be an eigenmode of the independent finite-difference Hessian")
        }
    }
    let gradientNorm = sqrt(result.gradient.reduce(0.0) { $0 + $1 * $1 })
    let outsideNorm = sqrt(result.baseGradient.reduce(0.0) { $0 + $1 * $1 })
    try expectNear(outsideNorm / gradientNorm, 0.06030544347821095, tolerance: 1e-7,
                   "all-free exact gradient must retain the independently measured negative-space force")
    var fixedMap = Array(repeating: -1, count: positions.count)
    fixedMap[5] = 0
    fixedMap[1] = 2
    let fixed = BoundaryIntegratedContact.evaluate(
        positions: positions, restPositions: positions, rings: [ring], shearModulusMu2D: 1.0,
        dofByParticle: fixedMap, dofCount: 4, sourceVertices: [5]
    )
    try expect(fixed.rows.count == 4, "fixed outer target endpoints must leave four positive free modes")
    try expect(sqrt(fixed.baseGradient.reduce(0.0) { $0 + $1 * $1 }) < 1e-10,
               "fixed outer target endpoints must remove negative-space gradient in this fixture")
}

private func testBoundaryIntegratedSchurMatchesIndependentDenseSystem() throws {
    let h = SelfContactBarrier.activationDistance
    let boundary = [
        Vec2(x: -1, y: 1), Vec2(x: 0, y: 0), Vec2(x: 1, y: 1), Vec2(x: 4, y: 4),
        Vec2(x: 4, y: 8), Vec2(x: 0, y: 0.5), Vec2(x: -4, y: 8), Vec2(x: -4, y: 4),
    ].map { $0 * h }
    let positions = boundary + [Vec2(x: 2e-4, y: 2e-4), Vec2(x: 3e-4, y: 2e-4), Vec2(x: 2e-4, y: 3e-4)]
    let ring = Ring(indices: Array(boundary.indices), role: .outer)
    let freeParticles = [0, 1, 2, 5]
    var dofByParticle = Array(repeating: -1, count: positions.count)
    for (index, particle) in freeParticles.enumerated() { dofByParticle[particle] = 2 * index }
    let contact = BoundaryIntegratedContact.evaluate(
        positions: positions, restPositions: positions, rings: [ring], shearModulusMu2D: 1.0,
        dofByParticle: dofByParticle, dofCount: 8
    )
    let perpendicularNorm = sqrt(contact.baseGradient.reduce(0.0) { $0 + $1 * $1 })
    var reconstructed = contact.baseGradient
    for row in contact.rows {
        for (local, dof) in row.dofs.enumerated() {
            reconstructed[dof] += row.firstDerivative * row.values[local]
        }
    }
    let dt = 0.1
    let massCoefficient = 1e5
    let desired = [1e-5, -2e-5, 3e-5, -1e-5, -2e-5, 2e-5, 1e-5, -3e-5]
    var velocities = Array(repeating: Vec2.zero, count: positions.count)
    var inverseMasses = Array(repeating: 0.0, count: positions.count)
    for (index, particle) in freeParticles.enumerated() {
        inverseMasses[particle] = 1.0 / (massCoefficient * dt * dt)
        velocities[particle] = Vec2(
            x: (contact.gradient[2 * index] - desired[2 * index]) / (massCoefficient * dt),
            y: (contact.gradient[2 * index + 1] - desired[2 * index + 1]) / (massCoefficient * dt)
        )
    }
    var matrix = (0..<8).map { row in (0..<8).map { column in row == column ? massCoefficient : 0.0 } }
    for row in contact.rows {
        for i in row.dofs.indices {
            for j in row.dofs.indices {
                matrix[row.dofs[i]][row.dofs[j]] += row.secondDerivative * row.values[i] * row.values[j]
            }
        }
    }
    var rhs = desired.map { -$0 }
    for pivot in 0..<8 {
        let largest = (pivot..<8).max { abs(matrix[$0][pivot]) < abs(matrix[$1][pivot]) }!
        matrix.swapAt(pivot, largest)
        rhs.swapAt(pivot, largest)
        for row in (pivot + 1)..<8 {
            let factor = matrix[row][pivot] / matrix[pivot][pivot]
            for column in pivot..<8 { matrix[row][column] -= factor * matrix[pivot][column] }
            rhs[row] -= factor * rhs[pivot]
        }
    }
    var expected = Array(repeating: 0.0, count: 8)
    for row in (0..<8).reversed() {
        expected[row] = (rhs[row] - ((row + 1)..<8).reduce(0.0) { $0 + matrix[row][$1] * expected[$1] }) / matrix[row][row]
    }
    try expect(expected.allSatisfy { abs($0) < 1e-7 }, "Schur fixture must use the single-correction stop path")
    let shape = try TriangleShapeConstraint(i0: 8, i1: 9, i2: 10, referencePositions: positions, shearModulusMu2D: 1.0)
    let area = Geometry.netArea(positions: positions, rings: [ring])
    let reference = ReferenceShape(
        restPositions: positions, rings: [ring], distanceConstraints: [], angleConstraints: [],
        fillCurve: FillCurve(deflatedArea: area, normalArea: area, maxArea: area),
        neck: nil, triangleConstraints: [shape]
    )
    var kernel = try Kernel(
        state: ParticleState(positions: positions, velocities: velocities, inverseMasses: inverseMasses),
        reference: reference, parameters: KernelParameters(dampingRate: 0.0)
    )
    let result = try kernel.stepGlobalMaterialExperiment(
        dt: dt, substeps: 1, gravity: .zero,
        areaCoupling: .localCells, selfContact: .boundaryIntegratedBarrier
    )
    try expect(result.failure == nil && result.stopReason == .converged && result.outerDiagnostics.count == 1,
               "boundary-integrated Schur fixture must accept exactly one correction")
    for (index, particle) in freeParticles.enumerated() {
        try expectNear(kernel.state.positions[particle].x - positions[particle].x, expected[2 * index], tolerance: 1e-13,
                       "Schur direction must match independent dense x displacement")
        try expectNear(kernel.state.positions[particle].y - positions[particle].y, expected[2 * index + 1], tolerance: 1e-13,
                       "Schur direction must match independent dense y displacement")
    }
    try expect((result.outerDiagnostics.first?.relativeLinearResidual ?? .infinity) < 1e-10,
               "boundary-integrated Schur direction must solve the full linear system")
    try expect(perpendicularNorm > 1e-6, "dense fixture must retain a substantial nonpositive-space contact force")
    for dof in 0..<8 {
        try expectNear(reconstructed[dof], contact.gradient[dof], tolerance: 1e-14,
                       "spectral contact force must reconstruct the full exact gradient")
    }
}

private func makeSeparatedReferenceSquare() throws -> (Kernel, InflationReferenceGeometry) {
    let deflated = square(0.09)
    let normal = square(0.10)
    let maximum = square(0.12)
    let geometry = InflationReferenceGeometry(deflatedPositions: deflated, normalPositions: normal, maxPositions: maximum)
    let fill = 0.75
    let raw = geometry.positions(at: fill)
    let triangles = [[0, 1, 2], [0, 2, 3]]
    let mu = 20.0
    let shapes = try triangles.map {
        try TriangleShapeConstraint(i0: $0[0], i1: $0[1], i2: $0[2], referencePositions: normal, shearModulusMu2D: mu)
    }
    let areas = try triangles.map { indices in
        try TriangleAreaConstraint(
            i0: indices[0], i1: indices[1], i2: indices[2],
            deflatedArea: Geometry.signedArea(positions: deflated, indices: indices),
            normalArea: Geometry.signedArea(positions: normal, indices: indices),
            maxArea: Geometry.signedArea(positions: maximum, indices: indices)
        )
    }
    let reference = ReferenceShape(
        restPositions: normal,
        rings: [Ring(indices: [0, 1, 2, 3], role: .outer)],
        distanceConstraints: [], angleConstraints: [],
        fillCurve: FillCurve(deflatedArea: 0.09 * 0.09, normalArea: 0.10 * 0.10, maxArea: 0.12 * 0.12),
        neck: nil, triangleConstraints: shapes, triangleAreaConstraints: areas,
        inflationReferenceGeometry: geometry
    )
    var kernel = try Kernel(
        state: ParticleState(positions: raw, velocities: Array(repeating: .zero, count: 4), inverseMasses: Array(repeating: 10.0, count: 4)),
        reference: reference,
        parameters: KernelParameters(areaCompliance: 0.001, dampingRate: 0.0)
    )
    kernel.setFill(fill)
    return (kernel, geometry)
}

private func testSeparatedInflationReferenceGeometryAndRawGoal() throws {
    let (kernel, geometry) = try makeSeparatedReferenceSquare()
    var rejectedLocalCells = kernel
    do {
        _ = try rejectedLocalCells.stepGlobalMaterialExperiment(
            dt: 0.01, substeps: 1, gravity: .zero,
            inflationReferenceMode: .normalAreaAboveNormal
        )
        throw TestFailure.assertion("area-normalized material mode must not silently change localCells")
    } catch GlobalMaterialExperimentError.areaNormalizedReferenceRequiresSharedCavity {
        // Only the explicit shared-cavity experiment may select this reference.
    }
    let ring = kernel.reference.rings
    for fill in [0.25, 0.5] {
        let raw = geometry.positions(at: fill)
        let material = geometry.materialPositions(from: raw, at: fill, rings: ring, mode: .normalAreaAboveNormal)
        try expect(material == raw, "lower fill and normal material reference must retain common geometry")
    }
    for fill in [0.75, 1.0] {
        let raw = geometry.positions(at: fill)
        let material = geometry.materialPositions(from: raw, at: fill, rings: ring, mode: .normalAreaAboveNormal)
        let normalArea = Geometry.netArea(positions: geometry.normalPositions, rings: ring)
        let rawArea = Geometry.netArea(positions: raw, rings: ring)
        try expectNear(Geometry.netArea(positions: material, rings: ring), normalArea, tolerance: 1e-15, "material area stays normal at nonendpoint and max fill")
        try expect(rawArea > normalArea, "fixture raw area must grow above normal")
        if fill == kernel.fill {
            try expectNear(kernel.areaGoal, rawArea, tolerance: 1e-15, "shared cavity goal must retain the original raw area")
        }
    }

    let normalOuter = square(0.20)
    let normalHole = square(0.08)
    let maxOuter = square(0.30)
    let maxHole = square(0.10)
    let withHole = InflationReferenceGeometry(
        deflatedPositions: normalOuter + normalHole,
        normalPositions: normalOuter + normalHole,
        maxPositions: maxOuter + maxHole
    )
    let rings = [Ring(indices: [0, 1, 2, 3], role: .outer), Ring(indices: [4, 5, 6, 7], role: .hole)]
    let raw = withHole.positions(at: 0.75)
    let material = withHole.materialPositions(from: raw, at: 0.75, rings: rings, mode: .normalAreaAboveNormal)
    try expectNear(Geometry.netArea(positions: material, rings: rings), 0.20 * 0.20 - 0.08 * 0.08, tolerance: 1e-15, "hole must be subtracted from normalized net area")
    try expectNear(Geometry.netArea(positions: raw, rings: rings), 0.25 * 0.25 - 0.09 * 0.09, tolerance: 1e-15, "hole raw area remains independent")
}

private func testSeparatedInflationReferenceCoupledStep() throws {
    var (oldKernel, geometry) = try makeSeparatedReferenceSquare()
    var (newKernel, _) = try makeSeparatedReferenceSquare()
    let raw = geometry.positions(at: 0.75)
    let material = geometry.materialPositions(from: raw, at: 0.75, rings: oldKernel.reference.rings, mode: .normalAreaAboveNormal)
    let normalArea = Geometry.netArea(positions: material, rings: oldKernel.reference.rings)
    let rawArea = Geometry.netArea(positions: raw, rings: oldKernel.reference.rings)
    let lambdaSquared = rawArea / normalArea
    let expectedMaterialPressure = 20.0 * (1.0 - 1.0 / lambdaSquared)
    let triangles = oldKernel.reference.triangleConstraints
    func materialEnergy(_ scale: Double) -> Double {
        let positions = raw.map { $0 * scale }
        return triangles.reduce(0.0) { partial, triangle in
            partial + triangle.compressionResistantEvaluation(positions: positions, metric: triangle.metric(referencePositions: material))!.energy
        }
    }
    let epsilon = 1e-6
    let plusArea = rawArea * (1.0 + epsilon) * (1.0 + epsilon)
    let minusArea = rawArea * (1.0 - epsilon) * (1.0 - epsilon)
    try expectNear((materialEnergy(1.0 + epsilon) - materialEnergy(1.0 - epsilon)) / (plusArea - minusArea), expectedMaterialPressure, tolerance: 1e-9, "independent uniform-stretch formula gives the initial material pressure")

    let old = try oldKernel.stepGlobalMaterialExperiment(
        dt: 0.01, substeps: 1, gravity: .zero,
        areaCoupling: .sharedCavity, shapeEnergy: .compressionResistant
    )
    try expect(old.failure == nil, "old common-X coupled step must remain valid")
    try expect(oldKernel.state.positions.indices.allSatisfy { (oldKernel.state.positions[$0] - raw[$0]).length < 1e-13 }, "old common-X has zero internal force at raw reference")

    let new = try newKernel.stepGlobalMaterialExperiment(
        dt: 0.01, substeps: 1, gravity: .zero,
        areaCoupling: .sharedCavity, shapeEnergy: .compressionResistant,
        inflationReferenceMode: .normalAreaAboveNormal
    )
    try expect(new.failure == nil, "separated coupled step must remain valid")
    try expect(new.diagnostics.actualNetArea < rawArea - 1e-8, "separated material must contract from raw reference")
    try expect(new.diagnostics.constitutivePressure2D > 0.0, "contraction below raw area goal must produce positive cavity pressure")
    try expectNear(new.diagnostics.areaGoal, rawArea, tolerance: 1e-15, "coupled step must retain raw area goal")

    newKernel.state.positions = raw
    newKernel.state.velocities = Array(repeating: .zero, count: raw.count)
    let switched = try newKernel.stepGlobalMaterialExperiment(
        dt: 0.01, substeps: 1, gravity: .zero,
        areaCoupling: .sharedCavity, shapeEnergy: .compressionResistant
    )
    try expect(switched.failure == nil, "return to default reference mode must remain valid")
    try expect(newKernel.state.positions.indices.allSatisfy { (newKernel.state.positions[$0] - raw[$0]).length < 1e-13 }, "default mode must not retain the prior normalized metric")
}

private func testQuadraticAirDragEnergyGradientAndHessian() throws {
    let displacement = Vec2(x: 0.012, y: -0.019)
    let coefficient = 0.7
    let h = 0.04
    let evaluation = QuadraticAirDrag.evaluate(displacement: displacement, coefficient: coefficient, h: h)
    let epsilon = 1e-7
    let directions = [Vec2(x: 1.0, y: 0.0), Vec2(x: 0.0, y: 1.0)]
    for (index, direction) in directions.enumerated() {
        let plus = QuadraticAirDrag.evaluate(displacement: displacement + direction * epsilon, coefficient: coefficient, h: h)
        let minus = QuadraticAirDrag.evaluate(displacement: displacement - direction * epsilon, coefficient: coefficient, h: h)
        let finiteGradient = (plus.energy - minus.energy) / (2.0 * epsilon)
        try expectNear(finiteGradient, index == 0 ? evaluation.gradient.x : evaluation.gradient.y, tolerance: 1e-9, "drag energy gradient finite difference")
        let finiteHessianX = (plus.gradient.x - minus.gradient.x) / (2.0 * epsilon)
        let finiteHessianY = (plus.gradient.y - minus.gradient.y) / (2.0 * epsilon)
        try expectNear(finiteHessianX, index == 0 ? evaluation.hxx : evaluation.hxy, tolerance: 1e-7, "drag Hessian x finite difference")
        try expectNear(finiteHessianY, index == 0 ? evaluation.hxy : evaluation.hyy, tolerance: 1e-7, "drag Hessian y finite difference")
    }
    try expect(evaluation.hxx > 0.0 && evaluation.hyy > 0.0 && evaluation.hxx * evaluation.hyy - evaluation.hxy * evaluation.hxy >= 0.0, "drag Hessian must be PSD")
    let stationary = QuadraticAirDrag.evaluate(displacement: .zero, coefficient: coefficient, h: h)
    try expect(stationary.energy == 0.0 && stationary.gradient == .zero && stationary.hxx == 0.0 && stationary.hxy == 0.0 && stationary.hyy == 0.0, "zero velocity has no drag energy, force or Hessian")
}

private func makeAirDragTriangle(positions: [Vec2], triangleIndices: [[Int]], velocity: Vec2, mass: Double, totalDrag: Double) throws -> Kernel {
    let constraints = try triangleIndices.map { triangle in
        try TriangleShapeConstraint(i0: triangle[0], i1: triangle[1], i2: triangle[2], referencePositions: positions, shearModulusMu2D: 20.0)
    }
    let area = Geometry.signedArea(positions: positions, indices: [0, 1, 2])
    let reference = ReferenceShape(
        restPositions: positions,
        rings: [Ring(indices: [0, 1, 2], role: .outer)],
        distanceConstraints: [], angleConstraints: [],
        fillCurve: FillCurve(deflatedArea: area, normalArea: area, maxArea: area),
        neck: nil, triangleConstraints: constraints
    )
    return try Kernel(
        state: ParticleState(positions: positions, velocities: Array(repeating: velocity, count: positions.count), inverseMasses: Array(repeating: 1.0 / mass, count: positions.count)),
        reference: reference,
        parameters: KernelParameters(dampingRate: 0.0, airDragCoefficient: totalDrag)
    )
}

private func testQuadraticAirDragRefinementAndImplicitTranslation() throws {
    let normal = [Vec2(x: 0.0, y: 0.0), Vec2(x: 0.2, y: 0.0), Vec2(x: 0.0, y: 0.2)]
    let centroid = (normal[0] + normal[1] + normal[2]) / 3.0
    let refined = normal + [centroid]
    let velocity = Vec2(x: 2.0, y: -1.0)
    let totalDrag = 0.6
    let coarseKernel = try makeAirDragTriangle(positions: normal, triangleIndices: [[0, 1, 2]], velocity: velocity, mass: 0.2, totalDrag: totalDrag)
    let refinedKernel = try makeAirDragTriangle(positions: refined, triangleIndices: [[0, 1, 3], [1, 2, 3], [2, 0, 3]], velocity: velocity, mass: 0.2, totalDrag: totalDrag)
    let expectedForce = velocity * (-totalDrag * velocity.length)
    for kernel in [coarseKernel, refinedKernel] {
        let sum = kernel.airDragCoefficients.reduce(0.0, +)
        let force = kernel.airDragCoefficients.reduce(Vec2.zero) { $0 - velocity * ($1 * velocity.length) }
        try expectNear(sum, totalDrag, tolerance: 1e-14, "normal area shares must preserve total drag under interior refinement")
        try expectNear((force - expectedForce).length, 0.0, tolerance: 1e-14, "equal velocity total force must not depend on point count")
    }

    for h in [0.02, 0.08] {
        var kernel = try makeAirDragTriangle(positions: normal, triangleIndices: [[0, 1, 2]], velocity: velocity, mass: 0.2, totalDrag: totalDrag)
        let nodeCoefficient = totalDrag / 3.0
        let initialSpeed = velocity.length
        let expectedSpeed = 2.0 * initialSpeed / (1.0 + sqrt(1.0 + 4.0 * nodeCoefficient * h * initialSpeed / 0.2))
        let expectedVelocity = velocity * (expectedSpeed / initialSpeed)
        let result = try kernel.stepGlobalMaterialExperiment(dt: h, substeps: 1, gravity: .zero, shapeEnergy: .compressionResistant)
        try expect(result.failure == nil && (result.stopReason == .completed || result.stopReason == .converged), "implicit drag triangle must solve")
        for vertex in normal.indices {
            try expectNear((kernel.state.velocities[vertex] - expectedVelocity).length, 0.0, tolerance: 1e-7, "two-duration implicit speed must match independent scalar equation")
            try expectNear((kernel.state.positions[vertex] - normal[vertex] - expectedVelocity * h).length, 0.0, tolerance: 1e-9, "triangle must translate without strain")
        }
        print("AIR-DRAG h=\(h) expectedVelocity=(\(expectedVelocity.x),\(expectedVelocity.y)) actualVelocity=(\(kernel.state.velocities[0].x),\(kernel.state.velocities[0].y))")
    }

    var stationary = try makeAirDragTriangle(positions: normal, triangleIndices: [[0, 1, 2]], velocity: .zero, mass: 0.2, totalDrag: totalDrag)
    var stationaryControl = try makeAirDragTriangle(positions: normal, triangleIndices: [[0, 1, 2]], velocity: .zero, mass: 0.2, totalDrag: 0.0)
    let result = try stationary.stepGlobalMaterialExperiment(dt: 0.08, substeps: 1, gravity: .zero, shapeEnergy: .compressionResistant)
    let control = try stationaryControl.stepGlobalMaterialExperiment(dt: 0.08, substeps: 1, gravity: .zero, shapeEnergy: .compressionResistant)
    try expect(result.failure == nil, "stationary drag fixture must remain valid")
    try expect(control.failure == nil, "stationary zero-drag control must remain valid")
    for vertex in normal.indices {
        try expectNear((stationary.state.positions[vertex] - stationaryControl.state.positions[vertex]).length, 0.0, tolerance: 1e-14, "air drag must not change the stationary material solve")
    }
}

private func testFrozenMaterialDissipationDifferentialAndWork() throws {
    let reference = [Vec2.zero, Vec2(x: 1.0, y: 0.0), Vec2(x: 0.0, y: 1.0)]
    let triangle = try TriangleShapeConstraint(i0: 0, i1: 1, i2: 2, referencePositions: reference, shearModulusMu2D: 5.0)
    let metric = triangle.metric(referencePositions: reference)
    let start = [Vec2(x: 0.1, y: -0.05), Vec2(x: 1.12, y: 0.08), Vec2(x: 0.18, y: 0.94)]
    let current = [Vec2(x: 0.11, y: -0.04), Vec2(x: 1.17, y: 0.10), Vec2(x: 0.21, y: 1.01)]
    let h = 0.08
    let tau = 0.3
    let weight = 5.0 * tau * 0.5 / h
    func independentEnergy(_ points: [Vec2]) -> Double {
        let f01 = start[1] - start[0]
        let f02 = start[2] - start[0]
        let df1 = points[1] - points[0] - f01
        let df2 = points[2] - points[0] - f02
        let residuals = [Vec2.dot(f01, df1), Vec2.dot(f02, df2), (Vec2.dot(f01, df2) + Vec2.dot(f02, df1)) / sqrt(2.0)]
        return 0.5 * weight * residuals.reduce(0.0) { $0 + $1 * $1 }
    }
    func analyticGradient(_ points: [Vec2]) -> [Double] {
        let evaluation = triangle.frozenStrainRate(start: start, positions: points, metric: metric)
        var result = Array(repeating: 0.0, count: 6)
        for row in 0..<3 {
            for vertex in 0..<3 {
                result[2 * vertex] += weight * evaluation.residuals[row] * evaluation.gradients[row][vertex].x
                result[2 * vertex + 1] += weight * evaluation.residuals[row] * evaluation.gradients[row][vertex].y
            }
        }
        return result
    }
    let evaluation = triangle.frozenStrainRate(start: start, positions: current, metric: metric)
    var hessian = Array(repeating: Array(repeating: 0.0, count: 6), count: 6)
    for row in 0..<3 {
        let jacobian = (0..<3).flatMap { vertex in [evaluation.gradients[row][vertex].x, evaluation.gradients[row][vertex].y] }
        for i in 0..<6 { for j in 0..<6 { hessian[i][j] += weight * jacobian[i] * jacobian[j] } }
    }
    let epsilon = 1e-6
    let gradient = analyticGradient(current)
    for dof in 0..<6 {
        var plus = current
        var minus = current
        if dof % 2 == 0 { plus[dof / 2].x += epsilon; minus[dof / 2].x -= epsilon }
        else { plus[dof / 2].y += epsilon; minus[dof / 2].y -= epsilon }
        try expectNear((independentEnergy(plus) - independentEnergy(minus)) / (2.0 * epsilon), gradient[dof], tolerance: 1e-9, "frozen strain-rate energy gradient")
        let plusGradient = analyticGradient(plus)
        let minusGradient = analyticGradient(minus)
        for other in 0..<6 {
            try expectNear((plusGradient[other] - minusGradient[other]) / (2.0 * epsilon), hessian[other][dof], tolerance: 1e-9, "frozen strain-rate exact Hessian")
            try expectNear(hessian[other][dof], hessian[dof][other], tolerance: 1e-12, "frozen strain-rate Hessian symmetry")
        }
    }
    for direction in [[1.0, -2.0, 0.3, 1.1, -0.8, 0.5], [0.0, 1.0, -1.0, 0.0, 2.0, -1.0]] {
        let quadratic = (0..<6).reduce(0.0) { sum, i in sum + direction[i] * (0..<6).reduce(0.0) { $0 + hessian[i][$1] * direction[$1] } }
        try expect(quadratic >= -1e-12, "frozen strain-rate Hessian must be PSD")
    }
    try expect(analyticGradient(start).allSatisfy { $0 == 0.0 }, "stationary material has no viscosity")
    let changedMetric = triangle.metric(referencePositions: [Vec2.zero, Vec2(x: 1.2, y: 0.1), Vec2(x: -0.1, y: 0.9)])
    let unchangedPositions = triangle.frozenStrainRate(start: start, positions: start, metric: changedMetric)
    try expect(unchangedPositions.residuals.allSatisfy { $0 == 0.0 }, "changing the common material reference must not create motion")
    let angle = 0.6
    let c = cos(angle)
    let s = sin(angle)
    let rotated = [Vec2.zero, Vec2(x: c, y: s), Vec2(x: -s, y: c)]
    let rotation = triangle.frozenStrainRate(start: reference, positions: rotated, metric: metric)
    let rotationNormSquared = rotation.residuals.reduce(0.0) { $0 + $1 * $1 }
    try expectNear(rotationNormSquared, 2.0 * (c - 1.0) * (c - 1.0), tolerance: 1e-14, "finite rotation has the documented fourth-order discretization cost")
    let infinitesimalRotation = [Vec2.zero, Vec2(x: 1.0, y: 0.2), Vec2(x: -0.2, y: 1.0)]
    let translated = infinitesimalRotation.map { $0 + Vec2(x: 0.4, y: -0.3) }
    let rigidRate = triangle.frozenStrainRate(start: reference, positions: translated, metric: metric)
    try expect(rigidRate.residuals.allSatisfy { abs($0) < 1e-15 }, "translation and instantaneous rotation lie in the frozen operator nullspace")

    let compressedRotation = [Vec2.zero, Vec2(x: 0.4, y: 0.8 * sqrt(3.0) / 2.0), Vec2(x: -0.8 * sqrt(3.0) / 2.0, y: 0.4)]
    let greenResidual = 0.5 * (0.8 * 0.8 - 1.0)
    let greenEndpointProjection = 2.0 * greenResidual * (0.8 * 0.8 - 0.4)
    try expectNear(-greenEndpointProjection, 0.0864, tolerance: 1e-14, "rejected finite-Green endpoint force performs positive work")
    let frozen = triangle.frozenStrainRate(start: reference, positions: compressedRotation, metric: metric)
    let frozenNormSquared = frozen.residuals.reduce(0.0) { $0 + $1 * $1 }
    try expectNear(-frozenNormSquared, -0.72, tolerance: 1e-14, "frozen operator has negative discrete work on the same path")
    try expectNear(1.0 - 1.2 * (5.0 / 7.0) + 0.84 * (5.0 / 7.0) * (5.0 / 7.0), 4.0 / 7.0, tolerance: 1e-14, "rejected path stays noninverted")
}

private func testFrozenMaterialDissipationImplicitStretch() throws {
    let normal = [Vec2.zero, Vec2(x: 1.0, y: 0.0), Vec2(x: 0.0, y: 1.0)]
    let q0 = 1.14
    let v0 = 0.4
    let mass = 0.2
    let mu = 5.0
    let tau = 0.3
    let alpha = 0.05
    func scalarGradient(_ q: Double, h: Double, tau: Double) -> Double {
        mass * (q - q0 - h * v0) / (h * h)
            + mu * 0.5 * (q - 1.0 / q)
            + (q - 1.0) / (4.0 * alpha)
            + mu * tau * 0.5 * q0 * q0 * (q - q0) / h
    }
    func independentRoot(h: Double, tau: Double) -> Double {
        var lower = 0.5
        var upper = 1.6
        for _ in 0..<100 {
            let middle = 0.5 * (lower + upper)
            if scalarGradient(middle, h: h, tau: tau) < 0.0 { lower = middle }
            else { upper = middle }
        }
        return 0.5 * (lower + upper)
    }
    func makeKernel(tau: Double) throws -> Kernel {
        let shape = try TriangleShapeConstraint(i0: 0, i1: 1, i2: 2, referencePositions: normal, shearModulusMu2D: mu)
        let area = try TriangleAreaConstraint(i0: 0, i1: 1, i2: 2, deflatedArea: 0.5, normalArea: 0.5, maxArea: 0.5)
        let reference = ReferenceShape(
            restPositions: normal, rings: [Ring(indices: [0, 1, 2], role: .outer)],
            distanceConstraints: [], angleConstraints: [], fillCurve: FillCurve(deflatedArea: 0.5, normalArea: 0.5, maxArea: 0.5),
            neck: nil, triangleConstraints: [shape], triangleAreaConstraints: [area]
        )
        return try Kernel(
            state: ParticleState(positions: [normal[0], normal[1], Vec2(x: 0.0, y: q0)], velocities: [.zero, .zero, Vec2(x: 0.0, y: v0)], inverseMasses: [0.0, 0.0, 1.0 / mass]),
            reference: reference, parameters: KernelParameters(areaCompliance: alpha, dampingRate: 0.0, materialRelaxationTime: tau)
        )
    }
    for h in [0.05, 0.12] {
        var kernel = try makeKernel(tau: tau)
        let expected = independentRoot(h: h, tau: tau)
        let result = try kernel.stepGlobalMaterialExperiment(dt: h, substeps: 1, gravity: .zero, shapeEnergy: .compressionResistant)
        try expect(result.failure == nil && (result.stopReason == .completed || result.stopReason == .converged), "implicit material stretch must solve")
        try expectNear(kernel.state.positions[2].y, expected, tolerance: 1e-7, "coupled step must match independent scalar root at both h")
        try expectNear(kernel.state.positions[2].x, 0.0, tolerance: 1e-10, "single-axis stretch must not create lateral motion")
        print("MATERIAL-VISCOSITY h=\(h) expectedQ=\(expected) actualQ=\(kernel.state.positions[2].y)")
    }
    var stationary = try makeKernel(tau: tau)
    var control = try makeKernel(tau: 0.0)
    stationary.state.positions[2] = normal[2]
    control.state.positions[2] = normal[2]
    stationary.state.velocities[2] = .zero
    control.state.velocities[2] = .zero
    let stationaryResult = try stationary.stepGlobalMaterialExperiment(dt: 0.05, substeps: 1, gravity: .zero, shapeEnergy: .compressionResistant)
    let controlResult = try control.stepGlobalMaterialExperiment(dt: 0.05, substeps: 1, gravity: .zero, shapeEnergy: .compressionResistant)
    try expect(stationaryResult.failure == nil && controlResult.failure == nil, "stationary comparison must solve")
    try expectNear(stationary.state.positions[2].y, control.state.positions[2].y, tolerance: 1e-7, "zero viscosity at rest should not change the static force")
}

@main
private enum KernelTestMain {
    static func main() {
        let tests: [(String, () throws -> Void)] = [
            ("net area subtracts holes", testNetAreaSubtractsHoleIndependentOfWinding),
            ("boundary CCD moving analytic pair", testBoundaryCCDMovingEdgesAnalyticTimeAndPair),
            ("boundary CCD midstep crossing", testBoundaryCCDDetectsMidstepCrossingWithSeparatedEndpoints),
            ("boundary CCD collinear slide", testBoundaryCCDDetectsCollinearSlideIn),
            ("boundary CCD separated parallel", testBoundaryCCDIgnoresSeparatedParallelMotion),
            ("boundary CCD adjacent exclusion", testBoundaryCCDExcludesTopologicallyAdjacentEdges),
            ("static segment dimensioned tolerance", testStaticSegmentIntersectionUsesDimensionedTolerance),
            ("self-contact barrier math", testSelfContactBarrierDerivativesAndBalance),
            ("self-contact near-zero interior gradient", testSelfContactNearZeroInteriorDistanceGradientPrecision),
            ("contact geometric curvature cross derivative", testContactGeometricCurvatureMatchesIndependentCrossDerivative),
            ("contact geometric curvature free DOF and endpoints", testContactGeometricCurvatureRespectsFreeDOFAndEndpoints),
            ("area-weighted self-contact math", testAreaWeightedSelfContactBarrierScaleAndBalance),
            ("discrete compliance normalization", testComplianceUsesDiscreteLengthNormalization),
            ("fill changes only area goal", testFillChangesOnlyAreaGoal),
            ("area pressure and multiplier sign", testAreaPressureAndSolverMultiplierHaveSameSign),
            ("static reference area goal follows fill", testStaticReferenceAreaGoalStillFollowsFill),
            ("hole pressure gradient", testAreaGradientMovesHoleInward),
            ("signed angle correction", testSignedAngleConstraintReducesError),
            ("regular polygon pressure oracle", testRegularPolygonStaticPressureOracle),
            ("neck metrics rotation invariance", testNeckMetricsRotateWithBody),
            ("grab fixed point and ground", testGrabFixedPointAndGroundShareSolveLoop),
            ("knot solved in material loop", testKnotDistanceSolvedAsMaterialConstraint),
            ("crossed ring failure", testCrossedRingIsReportedAsFailure),
            ("hole boundary contact failure", testHoleTouchingOuterIsReportedAsFailure),
            ("collapsed non-ring constraint failure", testCollapsedNonRingConstraintsAreReportedAsFailure),
            ("tension-only membrane and bilateral knot", testTensionOnlyMembraneAndBilateralKnotEdges),
            ("angle force fill smoothstep", testAngleShapeForceFollowsFillSmoothstep),
            ("triangle shape math and response", testTriangleShapeConstraintMathAndResponse),
            ("triangle compression divergence", testTriangleCompressionEnergyDivergesTowardCollapse),
            ("global compression material selection", testGlobalCompressionMaterialSelection),
            ("triangle area math and identities", testTriangleAreaGradientEnergyAndPressureIdentities),
            ("feasible area step root math", testFeasibleAreaStepMath),
            ("feasible step lambda scaling", testFeasibleStepScalesAreaLambdaWithPositionUpdate),
            ("internal triangle reflection failure", testInternalTriangleReflectionFailsWithUnchangedOuterBoundary),
            ("common inflation reference consistency", testCommonInflationReferenceConsistencyAndNormalIdentity),
            ("inflation reference path reflection", testInflationReferenceRejectsInteriorReflection),
            ("global material spring inertia and fixed DOF", testGlobalMaterialSpringInertiaAndFixedDOF),
            ("global material static state", testGlobalMaterialStaticStateDoesNotMove),
            ("global material submicron correction stop", testGlobalMaterialSubMicronCorrectionAppliesBeforeStopping),
            ("global material submicron free motion", testGlobalMaterialSubMicronFreeMotionPreservesVelocity),
            ("global self-contact gradient response", testGlobalSelfContactGradientMovesNearVertexOutward),
            ("global area-weighted self-contact response", testGlobalAreaWeightedSelfContactUsesScaledEnergyGradient),
            ("global self-contact active-set exit", testGlobalSelfContactActiveSetCanExit),
            ("global self-contact CCD", testGlobalSelfContactCCDStopsMidstepCrossing),
            ("global material unsupported rows", testGlobalMaterialExperimentRejectsUnsupportedRows),
            ("global sparse inactive tension slots", testGlobalSparsePatternKeepsInactiveTensionSlots),
            ("shared cavity rank-one analytic triangle", testSharedCavityAreaRankOneAnalyticTriangle),
            ("shared cavity pressure far-boundary work", testSharedCavityCompressionChangesPressureAndFarBoundaryWork),
            ("contact and shared-area low-rank direct match", testContactAndSharedAreaLowRankSolveMatchesDirectAssembly),
            ("contact curvature and shared-area direct match", testContactCurvatureAndSharedAreaSolveMatchesDirectAssembly),
            ("boundary-integrated split and interior independence", testBoundaryIntegratedSplitAndInteriorIndependence),
            ("boundary-integrated concave derivatives and PSD", testBoundaryIntegratedConcaveEnergyGradientAndCurvature),
            ("boundary-integrated Schur and dense direction", testBoundaryIntegratedSchurMatchesIndependentDenseSystem),
            ("separated inflation material reference and raw goal", testSeparatedInflationReferenceGeometryAndRawGoal),
            ("separated inflation coupled response and mode reset", testSeparatedInflationReferenceCoupledStep),
            ("quadratic air drag differential", testQuadraticAirDragEnergyGradientAndHessian),
            ("quadratic air drag refinement and implicit translation", testQuadraticAirDragRefinementAndImplicitTranslation),
            ("frozen material dissipation differential and work", testFrozenMaterialDissipationDifferentialAndWork),
            ("frozen material dissipation implicit stretch", testFrozenMaterialDissipationImplicitStretch),
        ]

        var failures = 0
        for (name, test) in tests {
            do {
                try test()
                print("PASS \(name)")
            } catch {
                failures += 1
                print("FAIL \(name): \(error)")
            }
        }
        print("RESULT passed=\(tests.count - failures) failed=\(failures) total=\(tests.count)")
        if failures > 0 { exit(1) }
    }
}
