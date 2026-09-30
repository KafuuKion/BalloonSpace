import Foundation

enum AssetAdapterError: Error, CustomStringConvertible {
    case invalid(String)

    var description: String {
        switch self {
        case let .invalid(message): return message
        }
    }
}

struct AssetPoint: Codable, Equatable {
    let x: Double
    let y: Double

    var vector: Vec2 { Vec2(x: x, y: y) }
}

struct AssetLoop: Codable, Equatable {
    let start: Int
    let count: Int
    let kind: String

    var indices: [Int] { Array(start..<(start + count)) }
}

struct AssetKeyframes: Codable {
    let deflated: [AssetPoint]
    let standard: [AssetPoint]
    let max: [AssetPoint]
}

struct AssetAxis: Codable {
    let x: Double
    let y: Double
}

struct AssetNozzle: Codable {
    let axis: AssetAxis
    let knot: [Int]
    let lips: [Int]
    let regionName: String
    let vertices: [Int]
}

struct AssetThroat: Codable {
    let name: String
    let vertexIDs: [Int]
    let sideRanges: [[Int]]
    let isNozzle: Bool
}

struct AssetMeanValueWeight: Codable {
    let indices: [Int]
    let weights: [Double]
}

struct AssetInterior: Codable {
    let interiorPoints: [AssetPoint]
    let triangles: [[Int]]
    let meanValueWeights: [AssetMeanValueWeight]
}

struct BalloonMeshInput: Codable {
    let schema: String
    let shape: String
    let units: String
    let vertexCount: Int
    let loops: [AssetLoop]
    let keyframes: AssetKeyframes
    let nozzle: AssetNozzle
    let throats: [AssetThroat]
    let unstretchedEdgeLength: [Double]
    let interior: AssetInterior
    /// SSF-Q67 assets (ssf-q67-2026-09-25): the Q67 neck term of the max key frame, M_SSF = max - maxNeckDisplacement;
    /// absent in the legacy and decision-274 round-2 assets.
    let maxNeckDisplacement: [AssetPoint]?
}

enum AssetFrame: String, CaseIterable {
    case deflated
    case normal
    case max
}

struct ProbeMaterial {
    static let latexMassKg = 2.8e-3
    static let membraneEA = 20.0
    static let neckEA = 6.0
    static let knotEA = 100.0
    static let membraneB = 2.0e-4
    static let neckB = 5.0e-5
}

struct ProbeAsset {
    let sourceURL: URL
    let raw: BalloonMeshInput
    let rings: [AssetLoop]
    let deflated: [Vec2]
    let normal: [Vec2]
    let max: [Vec2]
    let masses: [Double]
    let materialDeflated: [Vec2]
    let materialNormal: [Vec2]
    let materialMax: [Vec2]
    let materialMasses: [Double]
    let materialTriangles: [[Int]]
    let rootPair: (Int, Int)
    let lipPair: (Int, Int)
    let knotPair: (Int, Int)
    /// SSF-Q67: the Q67 neck term per boundary vertex (nil for assets without it).
    let maxNeckDisplacement: [Vec2]?

    var shape: String { raw.shape }

    func positions(for frame: AssetFrame) -> [Vec2] {
        switch frame {
        case .deflated: return deflated
        case .normal: return normal
        case .max: return max
        }
    }

    func materialPositions(for frame: AssetFrame) -> [Vec2] {
        switch frame {
        case .deflated: return materialDeflated
        case .normal: return materialNormal
        case .max: return materialMax
        }
    }

    func netArea(for frame: AssetFrame) -> Double {
        ProbeGeometry.netArea(positions(for: frame), loops: rings)
    }

