import Foundation
import Accelerate

// Decision 272 world-contact math gates W1-W26. Build (from behavior-prototype):
// swiftc -swift-version 6 -O -warnings-as-errors -framework Accelerate Kernel.swift World.swift WorldTests.swift \
//   probe/AssetAdapter.swift probe/Metrics.swift candidate-local-inflation/CandidateLocalInflationAdapter.swift \
//   candidate-shared-inflation-reference/SharedInflationAdapter.swift -o world-tests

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

private func relative(_ difference: Double, _ scale: Double) -> Double { scale > 0.0 ? difference / scale : difference }

private enum Paths {
    static let prototype = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    static let root = prototype.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    static let assets = root.appendingPathComponent("Resources/meshes")
    static let notesMass = prototype.appendingPathComponent("physics-1x-mass-drag-audit/notes-normal-asset-values.json")
}

private func loadAsset(_ name: String) throws -> ProbeAsset {
    try AssetAdapter.load(Paths.assets.appendingPathComponent("\(name).balloonmesh"))
}

private struct LCG {
    var state: UInt64
    mutating func next() -> Double {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Double(state >> 11) / Double(1 << 53)
    }
}

private let hContact = SelfContactBarrier.activationDistance

// MARK: Fixtures

/// Face-only 271 construction of a real asset: shared inflation reference, knot distance rows only, normal material state.
private func assetKernel(
    _ asset: ProbeAsset, positions: [Vec2]? = nil, velocity: Vec2 = .zero, totalMass: Double? = nil,
    airDrag: Double = 0.0, tau: Double = 0.04, muScale: Double = 1.0, fixed: [Int] = []
) throws -> Kernel {
    let original = try asset.makeSharedInflationReference()
    var reference = original
    reference.distanceConstraints = original.distanceConstraints.filter { $0.region == .knot }
    if muScale != 1.0 {
        reference.triangleConstraints = try reference.triangleConstraints.map {
            try TriangleShapeConstraint(i0: $0.i0, i1: $0.i1, i2: $0.i2, referencePositions: asset.materialNormal, shearModulusMu2D: $0.shearModulusMu2D * muScale)
        }
    }
    var state = asset.makeMaterialState(frame: .normal)
    if let positions { state.positions = positions; state.previousPositions = positions }
    if let totalMass {
        let latexMass = asset.materialMasses.reduce(0.0, +)
        for vertex in state.inverseMasses.indices { state.inverseMasses[vertex] *= latexMass / totalMass }
    }
    state.velocities = Array(repeating: velocity, count: state.positions.count)
    for vertex in fixed { state.inverseMasses[vertex] = 0.0 }
    return try Kernel(state: state, reference: reference, parameters: KernelParameters(dampingRate: 0.0, airDragCoefficient: airDrag, materialRelaxationTime: tau))
}

/// Star polygon triangulated as a fan from `center` (appended as the last particle); rest = current positions.
private func fanKernel(
    boundary: [Vec2], center: Vec2, mu: Double = 1.0, mass: Double = 1e-9, velocities: [Vec2]? = nil,
    fixed: Set<Int> = [], airDrag: Double = 0.0, tau: Double = 0.0, rest: [Vec2]? = nil
) throws -> Kernel {
    let positions = boundary + [center]
    let restPositions = rest ?? positions
    let c = boundary.count
    let triangles = try (0..<c).map { i in
        try TriangleShapeConstraint(i0: i, i1: (i + 1) % c, i2: c, referencePositions: restPositions, shearModulusMu2D: mu)
    }
    let area = Geometry.signedArea(positions: restPositions, indices: Array(0..<c))
    let reference = ReferenceShape(
        restPositions: restPositions, rings: [Ring(indices: Array(0..<c), role: .outer)],
        distanceConstraints: [], angleConstraints: [],
        fillCurve: FillCurve(deflatedArea: abs(area), normalArea: abs(area), maxArea: abs(area)),
        neck: nil, triangleConstraints: triangles
    )
    let inverseMasses = positions.indices.map { fixed.contains($0) ? 0.0 : 1.0 / mass }
    return try Kernel(
        state: ParticleState(positions: positions, velocities: velocities ?? Array(repeating: .zero, count: positions.count), inverseMasses: inverseMasses),
        reference: reference,
        parameters: KernelParameters(dampingRate: 0.0, airDragCoefficient: airDrag, materialRelaxationTime: tau)
    )
}

/// Annulus body: outer and hole rings of `count` vertices, triangulated as a quad strip.
private func annulusKernel(center: Vec2, outerRadius: Double, innerRadius: Double, count: Int, mu: Double = 1.0) throws -> Kernel {
    var positions: [Vec2] = []
    for k in 0..<count {
        let angle = 2.0 * Double.pi * Double(k) / Double(count)
        positions.append(center + Vec2(x: cos(angle), y: sin(angle)) * outerRadius)
    }
    for k in 0..<count {
        let angle = 2.0 * Double.pi * Double(k) / Double(count)
        positions.append(center + Vec2(x: cos(angle), y: sin(angle)) * innerRadius)
    }
    var triangles: [TriangleShapeConstraint] = []
    for k in 0..<count {
        let o0 = k, o1 = (k + 1) % count, i0 = count + k, i1 = count + (k + 1) % count
        triangles.append(try TriangleShapeConstraint(i0: o0, i1: o1, i2: i1, referencePositions: positions, shearModulusMu2D: mu))
        triangles.append(try TriangleShapeConstraint(i0: o0, i1: i1, i2: i0, referencePositions: positions, shearModulusMu2D: mu))
    }
    let area = Geometry.netArea(positions: positions, rings: [Ring(indices: Array(0..<count), role: .outer), Ring(indices: Array(count..<(2 * count)), role: .hole)])
    let reference = ReferenceShape(
        restPositions: positions,
        rings: [Ring(indices: Array(0..<count), role: .outer), Ring(indices: Array(count..<(2 * count)), role: .hole)],
        distanceConstraints: [], angleConstraints: [],
        fillCurve: FillCurve(deflatedArea: area, normalArea: area, maxArea: area), neck: nil, triangleConstraints: triangles
    )
    return try Kernel(
        state: ParticleState(positions: positions, velocities: Array(repeating: .zero, count: positions.count), inverseMasses: Array(repeating: 1e3, count: positions.count)),
        reference: reference, parameters: KernelParameters(dampingRate: 0.0)
    )
}

private func circle(center: Vec2, radius: Double, count: Int) -> [Vec2] {
    (0..<count).map { k in
        let angle = 2.0 * Double.pi * Double(k) / Double(count)
        return center + Vec2(x: cos(angle), y: sin(angle)) * radius
    }
}

/// Decision 266 concave notch (KernelTests Schur fixture): vertex 5 sits 0.5h above the V vertex 1; a floating triangle
/// carries the material modulus.
private func notchPositions(offset: Vec2 = .zero) -> [Vec2] {
    let boundary = [
        Vec2(x: -1, y: 1), Vec2(x: 0, y: 0), Vec2(x: 1, y: 1), Vec2(x: 4, y: 4),
        Vec2(x: 4, y: 8), Vec2(x: 0, y: 0.5), Vec2(x: -4, y: 8), Vec2(x: -4, y: 4),
    ].map { $0 * hContact + offset }
    return boundary + [Vec2(x: 2e-4, y: 2e-4), Vec2(x: 3e-4, y: 2e-4), Vec2(x: 2e-4, y: 3e-4)].map { $0 + offset }
}

private func notchKernel(offset: Vec2 = .zero, velocities: [Vec2]? = nil, mass: Double = 1e-9, areaCoupling: Bool = false) throws -> Kernel {
    let positions = notchPositions(offset: offset)
    let ring = Ring(indices: Array(0..<8), role: .outer)
    let shape = try TriangleShapeConstraint(i0: 8, i1: 9, i2: 10, referencePositions: positions, shearModulusMu2D: 1.0)
    let area = Geometry.netArea(positions: positions, rings: [ring])
    let reference = ReferenceShape(
        restPositions: positions, rings: [ring], distanceConstraints: [], angleConstraints: [],
        fillCurve: FillCurve(deflatedArea: area, normalArea: area, maxArea: area), neck: nil, triangleConstraints: [shape]
    )
    return try Kernel(
        state: ParticleState(positions: positions, velocities: velocities ?? Array(repeating: .zero, count: positions.count), inverseMasses: Array(repeating: 1.0 / mass, count: positions.count)),
        reference: reference, parameters: KernelParameters(dampingRate: 0.0, airDragCoefficient: areaCoupling ? 1e-12 : 0.0, materialRelaxationTime: areaCoupling ? 0.04 : 0.0)
    )
}

private func denseSolve(_ matrix: [[Double]], _ rhs: [Double]) -> [Double] {
    var a = matrix
    var b = rhs
    let n = b.count
    for pivot in 0..<n {
        let largest = (pivot..<n).max { abs(a[$0][pivot]) < abs(a[$1][pivot]) }!
        a.swapAt(pivot, largest)
        b.swapAt(pivot, largest)
        for row in (pivot + 1)..<n {
            let factor = a[row][pivot] / a[pivot][pivot]
            if factor == 0.0 { continue }
            for column in pivot..<n { a[row][column] -= factor * a[pivot][column] }
            b[row] -= factor * b[pivot]
        }
    }
    var x = Array(repeating: 0.0, count: n)
    for row in (0..<n).reversed() {
        var value = b[row]
        for column in (row + 1)..<n { value -= a[row][column] * x[column] }
        x[row] = value / a[row][row]
    }
    return x
}

/// Cyclic two-sided Jacobi, independent of the kernel's largest-pivot Jacobi; returns eigenvalues and column vectors.
private func symmetricEigen(_ matrix: [[Double]]) -> (values: [Double], vectors: [[Double]]) {
    let n = matrix.count
    var a = matrix
    var v = (0..<n).map { row in (0..<n).map { row == $0 ? 1.0 : 0.0 } }
    let scale = matrix.flatMap { $0 }.reduce(0.0) { max($0, abs($1)) }
    for _ in 0..<200 {
        var off = 0.0
        for p in 0..<n { for q in (p + 1)..<n { off = max(off, abs(a[p][q])) } }
        if off <= 1e-15 * scale { break }
        for p in 0..<n {
            for q in (p + 1)..<n where a[p][q] != 0.0 {
                let theta = (a[q][q] - a[p][p]) / (2.0 * a[p][q])
                let t = (theta >= 0.0 ? 1.0 : -1.0) / (abs(theta) + sqrt(theta * theta + 1.0))
                let c = 1.0 / sqrt(t * t + 1.0)
                let s = t * c
                for k in 0..<n {
                    let kp = a[k][p], kq = a[k][q]
                    a[k][p] = c * kp - s * kq
                    a[k][q] = s * kp + c * kq
                }
                for k in 0..<n {
                    let pk = a[p][k], qk = a[q][k]
                    a[p][k] = c * pk - s * qk
                    a[q][k] = s * pk + c * qk
                }
                for k in 0..<n {
                    let kp = v[k][p], kq = v[k][q]
                    v[k][p] = c * kp - s * kq
                    v[k][q] = s * kp + c * kq
                }
            }
        }
    }
    return ((0..<n).map { a[$0][$0] }, v)
}

private func psdProjection(_ matrix: [[Double]]) -> [[Double]] {
    let n = matrix.count
    let spectrum = symmetricEigen(matrix)
    let magnitude = spectrum.values.reduce(0.0) { max($0, abs($1)) }
    var result = Array(repeating: Array(repeating: 0.0, count: n), count: n)
    for column in 0..<n where spectrum.values[column] > 1e-12 * magnitude {
        for i in 0..<n { for j in 0..<n { result[i][j] += spectrum.values[column] * spectrum.vectors[i][column] * spectrum.vectors[j][column] } }
    }
    return result
}

/// Dense PSD matrix Sum_r s_r v_r v_r^T of contact spectral rows, restricted to `dofs`.
private func rowMatrix(_ rows: [BoundaryIntegratedSpectralRow], dofs: [Int]) -> [[Double]] {
    let local = Dictionary(uniqueKeysWithValues: dofs.enumerated().map { ($0.element, $0.offset) })
    var result = Array(repeating: Array(repeating: 0.0, count: dofs.count), count: dofs.count)
    for row in rows {
        for (i, di) in row.dofs.enumerated() {
            guard let a = local[di] else { continue }
            for (j, dj) in row.dofs.enumerated() {
                guard let b = local[dj] else { continue }
                result[a][b] += row.secondDerivative * row.values[i] * row.values[j]
            }
        }
    }
    return result
}

private func maxAbs(_ matrix: [[Double]]) -> Double { matrix.flatMap { $0 }.reduce(0.0) { max($0, abs($1)) } }
private func maxAbsDifference(_ a: [[Double]], _ b: [[Double]]) -> Double {
    zip(a.flatMap { $0 }, b.flatMap { $0 }).reduce(0.0) { max($0, abs($1.0 - $1.1)) }
}

private func reconstructGradient(_ contribution: BoundaryIntegratedContribution) -> [Double] {
    var result = contribution.baseGradient
    for row in contribution.rows {
        for (local, dof) in row.dofs.enumerated() { result[dof] += row.firstDerivative * row.values[local] }
    }
    return result
}

/// Two real round bodies: B is A shifted right by its width plus 4 mm and up by 3.1 mm; the facing boundary vertices
/// within 20 mm of the midline are flattened onto two parallel vertical lines with pseudo-random gaps so that every
/// flattened vertex is within h of the other body. Only the contact functions are evaluated on this configuration.
private func flattenedRoundPatch(_ asset: ProbeAsset, seed: UInt64 = 7) -> (a: [Vec2], b: [Vec2]) {
    let base = asset.materialNormal
    let outer = asset.rings[0].indices
    let maxX = outer.map { base[$0].x }.max()!
    let minX = outer.map { base[$0].x }.min()!
    let shift = Vec2(x: maxX - minX + 0.004, y: 0.0031)
    var a = base
    var b = base.map { $0 + shift }
    let midline = maxX + 0.002
    var random = LCG(state: seed)
    for vertex in outer {
        if a[vertex].x > midline - 0.02 { a[vertex].x = midline - hContact * (0.1 + 0.35 * random.next()) }
        if b[vertex].x < midline + 0.02 { b[vertex].x = midline + hContact * (0.1 + 0.35 * random.next()) }
    }
    return (a, b)
}

private func notesMassInput() throws -> (totalMass: Double, airDrag: Double) {
    let input = try JSONSerialization.jsonObject(with: Data(contentsOf: Paths.notesMass)) as! [String: Any]
    let totalMass = (input["standard_inertial_mass_total_kg"] as! NSNumber).doubleValue
    let normalArea = (input["normal_net_area_m2"] as! NSNumber).doubleValue
    let airDrag = 0.5 * (input["default_air_density_kg_m3"] as! NSNumber).doubleValue * 0.47 * normalArea
    return (totalMass, airDrag)
}

// MARK: W1 single-body World equals Kernel

private func compareBitwise(_ kernel: Kernel, _ world: World, label: String, substep: Int) throws -> Double {
    let a = kernel.state
    let b = world.bodies[0].kernel.state
    var maxDifference = 0.0
    var mismatches = 0
    for index in a.positions.indices {
        if a.positions[index] != b.positions[index] || a.velocities[index] != b.velocities[index] { mismatches += 1 }
        maxDifference = max(maxDifference, (a.positions[index] - b.positions[index]).length, (a.velocities[index] - b.velocities[index]).length)
    }
    try expect(mismatches == 0, "\(label) substep \(substep): \(mismatches) particles differ, max difference \(maxDifference)")
    return maxDifference
}

