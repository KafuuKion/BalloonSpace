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

@main
private enum KernelTestMain {
    static func main() {
        let tests: [(String, () throws -> Void)] = [
            ("net area subtracts holes", testNetAreaSubtractsHoleIndependentOfWinding),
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
            ("triangle area math and identities", testTriangleAreaGradientEnergyAndPressureIdentities),
            ("feasible area step root math", testFeasibleAreaStepMath),
            ("feasible step lambda scaling", testFeasibleStepScalesAreaLambdaWithPositionUpdate),
            ("internal triangle reflection failure", testInternalTriangleReflectionFailsWithUnchangedOuterBoundary),
            ("common inflation reference consistency", testCommonInflationReferenceConsistencyAndNormalIdentity),
            ("inflation reference path reflection", testInflationReferenceRejectsInteriorReflection),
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