    func makeReferenceShape() -> ReferenceShape {
        let kernelRings = rings.map { loop in
            Ring(indices: loop.indices, role: loop.kind == "hole" ? .hole : .outer)
        }
        let nozzleVertices = Set(raw.nozzle.vertices)
        var distances: [DistanceConstraint] = []
        var angles: [AngleConstraint] = []
        for loop in rings {
            for local in 0..<loop.count {
                let previous = loop.start + (local - 1 + loop.count) % loop.count
                let center = loop.start + local
                let next = loop.start + (local + 1) % loop.count
                let isNeckEdge = nozzleVertices.contains(center) && nozzleVertices.contains(next)
                distances.append(DistanceConstraint(
                    i: center,
                    j: next,
                    restLength: raw.unstretchedEdgeLength[center],
                    extensionalRigidityEA: isNeckEdge ? ProbeMaterial.neckEA : ProbeMaterial.membraneEA,
                    region: isNeckEdge ? .neck : .membrane
                ))
                let incoming = normal[previous] - normal[center]
                let outgoing = normal[next] - normal[center]
                let isNeckAngle = nozzleVertices.contains(previous) && nozzleVertices.contains(center) && nozzleVertices.contains(next)
                angles.append(AngleConstraint(
                    previous: previous,
                    center: center,
                    next: next,
                    referenceAngle: Vec2.signedAngle(from: incoming, to: outgoing),
                    dualLength: 0.5 * (incoming.length + outgoing.length),
                    bendingRigidity: isNeckAngle ? ProbeMaterial.neckB : ProbeMaterial.membraneB,
                    region: isNeckAngle ? .neck : .membrane
                ))
            }
        }
        distances.append(DistanceConstraint(
            i: knotPair.0,
            j: knotPair.1,
            restLength: ProbeGeometry.distance(deflated[knotPair.0], deflated[knotPair.1]),
            extensionalRigidityEA: ProbeMaterial.knotEA,
            region: .knot
        ))
        return ReferenceShape(
            restPositions: normal,
            rings: kernelRings,
            distanceConstraints: distances,
            angleConstraints: angles,
            fillCurve: FillCurve(
                deflatedArea: netArea(for: .deflated),
                normalArea: netArea(for: .normal),
                maxArea: netArea(for: .max)
            ),
            neck: NeckSpec(
                root: NeckSection(left: rootPair.0, right: rootPair.1),
                tip: NeckSection(left: lipPair.0, right: lipPair.1),
                knotPairs: [IndexPair(knotPair.0, knotPair.1)]
            )
        )
    }

    func makeNormalSlackReferenceShape() -> ReferenceShape {
        var reference = makeReferenceShape()
        for index in reference.distanceConstraints.indices {
            let constraint = reference.distanceConstraints[index]
            reference.distanceConstraints[index].restLength = ProbeGeometry.distance(normal[constraint.i], normal[constraint.j])
        }
        return reference
    }

    func makeLocalShapeReference() throws -> ReferenceShape {
        let boundaryReference = makeNormalSlackReferenceShape()
        let normalArea = netArea(for: .normal)
        guard normalArea.isFinite, normalArea > 0 else {
            throw AssetAdapterError.invalid("\(shape): invalid normal net area for local shape modulus")
        }
        let shearModulusMu2D = ProbeMaterial.membraneEA / sqrt(normalArea)
        let triangles = try materialTriangles.map { triangle in
            try TriangleShapeConstraint(
                i0: triangle[0],
                i1: triangle[1],
                i2: triangle[2],
                referencePositions: materialNormal,
                shearModulusMu2D: shearModulusMu2D
            )
        }
        return ReferenceShape(
            restPositions: materialNormal,
            rings: boundaryReference.rings,
            distanceConstraints: boundaryReference.distanceConstraints,
            angleConstraints: [],
            fillCurve: boundaryReference.fillCurve,
            neck: boundaryReference.neck,
            triangleConstraints: triangles
        )
    }

    func makeState(frame: AssetFrame, translation: Vec2 = .zero) -> ParticleState {
        let positions = positions(for: frame).map { $0 + translation }
        return ParticleState(
            positions: positions,
            velocities: Array(repeating: .zero, count: positions.count),
            inverseMasses: masses.map { 1.0 / $0 }
        )
    }

    func makeMaterialState(frame: AssetFrame, translation: Vec2 = .zero) -> ParticleState {
        let positions = materialPositions(for: frame).map { $0 + translation }
        return ParticleState(
            positions: positions,
            velocities: Array(repeating: .zero, count: positions.count),
            inverseMasses: materialMasses.map { 1.0 / $0 }
        )
    }

    func apexOppositeNozzle() -> Int {
        let axis = Vec2(x: raw.nozzle.axis.x, y: raw.nozzle.axis.y)
        let root = ProbeGeometry.midpoint(normal, rootPair)
        let nozzleVertices = Set(raw.nozzle.vertices)
        return rings[0].indices
            .filter { !nozzleVertices.contains($0) }
            .max { lhs, rhs in
                let left = Vec2.dot(normal[lhs] - root, -axis)
                let right = Vec2.dot(normal[rhs] - root, -axis)
                return left < right
            }!
    }

    func anchorOppositeGrab(_ grabVertex: Int) -> Int {
        let nozzleVertices = Set(raw.nozzle.vertices)
        return rings[0].indices
            .filter { $0 != grabVertex && !nozzleVertices.contains($0) }
            .max { lhs, rhs in
                ProbeGeometry.distance(normal[lhs], normal[grabVertex]) < ProbeGeometry.distance(normal[rhs], normal[grabVertex])
            }!
    }
}