private func testW1SingleBodyWorldMatchesKernel() throws {
    // (i) concave notch with active boundary-integrated self contact, CCD-limited steps.
    var random = LCG(state: 3)
    var velocities = (0..<11).map { _ in Vec2(x: (random.next() - 0.5) * 2e-4, y: (random.next() - 0.5) * 2e-4) }
    velocities[5] = Vec2(x: 0.0, y: -1.5e-3)
    var kernelA = try notchKernel(velocities: velocities)
    var worldA = try World(bodies: [kernelA], configuration: WorldConfiguration(areaCoupling: .localCells, shapeEnergy: .scaleInvariantShear, newtonStart: .committedStart))
    var notchReasons: [String] = []
    var notchSelfRows = 0
    for substep in 0..<6 {
        let k = try kernelA.stepGlobalMaterialExperiment(dt: 1.0 / 240.0, substeps: 1, gravity: Vec2(x: 0.0, y: -0.01), areaCoupling: .localCells, selfContact: .boundaryIntegratedBarrier, shapeEnergy: .scaleInvariantShear)
        let w = worldA.step(dt: 1.0 / 240.0, substeps: 1, gravity: Vec2(x: 0.0, y: -0.01))
        try expect(k.failure == nil && (k.stopReason == .converged || k.stopReason == .completed), "notch kernel substep \(substep) stopped \(k.stopReason)")
        try expect(w.stopReason.isSuccess, "notch world substep \(substep) stopped \(w.stopReason)")
        notchReasons.append(k.stopReason.rawValue)
        notchSelfRows = max(notchSelfRows, w.segments.last!.outer.map(\.selfRows).max() ?? 0)
        _ = try compareBitwise(kernelA, worldA, label: "notch", substep: substep)
    }
    try expect(notchSelfRows > 0, "notch fixture must exercise active self-contact rows")

    // (ii) fan square: shared cavity, drag, tau, gravity, one fixed vertex, moving grab.
    var square: [Vec2] = []
    for side in 0..<4 {
        let corners = [Vec2(x: 0, y: 0), Vec2(x: 0.1, y: 0), Vec2(x: 0.1, y: 0.1), Vec2(x: 0, y: 0.1)]
        let a = corners[side], b = corners[(side + 1) % 4]
        for j in 0..<3 { square.append(a + (b - a) * (Double(j) / 3.0)) }
    }
    let fanVelocities = (0..<13).map { i in Vec2(x: 0.05 * sin(Double(i)), y: 0.05 * cos(Double(i))) }
    var kernelB = try fanKernel(boundary: square, center: Vec2(x: 0.05, y: 0.05), mu: 60.0, mass: 1e-3, velocities: fanVelocities, fixed: [0], airDrag: 2e-3, tau: 0.04)
    kernelB.setGrab(GrabConstraint(vertex: 6, target: Vec2(x: 0.12, y: 0.11)))
    var worldB = try World(bodies: [kernelB], configuration: WorldConfiguration(newtonStart: .committedStart))
    for frame in 0..<3 {
        let target = Vec2(x: 0.1 + 0.01 * Double(frame + 1), y: 0.1 + 0.005 * Double(frame + 1))
        kernelB.setGrab(GrabConstraint(vertex: 6, target: target))
        worldB.setGrab(GrabConstraint(vertex: 6, target: target), body: 0)
        let k = try kernelB.stepGlobalMaterialExperiment(dt: 1.0 / 120.0, substeps: 2, gravity: Vec2(x: 0.0, y: -9.81), areaCoupling: .sharedCavity, selfContact: .boundaryIntegratedBarrier, shapeEnergy: .compressionResistant)
        let w = worldB.step(dt: 1.0 / 120.0, substeps: 2, gravity: Vec2(x: 0.0, y: -9.81))
        try expect(k.failure == nil && w.stopReason.isSuccess, "fan frame \(frame): kernel \(k.stopReason) world \(w.stopReason)")
        _ = try compareBitwise(kernelB, worldB, label: "fan", substep: frame)
    }

    // (iii) real notes normal with the decision 271 fixed supports, moving grab, measured mass and air drag.
    let asset = try loadAsset("notes")
    let mass = try notesMassInput()
    let nearHead = Array(77...91)
    let farHead = Array(27...41)
    let nearCenter = nearHead.map { asset.normal[$0] }.reduce(.zero, +) / Double(nearHead.count)
    let grabVertex = farHead.max { ProbeGeometry.distance(asset.normal[$0], nearCenter) < ProbeGeometry.distance(asset.normal[$1], nearCenter) }!
    let supportVertex = nearHead.min { asset.normal[$0].x < asset.normal[$1].x }!
    let supportNeighbor = [((supportVertex - 1) + asset.raw.vertexCount) % asset.raw.vertexCount, (supportVertex + 1) % asset.raw.vertexCount]
        .filter { nearHead.contains($0) }
        .min { ProbeGeometry.distance(asset.normal[supportVertex], asset.normal[$0]) < ProbeGeometry.distance(asset.normal[supportVertex], asset.normal[$1]) }!
    try expect([supportVertex, supportNeighbor] == [84, 83], "notes supports must match decision 271")
    let grabStart = asset.normal[grabVertex]
    let direction = (nearCenter - grabStart) / (nearCenter - grabStart).length
    var kernelC = try assetKernel(asset, totalMass: mass.totalMass, airDrag: mass.airDrag, fixed: [84, 83])
    var worldC = try World(bodies: [kernelC], configuration: WorldConfiguration(newtonStart: .committedStart))
    var controlC = kernelC
    var notesSubsteps = 0
    var notesOuter = 0
    for frame in 1...6 {
        let grab = GrabConstraint(vertex: grabVertex, target: grabStart + direction * (0.2 * Double(frame) / 24.0))
        kernelC.setFill(0.5)
        kernelC.setGrab(grab)
        worldC.setFill(0.5, body: 0)
        worldC.setGrab(grab, body: 0)
        for _ in 0..<2 {
            let k = try kernelC.stepGlobalMaterialExperiment(dt: 1.0 / 240.0, substeps: 1, gravity: .zero, areaCoupling: .sharedCavity, selfContact: .boundaryIntegratedBarrier, shapeEnergy: .compressionResistant)
            let w = worldC.step(dt: 1.0 / 240.0, substeps: 1, gravity: .zero)
            controlC.setFill(0.5)
            controlC.setGrab(grab)
            _ = try controlC.stepGlobalMaterialExperiment(dt: 1.0 / 240.0, substeps: 1, gravity: .zero, areaCoupling: .sharedCavity, selfContact: .boundaryIntegratedBarrier, shapeEnergy: .compressionResistant)
            try expect(zip(controlC.state.positions, kernelC.state.positions).allSatisfy { $0 == $1 }, "Kernel must be bitwise reproducible against its own copy (threading control)")
            try expect(k.failure == nil && w.stopReason.isSuccess, "notes frame \(frame): kernel \(k.stopReason) world \(w.stopReason)")
            notesOuter += k.outerDiagnostics.count
            notesSubsteps += 1
            _ = try compareBitwise(kernelC, worldC, label: "notes", substep: notesSubsteps)
        }
    }
    print("W1 notch substeps=6 stop=\(notchReasons) maxSelfRows=\(notchSelfRows) bitwise=true; fan substeps=6 bitwise=true; notes substeps=\(notesSubsteps) outer=\(notesOuter) grab=\(grabVertex) supports=[84,83] bitwise=true")
}

// MARK: W2 generalized contact equals the verbatim legacy evaluate

private struct ContactCase {
    let name: String
    let positions: [Vec2]
    let rest: [Vec2]
    let rings: [Ring]
    let dofByParticle: [Int]
    let dofCount: Int
    let multiGroup: Bool
}

private func outwardNormal(_ positions: [Vec2], ring: [Int], edge: Int, orientation: Double) -> Vec2 {
    let a = positions[ring[edge]]
    let b = positions[ring[(edge + 1) % ring.count]]
    let t = (b - a) / (b - a).length
    return Vec2(x: t.y, y: -t.x) * orientation
}

private func nearContactCases() throws -> [ContactCase] {
    var cases: [ContactCase] = []
    for name in ["round", "treble", "notes"] {
        let asset = try loadAsset(name)
        let rest = asset.materialNormal
        let rings = asset.rings.map { Ring(indices: $0.indices, role: $0.kind == "hole" ? .hole : .outer) }
        let outer = rings[0].indices
        let orientation = Geometry.signedArea(positions: rest, indices: outer) >= 0.0 ? 1.0 : -1.0
        var p = rest
        let n = outer.count
        // PE: vertex 5 placed 0.4h outside edge (40,41) midpoint.
        let e = 40
        let mid = (p[outer[e]] + p[outer[e + 1]]) * 0.5
        p[outer[5]] = mid + outwardNormal(p, ring: outer, edge: e, orientation: orientation) * (0.4 * hContact)
        // PE+PE-PP from inside a convex target vertex (concave from the query side).
        let v = outer[60]
        let inward = -(outwardNormal(p, ring: outer, edge: 59, orientation: orientation) + outwardNormal(p, ring: outer, edge: 60, orientation: orientation))
        p[outer[15]] = p[v] + inward / inward.length * (0.5 * hContact)
        // Collinear target: vertex 71 moved onto chord 70-72; query near it with a tangential offset.
        p[outer[71]] = (p[outer[70]] + p[outer[72]]) * 0.5
        let chord = (p[outer[72]] - p[outer[70]]) / (p[outer[72]] - p[outer[70]]).length
        p[outer[25]] = p[outer[71]] + Vec2(x: chord.y, y: -chord.x) * (orientation * 0.3 * hContact) + chord * (0.2 * hContact)
        // Near-zero gap query.
        let e2 = 50
        let mid2 = (p[outer[e2]] * 0.3 + p[outer[e2 + 1]] * 0.7)
        p[outer[33]] = mid2 + outwardNormal(p, ring: outer, edge: e2, orientation: orientation) * (0.05 * hContact)
        var holeNote = ""
        if rings.count > 1 {
            let hole = rings[1].indices
            let holeOrientation = Geometry.signedArea(positions: rest, indices: hole) >= 0.0 ? 1.0 : -1.0
            // Outer vertex near a hole edge (inside the hole), and a hole vertex near a non-adjacent hole vertex.
            let hm = (p[hole[10]] + p[hole[11]]) * 0.5
            p[outer[80]] = hm + outwardNormal(p, ring: hole, edge: 10, orientation: -holeOrientation) * (0.45 * hContact)
            let hv = hole[30]
            let holeInward = outwardNormal(p, ring: hole, edge: 29, orientation: holeOrientation) + outwardNormal(p, ring: hole, edge: 30, orientation: holeOrientation)
            p[hole[20]] = p[hv] + holeInward / holeInward.length * (0.6 * hContact)
            holeNote = "hole"
        }
        let allFree = p.indices.map { 2 * $0 }
        cases.append(ContactCase(name: "\(name)-single-group\(holeNote)", positions: p, rest: rest, rings: rings, dofByParticle: allFree, dofCount: 2 * p.count, multiGroup: false))
        var partlyFixed = Array(repeating: -1, count: p.count)
        var next = 0
        for particle in p.indices where particle % 7 != 3 {
            partlyFixed[particle] = next
            next += 2
        }
        cases.append(ContactCase(name: "\(name)-fixed-dofs", positions: p, rest: rest, rings: rings, dofByParticle: partlyFixed, dofCount: next, multiGroup: false))
        // Two groups for one source: vertex 88 moved to the far side of source 44 placed near edge (84,85).
        var q = p
        let e3 = 84
        let mid3 = (q[outer[e3]] + q[outer[(e3 + 1) % n]]) * 0.5
        let normal3 = outwardNormal(q, ring: outer, edge: e3, orientation: orientation)
        q[outer[44]] = mid3 + normal3 * (0.4 * hContact)
        q[outer[90]] = q[outer[44]] + normal3 * (0.6 * hContact)
        cases.append(ContactCase(name: "\(name)-two-groups", positions: q, rest: rest, rings: rings, dofByParticle: allFree, dofCount: 2 * q.count, multiGroup: true))
    }
    return cases
}

private func rowsEqual(_ a: BoundaryIntegratedSpectralRow, _ b: BoundaryIntegratedSpectralRow) -> Bool {
    a.secondDerivative == b.secondDerivative && a.firstDerivative == b.firstDerivative && a.dofs == b.dofs && a.values == b.values
}

private func testW2GeneralizedContactMatchesLegacy() throws {
    var summary: [String] = []
    for item in try nearContactCases() {
        let legacy = LegacyBoundaryIntegratedContact.evaluate(
            positions: item.positions, restPositions: item.rest, rings: item.rings, shearModulusMu2D: 73.9,
            dofByParticle: item.dofByParticle, dofCount: item.dofCount
        )
        let current = BoundaryIntegratedContact.evaluate(
            positions: item.positions, restPositions: item.rest, rings: item.rings, shearModulusMu2D: 73.9,
            dofByParticle: item.dofByParticle, dofCount: item.dofCount
        )
        try expect(legacy.rows.count > 0 && legacy.energy > 0.0, "\(item.name) must activate contact")
        let bitwise = legacy.energy == current.energy && legacy.gradient == current.gradient
            && legacy.baseGradient == current.baseGradient && legacy.rows.count == current.rows.count
            && zip(legacy.rows, current.rows).allSatisfy(rowsEqual)
        if item.multiGroup {
            // Legacy visits groups in Dictionary storage order, which Swift seeds per table; compare as multisets.
            let key: (BoundaryIntegratedSpectralRow) -> String = { "\($0.dofs)|\($0.secondDerivative)|\($0.firstDerivative)|\($0.values)" }
            try expect(legacy.rows.map(key).sorted() == current.rows.map(key).sorted(), "\(item.name) rows must match as a multiset")
            let energyError = abs(legacy.energy - current.energy) / legacy.energy
            let gradientScale = legacy.gradient.reduce(0.0) { max($0, abs($1)) }
            let gradientError = zip(legacy.gradient, current.gradient).reduce(0.0) { max($0, abs($1.0 - $1.1)) } / gradientScale
            let baseError = zip(legacy.baseGradient, current.baseGradient).reduce(0.0) { max($0, abs($1.0 - $1.1)) } / gradientScale
            try expect(energyError <= 4.0 * Double.ulpOfOne && gradientError <= 4.0 * Double.ulpOfOne && baseError <= 4.0 * Double.ulpOfOne,
                       "\(item.name) order-only differences must be rounding: energy \(energyError) gradient \(gradientError) base \(baseError)")
            var legacyOrders: Set<String> = []
            var legacyEnergies: Set<UInt64> = []
            for _ in 0..<40 {
                let again = LegacyBoundaryIntegratedContact.evaluate(
                    positions: item.positions, restPositions: item.rest, rings: item.rings, shearModulusMu2D: 73.9,
                    dofByParticle: item.dofByParticle, dofCount: item.dofCount
                )
                legacyOrders.insert(again.rows.map(key).joined(separator: ";"))
                legacyEnergies.insert(again.energy.bitPattern)
            }
            var currentOrders: Set<String> = []
            for _ in 0..<40 {
                let again = BoundaryIntegratedContact.evaluate(
                    positions: item.positions, restPositions: item.rest, rings: item.rings, shearModulusMu2D: 73.9,
                    dofByParticle: item.dofByParticle, dofCount: item.dofCount
                )
                currentOrders.insert(again.rows.map(key).joined(separator: ";") + "#\(again.energy.bitPattern)")
            }
            try expect(currentOrders.count == 1, "\(item.name) generalized evaluation must be deterministic")
            summary.append("\(item.name): rows=\(legacy.rows.count) bitwiseThisCall=\(bitwise) multisetRows=true energyRel=\(energyError) gradRel=\(gradientError) baseRel=\(baseError) legacyRowOrdersOver40=\(legacyOrders.count) legacyEnergyBitPatterns=\(legacyEnergies.count) currentDistinct=\(currentOrders.count)")
        } else {
            try expect(bitwise, "\(item.name) single-group contact must be bitwise identical")
            summary.append("\(item.name): rows=\(legacy.rows.count) energy=\(legacy.energy) bitwise=true")
        }
    }
    print("W2 " + summary.joined(separator: " | "))
}

// MARK: W3-W6 two-body energy

private func twoRoundWorld(_ asset: ProbeAsset, muScaleB: Double = 1.0, swap: Bool = false, seed: UInt64 = 7) throws -> (World, IslandLayout, [Vec2]) {
    let patch = flattenedRoundPatch(asset, seed: seed)
    let a = try assetKernel(asset, positions: patch.a)
    let b = try assetKernel(asset, positions: patch.b, muScale: muScaleB)
    // Positions are deliberately not a legal material state (flattened boundary only); bypass World legality by using a
    // world built from the unflattened states and then evaluating the contact functions on the flattened positions.
    let legalA = try assetKernel(asset)
    let legalB = try assetKernel(asset, positions: asset.materialNormal.map { $0 + Vec2(x: 1.0, y: 0.0) }, muScale: muScaleB)
    let world = try World(bodies: swap ? [legalB, legalA] : [legalA, legalB])
    let layout = world.makeLayout(bodyIndices: [0, 1])
    let positions = world.islandPositions(layout: layout, bodyPositions: swap ? [b.state.positions, a.state.positions] : [a.state.positions, b.state.positions])
    return (world, layout, positions)
}

private func testW3ExchangeInvariance() throws {
    let asset = try loadAsset("round")
    let (world, layout, positions) = try twoRoundWorld(asset)
    let (swappedWorld, swappedLayout, swappedPositions) = try twoRoundWorld(asset, swap: true)
    let direct = world.crossContact(layout: layout, positions: positions, first: 0, second: 1)
    let swapped = swappedWorld.crossContact(layout: swappedLayout, positions: swappedPositions, first: 0, second: 1)
    try expect(direct.rows.count >= 20, "patch must activate many cross rows, got \(direct.rows.count)")
    let bodyDOFs = 2 * layout.bodyDOFMaps[0].filter { $0 >= 0 }.count
    func permuted(_ dof: Int) -> Int { dof < bodyDOFs ? dof + bodyDOFs : dof - bodyDOFs }
    try expect(direct.energy == swapped.energy, "E(A,B) must equal E(B,A) bitwise: \(direct.energy) vs \(swapped.energy)")
    var gradientMismatch = 0
    var baseDifference = 0.0
    let scale = direct.gradient.reduce(0.0) { max($0, abs($1)) }
    for dof in 0..<layout.dofCount {
        if direct.gradient[dof] != swapped.gradient[permuted(dof)] { gradientMismatch += 1 }
        baseDifference = max(baseDifference, abs(direct.baseGradient[dof] - swapped.baseGradient[permuted(dof)]))
    }
    try expect(gradientMismatch == 0, "exact gradient must permute bitwise, mismatches \(gradientMismatch)")
    try expect(baseDifference <= 1e-12 * scale, "baseGradient must permute to rounding: \(baseDifference / scale)")
    let activeDofs = Array(Set(direct.rows.flatMap(\.dofs))).sorted()
    let directMatrix = rowMatrix(direct.rows, dofs: activeDofs)
    let swappedMatrix = rowMatrix(swapped.rows, dofs: activeDofs.map(permuted))
    let psdError = maxAbsDifference(directMatrix, swappedMatrix) / maxAbs(directMatrix)
    try expect(psdError <= 1e-12, "PSD reconstruction must permute to rounding: \(psdError)")
    print("W3 rows=\(direct.rows.count)/\(swapped.rows.count) energy=\(direct.energy) energyBitwise=true gradientBitwise=true baseRel=\(baseDifference / scale) psdRel=\(psdError)")
}

private func testW4ActionReaction() throws {
    let asset = try loadAsset("round")
    let (world, layout, positions) = try twoRoundWorld(asset, seed: 11)
    let contact = world.crossContact(layout: layout, positions: positions, first: 0, second: 1)
    var force = Vec2.zero
    var torque = 0.0
    var forceScale = 0.0
    var torqueScale = 0.0
    for particle in 0..<layout.particleCount {
        let base = layout.dofByParticle[particle]
        if base < 0 { continue }
        let g = Vec2(x: contact.gradient[base], y: contact.gradient[base + 1])
        force += g
        torque += Vec2.cross(positions[particle], g)
        forceScale += g.length
        torqueScale += positions[particle].length * g.length
    }
    let activeSources = Set(contact.rows.flatMap(\.dofs)).count
    try expect(force.length <= 1e-13 * forceScale, "sum of E_AB gradient must vanish: \(force.length / forceScale)")
    try expect(abs(torque) <= 1e-13 * torqueScale, "sum of x cross E_AB gradient must vanish: \(abs(torque) / torqueScale)")
    print("W4 rows=\(contact.rows.count) activeDofs=\(activeSources) |sumF|/sum|F|=\(force.length / forceScale) |sumTorque|/sum|x||F|=\(abs(torque) / torqueScale) sum|F|=\(forceScale)N")
}

/// Single-source cross-body query against the notch target, all DOFs free; returns positions and contribution closure.
private func singleSourceQuery(_ source: Vec2, target: [Vec2], rings: [Ring], kappa: Double) -> (positions: [Vec2], evaluate: ([Vec2]) -> BoundaryIntegratedContribution) {
    let positions = target + [source]
    let graph = BoundaryIntegratedContact.TargetGraph(rings: rings, particleCount: positions.count)
    let dofs = positions.indices.map { 2 * $0 }
    return (positions, { p in
        BoundaryIntegratedContact.evaluate(positions: p, sources: [positions.count - 1], kappas: [kappa], target: graph, dofByParticle: dofs, dofCount: 2 * p.count)
    })
}

private func testW5FiniteDifferences() throws {
    // Full E_AB on the real round patch: gradient against central energy differences and exact force decomposition.
    let asset = try loadAsset("round")
    let (world, layout, positions) = try twoRoundWorld(asset, seed: 5)
    let contact = world.crossContact(layout: layout, positions: positions, first: 0, second: 1)
    let activeDofs = Array(Set(contact.rows.flatMap(\.dofs))).sorted()
    let step = 1e-10
    var gradientError = 0.0
    let gradientScale = contact.gradient.reduce(0.0) { max($0, abs($1)) }
    let particleByDOF = Dictionary(uniqueKeysWithValues: layout.dofByParticle.enumerated().compactMap { $0.element >= 0 ? ($0.element, $0.offset) : nil })
    for dof in activeDofs {
        var plus = positions
        var minus = positions
        let particle = particleByDOF[dof - dof % 2]!
        if dof % 2 == 0 { plus[particle].x += step; minus[particle].x -= step } else { plus[particle].y += step; minus[particle].y -= step }
        let fd = (world.crossContact(layout: layout, positions: plus, first: 0, second: 1).energy - world.crossContact(layout: layout, positions: minus, first: 0, second: 1).energy) / (2.0 * step)
        gradientError = max(gradientError, abs(fd - contact.gradient[dof]))
    }
    try expect(gradientError <= 1e-5 * gradientScale, "E_AB gradient must match energy FD: \(gradientError / gradientScale)")
    let reconstructed = reconstructGradient(contact)
    let reconstructionError = zip(reconstructed, contact.gradient).reduce(0.0) { max($0, abs($1.0 - $1.1)) } / gradientScale
    try expect(reconstructionError <= 1e-13, "total gradient must equal baseGradient plus row forces: \(reconstructionError)")
    let perpendicular = sqrt(contact.baseGradient.reduce(0.0) { $0 + $1 * $1 }) / sqrt(contact.gradient.reduce(0.0) { $0 + $1 * $1 })

    // Per-group exact Hessian: single cross-body sources forming PE, PE+PE-PP (notch, uncancelled) and cancelled PP groups.
    let target = Array(notchPositions().prefix(8))
    let rings = [Ring(indices: Array(0..<8), role: .outer)]
    let sources: [(String, Vec2)] = [
        ("PE", Vec2(x: 2.5 * hContact, y: 2.5 * hContact) + Vec2(x: 0.35, y: -0.35) * hContact),
        ("PE+PE-PP", Vec2(x: 0.0, y: 1.45 * hContact)),
        ("PP-cancel", Vec2(x: 0.3 * hContact, y: -0.6 * hContact)),
    ]
    var groupSummary: [String] = []
    for (name, source) in sources {
        let query = singleSourceQuery(source, target: target, rings: rings, kappa: 2.0)
        let result = query.evaluate(query.positions)
        try expect(!result.rows.isEmpty, "\(name) query must be active")
        try expect(result.rows.allSatisfy { $0.dofs == result.rows[0].dofs }, "\(name) query must form exactly one local group")
        let dofs = Array(Set(result.rows.flatMap(\.dofs))).sorted()
        let fdStep = 1e-9
        var hessian = Array(repeating: Array(repeating: 0.0, count: dofs.count), count: dofs.count)
        var energyGradientError = 0.0
        for (column, dof) in dofs.enumerated() {
            var plus = query.positions
            var minus = query.positions
            if dof % 2 == 0 { plus[dof / 2].x += fdStep; minus[dof / 2].x -= fdStep } else { plus[dof / 2].y += fdStep; minus[dof / 2].y -= fdStep }
            let p = query.evaluate(plus)
            let m = query.evaluate(minus)
            energyGradientError = max(energyGradientError, abs((p.energy - m.energy) / (2.0 * fdStep) - result.gradient[dof]))
            for (row, other) in dofs.enumerated() { hessian[row][column] = (p.gradient[other] - m.gradient[other]) / (2.0 * fdStep) }
        }
        let symmetric = dofs.indices.map { i in dofs.indices.map { j in 0.5 * (hessian[i][j] + hessian[j][i]) } }
        var eigenResidual = 0.0
        for row in result.rows {
            let vector = dofs.map { dof in row.dofs.firstIndex(of: dof).map { row.values[$0] } ?? 0.0 }
            for i in dofs.indices {
                let product = zip(symmetric[i], vector).reduce(0.0) { $0 + $1.0 * $1.1 }
                eigenResidual = max(eigenResidual, abs(product - row.secondDerivative * vector[i]))
            }
        }
        eigenResidual /= maxAbs(symmetric)
        try expect(eigenResidual <= 1e-5, "\(name) rows must be eigenmodes of the FD Hessian: \(eigenResidual)")
        let projection = psdProjection(symmetric)
        let reconstructionMatrix = rowMatrix(result.rows, dofs: dofs)
        let psdError = maxAbsDifference(projection, reconstructionMatrix) / maxAbs(symmetric)
        let localScale = result.gradient.reduce(0.0) { max($0, abs($1)) }
        let negativeEigen = symmetricEigen(symmetric).values.filter { $0 < -1e-9 * maxAbs(symmetric) }.count
        let groupReconstruction = zip(reconstructGradient(result), result.gradient).reduce(0.0) { max($0, abs($1.0 - $1.1)) } / localScale
        try expect(energyGradientError <= 1e-6 * localScale, "\(name) gradient FD: \(energyGradientError / localScale)")
        try expect(psdError <= 1e-5, "\(name) PSD rows must equal the projection of the exact group Hessian: \(psdError)")
        try expect(groupReconstruction <= 1e-13, "\(name) force decomposition: \(groupReconstruction)")
        groupSummary.append("\(name) rows=\(result.rows.count) negEig=\(negativeEigen) gradFDRel=\(energyGradientError / localScale) eigenRel=\(eigenResidual) psdRel=\(psdError)")
    }
    print("W5 patch rows=\(contact.rows.count) gradFDRel=\(gradientError / gradientScale) reconstructRel=\(reconstructionError) |g_perp|/|g|=\(perpendicular); " + groupSummary.joined(separator: "; "))
}

private func testW6ScaleOracleAndPairModulus() throws {
    let asset = try loadAsset("round")
    let patch = flattenedRoundPatch(asset, seed: 13)
    var a = patch.a
    let outer = asset.rings[0].indices
    // Self contact inside A as well, so the combined-ring oracle must separate it.
    let e = 40
    let normal = outwardNormal(a, ring: outer, edge: e, orientation: Geometry.signedArea(positions: asset.materialNormal, indices: outer) >= 0 ? 1.0 : -1.0)
    a[outer[5]] = (a[outer[e]] + a[outer[e + 1]]) * 0.5 + normal * (0.4 * hContact)
    let (world, layout, _) = try twoRoundWorld(asset, seed: 13)
    let positions = world.islandPositions(layout: layout, bodyPositions: [a, patch.b])
    let mu = world.bodies[0].shearModulusMu2D
    let cross = world.crossContact(layout: layout, positions: positions, first: 0, second: 1)
    let count = a.count
    let ringsA = asset.rings.map { Ring(indices: $0.indices, role: $0.kind == "hole" ? .hole : .outer) }
    let ringsB = ringsA.map { Ring(indices: $0.indices.map { $0 + count }, role: $0.role) }
    let combinedPositions = a + patch.b
    let combinedRest = asset.materialNormal + asset.materialNormal
    let allFree = combinedPositions.indices.map { 2 * $0 }
    let combined = LegacyBoundaryIntegratedContact.evaluate(positions: combinedPositions, restPositions: combinedRest, rings: ringsA + ringsB, shearModulusMu2D: mu, dofByParticle: allFree, dofCount: 2 * combinedPositions.count)
    let aloneA = LegacyBoundaryIntegratedContact.evaluate(positions: a, restPositions: asset.materialNormal, rings: ringsA, shearModulusMu2D: mu, dofByParticle: a.indices.map { 2 * $0 }, dofCount: 2 * count)
    let aloneB = LegacyBoundaryIntegratedContact.evaluate(positions: patch.b, restPositions: asset.materialNormal, rings: ringsA, shearModulusMu2D: mu, dofByParticle: patch.b.indices.map { 2 * $0 }, dofCount: 2 * count)
    try expect(aloneA.energy > 0.0, "A must carry its own self contact in the oracle fixture")
    let oracle = combined.energy - aloneA.energy - aloneB.energy
    let energyError = abs(cross.energy - oracle) / cross.energy
    var gradientError = 0.0
    let scale = cross.gradient.reduce(0.0) { max($0, abs($1)) }
    for dof in 0..<(2 * combinedPositions.count) {
        let own = dof < 2 * count ? aloneA.gradient[dof] : aloneB.gradient[dof - 2 * count]
        gradientError = max(gradientError, abs(combined.gradient[dof] - own - cross.gradient[dof]))
    }
    try expect(energyError <= 1e-12, "equal-material E_AB must equal combined-ring self contact minus each body: \(energyError)")
    try expect(gradientError <= 1e-12 * scale, "equal-material E_AB gradient oracle: \(gradientError / scale)")

    let pairEqual = World.pairShearModulus(mu, mu)
    let pairSymmetric = World.pairShearModulus(2.0 * mu, 5.0 * mu) == World.pairShearModulus(5.0 * mu, 2.0 * mu)
    let rigidLimit = World.pairShearModulus(mu, 1e12 * mu) / (2.0 * mu)
    try expectNear(pairEqual, mu, tolerance: 1e-14 * mu, "equal materials must give mu_AB = mu")
    try expect(pairSymmetric, "mu_AB must be symmetric")
    try expectNear(rigidLimit, 1.0, tolerance: 1e-11, "mu_B to infinity must give 2 mu_A")
    let (stiffWorld, stiffLayout, _) = try twoRoundWorld(asset, muScaleB: 3.0, seed: 13)
    let stiff = stiffWorld.crossContact(layout: stiffLayout, positions: positions, first: 0, second: 1)
    let expectedRatio = (2.0 * mu * 3.0 * mu / (mu + 3.0 * mu)) / mu
    let ratio = stiff.energy / cross.energy
    try expectNear(ratio, expectedRatio, tolerance: 1e-12, "unequal-material E_AB must scale with the harmonic mu_AB")
    print("W6 E_AB=\(cross.energy) oracle=\(oracle) energyRel=\(energyError) gradRel=\(gradientError / scale) selfA=\(aloneA.energy) muAB(mu,mu)/mu=\(pairEqual / mu) muAB(mu,1e12mu)/(2mu)=\(rigidLimit) E(mu,3mu)/E(mu,mu)=\(ratio) expected=\(expectedRatio)")
}

// MARK: W7 collinear target split

private func testW7CollinearSplitCancellation() throws {
    let side = 40.0 * hContact
    let unsplit = [Vec2(x: 0, y: 0), Vec2(x: side, y: 0), Vec2(x: side, y: side), Vec2(x: 0, y: side)]
    var split = unsplit
    split.insert(Vec2(x: 0.5 * side, y: 0), at: 1)
    var bent = unsplit
    bent.insert(Vec2(x: 0.5 * side, y: 0.3 * hContact), at: 1)
    var lines: [String] = []
    for (label, tangential) in [("above-node", 0.0), ("offset", 0.3 * hContact), ("interior", 3.0 * hContact)] {
        let query = Vec2(x: 0.5 * side + tangential, y: -0.5 * hContact)
        func psi(_ target: [Vec2]) -> BoundaryIntegratedContribution {
            singleSourceQuery(query, target: target, rings: [Ring(indices: Array(target.indices), role: .outer)], kappa: 1.0).evaluate(target + [query])
        }
        let before = psi(unsplit)
        let after = psi(split)
        let control = psi(bent)
        let qBefore = 2 * unsplit.count
        let qAfter = 2 * split.count
        let energyError = abs(after.energy - before.energy) / before.energy
        let forceError = max(abs(after.gradient[qAfter] - before.gradient[qBefore]), abs(after.gradient[qAfter + 1] - before.gradient[qBefore + 1])) / Vec2(x: before.gradient[qBefore], y: before.gradient[qBefore + 1]).length
        try expect(before.energy > 0.0, "\(label) query must be active")
        try expect(energyError <= 1e-13, "\(label) collinear split must leave Psi_B unchanged: \(energyError)")
        try expect(forceError <= 1e-12, "\(label) collinear split must leave the query force unchanged: \(forceError)")
        let controlChange = abs(control.energy - before.energy) / before.energy
        try expect(controlChange > 1e-3, "\(label) non-collinear split must change the energy: \(controlChange)")
        lines.append("\(label) energyRel=\(energyError) forceRel=\(forceError) bentControlRel=\(controlChange)")
    }
    // External straight edge: I(A->W) for one source must not depend on the quadrature split of the obstacle edge.
    // Query 0.5h above the edge; with spacing 1e-4 a split node lies 0.3h tangentially from its foot (PE+PP-PP case).
    let body = try fanKernel(boundary: [Vec2(x: 0.3e-3 + 0.3 * hContact, y: 0.5 * hContact), Vec2(x: 2e-3, y: 1e-3), Vec2(x: -1.4e-3, y: 1e-3)], center: Vec2(x: 0.3e-3, y: 0.7e-3))
    let obstacle = KinematicPolyline(vertices: [Vec2(x: 5e-3, y: 0.0), Vec2(x: -5e-3, y: 0.0), Vec2(x: -5e-3, y: -5e-3), Vec2(x: 5e-3, y: -5e-3)])
    var energies: [Double] = []
    for spacing in [1.0, 5e-3, 1e-3, 1e-4, 0.37e-3] {
        let world = try World(bodies: [body], configuration: WorldConfiguration(kinematicQuadratureSpacing: spacing, obstacles: [obstacle]))
        let layout = world.makeLayout(bodyIndices: [0])
        let positions = world.islandPositions(layout: layout, bodyPositions: [body.state.positions])
        let contribution = World.sourceContact(
            positions: positions, sources: [layout.bodySources[0][0]], weights: [layout.bodySourceWeights[0][0]], mu: 1.0,
            target: layout.obstacleTargets[0], dofByParticle: layout.dofByParticle, dofCount: layout.dofCount
        )
        energies.append(contribution?.energy ?? 0.0)
    }
    let externalError = energies.map { abs($0 - energies[0]) / energies[0] }.max()!
    try expect(energies[0] > 0.0 && externalError <= 1e-13, "I(A->W) must be invariant to the collinear quadrature split: \(externalError)")
    print("W7 " + lines.joined(separator: "; ") + "; external I(A->W) spacings=[1,5e-3,1e-3,1e-4,3.7e-4] maxRel=\(externalError)")
}

// MARK: W8 joint Schur against a dense direct solve

private func testW8JointSchurMatchesDense() throws {
    let notchVelocities = (0..<11).map { i in Vec2(x: 1e-4 * sin(Double(i) + 0.3), y: -1e-4 * cos(Double(i))) }
    let notch = try notchKernel(velocities: notchVelocities, areaCoupling: true)
    let lower = [(-3.0, -5.0), (3.0, -5.0), (3.0, -0.5), (1.3, -0.5), (0.4, -0.5), (-1.0, -0.5), (-3.0, -0.5)].map { Vec2(x: $0.0, y: $0.1) * hContact }
    let fanVelocities = (0..<8).map { i in Vec2(x: 2e-4 * cos(Double(i)), y: 3e-4 * sin(Double(i) + 1.0)) }
    let fan = try fanKernel(boundary: lower, center: Vec2(x: 0.0, y: -2.75 * hContact), mass: 2e-9, velocities: fanVelocities, airDrag: 1e-12, tau: 0.04)
    let world = try World(bodies: [notch, fan])
    let layout = world.makeLayout(bodyIndices: [0, 1])
    let h = 1.0 / 240.0
    let starts = [notch.state.positions, fan.state.positions]
    let targets = [notch.globalInertialTarget(h: h, gravity: .zero), fan.globalInertialTarget(h: h, gravity: .zero)]
    let positions = world.islandPositions(layout: layout, bodyPositions: starts)
    let (system, counts) = world.assemble(layout: layout, positions: positions, substepStart: starts, inertialTarget: targets, h: h)
    try expect(counts.crossRows > 0 && counts.selfRows > 0, "fixture must have cross and self rows: \(counts)")
    let areaRows = system.lowRankRows.filter { $0.secondDerivative == 1.0 / PrototypeDefaults.areaCompliance }.count
    try expect(areaRows == 2, "both shared-cavity rows must be present, got \(areaRows)")

    // Assembly: the island gradient equals each body's own system plus E_AB.
    var expectedGradient = Array(repeating: 0.0, count: layout.dofCount)
    for k in 0..<2 {
        let part = world.bodies[k].kernel.makeGlobalEnergySystem(
            positions: starts[k], inertialTarget: targets[k], substepStart: starts[k], h: h,
            dofByParticle: layout.bodyDOFMaps[k], dofCount: layout.dofCount, areaCoupling: .sharedCavity,
            selfContact: .boundaryIntegratedBarrier, selfContactKappas: nil, shapeEnergy: .compressionResistant
        )
        for dof in 0..<layout.dofCount { expectedGradient[dof] += part.gradient[dof] }
    }
    let cross = world.crossContact(layout: layout, positions: positions, first: 0, second: 1)
    for dof in 0..<layout.dofCount { expectedGradient[dof] += cross.gradient[dof] }
    let gradientScale = system.gradient.reduce(0.0) { max($0, abs($1)) }
    let assemblyError = zip(expectedGradient, system.gradient).reduce(0.0) { max($0, abs($1.0 - $1.1)) } / gradientScale
    try expect(assemblyError <= 1e-14, "island gradient assembly: \(assemblyError)")

    var pattern = Kernel.makeGlobalSparsePattern(rowDOFs: layout.rowDOFs, dofCount: layout.dofCount, includeDragCoupling: layout.includeDragCoupling)!
    defer { if let symbolic = pattern.symbolicFactorization { SparseCleanup(symbolic) } }
    let linear = Kernel.solveSparsePositiveDefinite(system: system, pattern: &pattern)!
    let n = layout.dofCount
    var matrix = (0..<n).map { row in (0..<n).map { row == $0 ? system.baseDiagonal[row] : 0.0 } }
    for index in system.dragOffDiagonal.indices {
        matrix[2 * index][2 * index + 1] += system.dragOffDiagonal[index]
        matrix[2 * index + 1][2 * index] += system.dragOffDiagonal[index]
    }
    for row in system.rows {
        for a in row.jacobian { for b in row.jacobian { matrix[a.dof][b.dof] += row.inverseCompliance * a.value * b.value } }
    }
    for row in system.lowRankRows {
        for a in row.jacobian { for b in row.jacobian { matrix[a.dof][b.dof] += row.secondDerivative * a.value * b.value } }
    }
    let dense = denseSolve(matrix, system.gradient.map { -$0 })
    let scale = dense.reduce(0.0) { max($0, abs($1)) }
    let error = zip(dense, linear.solution).reduce(0.0) { max($0, abs($1.0 - $1.1)) } / scale
    try expect(error <= 1e-9, "joint Schur direction must equal the dense direct solve: \(error)")
    try expect(linear.relativeResidual <= 1e-9, "joint Schur residual: \(linear.relativeResidual)")
    print("W8 dofs=\(n) lowRank=\(system.lowRankRows.count) cross=\(counts.crossRows) self=\(counts.selfRows) area=\(areaRows) K0rows=\(system.rows.count) assemblyRel=\(assemblyError) denseRel=\(error) schurResidual=\(linear.relativeResidual)")
}