enum AssetAdapter {
    static func load(_ url: URL) throws -> ProbeAsset {
        let data = try Data(contentsOf: url)
        let raw = try JSONDecoder().decode(BalloonMeshInput.self, from: data)
        guard raw.schema == "balloonmesh/1.1" else {
            throw AssetAdapterError.invalid("\(raw.shape): unsupported schema \(raw.schema)")
        }
        guard raw.vertexCount > 2,
              raw.keyframes.deflated.count == raw.vertexCount,
              raw.keyframes.standard.count == raw.vertexCount,
              raw.keyframes.max.count == raw.vertexCount,
              raw.unstretchedEdgeLength.count == raw.vertexCount else {
            throw AssetAdapterError.invalid("\(raw.shape): vertex/keyframe/rest-length count mismatch")
        }
        guard raw.loops.count >= 1, raw.loops.first?.kind == "outer" else {
            throw AssetAdapterError.invalid("\(raw.shape): first loop must be the real outer boundary")
        }
        var covered = Set<Int>()
        for loop in raw.loops {
            guard loop.count >= 3, loop.start >= 0, loop.start + loop.count <= raw.vertexCount,
                  loop.kind == "outer" || loop.kind == "hole" else {
                throw AssetAdapterError.invalid("\(raw.shape): invalid loop descriptor")
            }
            for index in loop.indices {
                guard covered.insert(index).inserted else {
                    throw AssetAdapterError.invalid("\(raw.shape): overlapping loops at vertex \(index)")
                }
            }
        }
        guard covered.count == raw.vertexCount else {
            throw AssetAdapterError.invalid("\(raw.shape): loops do not cover every boundary vertex")
        }
        guard raw.nozzle.knot.count == 2, raw.nozzle.lips.count == 2,
              let nozzle = raw.throats.first(where: { $0.isNozzle && $0.name == raw.nozzle.regionName }),
              nozzle.vertexIDs.count >= 4 else {
            throw AssetAdapterError.invalid("\(raw.shape): missing nozzle, lip, or knot mapping")
        }
        let rootPair = (nozzle.vertexIDs[0], nozzle.vertexIDs[nozzle.vertexIDs.count - 1])
        let lipPair = (raw.nozzle.lips[0], raw.nozzle.lips[1])
        let knotPair = (raw.nozzle.knot[0], raw.nozzle.knot[1])
        let allSpecial = [rootPair.0, rootPair.1, lipPair.0, lipPair.1, knotPair.0, knotPair.1]
        guard allSpecial.allSatisfy({ $0 >= 0 && $0 < raw.vertexCount }) else {
            throw AssetAdapterError.invalid("\(raw.shape): nozzle mapping points outside the real boundary")
        }

        let deflated = raw.keyframes.deflated.map(\.vector)
        let normal = raw.keyframes.standard.map(\.vector)
        let max = raw.keyframes.max.map(\.vector)
        func materialPositions(boundary: [Vec2]) throws -> [Vec2] {
            var positions = boundary
            for (point, weight) in raw.interior.meanValueWeights.enumerated() {
                guard weight.indices.count == weight.weights.count, !weight.indices.isEmpty,
                      weight.indices.allSatisfy({ $0 >= 0 && $0 < raw.vertexCount }),
                      weight.weights.allSatisfy(\.isFinite) else {
                    throw AssetAdapterError.invalid("\(raw.shape): invalid mean-value weights at interior point \(point)")
                }
                var value = Vec2.zero
                for (index, coefficient) in zip(weight.indices, weight.weights) {
                    value = value + boundary[index] * coefficient
                }
                positions.append(value)
            }
            return positions
        }
        guard raw.interior.interiorPoints.count == raw.interior.meanValueWeights.count else {
            throw AssetAdapterError.invalid("\(raw.shape): interior point and weight count mismatch")
        }
        let materialDeflated = try materialPositions(boundary: deflated)
        let materialNormal = try materialPositions(boundary: normal)
        let materialMax = try materialPositions(boundary: max)
        let materialVertexCount = materialNormal.count
        var materialMasses = [Double](repeating: 0, count: materialVertexCount)
        var normalTriangleArea = 0.0
        for (triangleIndex, triangle) in raw.interior.triangles.enumerated() {
            guard triangle.count == 3, Set(triangle).count == 3,
                  triangle.allSatisfy({ $0 >= 0 && $0 < materialVertexCount }) else {
                throw AssetAdapterError.invalid("\(raw.shape): invalid material triangle \(triangleIndex)")
            }
            let area = abs(ProbeGeometry.signedArea(materialNormal, indices: triangle))
            guard area.isFinite, area > 1e-12 else {
                throw AssetAdapterError.invalid("\(raw.shape): degenerate normal material triangle \(triangleIndex)")
            }
            normalTriangleArea += area
        }
        let normalNetArea = ProbeGeometry.netArea(normal, loops: raw.loops)
        guard abs(normalTriangleArea - normalNetArea) <= 1e-10 else {
            throw AssetAdapterError.invalid("\(raw.shape): material triangles do not reproduce normal net area")
        }
        for triangle in raw.interior.triangles {
            let area = abs(ProbeGeometry.signedArea(materialNormal, indices: triangle))
            let vertexMass = ProbeMaterial.latexMassKg * area / (3 * normalTriangleArea)
            for index in triangle { materialMasses[index] += vertexMass }
        }
        guard materialMasses.allSatisfy({ $0.isFinite && $0 > 0 }),
              abs(materialMasses.reduce(0, +) - ProbeMaterial.latexMassKg) < 1e-12 else {
            throw AssetAdapterError.invalid("\(raw.shape): material mass partition does not preserve 2.8 g")
        }
        let restTotal = raw.unstretchedEdgeLength.reduce(0, +)
        guard restTotal > 0, raw.unstretchedEdgeLength.allSatisfy({ $0.isFinite && $0 > 0 }) else {
            throw AssetAdapterError.invalid("\(raw.shape): invalid material edge lengths")
        }
        var previousEdge = [Int](repeating: 0, count: raw.vertexCount)
        for loop in raw.loops {
            for local in 0..<loop.count {
                let vertex = loop.start + local
                previousEdge[vertex] = loop.start + (local - 1 + loop.count) % loop.count
            }
        }
        // SSF-Q67 assets: the skin rest is the deflated key frame (Q57 ruling), so unstretchedEdgeLength must be the deflated
        // edge length on every edge outside the knot block (both end points nozzle vertices keep the compiled value). The
        // two uses of the field below follow it: the boundary mass partition `masses` (read by makeState, the
        // boundary-only probe path, and as the weights of rigidRemovedRMS and residualSpeedRMS diagnostics in several
        // probe runners, whose readings on SSF-Q67 assets shift with the larger neck mass share; the 2.x World kernels
        // use materialMasses from the normal triangle areas) and the
        // rest length of the ring distance constraints of makeReferenceShape (tension-only rows in the Kernel; the
        // normal-slack, local-shape and shared-inflation references replace it by the normal edge length, and the World
        // kernels keep only the knot row, whose rest is the deflated knot distance).
        var neckDelta: [Vec2]? = nil
        if let delta = raw.maxNeckDisplacement {
            guard delta.count == raw.vertexCount, delta.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else {
                throw AssetAdapterError.invalid("\(raw.shape): maxNeckDisplacement count or values")
            }
            neckDelta = delta.map(\.vector)
            let nozzle = Set(raw.nozzle.vertices)
            for loop in raw.loops {
                for local in 0..<loop.count {
                    let i = loop.start + local, j = loop.start + (local + 1) % loop.count
                    if nozzle.contains(i) && nozzle.contains(j) { continue }
                    let restDeflated = ProbeGeometry.distance(deflated[i], deflated[j])
                    guard abs(raw.unstretchedEdgeLength[i] - restDeflated) <= 1e-12 * restDeflated else {
                        throw AssetAdapterError.invalid("\(raw.shape): unstretchedEdgeLength[\(i)] is not the deflated edge length of an SSF-Q67 asset")
                    }
                }
            }
        }
        let masses = (0..<raw.vertexCount).map { vertex in
            ProbeMaterial.latexMassKg
                * (raw.unstretchedEdgeLength[previousEdge[vertex]] + raw.unstretchedEdgeLength[vertex])
                / (2 * restTotal)
        }
        guard abs(masses.reduce(0, +) - ProbeMaterial.latexMassKg) < 1e-12 else {
            throw AssetAdapterError.invalid("\(raw.shape): mass partition does not preserve 2.8 g")
        }
        return ProbeAsset(
            sourceURL: url,
            raw: raw,
            rings: raw.loops,
            deflated: deflated,
            normal: normal,
            max: max,
            masses: masses,
            materialDeflated: materialDeflated,
            materialNormal: materialNormal,
            materialMax: materialMax,
            materialMasses: materialMasses,
            materialTriangles: raw.interior.triangles,
            rootPair: rootPair,
            lipPair: lipPair,
            knotPair: knotPair,
            maxNeckDisplacement: neckDelta
        )
    }
}