// MARK: W9 ground

private func testW9GroundDerivatives() throws {
    let heights = [0.3, 0.6, 1.5, 0.2, 0.9, 3.0]
    let bottom = heights.enumerated().map { Vec2(x: Double($0.offset) * 2.0 * hContact, y: $0.element * hContact) }
    let boundary = bottom + [Vec2(x: 10.0 * hContact, y: 20.0 * hContact), Vec2(x: 0.0, y: 20.0 * hContact)]
    let body = try fanKernel(boundary: boundary, center: Vec2(x: 5.0 * hContact, y: 10.0 * hContact), mu: 3.0, fixed: [3])
    let ground = Ground(y: 0.0)
    let world = try World(bodies: [body], configuration: WorldConfiguration(ground: ground))
    let layout = world.makeLayout(bodyIndices: [0])
    let positions = world.islandPositions(layout: layout, bodyPositions: [body.state.positions])
    let contact = world.groundContact(layout: layout, positions: positions, body: 0, ground: ground)
    let weights = world.bodies[0].boundaryWeights
    var expected = 0.0
    for (vertex, g) in heights.enumerated() where g < 1.0 {
        let d = g * hContact
        expected += 3.0 * weights[vertex] / hContact * (-(d - hContact) * (d - hContact) * log(d / hContact))
    }
    try expectNear(contact.energy, expected, tolerance: 1e-14 * expected, "ground energy must be the per-point sum without PP terms")
    let activeFree = heights.enumerated().filter { $0.element < 1.0 && $0.offset != 3 }.map(\.offset)
    try expect(contact.rows.count == activeFree.count, "one Schur row per active free point: \(contact.rows.count)")
    try expect(Set(contact.gradient.keys) == Set(activeFree.map { layout.dofByParticle[$0] + 1 }), "ground gradient must act only on active y DOFs")
    let step = 1e-11
    var gradientError = 0.0
    var hessianError = 0.0
    var gradientScale = 0.0
    for vertex in activeFree {
        let dof = layout.dofByParticle[vertex] + 1
        var plus = positions
        var minus = positions
        plus[vertex].y += step
        minus[vertex].y -= step
        let p = world.groundContact(layout: layout, positions: plus, body: 0, ground: ground)
        let m = world.groundContact(layout: layout, positions: minus, body: 0, ground: ground)
        let g = contact.gradient[dof]!
        gradientScale = max(gradientScale, abs(g))
        gradientError = max(gradientError, abs((p.energy - m.energy) / (2.0 * step) - g))
        let curvature = contact.rows.first { $0.jacobian[0].dof == dof }!.secondDerivative
        hessianError = max(hessianError, abs(((p.gradient[dof] ?? 0.0) - (m.gradient[dof] ?? 0.0)) / (2.0 * step) - curvature) / curvature)
        for other in activeFree where other != vertex {
            let otherDOF = layout.dofByParticle[other] + 1
            try expect((p.gradient[otherDOF] ?? 0.0) == (m.gradient[otherDOF] ?? 0.0), "ground Hessian must be diagonal")
        }
    }
    try expect(gradientError <= 1e-6 * gradientScale, "ground gradient FD: \(gradientError / gradientScale)")
    try expect(hessianError <= 1e-5, "ground Hessian FD: \(hessianError)")
    let (system, counts) = world.assemble(layout: layout, positions: positions, substepStart: [body.state.positions], inertialTarget: [body.state.positions], h: 1.0 / 240.0)
    let groundFree = WorldConfiguration()
    let plain = try World(bodies: [body], configuration: groundFree)
    let (plainSystem, _) = plain.assemble(layout: plain.makeLayout(bodyIndices: [0]), positions: positions, substepStart: [body.state.positions], inertialTarget: [body.state.positions], h: 1.0 / 240.0)
    try expect(system.baseDiagonal == plainSystem.baseDiagonal && system.baseGradient == plainSystem.baseGradient, "ground must not enter K0 or baseGradient")
    try expect(system.lowRankRows.count - plainSystem.lowRankRows.count == counts.groundRows, "ground rows must be Schur rows")
    let push = positions.indices.map { $0 == 0 ? Vec2(x: 0.0, y: -0.6 * hContact) : Vec2.zero }
    let fraction = world.earliestContactFraction(layout: layout, positions: positions, displacements: push)
    try expect(fraction != nil && abs(fraction! - 0.5) <= 1e-12, "ground CCD must return the linear root g0/-dy: \(String(describing: fraction))")
    print("W9 energy=\(contact.energy) expected=\(expected) activeRows=\(contact.rows.count) gradFDRel=\(gradientError / gradientScale) hessFDRel=\(hessianError) groundInK0=false ccdFraction=\(fraction!)")
}

// MARK: W10 ground and flat external edge scale

private func testW10GroundAndFlatWallScale() throws {
    let s = 5e-3
    let length = 0.1
    let height = 0.05
    let d = 0.5 * hContact
    func rectangleBoundary(spacing: Double) -> [Vec2] {
        var points: [Vec2] = []
        let nx = Int((length / spacing).rounded())
        let ny = Int((height / spacing).rounded())
        for i in 0..<nx { points.append(Vec2(x: Double(i) * length / Double(nx), y: d)) }
        for j in 0..<ny { points.append(Vec2(x: length, y: d + Double(j) * height / Double(ny))) }
        for i in 0..<nx { points.append(Vec2(x: length - Double(i) * length / Double(nx), y: d + height)) }
        for j in 0..<ny { points.append(Vec2(x: 0.0, y: d + height - Double(j) * height / Double(ny))) }
        return points
    }
    let mu = 5.0
    var lines: [String] = []
    for (label, bodySpacing, wallOffset, wallSpacing) in [("aligned", s, 0.0, s), ("half-offset", s, 0.5 * s, s), ("wall-2x-denser", s, 0.0, 0.5 * s)] {
        let body = try fanKernel(boundary: rectangleBoundary(spacing: bodySpacing), center: Vec2(x: 0.5 * length, y: d + 0.5 * height), mu: mu)
        let groundWorld = try World(bodies: [body], configuration: WorldConfiguration(ground: Ground(y: 0.0)))
        let groundLayout = groundWorld.makeLayout(bodyIndices: [0])
        let groundPositions = groundWorld.islandPositions(layout: groundLayout, bodyPositions: [body.state.positions])
        let groundEnergy = groundWorld.groundContact(layout: groundLayout, positions: groundPositions, body: 0, ground: Ground(y: 0.0)).energy
        let margin = 4.0 * s
        let wall = KinematicPolyline(vertices: [
            Vec2(x: length + margin + wallOffset, y: 0.0), Vec2(x: -margin + wallOffset, y: 0.0),
            Vec2(x: -margin + wallOffset, y: -0.05), Vec2(x: length + margin + wallOffset, y: -0.05),
        ])
        let wallWorld = try World(bodies: [body], configuration: WorldConfiguration(kinematicQuadratureSpacing: wallSpacing, obstacles: [wall]))
        let wallLayout = wallWorld.makeLayout(bodyIndices: [0])
        let wallPositions = wallWorld.islandPositions(layout: wallLayout, bodyPositions: [body.state.positions])
        let forward = World.sourceContact(
            positions: wallPositions, sources: wallLayout.bodySources[0], weights: wallLayout.bodySourceWeights[0], mu: mu,
            target: wallLayout.obstacleTargets[0], dofByParticle: wallLayout.dofByParticle, dofCount: wallLayout.dofCount
        )?.energy ?? 0.0
        let reverse = World.sourceContact(
            positions: wallPositions, sources: wallLayout.obstacleSources[0], weights: wallWorld.quadratures[0].weights, mu: mu,
            target: wallLayout.bodyTargets[0], dofByParticle: wallLayout.dofByParticle, dofCount: wallLayout.dofCount
        )?.energy ?? 0.0
        let wallEnergy = wallWorld.externalContact(layout: wallLayout, positions: wallPositions, body: 0, obstacle: 0).energy
        try expectNear(wallEnergy, forward + reverse, tolerance: 1e-14 * wallEnergy, "E_AW must be I(A->W)+I(W->A) scaled")
        let ratio = wallEnergy / groundEnergy
        if label == "aligned" { try expectNear(ratio, 1.0, tolerance: 1e-12, "aligned equal-density flat wall must match the ground scale") }
        lines.append("\(label) E_ground=\(groundEnergy) E_AW=\(wallEnergy) ratio=\(ratio) I(A->W)/I(W->A)=\(forward / reverse)")
    }
    print("W10 " + lines.joined(separator: "; "))
}

// MARK: W11 initial legality

private func testW11InitialLegality() throws {
    let ring = try annulusKernel(center: .zero, outerRadius: 0.05, innerRadius: 0.03, count: 24)
    let inHole = try fanKernel(boundary: circle(center: Vec2(x: 0.005, y: 0.0), radius: 0.01, count: 12), center: Vec2(x: 0.005, y: 0.0))
    _ = try World(bodies: [ring, inHole])
    var outcomes = ["hole: legal"]
    func expectThrow(_ label: String, _ expected: WorldInputError, _ make: () throws -> World) throws {
        do {
            _ = try make()
            throw TestFailure.assertion("\(label) must be rejected")
        } catch let error as WorldInputError {
            try expect(error == expected, "\(label): expected \(expected), got \(error)")
            outcomes.append("\(label): \(error)")
        }
    }
    let inMaterial = try fanKernel(boundary: circle(center: Vec2(x: 0.04, y: 0.0), radius: 0.004, count: 10), center: Vec2(x: 0.04, y: 0.0))
    try expectThrow("material nesting", .materialContainment(inner: 1, outer: 0)) { try World(bodies: [ring, inMaterial]) }
    let big = try fanKernel(boundary: circle(center: .zero, radius: 0.1, count: 16), center: .zero)
    let small = try fanKernel(boundary: circle(center: Vec2(x: 0.02, y: 0.0), radius: 0.01, count: 10), center: Vec2(x: 0.02, y: 0.0))
    try expectThrow("full nesting without hole", .materialContainment(inner: 1, outer: 0)) { try World(bodies: [big, small]) }
    let overlap = try fanKernel(boundary: circle(center: Vec2(x: 0.15, y: 0.0), radius: 0.1, count: 16), center: Vec2(x: 0.15, y: 0.0))
    try expectThrow("boundary intersection", .boundariesIntersect(first: 0, second: 1)) { try World(bodies: [big, overlap]) }
    let box = KinematicPolyline(vertices: [Vec2(x: -0.2, y: -0.2), Vec2(x: 0.2, y: -0.2), Vec2(x: 0.2, y: 0.2), Vec2(x: -0.2, y: 0.2)])
    try expectThrow("inside external polygon", .bodyInsideObstacle(body: 0, obstacle: 0)) { try World(bodies: [small], configuration: WorldConfiguration(obstacles: [box])) }
    let crossingBox = KinematicPolyline(vertices: [Vec2(x: 0.025, y: -0.02), Vec2(x: 0.05, y: -0.02), Vec2(x: 0.05, y: 0.02), Vec2(x: 0.025, y: 0.02)])
    try expectThrow("external polygon crossing the boundary", .obstacleIntersectsBody(obstacle: 0, body: 0)) { try World(bodies: [small], configuration: WorldConfiguration(obstacles: [crossingBox])) }
    let pebble = KinematicPolyline(vertices: [Vec2(x: -0.05, y: -0.005), Vec2(x: -0.04, y: -0.005), Vec2(x: -0.045, y: 0.005)])
    try expectThrow("external polygon inside the material", .obstacleInsideBodyMaterial(obstacle: 0, body: 0)) { try World(bodies: [big], configuration: WorldConfiguration(obstacles: [pebble])) }
    try expectThrow("below ground", .bodyBelowGround(body: 0)) { try World(bodies: [small], configuration: WorldConfiguration(ground: Ground(y: -0.005))) }
    print("W11 " + outcomes.joined(separator: "; "))
}

// MARK: W12 island merge after the Newton path leaves the initial broad phase

private func testW12IslandMergeOnPathOverlap() throws {
    func square(x0: Double) -> [Vec2] {
        let corners = [Vec2(x: x0, y: 0.0), Vec2(x: x0 + 0.01, y: 0.0), Vec2(x: x0 + 0.01, y: 0.01), Vec2(x: x0, y: 0.01)]
        var points: [Vec2] = []
        for side in 0..<4 {
            let next: Vec2 = corners[(side + 1) % 4]
            points.append(corners[side])
            points.append((corners[side] + next) * 0.5)
        }
        return points
    }
    var a = try fanKernel(boundary: square(x0: 0.0), center: Vec2(x: 0.005, y: 0.005), mu: 60.0, mass: 1e-4)
    let b = try fanKernel(boundary: square(x0: 0.012), center: Vec2(x: 0.017, y: 0.005), mu: 60.0, mass: 1e-4)
    // Grab on A's right mid vertex toward a target 4 mm inside B; y = x0, so the initial x0/y boxes are 2 mm apart.
    a.setGrab(GrabConstraint(vertex: 3, target: Vec2(x: 0.016, y: 0.005), compliance: 1e-3))
    var alone = try World(bodies: [a])
    let aloneResult = alone.step(dt: 1.0 / 240.0, substeps: 1, gravity: .zero)
    let aloneReach = alone.bodies[0].kernel.state.positions[3].x
    try expect(aloneResult.stopReason.isSuccess && aloneReach > 0.012, "A alone must travel past B's boundary to exercise the merge: x=\(aloneReach)")
    var world = try World(bodies: [a, b])
    let result = world.step(dt: 1.0 / 240.0, substeps: 1, gravity: .zero)
    let segment = result.segments[0]
    try expect(result.stopReason.isSuccess, "merged island must solve: \(result.stopReason)")
    try expect(segment.islandMerges == 1 && segment.islands == [[0, 1]], "path overlap must merge the islands: \(segment.islands) merges \(segment.islandMerges)")
    try expect((segment.minimumCrossGap ?? 0.0) > 0.0 && segment.crossRows > 0, "merged solve must end in positive-gap contact")
    let reach = world.bodies[0].kernel.state.positions[3].x
    let leftB = world.bodies[1].kernel.state.positions[7].x
    let inside = world.bodies[0].kernel.state.positions.prefix(8).contains {
        World.pointInMaterial($0, rings: world.bodies[1].kernel.reference.rings, positions: world.bodies[1].kernel.state.positions)
    }
    try expect(!inside && world.endStateViolation(world.bodies.map(\.kernel.state.positions)) == nil, "A must stay outside B after the merged solve")
    print("W12 aloneReach=\(aloneReach) islands=\(segment.islands) merges=\(segment.islandMerges) stop=\(segment.stopReason) crossRows=\(segment.crossRows) minGap=\(segment.minimumCrossGap!) reach=\(reach) BleftMid=\(leftB) outer=\(segment.outer.count)")
}

// MARK: Moving external geometry: feasible seed and atomic segments

private let hSegment = 1.0 / 240.0

/// Rectangle obstacle [x0,x1]x[y0,y1] translating with constant `velocity` from t=0 until `stop`, then at rest.
private func movingRectangle(x0: Double, x1: Double, y0: Double, y1: Double, velocity: Vec2, stop: Double = 1.0) -> KinematicPolyline {
    KinematicPolyline(
        vertices: [Vec2(x: x0, y: y0), Vec2(x: x1, y: y0), Vec2(x: x1, y: y1), Vec2(x: x0, y: y1)],
        keyframes: [KinematicKeyframe(time: 0.0, offset: .zero), KinematicKeyframe(time: stop, offset: velocity * stop)]
    )
}

/// Boundary-only strip between two parallel rails of `count` points each, quad-strip triangulated: every particle is a
/// boundary point, so a feasible seed can translate it rigidly.
private func stripKernel(rail0: [Vec2], rail1: [Vec2], mu: Double = 60.0, mass: Double = 1e-4, tau: Double = 0.0) throws -> Kernel {
    let n = rail0.count
    let positions = rail0 + rail1
    var ring = [0] + Array(n..<(2 * n)) + Array((1..<n).reversed())
    if Geometry.signedArea(positions: positions, indices: ring) < 0.0 { ring.reverse() }
    var triangles: [TriangleShapeConstraint] = []
    for j in 0..<(n - 1) {
        for var tri in [[j, n + j, n + j + 1], [j, n + j + 1, j + 1]] {
            if Geometry.signedArea(positions: positions, indices: tri) < 0.0 { tri.swapAt(1, 2) }
            triangles.append(try TriangleShapeConstraint(i0: tri[0], i1: tri[1], i2: tri[2], referencePositions: positions, shearModulusMu2D: mu))
        }
    }
    let area = abs(Geometry.signedArea(positions: positions, indices: ring))
    let reference = ReferenceShape(
        restPositions: positions, rings: [Ring(indices: ring, role: .outer)], distanceConstraints: [], angleConstraints: [],
        fillCurve: FillCurve(deflatedArea: area, normalArea: area, maxArea: area), neck: nil, triangleConstraints: triangles
    )
    return try Kernel(
        state: ParticleState(positions: positions, velocities: Array(repeating: .zero, count: positions.count), inverseMasses: Array(repeating: 1.0 / mass, count: positions.count)),
        reference: reference, parameters: KernelParameters(dampingRate: 0.0, materialRelaxationTime: tau)
    )
}

private func norm(_ values: [Double]) -> Double { sqrt(values.reduce(0.0) { $0 + $1 * $1 }) }

private func maxDistance(_ a: [Vec2], _ b: [Vec2]) -> Double { zip(a, b).reduce(0.0) { max($0, ($1.0 - $1.1).length) } }

private func stateSnapshot(_ world: World) -> [String] {
    var lines: [String] = []
    for body in world.bodies {
        let s = body.kernel.state
        lines.append("\(s.positions.map { [$0.x.bitPattern, $0.y.bitPattern] })")
        lines.append("\(s.velocities.map { [$0.x.bitPattern, $0.y.bitPattern] })")
        lines.append("\(s.previousPositions.map { [$0.x.bitPattern, $0.y.bitPattern] })")
        lines.append("\(body.kernel.fill.bitPattern)")
    }
    lines.append("\(world.time.bitPattern) \(world.obstacleTime.bitPattern)")
    lines.append("\(world.obstacleOffsets.map { [$0.x.bitPattern, $0.y.bitPattern] })")
    return lines
}

// MARK: W13 naive baseline (task W12): wall at W1, Newton from x0

private func testW13NaiveBaselineCannotAdvance() throws {
    let radius = 0.005
    let body = try fanKernel(boundary: circle(center: .zero, radius: radius, count: 16), center: .zero, mu: 60.0, mass: 1e-4)
    let gap = 0.5 * hContact
    let speed = 0.2
    let wall = movingRectangle(x0: -radius - gap - 0.01, x1: -radius - gap, y0: -0.02, y1: 0.02, velocity: Vec2(x: speed, y: 0.0))
    let advance = speed * hSegment
    var naive = try World(bodies: [body], configuration: WorldConfiguration(obstacles: [wall], newtonStart: .committedStart, maxSplitDepth: 0))
    let x0 = naive.bodies[0].kernel.state.positions
    let w1 = [wall.offset(at: hSegment)]
    let startViolation = naive.endStateViolation([x0], obstacleOffsets: w1)
    try expect(startViolation != nil, "x0 must be an infeasible state against the wall at W1")
    let y = [naive.bodies[0].kernel.globalInertialTarget(h: hSegment, gravity: .zero)]
    let newton = naive.solveSegment(initialIterate: [x0], inertialTarget: y, h: hSegment, obstacleOffsets: w1)
    let newtonViolation = newton.stopReason.isSuccess ? naive.endStateViolation(newton.positions, obstacleOffsets: w1) : newton.stopReason
    try expect(newtonViolation != nil, "Newton from x0 with the wall at W1 must not produce a committable state")
    let before = stateSnapshot(naive)
    let naiveResult = naive.step(dt: hSegment, substeps: 1, gravity: .zero)
    try expect(naiveResult.stopReason == .infeasibleStart && stateSnapshot(naive) == before, "naive start must be rejected without advancing: \(naiveResult.stopReason)")
    var naiveSplit = try World(bodies: [body], configuration: WorldConfiguration(obstacles: [wall], newtonStart: .committedStart))
    let splitResult = naiveSplit.step(dt: hSegment, substeps: 1, gravity: .zero)
    try expect(!splitResult.stopReason.isSuccess && naiveSplit.time == 0.0, "halving to depth 3 must not rescue the naive start: \(splitResult.stopReason) time \(naiveSplit.time)")
    var seeded = try World(bodies: [body], configuration: WorldConfiguration(obstacles: [wall], maxSplitDepth: 0))
    let seededResult = seeded.step(dt: hSegment, substeps: 1, gravity: .zero)
    try expect(seededResult.stopReason.isSuccess, "seeded segment must advance: \(seededResult.stopReason)")
    let segment = seededResult.segments[0]
    let leftmost = seeded.bodies[0].kernel.state.positions[8].x - x0[8].x
    try expect((segment.minimumExternalGap ?? 0.0) > 0.0 && segment.externalRows > 0, "seeded result must end in positive-gap wall contact")
    try expect(leftmost >= advance - gap, "contact point must keep up with the wall: moved \(leftmost), wall \(advance)")
    print("W13 wallAdvance=\(advance) startGap=\(gap) naiveStart=\(startViolation!) naiveNewton=\(newton.stopReason)->\(newtonViolation!) naiveStep=\(naiveResult.stopReason) naiveSplitStep=\(splitResult.stopReason) depth=\(splitResult.failure?.splitDepth ?? -1) splits=\(splitResult.splits); seeded=\(seededResult.stopReason) seedRounds=\(segment.seedRounds) seedConstraints=\(segment.seedConstraints) externalRows=\(segment.externalRows) minGap=\(segment.minimumExternalGap!) contactPointMoved=\(leftmost)")
}

// MARK: W14 seed properties (task W13)

private func testW14SeedProperties() throws {
    let radius = 0.005
    let body = try fanKernel(boundary: circle(center: .zero, radius: radius, count: 16), center: .zero, mu: 60.0, mass: 1e-4, velocities: Array(repeating: Vec2(x: -0.05, y: 0.01), count: 17), tau: 0.04)
    let gap = 0.5 * hContact
    let wall = movingRectangle(x0: -radius - gap - 0.01, x1: -radius - gap, y0: -0.02, y1: 0.02, velocity: Vec2(x: 0.2, y: 0.0))
    let world = try World(bodies: [body], configuration: WorldConfiguration(obstacles: [wall]))
    let x0 = world.bodies[0].kernel.state.positions
    let y = world.bodies[0].kernel.globalInertialTarget(h: hSegment, gravity: .zero)
    let w0 = world.obstacleOffsets
    let w1 = [wall.offset(at: hSegment)]
    let seed = world.feasibleSeed(x0: [x0], y: [y], w0: w0, w1: w1)
    guard let zs = seed.z else { throw TestFailure.assertion("seed must be found: \(seed.reason)") }
    let z = zs[0]
    let layout = world.makeLayout(bodyIndices: [0])
    let seedPath = world.relativePath(layout: layout, start: [x0], end: [z], from: w0, to: w1)
    try expect(world.earliestSpaceTimeEvent(layout: layout, positions: seedPath.positions, displacements: seedPath.displacements) == nil, "(x0,W0)->(z,W1) must be contact-free")
    let seedGap = world.contactState(positions: [z], obstacleOffsets: w1).external ?? 0.0
    try expect(seedGap > 0.0 && !seed.constraints.isEmpty && maxDistance(z, y) > 0.0, "z must be a strictly positive-gap correction of y")
    try expect(world.bodies[0].kernel.feasiblePredictionScale(positions: x0, displacements: zip(z, x0).map { $0 - $1 }) == 1.0, "x0->z must keep every triangle feasible")
    var committed = world
    let result = committed.step(dt: hSegment, substeps: 1, gravity: .zero)
    try expect(result.stopReason == .converged, "seeded segment must converge: \(result.stopReason)")
    let state = committed.bodies[0].kernel.state
    let x = state.positions
    try expect(maxDistance(x, z) > 1e-7, "z must not be committed")
    try expect(state.previousPositions == x0 && zip(zip(x, x0), state.velocities).allSatisfy { ($0.0 - $0.1) / hSegment == $1 }, "commit must be x with v=(x-x0)/h")
    let fromSeed = world.solveSegment(initialIterate: [z], inertialTarget: [y], h: hSegment, obstacleOffsets: w1)
    try expect(fromSeed.positions[0] == x, "committed result must be Newton from z toward y")
    func gradientNorm(_ positions: [Vec2], target: [Vec2]) -> Double {
        let island = world.islandPositions(layout: layout, bodyPositions: [positions], obstacleOffsets: w1)
        return norm(world.assemble(layout: layout, positions: island, substepStart: [x0], inertialTarget: [target], h: hSegment).system.gradient)
    }
    let gradientAtX = gradientNorm(x, target: y)
    let gradientAtZ = gradientNorm(z, target: y)
    let gradientWrongTarget = gradientNorm(x, target: z)
    try expect(gradientAtX <= 1e-6 * gradientAtZ && gradientWrongTarget >= 1e3 * gradientAtX, "x must be a stationary point of the true-target energy: |g(x)|=\(gradientAtX) |g(z)|=\(gradientAtZ) |g_z(x)|=\(gradientWrongTarget)")
    let rigid = x0.map { $0 + (w1[0] - w0[0]) }
    let rigidPath = world.relativePath(layout: layout, start: [x0], end: [rigid], from: w0, to: w1)
    try expect(world.earliestSpaceTimeEvent(layout: layout, positions: rigidPath.positions, displacements: rigidPath.displacements) == nil, "rigid wall-following start must be feasible")
    let fromRigid = world.solveSegment(initialIterate: [rigid], inertialTarget: [y], h: hSegment, obstacleOffsets: w1)
    try expect(fromRigid.stopReason == .converged, "Newton from the rigid start must converge: \(fromRigid.stopReason)")
    let spread = maxDistance(fromRigid.positions[0], x)
    try expect(spread <= 1e-8, "two feasible starts must reach the same solution: \(spread)")
    let externalRows = result.segments[0].externalRows
    print("W14 seedRounds=\(seed.rounds) constraints=\(seed.constraints.count) |z-y|max=\(maxDistance(z, y)) seedGap=\(seedGap) |x-z|max=\(maxDistance(x, z)) |g_y(x)|=\(gradientAtX) |g_y(z)|=\(gradientAtZ) |g_z(x)|=\(gradientWrongTarget) outerFromSeed=\(fromSeed.outer.count) outerFromRigid=\(fromRigid.outer.count) |x_seed-x_rigid|max=\(spread) externalRows=\(externalRows) endGap=\(result.segments[0].minimumExternalGap!)")
}

// MARK: W15 sustained push (task W14)

private func testW15SustainedPush() throws {
    let radius = 0.01
    let count = 16
    let body = try fanKernel(boundary: circle(center: .zero, radius: radius, count: count), center: .zero, mu: 60.0, mass: 1e-3, tau: 0.04)
    let gap = 0.5 * hContact
    let speed = 0.2
    let face = -radius - gap
    let wall = movingRectangle(x0: face - 0.02, x1: face, y0: -0.05, y1: 0.05, velocity: Vec2(x: speed, y: 0.0))
    var world = try World(bodies: [body], configuration: WorldConfiguration(obstacles: [wall]))
    let masses = world.bodies[0].kernel.state.inverseMasses.map { 1.0 / $0 }
    let totalMass = masses.reduce(0.0, +)
    func kinetic() -> Double { zip(world.bodies[0].kernel.state.velocities, masses).reduce(0.0) { $0 + 0.5 * $1.1 * $1.0.lengthSquared } }
    let kinetic0 = kinetic()
    let stored0 = world.storedEnergy(positions: world.bodies.map(\.kernel.state.positions))
    var externalWork = 0.0
    var drag = 0.0
    var material = 0.0
    var minimumGap = Double.infinity
    var maxRounds = 0
    var maxConstraints = 0
    var contactSubsteps = 0
    var splits = 0
    var boundaryVelocities: [Double] = []
    var centroidVelocities: [Double] = []
    var frameGaps: [Double] = []
    let substeps = 120
    for frame in 0..<(substeps / 2) {
        let result = world.step(dt: 2.0 * hSegment, substeps: 2, gravity: .zero)
        try expect(result.stopReason.isSuccess, "frame \(frame) must advance: \(result.stopReason) \(String(describing: result.failure?.reason))")
        splits += result.splits
        for segment in result.segments {
            let segmentGap = segment.minimumExternalGap ?? .infinity
            try expect(segmentGap > 0.0, "gap must stay positive")
            minimumGap = min(minimumGap, segmentGap)
            maxRounds = max(maxRounds, segment.seedRounds)
            maxConstraints = max(maxConstraints, segment.seedConstraints)
            if segment.externalRows > 0 { contactSubsteps += 1 }
            externalWork += segment.externalWork
            drag += segment.dragDissipation
            material += segment.materialDissipation
        }
        frameGaps.append(result.segments.last!.minimumExternalGap!)
        let state = world.bodies[0].kernel.state
        try expect(world.bodies[0].kernel.topologyIsValid(positions: state.positions, checkOrientation: true), "no crossing or inversion")
        let wallFace = face + world.obstacleOffsets[0].x
        let contact = (0..<count).filter { state.positions[$0].x - wallFace < hContact }
        centroidVelocities.append(zip(state.velocities, masses).reduce(0.0) { $0 + $1.0.x * $1.1 } / totalMass)
        boundaryVelocities.append(contact.isEmpty ? .nan : contact.map { state.velocities[$0].x }.reduce(0.0, +) / Double(contact.count))
    }
    let kinetic1 = kinetic()
    let stored1 = world.storedEnergy(positions: world.bodies.map(\.kernel.state.positions))
    let residual = (kinetic1 - kinetic0) + (stored1 - stored0) + drag + material - externalWork
    let contactFrames = boundaryVelocities.indices.filter { !boundaryVelocities[$0].isNaN }
    try expect(!contactFrames.isEmpty, "the wall must reach the body")
    let boundaryError = contactFrames.map { abs(boundaryVelocities[$0] - speed) / speed }.max()!
    let lastContact = contactFrames.max()!
    let finalCentroid = centroidVelocities.last!
    let impulseWork = totalMass * finalCentroid * speed
    print("W15 substeps=\(substeps) speed=\(speed) mass=\(totalMass) splits=\(splits) minGap=\(minimumGap) contactSubsteps=\(contactSubsteps) maxSeedRounds=\(maxRounds) maxSeedConstraints=\(maxConstraints) contactFrames=\(contactFrames.map { $0 + 1 }) boundaryVelRelErrInContact=\(boundaryError) finalCentroidV/v=\(finalCentroid / speed) centroidV=\(centroidVelocities.prefix(8).map { String(format: "%.4f", $0) }.joined(separator: ",")),... boundaryV=\(boundaryVelocities.prefix(8).map { $0.isNaN ? "-" : String(format: "%.4f", $0) }.joined(separator: ",")),... gapLastContact=\(frameGaps[lastContact]) gapEnd=\(frameGaps.last!) W_ext=\(externalWork) M*v_end*v=\(impulseWork) relDiff=\(abs(externalWork - impulseWork) / externalWork) dKE=\(kinetic1 - kinetic0) dStored=\(stored1 - stored0) drag=\(drag) material=\(material) residual=\(residual)")
    try expect(abs(externalWork - impulseWork) <= 1e-3 * externalWork, "external work must equal wall speed times the momentum it delivered: \(externalWork) vs \(impulseWork)")
    try expect(splits == 0, "every segment must be accepted without halving")
    try expect(boundaryError <= 0.01, "the contact-side boundary must move with the wall while in contact")
    try expect(finalCentroid >= speed && finalCentroid <= 2.0 * speed, "the body must leave at no less than the wall speed")
    try expect(zip(frameGaps[lastContact...], frameGaps[lastContact...].dropFirst()).allSatisfy { $0 < $1 }, "after the last contact the gap must grow")
}

// MARK: W16 atomic failure (task W15): two plates squeeze a thin strip

private func testW16AtomicSeedFailure() throws {
    let thickness = 1e-3
    let length = 0.01
    let rail0 = (0...4).map { Vec2(x: Double($0) * length / 4.0, y: 0.0) }
    let rail1 = rail0.map { $0 + Vec2(x: 0.0, y: thickness) }
    let strip = try stripKernel(rail0: rail0, rail1: rail1)
    let gap = 0.5 * hContact
    let speed = 1.5
    let lower = movingRectangle(x0: -0.01, x1: 0.02, y0: -gap - 0.01, y1: -gap, velocity: Vec2(x: 0.0, y: speed))
    let upper = movingRectangle(x0: -0.01, x1: 0.02, y0: thickness + gap, y1: thickness + gap + 0.01, velocity: Vec2(x: 0.0, y: -speed))
    var world = try World(bodies: [strip], configuration: WorldConfiguration(obstacles: [lower, upper]))
    world.setFill(0.7, body: 0)
    let before = stateSnapshot(world)
    let result = world.step(dt: hSegment, substeps: 1, gravity: .zero)
    try expect(stateSnapshot(world) == before, "failed segment must leave positions, velocities, previous positions, fill, time and external-geometry time and offsets bitwise unchanged")
    try expect(result.stopReason == .seedInfeasible, "squeezing the strip must be reported as seed infeasible: \(result.stopReason)")
    guard let failure = result.failure else { throw TestFailure.assertion("failure record missing") }
    try expect(failure.splitDepth == 3 && failure.h == hSegment / 8.0 && result.splits == 3, "shortest failing segment must be depth 3: depth \(failure.splitDepth) h \(failure.h)")
    try expect(failure.positions[0] == strip.state.positions && failure.fills == [0.7] && failure.obstacleOffsetsEnd.count == 2
               && failure.failingEvent != nil && !failure.seedConstraints.isEmpty && failure.inertialTarget.count == 1, "frozen record must carry the start state, y, W0/W1, the constraints and the failing pair")
    let owners = Set(failure.seedConstraints.map { $0.edgeOwner } + failure.seedConstraints.map { $0.pointOwner })
    try expect(owners.contains(-1) && owners.contains(-2), "both plates must appear in the constraint set: \(owners)")
    let event = failure.failingEvent!
    // Body-only constraints have a zero right side (z = x0 satisfies them), so a contradiction needs the plate rows; the
    // constraint whose addition makes the set contradictory is the strip's own self-contact event.
    try expect(event.pointOwner == 0 && event.edgeOwner == 0, "the contradiction must appear when the strip self-contact constraint is added: point owner \(event.pointOwner), edge owner \(event.edgeOwner)")
    print("W16 reason=\(result.stopReason) splits=\(result.splits) depth=\(failure.splitDepth) h=\(failure.h) rounds=\(failure.seedRounds) constraints=\(failure.seedConstraints.count) failing=(point \(event.point) owner \(event.pointOwner), edge \(event.edge0)-\(event.edge1) owner \(event.edgeOwner), n=(\(event.normal.x),\(event.normal.y)), s=\(event.edgeParameter), t=\(event.eventFraction)) W0=\(failure.obstacleOffsetsStart.map { [$0.x, $0.y] }) W1=\(failure.obstacleOffsetsEnd.map { [$0.x, $0.y] }) stateBitwiseUnchanged=true")
}

// MARK: W17 tunneling: a fast thin plate crosses a thin strip within one segment

private func testW17RelativeCCDTunneling() throws {
    let thickness = 1e-3
    let rail0 = (0...4).map { Vec2(x: 0.0, y: Double($0) * 0.005) }
    let rail1 = rail0.map { $0 + Vec2(x: thickness, y: 0.0) }
    let strip = try stripKernel(rail0: rail0, rail1: rail1)
    let travel = 3e-3
    let plate = movingRectangle(x0: -1.5e-3, x1: -0.5e-3, y0: -0.01, y1: 0.03, velocity: Vec2(x: travel / hSegment, y: 0.0))
    var world = try World(bodies: [strip], configuration: WorldConfiguration(obstacles: [plate]))
    let x0 = strip.state.positions
    let w0 = world.obstacleOffsets
    let w1 = [plate.offset(at: hSegment)]
    let layout = world.makeLayout(bodyIndices: [0])
    let path = world.relativePath(layout: layout, start: [x0], end: [x0], from: w0, to: w1)
    let relative = world.earliestSpaceTimeEvent(layout: layout, positions: path.positions, displacements: path.displacements)
    let fraction = BoundaryCCD.earliestContactFraction(positions: path.positions, displacements: path.displacements, edges: layout.ccdEdges, owners: layout.ccdOwners, includeSameOwner: true)
    let atW1 = world.islandPositions(layout: layout, bodyPositions: [x0], obstacleOffsets: w1)
    let staticEvent = BoundaryCCD.earliestContactEvent(positions: atW1, displacements: Array(repeating: .zero, count: atW1.count), edges: layout.ccdEdges, owners: layout.ccdOwners, includeSameOwner: true)
    try expect(staticEvent == nil && world.endStateViolation([x0], obstacleOffsets: w1) == nil, "fixture: with the plate at rest at W1 nothing overlaps the strip")
    try expect(relative != nil && relative!.fraction == fraction, "only the relative space-time CCD sees the crossing: \(String(describing: relative)) fraction \(String(describing: fraction))")
    let result = world.step(dt: hSegment, substeps: 1, gravity: .zero)
    try expect(result.stopReason.isSuccess, "the strip must be carried by the plate: \(result.stopReason)")
    let plateFace = -0.5e-3 + world.obstacleOffsets[0].x
    let behind = world.bodies[0].kernel.state.positions.filter { $0.x <= plateFace }.count
    let segment = result.segments[0]
    try expect(behind == 0 && (segment.minimumExternalGap ?? 0.0) > 0.0, "no strip point may be left behind the plate: \(behind)")
    print("W17 plateTravel=\(travel) relativeEvent=(t \(relative!.fraction), point \(relative!.point), edge \(relative!.edge0)-\(relative!.edge1)) staticAtW1=nil committed=\(result.stopReason) seedRounds=\(segment.seedRounds) seedConstraints=\(segment.seedConstraints) splits=\(result.splits) minStripX-plateFace=\(world.bodies[0].kernel.state.positions.map { $0.x - plateFace }.min()!) externalRows=\(segment.externalRows) W_ext=\(segment.externalWork)")
}

// MARK: W18 keyframe inside a segment: the segment is cut there, so the chord is the prescribed path

private func testW18KeyframeInsideSegment() throws {
    let rail0 = (0...4).map { Vec2(x: 0.0, y: Double($0) * 0.005) }
    let rail1 = rail0.map { $0 + Vec2(x: 1e-3, y: 0.0) }
    let strip = try stripKernel(rail0: rail0, rail1: rail1)
    let reach = 3e-3
    // The 1 mm plate starts 0.5 mm left of the strip, reaches +3 mm (past the whole strip) at h/2 and is back at 0 at h,
    // so the chord W0 -> W1 of the uncut segment is zero.
    let plate = KinematicPolyline(
        vertices: [Vec2(x: -1.5e-3, y: -0.01), Vec2(x: -0.5e-3, y: -0.01), Vec2(x: -0.5e-3, y: 0.03), Vec2(x: -1.5e-3, y: 0.03)],
        keyframes: [KinematicKeyframe(time: 0.0, offset: .zero), KinematicKeyframe(time: 0.5 * hSegment, offset: Vec2(x: reach, y: 0.0)), KinematicKeyframe(time: hSegment, offset: .zero)]
    )
    var world = try World(bodies: [strip], configuration: WorldConfiguration(obstacles: [plate]))
    let cuts = world.interiorKeyframeTimes(from: 0.0, to: hSegment)
    try expect(cuts == [0.5 * hSegment], "the interior keyframe must cut the segment: \(cuts)")
    // Rounding guard: 240 substeps of 1/240 s end 2.3e-15 s before a keyframe at 1 s (D1); that keyframe is no cut.
    var accumulated = 0.0
    for _ in 0..<240 { accumulated += hSegment }
    let stopping = try World(bodies: [strip], configuration: WorldConfiguration(obstacles: [movingRectangle(x0: -1.0, x1: -0.5, y0: -1.0, y1: 1.0, velocity: Vec2(x: 1.0, y: 0.0))]))
    let nearEnd = stopping.interiorKeyframeTimes(from: accumulated - hSegment, to: accumulated) + stopping.interiorKeyframeTimes(from: accumulated, to: accumulated + hSegment)
    let straddle = stopping.interiorKeyframeTimes(from: 1.0 - 0.5 * hSegment, to: 1.0 + 0.5 * hSegment)
    try expect(accumulated != 1.0 && nearEnd.isEmpty && straddle == [1.0], "a keyframe at rounding distance from a segment end must not cut, a mid-segment one must: \(accumulated) \(nearEnd) \(straddle)")
    let x0 = world.bodies[0].kernel.state.positions
    let result = world.step(dt: hSegment, substeps: 1, gravity: .zero)
    try expect(result.stopReason.isSuccess, "the cut segment must advance: \(result.stopReason)")
    let pieces = result.segments
    try expect(pieces.count == 2 && pieces.allSatisfy { $0.h == 0.5 * hSegment && $0.splitDepth == 0 } && result.splits == 0, "two keyframe pieces of h/2: \(pieces.map(\.h))")
    try expect(world.time == hSegment && world.obstacleTime == hSegment && world.obstacleOffsets == [.zero], "the pieces must end at t0+h with W(t0+h)")
    let advance = zip(world.bodies[0].kernel.state.positions, x0).map { $0.x - $1.x }.min()!
    try expect(advance >= reach - 0.5e-3, "at h/2 the plate face is at +2.5 mm, so the whole strip must have been carried past it: \(advance)")
    try expect(pieces[0].externalWork > 0.0 && pieces[1].externalWork == 0.0, "work is booked on the pushing piece only: \(pieces.map(\.externalWork))")
    print("W18 cuts=\(cuts) snappedNearEnd=\(nearEnd) straddle=\(straddle) accumulated240-1=\(accumulated - 1.0) stop=\(result.stopReason) pieces h=\(pieces.map(\.h)) reasons=\(pieces.map(\.stopReason.rawValue)) seed=\(pieces.map(\.seedRounds))/\(pieces.map(\.seedConstraints)) minStripAdvance=\(advance) W_ext=\(pieces.map(\.externalWork)) endOffset=\(world.obstacleOffsets[0].x)")
}

// MARK: W19 hole rings take part in the world CCD

private func testW19HoleRingCCD() throws {
    let inner = 0.03
    let ring = try annulusKernel(center: .zero, outerRadius: 0.05, innerRadius: inner, count: 24, mu: 60.0)
    let radius = 0.002
    let start = inner - radius - 0.5 * hContact
    let small = try fanKernel(
        boundary: circle(center: Vec2(x: start, y: 0.0), radius: radius, count: 12), center: Vec2(x: start, y: 0.0), mu: 60.0, mass: 1e-4,
        velocities: Array(repeating: Vec2(x: 1e-3 / hSegment, y: 0.0), count: 13)
    )
    var world = try World(bodies: [ring, small])
    let rings = world.bodies[0].kernel.reference.rings
    let x0 = world.bodies.map(\.kernel.state.positions)
    let y = world.bodies.map { $0.kernel.globalInertialTarget(h: hSegment, gravity: .zero) }
    let yInMaterial = y[1].prefix(12).filter { World.pointInMaterial($0, rings: rings, positions: x0[0]) }.count
    try expect(yInMaterial > 0, "fixture: y must carry the small body across the hole edge")
    let seed = world.feasibleSeed(x0: x0, y: y, w0: [], w1: [])
    // Body 0 has layout offset 0, so its hole ring keeps its local indices.
    let hole = Set(rings.first { $0.role == .hole }!.indices)
    let holeConstraints = seed.constraints.filter { ($0.edgeOwner == 0 && hole.contains($0.edge0)) || ($0.pointOwner == 0 && hole.contains($0.point)) }
    try expect(seed.z != nil && !holeConstraints.isEmpty, "the seed must see the hole ring: \(seed.reason), \(holeConstraints.count) hole constraints of \(seed.constraints.count)")
    let result = world.step(dt: hSegment, substeps: 1, gravity: .zero)
    try expect(result.stopReason.isSuccess && result.splits == 0, "the segment must advance unsplit: \(result.stopReason) splits \(result.splits)")
    let state = world.bodies.map(\.kernel.state.positions)
    let inMaterial = state[1].prefix(12).filter { World.pointInMaterial($0, rings: rings, positions: state[0]) }.count
    let segment = result.segments[0]
    try expect(inMaterial == 0 && (segment.minimumCrossGap ?? 0.0) > 0.0 && segment.crossRows > 0, "the small body must stay in the hole in positive-gap contact: \(inMaterial) in material")
    print("W19 yPointsInMaterial=\(yInMaterial) seedRounds=\(seed.rounds) constraints=\(seed.constraints.count) holeConstraints=\(holeConstraints.count) stop=\(result.stopReason) splits=\(result.splits) crossRows=\(segment.crossRows) minGap=\(segment.minimumCrossGap!) pointsInMaterial=\(inMaterial) maxX=\(state[1].map(\.x).max()!)")
}

// MARK: W20 external quadrature weights on edges that are not multiples of the spacing

private func testW20QuadratureWeights() throws {
    let spacing = 5e-3
    let vertices = [Vec2(x: 0.0, y: 0.0), Vec2(x: 0.012, y: 0.0), Vec2(x: 0.013, y: 0.007), Vec2(x: -0.001, y: 0.0065)]
    let quadrature = KinematicQuadrature(polyline: KinematicPolyline(vertices: vertices), spacing: spacing)
    var nodes: [Vec2] = []
    var following: [Double] = []
    var perimeter = 0.0
    var pieceCounts: [Int] = []
    for k in vertices.indices {
        let a = vertices[k]
        let b = vertices[(k + 1) % vertices.count]
        let length = (b - a).length
        let pieces = Int((length / spacing).rounded(.up))
        pieceCounts.append(pieces)
        perimeter += length
        for j in 0..<pieces {
            nodes.append(a + (b - a) * (Double(j) / Double(pieces)))
            following.append(length / Double(pieces))
        }
    }
    let m = nodes.count
    let expected = (0..<m).map { 0.5 * (following[$0] + following[($0 + m - 1) % m]) }
    let weightError = zip(quadrature.weights, expected).map { abs($0 - $1) / $1 }.max() ?? .infinity
    let sum = quadrature.weights.reduce(0.0, +)
    try expect(quadrature.nodes.count == m && maxDistance(quadrature.nodes, nodes) <= 1e-18 && following.allSatisfy { $0 <= spacing }, "nodes must split every edge into ceil(L/spacing) equal collinear pieces")
    try expect(weightError <= 1e-12 && abs(sum - perimeter) <= 1e-12 * perimeter && Set(expected.map { $0.bitPattern }).count > 2, "weights must be the arc-length shares: maxRel \(weightError), sum \(sum) perimeter \(perimeter)")
    print("W20 spacing=\(spacing) pieces=\(pieceCounts) nodes=\(m) weights=\(quadrature.weights.map { String(format: "%.6g", $0) }.joined(separator: ",")) maxRelToArcShare=\(weightError) sum-perimeter=\(sum - perimeter)")
}

// MARK: W21 each acceptance check rejects a constructed end state that only it can see

private func testW21AcceptanceChecks() throws {
    let body = try fanKernel(boundary: circle(center: .zero, radius: 0.005, count: 16), center: .zero, mu: 60.0, mass: 1e-4)
    let x0 = body.state.positions
    func translated(_ d: Vec2) -> [Vec2] { x0.map { $0 + d } }
    // (a) End state wholly inside a static box: no edge crosses the box, only the point-in-polygon test sees it.
    let box = KinematicPolyline(vertices: [Vec2(x: 0.02, y: -0.02), Vec2(x: 0.06, y: -0.02), Vec2(x: 0.06, y: 0.02), Vec2(x: 0.02, y: 0.02)])
    let boxed = try World(bodies: [body], configuration: WorldConfiguration(obstacles: [box]))
    let inside = translated(Vec2(x: 0.04, y: 0.0))
    try expect(!World.ringSetsIntersect([Ring(indices: Array(box.vertices.indices), role: .outer)], box.vertices, body.reference.rings, inside), "fixture (a): no edge may cross the box")
    let a = boxed.acceptanceViolation(x0: [x0], x: [inside], w0: [.zero], w1: [.zero])
    try expect(a?.reason == .obstacleIntersection, "an end state inside the obstacle must be rejected by the end-state check: \(String(describing: a?.reason))")
    // (b) End state past a thin static plate: the end is legal, only the space-time path CCD sees the crossing.
    let plate = KinematicPolyline(vertices: [Vec2(x: 0.008, y: -0.02), Vec2(x: 0.009, y: -0.02), Vec2(x: 0.009, y: 0.02), Vec2(x: 0.008, y: 0.02)])
    let plated = try World(bodies: [body], configuration: WorldConfiguration(obstacles: [plate]))
    let past = translated(Vec2(x: 0.02, y: 0.0))
    try expect(plated.endStateViolation([past]) == nil, "fixture (b): the end state must be legal")
    let b = plated.acceptanceViolation(x0: [x0], x: [past], w0: [.zero], w1: [.zero])
    try expect(b?.reason == .acceptPathContact && b?.event != nil, "a path through the plate must be rejected by the path CCD: \(String(describing: b?.reason))")
    // (c) x = A x0 with A = diag(-1, -4): the end polygon is legal with the same orientation (det A = 4), but along the
    // straight path det((1-t)I + tA) = (1-2t)(1-5t) < 0 for 0.2 < t < 0.5, so every triangle inverts on the way. Self
    // contact is off so that the collapse is not reported first by the path CCD.
    let free = try World(bodies: [body], configuration: WorldConfiguration(selfContact: .disabled))
    let mapped = x0.map { Vec2(x: -$0.x, y: -4.0 * $0.y) }
    try expect(free.endStateViolation([mapped]) == nil, "fixture (c): the mapped end state must be legal")
    let c = free.acceptanceViolation(x0: [x0], x: [mapped], w0: [], w1: [])
    try expect(c?.reason == .acceptTriangleInfeasible, "a path that inverts the triangles must be rejected by the triangle check: \(String(describing: c?.reason))")
    let control = plated.acceptanceViolation(x0: [x0], x: [translated(Vec2(x: 0.001, y: 0.0))], w0: [.zero], w1: [.zero])
    try expect(control == nil, "a clean short translation must pass every check: \(String(describing: control?.reason))")
    print("W21 insideBox=\(a!.reason) pastPlate=\(b!.reason) event=(point \(b!.event!.point), edge \(b!.event!.edge0)-\(b!.event!.edge1), t \(b!.event!.eventFraction)) invertedPath=\(c!.reason) control=nil")
}

// MARK: W22 seed triangle check and a successful split

private func testW22SeedTriangleAndSplit() throws {
    let radius = 0.005
    let body = try fanKernel(boundary: circle(center: .zero, radius: radius, count: 16), center: .zero, mu: 60.0, mass: 1e-4)
    let gap = 0.5 * hContact
    let travel = 3e-3
    let wall = movingRectangle(x0: -radius - gap - 0.01, x1: -radius - gap, y0: -0.02, y1: 0.02, velocity: Vec2(x: travel / hSegment, y: 0.0), stop: hSegment)
    var world = try World(bodies: [body], configuration: WorldConfiguration(obstacles: [wall]))
    let x0 = world.bodies[0].kernel.state.positions
    let y = world.bodies[0].kernel.globalInertialTarget(h: hSegment, gravity: .zero)
    // The wall covers 3 mm of a 5 mm radius in one segment; projecting only the constrained points drags the wall-side
    // boundary past the fixed-in-place centre, so the contact-free candidate inverts triangles.
    let seed = world.feasibleSeed(x0: [x0], y: [y], w0: world.obstacleOffsets, w1: [wall.offset(at: hSegment)])
    try expect(seed.reason == .seedTriangleInfeasible && seed.z == nil && !seed.constraints.isEmpty, "the unsplit seed must be rejected by the triangle check: \(seed.reason)")
    let result = world.step(dt: hSegment, substeps: 1, gravity: .zero)
    try expect(result.stopReason.isSuccess && result.splits == 1 && result.segments.map(\.splitDepth) == [1, 1] && result.segments.map(\.h) == [0.5 * hSegment, 0.5 * hSegment], "the halves must succeed: \(result.stopReason) splits \(result.splits) h \(result.segments.map(\.h))")
    try expect(world.time == hSegment && world.obstacleTime == hSegment && world.obstacleOffsets == [wall.offset(at: hSegment)], "the halves must end at t0+h with W(t0+h): time \(world.time)")
    let state = world.bodies[0].kernel.state
    let hLocal = 0.5 * hSegment
    try expect(zip(zip(state.positions, state.previousPositions), state.velocities).allSatisfy { ($0.0 - $0.1) / hLocal == $1 }, "velocities must be (x - x0)/h with the local h of the last half")
    let leftmost = state.positions[8].x - x0[8].x
    try expect(leftmost >= travel - gap && (result.segments.last!.minimumExternalGap ?? 0.0) > 0.0, "the contact point must keep up with the wall: \(leftmost)")
    print("W22 unsplitSeed=\(seed.reason) rounds=\(seed.rounds) constraints=\(seed.constraints.count) step=\(result.stopReason) splits=\(result.splits) h=\(result.segments.map(\.h)) seed=\(result.segments.map(\.seedRounds))/\(result.segments.map(\.seedConstraints)) time=\(world.time) contactPointMoved=\(leftmost) endGap=\(result.segments.last!.minimumExternalGap!)")
}

// MARK: W23 two moving bodies: seed constraints on both sides, post-Newton atomicity and a successful split

private func twoFanWorld(relativeSpeed: Double, configuration: WorldConfiguration = WorldConfiguration()) throws -> World {
    let radius = 0.005
    let ca = Vec2(x: -radius - 0.25 * hContact, y: 0.0)
    let cb = Vec2(x: radius + 0.25 * hContact, y: 0.001)
    let a = try fanKernel(boundary: circle(center: ca, radius: radius, count: 16), center: ca, mu: 60.0, mass: 1e-4, velocities: Array(repeating: Vec2(x: 0.5 * relativeSpeed, y: 0.0), count: 17), tau: 0.04)
    let b = try fanKernel(boundary: circle(center: cb, radius: radius, count: 16), center: cb, mu: 60.0, mass: 1e-4, velocities: Array(repeating: Vec2(x: -0.5 * relativeSpeed, y: 0.0), count: 17), tau: 0.04)
    return try World(bodies: [a, b], configuration: configuration)
}

/// Smallest n.[(z_p-x0_p) - (1-s)(z_a-x0_a) - s(z_b-x0_b)] over the constraints, recomputed from the recorded point, edge,
/// s and n with every particle's own displacement (external nodes W1-W0, fixed particles 0).
private func worstConstraintSlack(_ world: World, _ constraints: [WorldSeedConstraint], x0: [[Vec2]], z: [[Vec2]], w0: [Vec2], w1: [Vec2]) -> Double {
    let layout = world.makeLayout(bodyIndices: Array(world.bodies.indices))
    let start = world.islandPositions(layout: layout, bodyPositions: x0, obstacleOffsets: w0)
    let end = world.islandPositions(layout: layout, bodyPositions: z, obstacleOffsets: w1)
    return constraints.map { c -> Double in
        func d(_ i: Int) -> Vec2 { end[i] - start[i] }
        if c.edge0 < 0 { return Vec2.dot(c.normal, d(c.point)) }
        return Vec2.dot(c.normal, d(c.point) - d(c.edge0) * (1.0 - c.edgeParameter) - d(c.edge1) * c.edgeParameter)
    }.min() ?? .infinity
}

private func testW23TwoBodySeedAtomicitySplit() throws {
    // (i) 1 m/s: y crosses; the seed constrains points of each body against edges of the other.
    var slow = try twoFanWorld(relativeSpeed: 1.0)
    let x0 = slow.bodies.map(\.kernel.state.positions)
    let y = slow.bodies.map { $0.kernel.globalInertialTarget(h: hSegment, gravity: .zero) }
    let seed = slow.feasibleSeed(x0: x0, y: y, w0: [], w1: [])
    guard let z = seed.z else { throw TestFailure.assertion("two-body seed must be found: \(seed.reason)") }
    let aOnB = seed.constraints.filter { $0.pointOwner == 0 && $0.edgeOwner == 1 }.count
    let bOnA = seed.constraints.filter { $0.pointOwner == 1 && $0.edgeOwner == 0 }.count
    let slack = worstConstraintSlack(slow, seed.constraints, x0: x0, z: z, w0: [], w1: [])
    let layout = slow.makeLayout(bodyIndices: [0, 1])
    let seedPath = slow.relativePath(layout: layout, start: x0, end: z, from: [], to: [])
    try expect(seed.rounds > 1 && aOnB > 0 && bOnA > 0, "the seed must constrain both bodies against each other: A on B \(aOnB), B on A \(bOnA)")
    try expect(slack >= -1e-15 && slow.earliestSpaceTimeEvent(layout: layout, positions: seedPath.positions, displacements: seedPath.displacements) == nil, "z must satisfy every two-sided constraint and its path must be contact-free: slack \(slack)")
    let slowResult = slow.step(dt: 2.0 * hSegment, substeps: 2, gravity: .zero)
    try expect(slowResult.stopReason.isSuccess && slowResult.splits == 0 && slowResult.segments[0].crossRows > 0 && (slowResult.segments[0].minimumCrossGap ?? 0.0) > 0.0, "the seeded two-body frame must advance in positive-gap contact: \(slowResult.stopReason)")
    // (ii) 4 m/s: the first segment only succeeds after halving.
    var fast = try twoFanWorld(relativeSpeed: 4.0)
    let first = fast.step(dt: hSegment, substeps: 1, gravity: .zero)
    let firstTime = fast.time
    let total = first.segments.reduce(0.0) { $0 + $1.h }
    try expect(first.stopReason.isSuccess && first.splits >= 2 && first.segments.allSatisfy { $0.h == hSegment / Double(1 << $0.splitDepth) }, "the split segment must succeed with halves of the local h: \(first.stopReason) splits \(first.splits) h \(first.segments.map(\.h))")
    try expect(abs(fast.time - hSegment) <= 4.0 * hSegment.ulp && abs(total - hSegment) <= 4.0 * hSegment.ulp, "the pieces must add up to the segment: time \(fast.time) sum \(total)")
    let lastH = first.segments.last!.h
    try expect(fast.bodies.allSatisfy { b in zip(zip(b.kernel.state.positions, b.kernel.state.previousPositions), b.kernel.state.velocities).allSatisfy { ($0.0 - $0.1) / lastH == $1 } }, "velocities must use the local h of the last piece")
    // (iii) The next unsplit segment passes the seed and Newton but its straight path (x0,W0)->(x,W1) reaches contact.
    var strict = try World(bodies: fast.bodies.map(\.kernel), configuration: WorldConfiguration(maxSplitDepth: 0))
    let before = stateSnapshot(strict)
    let rejected = strict.step(dt: hSegment, substeps: 1, gravity: .zero)
    try expect(rejected.stopReason == .acceptPathContact && rejected.failure?.failingEvent != nil, "the unsplit segment must be rejected by the path check: \(rejected.stopReason)")
    try expect(stateSnapshot(strict) == before, "a failure after Newton must leave the world bitwise unchanged")
    let second = fast.step(dt: hSegment, substeps: 1, gravity: .zero)
    try expect(second.stopReason.isSuccess && second.splits >= 1, "halving must resolve the rejected segment: \(second.stopReason)")
    print("W23 slow: seedRounds=\(seed.rounds) constraints=\(seed.constraints.count) AonB=\(aOnB) BonA=\(bOnA) slack=\(slack) frame=\(slowResult.stopReason) crossRows=\(slowResult.segments[0].crossRows) gap=\(slowResult.segments[0].minimumCrossGap!); fast: first splits=\(first.splits) depths=\(first.segments.map(\.splitDepth)) reasons=\(first.segments.map(\.stopReason.rawValue)) time-h=\(firstTime - hSegment); strict=\(rejected.stopReason) event=(point \(rejected.failure!.failingEvent!.point) owner \(rejected.failure!.failingEvent!.pointOwner), edge owner \(rejected.failure!.failingEvent!.edgeOwner)) unchanged=true; second splits=\(second.splits) depths=\(second.segments.map(\.splitDepth)) gap=\(second.segments.last!.minimumCrossGap!)")
}

// MARK: W24 ground seed constraint

private func testW24GroundSeed() throws {
    let radius = 0.005
    let center = Vec2(x: 0.0, y: radius + 0.5 * hContact)
    let body = try fanKernel(boundary: circle(center: center, radius: radius, count: 16), center: center, mu: 60.0, mass: 1e-4, velocities: Array(repeating: Vec2(x: 0.05, y: -0.3), count: 17), tau: 0.04)
    let gravity = Vec2(x: 0.0, y: -9.81)
    var world = try World(bodies: [body], configuration: WorldConfiguration(ground: Ground(y: 0.0)))
    let x0 = world.bodies[0].kernel.state.positions
    let y = world.bodies[0].kernel.globalInertialTarget(h: hSegment, gravity: gravity)
    let seed = world.feasibleSeed(x0: [x0], y: [y], w0: [], w1: [])
    guard let z = seed.z?[0] else { throw TestFailure.assertion("ground seed must be found: \(seed.reason)") }
    let ground = seed.constraints.filter { $0.edge0 == -1 && $0.normal == Vec2(x: 0.0, y: 1.0) }
    try expect(y.contains { $0.y <= 0.0 } && !ground.isEmpty && ground.count == seed.constraints.count, "y must cross the ground and the seed must add ground constraints: \(ground.count) of \(seed.constraints.count)")
    let groundSlack = ground.map { z[$0.point].y - x0[$0.point].y }.min()!
    try expect(groundSlack >= -1e-15 && z.allSatisfy { $0.y > 0.0 }, "z must satisfy z_p.y >= x0_p.y and stay above the ground: slack \(groundSlack), min z.y \(z.map(\.y).min()!)")
    var minimumGap = Double.infinity
    var constrainedSegments = 0
    for frame in 0..<30 {
        let result = world.step(dt: 2.0 * hSegment, substeps: 2, gravity: gravity)
        try expect(result.stopReason.isSuccess, "frame \(frame) must advance: \(result.stopReason)")
        for segment in result.segments {
            minimumGap = min(minimumGap, segment.minimumGroundGap ?? .infinity)
            if segment.seedConstraints > 0 { constrainedSegments += 1 }
        }
    }
    try expect(minimumGap > 0.0, "the ground gap must stay positive: \(minimumGap)")
    print("W24 seedRounds=\(seed.rounds) groundConstraints=\(ground.count) slack=\(groundSlack) frames=30 constrainedSegments=\(constrainedSegments) minGroundGap=\(minimumGap) endMinY=\(world.bodies[0].kernel.state.positions.map(\.y).min()!)")
}

// MARK: W25 seed projection in the mass metric, and fixed particles in an event pair

/// Brute-force oracle for min Sum_d metric_d (z_d - target_d)^2/2 subject to a_i . z >= rhs_i: tries every active set,
/// solves its KKT equalities densely and returns the one with nonnegative multipliers that satisfies every row.
private func kktProjection(a: [[Double]], rhs: [Double], target: [Double], metric: [Double]) -> (z: [Double], active: [Int])? {
    let n = metric.count
    for subset in 0..<(1 << a.count) {
        let active = a.indices.filter { subset & (1 << $0) != 0 }
        var z = target
        if !active.isEmpty {
            let gram = active.map { i in active.map { j in (0..<n).reduce(0.0) { $0 + a[i][$1] * a[j][$1] / metric[$1] } } }
            let residual = active.map { i in rhs[i] - (0..<n).reduce(0.0) { $0 + a[i][$1] * target[$1] } }
            let lambda = denseSolve(gram, residual)
            if lambda.contains(where: { !($0 >= -1e-14) }) { continue }
            for (k, i) in active.enumerated() { for d in z.indices { z[d] += lambda[k] * a[i][d] / metric[d] } }
        }
        let scale = max(1.0, rhs.map(abs).max() ?? 0.0)
        if a.indices.allSatisfy({ i in (0..<n).reduce(0.0) { $0 + a[i][$1] * z[$1] } >= rhs[i] - 1e-12 * scale }) { return (z, active) }
    }
    return nil
}

private func testW25SeedProjectionMetric() throws {
    // (i) Coupled rows, unequal masses: compare with a brute-force active-set KKT oracle.
    let mass = [1.0, 3.0, 0.5, 2.0, 7.0, 1.5]
    let target = [0.1, -0.2, 0.3, 0.05, -0.1, 0.2]
    let rows: [[(dof: Int, value: Double)]] = [
        [(0, 1.0), (2, -0.6), (4, -0.4)],
        [(1, 1.0), (3, -1.0)],
        [(2, 0.7), (3, 0.7), (5, -1.0)],
        [(0, -0.5), (5, 1.0), (4, 0.3)],
    ]
    let rhs = [0.4, 0.1, 0.35, 0.2]
    func dense(_ row: [(dof: Int, value: Double)]) -> [Double] {
        var v = Array(repeating: 0.0, count: mass.count)
        for entry in row { v[entry.dof] += entry.value }
        return v
    }
    let a = rows.map(dense)
    guard case .solved(let z) = World.seedProjection(rows: rows, rhs: rhs, target: target, mass: mass),
          let expected = kktProjection(a: a, rhs: rhs, target: target, metric: mass),
          let unit = kktProjection(a: a, rhs: rhs, target: target, metric: Array(repeating: 1.0, count: mass.count)) else {
        throw TestFailure.assertion("seed projection and oracle must solve the coupled problem")
    }
    let error = zip(z, expected.z).map { abs($0 - $1) }.max()!
    let metricEffect = zip(expected.z, unit.z).map { abs($0 - $1) }.max()!
    try expect(expected.active.count >= 2 && metricEffect > 1e-3, "fixture: at least two coupled active rows and a mass-sensitive optimum: active \(expected.active) effect \(metricEffect)")
    try expect(error <= 1e-12, "seed projection must equal the KKT optimum in the mass metric: \(error)")
    // (ii) Fixed particles in event pairs: B's three wall-side vertices are fixed; their displacement is 0 on the right side.
    let radius = 0.005
    let ca = Vec2(x: -radius - 0.25 * hContact, y: 0.0)
    let cb = Vec2(x: radius + 0.25 * hContact, y: 0.001)
    let bodyA = try fanKernel(boundary: circle(center: ca, radius: radius, count: 16), center: ca, mu: 60.0, mass: 1e-4, velocities: Array(repeating: Vec2(x: 0.5, y: 0.0), count: 17))
    let bodyB = try fanKernel(boundary: circle(center: cb, radius: radius, count: 16), center: cb, mu: 60.0, mass: 1e-4, fixed: [7, 8, 9])
    var world = try World(bodies: [bodyA, bodyB])
    let x0 = world.bodies.map(\.kernel.state.positions)
    let y = world.bodies.map { $0.kernel.globalInertialTarget(h: hSegment, gravity: .zero) }
    let seed = world.feasibleSeed(x0: x0, y: y, w0: [], w1: [])
    guard let zs = seed.z else { throw TestFailure.assertion("seed with fixed particles must be found: \(seed.reason)") }
    let offset = world.makeLayout(bodyIndices: [0, 1]).particleOffsets[1]
    let fixed = Set([7, 8, 9].map { $0 + offset })
    let withFixed = seed.constraints.filter { fixed.contains($0.point) || fixed.contains($0.edge0) || fixed.contains($0.edge1) }
    let slack = worstConstraintSlack(world, seed.constraints, x0: x0, z: zs, w0: [], w1: [])
    try expect(!withFixed.isEmpty && [7, 8, 9].allSatisfy { zs[1][$0] == x0[1][$0] } && slack >= -1e-15, "fixed particles must stay at x0 and their constraints hold with zero fixed displacement: \(withFixed.count) constraints, slack \(slack)")
    let result = world.step(dt: hSegment, substeps: 1, gravity: .zero)
    try expect(result.stopReason.isSuccess && [7, 8, 9].allSatisfy { world.bodies[1].kernel.state.positions[$0] == x0[1][$0] }, "the step must advance with the fixed particles in place: \(result.stopReason)")
    // (iii) Two moving bodies of unequal mass (B four times heavier per point): the seed z must be the mass-metric KKT
    // projection of y onto the recorded two-sided constraints, which differs from the unit-metric projection.
    let light = try fanKernel(boundary: circle(center: ca, radius: radius, count: 16), center: ca, mu: 60.0, mass: 1e-4, velocities: Array(repeating: Vec2(x: 0.25, y: 0.0), count: 17), tau: 0.04)
    let heavy = try fanKernel(boundary: circle(center: cb, radius: radius, count: 16), center: cb, mu: 60.0, mass: 4e-4, velocities: Array(repeating: Vec2(x: -0.25, y: 0.0), count: 17), tau: 0.04)
    let pair = try World(bodies: [light, heavy])
    let px0 = pair.bodies.map(\.kernel.state.positions)
    let py = pair.bodies.map { $0.kernel.globalInertialTarget(h: hSegment, gravity: .zero) }
    let pairSeed = pair.feasibleSeed(x0: px0, y: py, w0: [], w1: [])
    guard let pz = pairSeed.z else { throw TestFailure.assertion("two-body seed must be found: \(pairSeed.reason)") }
    let layout = pair.makeLayout(bodyIndices: [0, 1])
    let flatX0 = pair.islandPositions(layout: layout, bodyPositions: px0)
    func flat(_ values: [[Vec2]]) -> [Double] {
        var out = Array(repeating: 0.0, count: layout.dofCount)
        for (k, body) in values.enumerated() {
            for (i, p) in body.enumerated() where layout.bodyDOFMaps[k][i] >= 0 { out[layout.bodyDOFMaps[k][i]] = p.x; out[layout.bodyDOFMaps[k][i] + 1] = p.y }
        }
        return out
    }
    var metric = Array(repeating: 0.0, count: layout.dofCount)
    for (k, body) in pair.bodies.enumerated() {
        for (i, inverse) in body.kernel.state.inverseMasses.enumerated() where layout.bodyDOFMaps[k][i] >= 0 {
            metric[layout.bodyDOFMaps[k][i]] = 1.0 / inverse
            metric[layout.bodyDOFMaps[k][i] + 1] = 1.0 / inverse
        }
    }
    var pairRows: [[Double]] = []
    var pairRHS: [Double] = []
    for c in pairSeed.constraints {
        var row = Array(repeating: 0.0, count: layout.dofCount)
        var bound = 0.0
        for (particle, coefficient) in [(c.point, 1.0), (c.edge0, -(1.0 - c.edgeParameter)), (c.edge1, -c.edgeParameter)] {
            let base = layout.dofByParticle[particle]
            row[base] += coefficient * c.normal.x
            row[base + 1] += coefficient * c.normal.y
            bound += coefficient * Vec2.dot(c.normal, flatX0[particle])
        }
        pairRows.append(row)
        pairRHS.append(bound)
    }
    let pairTarget = flat(py)
    guard let pairExpected = kktProjection(a: pairRows, rhs: pairRHS, target: pairTarget, metric: metric),
          let pairUnit = kktProjection(a: pairRows, rhs: pairRHS, target: pairTarget, metric: Array(repeating: 1.0, count: metric.count)) else {
        throw TestFailure.assertion("oracle must solve the recorded two-body constraints")
    }
    let correction = zip(flat(pz), pairTarget).map { abs($0 - $1) }.max()!
    let pairError = zip(flat(pz), pairExpected.z).map { abs($0 - $1) }.max()!
    let pairMetricEffect = zip(pairExpected.z, pairUnit.z).map { abs($0 - $1) }.max()!
    try expect(pairSeed.constraints.contains { $0.pointOwner != $0.edgeOwner } && pairMetricEffect > 0.1 * correction, "fixture: cross-body constraints with a mass-sensitive projection: effect \(pairMetricEffect) of correction \(correction)")
    try expect(pairError <= 1e-9 * correction, "the two-body seed must be the mass-metric projection: error \(pairError) of correction \(correction)")
    print("W25 kktError=\(error) active=\(expected.active) unitMetricShift=\(metricEffect); twoBodyUnequalMass: constraints=\(pairSeed.constraints.count) active=\(pairExpected.active.count) |z-y|max=\(correction) kktError=\(pairError) unitMetricShift=\(pairMetricEffect); fixed: seedRounds=\(seed.rounds) constraints=\(seed.constraints.count) withFixed=\(withFixed.count) slack=\(slack) step=\(result.stopReason) crossRows=\(result.segments.last!.crossRows)")
}

// MARK: W26 drag and material dissipation ledger against the energy balance under h-refinement

private func testW26LedgerRefinement() throws {
    let radius = 0.005
    let frames = 24
    func run(substeps: Int) throws -> (residual: Double, drag: Double, material: Double) {
        let boundary = circle(center: .zero, radius: radius, count: 16)
        let velocities = (boundary + [.zero]).map { Vec2(x: 0.01 * $0.x / radius + 0.1, y: -0.01 * $0.y / radius) }
        let body = try fanKernel(boundary: boundary, center: .zero, mu: 60.0, mass: 0.1, velocities: velocities, airDrag: 0.1, tau: 0.04)
        var world = try World(bodies: [body])
        let masses = world.bodies[0].kernel.state.inverseMasses.map { 1.0 / $0 }
        func kinetic() -> Double { zip(world.bodies[0].kernel.state.velocities, masses).reduce(0.0) { $0 + 0.5 * $1.1 * $1.0.lengthSquared } }
        let kinetic0 = kinetic()
        let stored0 = world.storedEnergy(positions: world.bodies.map(\.kernel.state.positions))
        var drag = 0.0
        var material = 0.0
        for frame in 0..<frames {
            let result = world.step(dt: 2.0 * hSegment, substeps: substeps, gravity: .zero)
            try expect(result.stopReason.isSuccess, "substeps \(substeps) frame \(frame): \(result.stopReason)")
            for segment in result.segments {
                try expect(segment.dragDissipation >= 0.0 && segment.materialDissipation >= 0.0, "dissipation must be nonnegative: drag \(segment.dragDissipation) material \(segment.materialDissipation)")
                drag += segment.dragDissipation
                material += segment.materialDissipation
            }
        }
        let stored1 = world.storedEnergy(positions: world.bodies.map(\.kernel.state.positions))
        return ((kinetic() - kinetic0) + (stored1 - stored0) + drag + material, drag, material)
    }
    let coarse = try run(substeps: 8)
    let fine = try run(substeps: 16)
    // Implicit Euler dissipates O(h): the residual halves with h and its extrapolation 2 r(h/2) - r(h) vanishes, which holds
    // only if the ledger books the true drag and material dissipation.
    let ratio = coarse.residual / fine.residual
    let extrapolated = 2.0 * fine.residual - coarse.residual
    let scale = fine.drag + fine.material
    try expect(fine.drag > 0.1 * scale && fine.material > 0.1 * scale, "fixture: both dissipations must matter: drag \(fine.drag) material \(fine.material)")
    try expect(ratio >= 1.8 && ratio <= 2.2 && abs(extrapolated) <= 0.01 * scale, "the ledger residual must be first-order numerical dissipation: ratio \(ratio), extrapolated \(extrapolated) of \(scale)")
    print("W26 frames=\(frames) residual(8)=\(coarse.residual) residual(16)=\(fine.residual) ratio=\(ratio) extrapolated=\(extrapolated) extrapolated/(drag+material)=\(extrapolated / scale) drag(16)=\(fine.drag) material(16)=\(fine.material)")
}

@main
private enum WorldTestMain {
    static func main() {
        setvbuf(stdout, nil, _IOLBF, 0)
        // Accelerate's threaded sparse factorization is not bitwise reproducible run to run (W1 control); bitwise gates
        // therefore run single-threaded.
        setenv("VECLIB_MAXIMUM_THREADS", "1", 1)
        let tests: [(String, () throws -> Void)] = [
            ("W1 single-body World equals Kernel", testW1SingleBodyWorldMatchesKernel),
            ("W2 generalized contact equals legacy evaluate", testW2GeneralizedContactMatchesLegacy),
            ("W3 exchange invariance", testW3ExchangeInvariance),
            ("W4 action-reaction", testW4ActionReaction),
            ("W5 finite differences and PSD projection", testW5FiniteDifferences),
            ("W6 scale oracle and pair modulus", testW6ScaleOracleAndPairModulus),
            ("W7 collinear split PE-PP cancellation", testW7CollinearSplitCancellation),
            ("W8 joint Schur equals dense solve", testW8JointSchurMatchesDense),
            ("W9 ground derivatives", testW9GroundDerivatives),
            ("W10 ground and flat wall scale", testW10GroundAndFlatWallScale),
            ("W11 initial legality", testW11InitialLegality),
            ("W12 island merge on Newton path overlap", testW12IslandMergeOnPathOverlap),
            ("W13 naive baseline cannot advance", testW13NaiveBaselineCannotAdvance),
            ("W14 seed properties", testW14SeedProperties),
            ("W15 sustained wall push", testW15SustainedPush),
            ("W16 atomic seed failure", testW16AtomicSeedFailure),
            ("W17 relative CCD tunneling", testW17RelativeCCDTunneling),
            ("W18 keyframe inside a segment", testW18KeyframeInsideSegment),
            ("W19 hole ring in the world CCD", testW19HoleRingCCD),
            ("W20 external quadrature arc-length weights", testW20QuadratureWeights),
            ("W21 acceptance checks reject", testW21AcceptanceChecks),
            ("W22 seed triangle check and successful split", testW22SeedTriangleAndSplit),
            ("W23 two-body seed, post-Newton atomicity and split", testW23TwoBodySeedAtomicitySplit),
            ("W24 ground seed constraint", testW24GroundSeed),
            ("W25 seed projection mass metric and fixed particles", testW25SeedProjectionMetric),
            ("W26 dissipation ledger under refinement", testW26LedgerRefinement),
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

// MARK: Verbatim decision 266 oracle
// Byte-for-byte copy of `enum BoundaryIntegratedContact` from Kernel.swift at 57206f6 (lines 1299-1558), renamed only.
enum LegacyBoundaryIntegratedContact {
    private struct Edge {
        let a: Int
        let b: Int
    }

    private struct Differential {
        let particles: [Int]
        let distance: Double
        let gradient: [Double]
        let hessian: [[Double]]
    }

    private struct ActiveEdge {
        let differential: Differential
    }

    private struct Correction {
        let vertex: Int
        let first: Int
        let second: Int
        let differential: Differential
    }

    static func referenceWeights(restPositions: [Vec2], rings: [Ring], particleCount: Int) -> [Double] {
        var weights = Array(repeating: 0.0, count: particleCount)
        for ring in rings {
            for local in ring.indices.indices {
                let vertex = ring.indices[local]
                let previous = ring.indices[(local + ring.indices.count - 1) % ring.indices.count]
                let next = ring.indices[(local + 1) % ring.indices.count]
                weights[vertex] = 0.5 * ((restPositions[vertex] - restPositions[previous]).length + (restPositions[next] - restPositions[vertex]).length)
            }
        }
        return weights
    }

    private static func pointPoint(_ q: Int, _ v: Int, positions: [Vec2]) -> Differential? {
        let delta = positions[q] - positions[v]
        let d = delta.length
        guard d > 0.0 else { return nil }
        let normal = delta / d
        let j = [normal.x, normal.y, -normal.x, -normal.y]
        var h = Array(repeating: Array(repeating: 0.0, count: 4), count: 4)
        let nx = [normal.x, normal.y]
        for i in 0..<4 {
            for k in 0..<4 {
                let sign = (i < 2 ? 1.0 : -1.0) * (k < 2 ? 1.0 : -1.0)
                h[i][k] = sign * ((i % 2 == k % 2 ? 1.0 : 0.0) - nx[i % 2] * nx[k % 2]) / d
            }
        }
        return Differential(particles: [q, v], distance: d, gradient: j, hessian: h)
    }

    private static func pointEdge(_ q: Int, _ edge: Edge, value: PointEdgeDistanceEvaluation, positions: [Vec2]) -> Differential? {
        if value.edgeParameter == 0.0 { return pointPoint(q, edge.a, positions: positions) }
        if value.edgeParameter == 1.0 { return pointPoint(q, edge.b, positions: positions) }
        let delta = positions[edge.b] - positions[edge.a]
        let length = delta.length
        let tangent = delta / length
        let normal = value.normal
        let t = value.edgeParameter
        let j = [value.vertexGradient.x, value.vertexGradient.y, value.edge0Gradient.x, value.edge0Gradient.y, value.edge1Gradient.x, value.edge1Gradient.y]
        let a = [tangent, -tangent * (1.0 - t), -tangent * t]
        let b = [Vec2.zero, -normal, normal]
        let av = a.flatMap { [$0.x, $0.y] }
        let bv = b.flatMap { [$0.x, $0.y] }
        var h = Array(repeating: Array(repeating: 0.0, count: 6), count: 6)
        for i in 0..<6 {
            for k in 0..<6 {
                h[i][k] = -(av[i] * bv[k] + bv[i] * av[k]) / length - value.distance * bv[i] * bv[k] / (length * length)
            }
        }
        return Differential(particles: [q, edge.a, edge.b], distance: value.distance, gradient: j, hessian: h)
    }

    private static func eigenpairs(_ source: [[Double]]) -> (values: [Double], vectors: [[Double]]) {
        let n = source.count
        var a = source
        var vectors = Array(repeating: Array(repeating: 0.0, count: n), count: n)
        for i in 0..<n { vectors[i][i] = 1.0 }
        let scale = source.flatMap { $0 }.reduce(0.0) { max($0, abs($1)) }
        let tolerance = 32.0 * Double.ulpOfOne * Double(n) * scale
        for _ in 0..<(50 * n * n) {
            var p = 0
            var q = 0
            var largest = 0.0
            for i in 0..<n {
                for k in (i + 1)..<n where abs(a[i][k]) > largest {
                    largest = abs(a[i][k])
                    p = i
                    q = k
                }
            }
            if largest <= tolerance { break }
            let tau = (a[q][q] - a[p][p]) / (2.0 * a[p][q])
            let t = (tau >= 0.0 ? 1.0 : -1.0) / (abs(tau) + sqrt(1.0 + tau * tau))
            let c = 1.0 / sqrt(1.0 + t * t)
            let s = t * c
            let apq = a[p][q]
            a[p][p] -= t * apq
            a[q][q] += t * apq
            a[p][q] = 0.0
            a[q][p] = 0.0
            for k in 0..<n where k != p && k != q {
                let kp = a[k][p]
                let kq = a[k][q]
                a[k][p] = c * kp - s * kq
                a[p][k] = a[k][p]
                a[k][q] = s * kp + c * kq
                a[q][k] = a[k][q]
            }
            for k in 0..<n {
                let vp = vectors[k][p]
                let vq = vectors[k][q]
                vectors[k][p] = c * vp - s * vq
                vectors[k][q] = s * vp + c * vq
            }
        }
        return ((0..<n).map { a[$0][$0] }, vectors)
    }

    static func evaluate(
        positions: [Vec2], restPositions: [Vec2], rings: [Ring],
        shearModulusMu2D: Double, dofByParticle: [Int], dofCount: Int,
        sourceVertices: [Int]? = nil
    ) -> BoundaryIntegratedContribution {
        var result = BoundaryIntegratedContribution(
            energy: 0.0, gradient: Array(repeating: 0.0, count: dofCount),
            baseGradient: Array(repeating: 0.0, count: dofCount), rows: []
        )
        let weights = referenceWeights(restPositions: restPositions, rings: rings, particleCount: positions.count)
        var edges: [Edge] = []
        var incoming = Array(repeating: -1, count: positions.count)
        var outgoing = Array(repeating: -1, count: positions.count)
        var vertices: [Int] = []
        for ring in rings {
            for local in ring.indices.indices {
                let a = ring.indices[local]
                let b = ring.indices[(local + 1) % ring.indices.count]
                let edgeID = edges.count
                edges.append(Edge(a: a, b: b))
                outgoing[a] = edgeID
                incoming[b] = edgeID
                vertices.append(a)
            }
        }
        let h = SelfContactBarrier.activationDistance
        for q in sourceVertices ?? vertices {
            let kappa = shearModulusMu2D * weights[q] / (2.0 * h)
            var active: [ActiveEdge] = []
            var activeByEdge: [Int: Int] = [:]
            for edgeID in edges.indices {
                let edge = edges[edgeID]
                if edge.a == q || edge.b == q { continue }
                guard let distance = SelfContactBarrier.pointEdgeDistance(vertex: positions[q], edge0: positions[edge.a], edge1: positions[edge.b]) else {
                    result.energy = .infinity
                    return result
                }
                if distance.distance >= h { continue }
                guard let differential = pointEdge(q, edge, value: distance, positions: positions) else {
                    result.energy = .infinity
                    return result
                }
                activeByEdge[edgeID] = active.count
                active.append(ActiveEdge(differential: differential))
            }
            if active.isEmpty { continue }
            var parent = Array(active.indices)
            func root(_ index: Int) -> Int {
                var current = index
                while parent[current] != current { current = parent[current] }
                return current
            }
            var corrections: [Correction] = []
            for v in vertices {
                guard let first = activeByEdge[incoming[v]], let second = activeByEdge[outgoing[v]] else { continue }
                let distance = (positions[q] - positions[v]).length
                guard distance > 0.0 else {
                    result.energy = .infinity
                    return result
                }
                if distance >= h { continue }
                guard let differential = pointPoint(q, v, positions: positions) else {
                    result.energy = .infinity
                    return result
                }
                corrections.append(Correction(vertex: v, first: first, second: second, differential: differential))
                parent[root(second)] = root(first)
            }
            var groups: [Int: [Int]] = [:]
            for index in active.indices { groups[root(index), default: []].append(index) }
            for group in groups.values {
                let groupSet = Set(group)
                let groupCorrections = corrections.filter { groupSet.contains($0.first) }
                var cancelledEdges: Set<Int> = []
                var remainingCorrections: [Correction] = []
                for correction in groupCorrections {
                    let endpoint = [correction.first, correction.second].first { index in
                        !cancelledEdges.contains(index)
                            && active[index].differential.particles.count == 2
                            && active[index].differential.particles[1] == correction.vertex
                    }
                    if let endpoint { cancelledEdges.insert(endpoint) }
                    else { remainingCorrections.append(correction) }
                }
                let positive = group.filter { !cancelledEdges.contains($0) }.map { active[$0].differential }
                let signed = positive.map { ($0, 1.0) } + remainingCorrections.map { ($0.differential, -1.0) }
                let freeDofs = Array(Set(signed.flatMap { differential, _ in
                    differential.particles.flatMap { particle -> [Int] in
                        let base = dofByParticle[particle]
                        return base >= 0 ? [base, base + 1] : []
                    }
                })).sorted()
                let localByGlobal = Dictionary(uniqueKeysWithValues: freeDofs.enumerated().map { ($0.element, $0.offset) })
                var g = Array(repeating: 0.0, count: freeDofs.count)
                var matrix = Array(repeating: Array(repeating: 0.0, count: freeDofs.count), count: freeDofs.count)
                for (differential, sign) in signed {
                    let barrier = SelfContactBarrier.evaluate(distance: differential.distance, stiffnessKappa: kappa)
                    result.energy += sign * barrier.energy
                    let localDofs = differential.particles.flatMap { particle -> [Int] in
                        let base = dofByParticle[particle]
                        return base >= 0 ? [base, base + 1] : [-1, -1]
                    }
                    for i in localDofs.indices {
                        guard let localI = localByGlobal[localDofs[i]] else { continue }
                        g[localI] += sign * barrier.firstDerivative * differential.gradient[i]
                        for j in localDofs.indices {
                            guard let localJ = localByGlobal[localDofs[j]] else { continue }
                            matrix[localI][localJ] += sign * (
                                barrier.secondDerivative * differential.gradient[i] * differential.gradient[j]
                                    + barrier.firstDerivative * differential.hessian[i][j]
                            )
                        }
                    }
                }
                for (local, dof) in freeDofs.enumerated() { result.gradient[dof] += g[local] }
                if freeDofs.isEmpty { continue }
                let spectrum = eigenpairs(matrix)
                let magnitude = spectrum.values.reduce(0.0) { max($0, abs($1)) }
                let eigenTolerance = 32.0 * Double.ulpOfOne * Double(freeDofs.count) * magnitude
                for column in spectrum.values.indices {
                    let vector = spectrum.vectors.map { $0[column] }
                    let coefficient = zip(vector, g).reduce(0.0) { $0 + $1.0 * $1.1 }
                    if spectrum.values[column] > eigenTolerance {
                        result.rows.append(BoundaryIntegratedSpectralRow(
                            secondDerivative: spectrum.values[column], firstDerivative: coefficient,
                            dofs: freeDofs, values: vector
                        ))
                    } else {
                        for (local, dof) in freeDofs.enumerated() {
                            result.baseGradient[dof] += coefficient * vector[local]
                        }
                    }
                }
            }
        }
        return result
    }
}
