import Foundation

struct NeckCut: Decodable {
    let edge: [Int]
    let weights: [Double]
    let pointMeters: [Double]
    let sMeters: Double
}
struct CutSection: Decodable {
    let left: NeckCut
    let right: NeckCut
}
struct NeckDomain: Decodable {
    let shape: String
    let rootPair: [Int]
    let knotPair: [Int]
    let lipPair: [Int]
    let shoulderSMeters: Double
    let materialVertexQ: [Double]
    let triangleQ: [Double]
    let touchedTriangleIndices: [Int]
    let touchedMembraneEdgeIndices: [Int]
    let sections: [String: CutSection]
}
struct NeckState: Encodable {
    let positionsMeters: [[Double]]
    let previousPositionsMeters: [[Double]]
    let velocitiesMetersPerSecond: [[Double]]
    let inverseMassesPerKilogram: [Double]
}
struct NeckFailure: Encodable {
    let frame: Int
    let fill: Double
    let stopReason: String
    let failure: String?
    let lastSubstepIndex: Int?
    let lastOuterIteration: Int?
    let previousAcceptedPositionsMeters: [[Double]]
    let entryState: NeckState
    let returnedPositionsMeters: [[Double]]
    let returnedVelocitiesMetersPerSecond: [[Double]]
}
struct NeckFrame: Encodable {
    let frame: Int
    let fill: Double
    let phase: String
    let stopReason: String
    let failure: String?
    let goalAreaSquareMeters: Double
    let actualAreaSquareMeters: Double
    let holeAreaSquareMeters: Double
    let pressureNewtonsPerMeter: Double
    let diagnosticPressureNewtonsPerMeter: Double
    let neckLengthsMeters: [String: Double]
    let sectionWidthsMeters: [String: Double]
    let rigidRemovedDeformationMeters: Double
    let boundaryWidthMeters: Double
    let boundaryHeightMeters: Double
    let minimumMaterialJ: Double
    let minimumBoundaryGapMeters: Double
    let strictCrossings: Int
    let invertedTriangles: Int
    let elapsedSeconds: Double
    let positionsMeters: [[Double]]?
}
struct NeckRun: Encodable {
    let date: String
    let sourceCommit: String
    let shape: String
    let variant: String
    let lastFrameRequested: Int
    let executionStatus: String
    let firstFailure: NeckFailure?
    let frames: [NeckFrame]
}
struct NeckStatic: Encodable {
    let date: String
    let sourceCommit: String
    let shape: String
    let normalReferenceFrozen: Bool
    let allTriangleDmAndReferenceAreasUnchanged: Bool
    let allRestLengthsAndIndicesUnchanged: Bool
    let knotLipTriangleModuliUnchanged: Bool
    let neckAndKnotEdgeEAUnchanged: Bool
    let positiveQVertices: Int
    let softenedTriangles: Int
    let softenedMembraneEdges: Int
    let triangle0Indices: [Int]
    let triangle0Q: Double
    let triangle0BaselineMu: Double
    let triangle0CandidateMu: Double
    let shoulderSMeters: Double
}

@main
enum PressureNeckMain {
    static let dt = 1.0 / 120.0
    static let substeps = 2
    static let sections = ["root", "q25", "q50", "q75", "shoulder", "knot", "lip"]
    static let neckSections = ["root", "q25", "q50", "q75", "shoulder"]

    static func main() throws {
        let arguments = CommandLine.arguments
        guard let mode = argument("--mode", in: arguments),
              let shape = argument("--shape", in: arguments),
              let assets = argument("--assets", in: arguments),
              let domainPath = argument("--domain", in: arguments),
              let outputPath = argument("--output", in: arguments) else { throw ProbeFailure.usage }
        let commit = argument("--commit", in: arguments) ?? "unrecorded"
        let asset = try AssetAdapter.load(URL(fileURLWithPath: assets).appendingPathComponent("\(shape).balloonmesh"))
        let domain = try JSONDecoder().decode(NeckDomain.self, from: Data(contentsOf: URL(fileURLWithPath: domainPath)))
        guard domain.shape == shape else { throw ProbeFailure.scene("domain shape mismatch") }
        let baseline = try asset.makeLocalInflationReference()
        let candidate = try makeCandidate(asset: asset, baseline: baseline, domain: domain)
        let audit = try checkStatic(asset: asset, baseline: baseline, candidate: candidate, domain: domain, commit: commit)
        if mode == "static" {
            try write(audit, to: outputPath)
            print("PRESSURE-NECK-STATIC shape=\(shape) triangles=\(audit.softenedTriangles) edges=\(audit.softenedMembraneEdges) tri0q=\(audit.triangle0Q) tri0mu=\(audit.triangle0CandidateMu)")
            return
        }
        guard mode == "prefix" || mode == "full", let variant = argument("--variant", in: arguments), ["baseline", "candidate"].contains(variant) else { throw ProbeFailure.usage }
        let lastFrame = mode == "prefix" ? 12 : 240
        let reference = variant == "candidate" ? candidate : baseline
        let result = try run(asset: asset, reference: reference, domain: domain, variant: variant, commit: commit, lastFrame: lastFrame)
        try write(result, to: outputPath)
        if let failure = result.firstFailure, let failurePath = argument("--failure-output", in: arguments) {
            try write(failure, to: failurePath)
        }
        print("PRESSURE-NECK shape=\(shape) variant=\(variant) mode=\(mode) status=\(result.executionStatus) frame=\(result.frames.last?.frame ?? -1) stop=\(result.frames.last?.stopReason ?? "none")")
    }

    static func argument(_ key: String, in args: [String]) -> String? {
        args.firstIndex(of: key).flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil }
    }
    static func pairs(_ values: [Vec2]) -> [[Double]] { values.map { [$0.x, $0.y] } }
    static func state(_ value: ParticleState) -> NeckState {
        NeckState(positionsMeters: pairs(value.positions), previousPositionsMeters: pairs(value.previousPositions), velocitiesMetersPerSecond: pairs(value.velocities), inverseMassesPerKilogram: value.inverseMasses)
    }
    static func write<T: Encodable>(_ value: T, to path: String) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.nonConformingFloatEncodingStrategy = .convertToString(positiveInfinity: "Infinity", negativeInfinity: "-Infinity", nan: "NaN")
        try encoder.encode(value).write(to: URL(fileURLWithPath: path), options: .atomic)
    }

    static func makeCandidate(asset: ProbeAsset, baseline: ReferenceShape, domain: NeckDomain) throws -> ReferenceShape {
        guard baseline.inflationReferenceGeometry == nil,
              domain.materialVertexQ.count == asset.materialNormal.count,
              domain.triangleQ.count == baseline.triangleConstraints.count else { throw ProbeFailure.scene("normal reference or q count mismatch") }
        var candidate = baseline
        for index in candidate.triangleConstraints.indices {
            let old = baseline.triangleConstraints[index]
            let q = domain.triangleQ[index]
            guard (0...1).contains(q) else { throw ProbeFailure.scene("triangle q outside 0...1") }
            if q > 0 {
                candidate.triangleConstraints[index] = try TriangleShapeConstraint(
                    i0: old.i0, i1: old.i1, i2: old.i2,
                    referencePositions: asset.materialNormal,
                    shearModulusMu2D: old.shearModulusMu2D * (1.0 - 0.7 * q)
                )
            }
        }
        for index in candidate.distanceConstraints.indices {
            let old = baseline.distanceConstraints[index]
            if old.region == .membrane {
                let q = 0.5 * (domain.materialVertexQ[old.i] + domain.materialVertexQ[old.j])
                candidate.distanceConstraints[index].extensionalRigidityEA = old.extensionalRigidityEA * (1.0 - 0.7 * q)
            }
        }
        return candidate
    }

    static func checkStatic(asset: ProbeAsset, baseline: ReferenceShape, candidate: ReferenceShape, domain: NeckDomain, commit: String) throws -> NeckStatic {
        let pairs = zip(baseline.triangleConstraints, candidate.triangleConstraints)
        let dmSame = pairs.allSatisfy { a, b in
            a.i0 == b.i0 && a.i1 == b.i1 && a.i2 == b.i2 &&
            a.inv00 == b.inv00 && a.inv01 == b.inv01 && a.inv10 == b.inv10 && a.inv11 == b.inv11 && a.referenceArea == b.referenceArea
        }
        let edgeSame = zip(baseline.distanceConstraints, candidate.distanceConstraints).allSatisfy { a, b in
            a.i == b.i && a.j == b.j && a.restLength == b.restLength && a.region == b.region
        }
        let protected = Set(domain.knotPair + domain.lipPair)
        let protectedSame = zip(baseline.triangleConstraints, candidate.triangleConstraints).allSatisfy { a, b in
            protected.contains(a.i0) || protected.contains(a.i1) || protected.contains(a.i2) ? a.shearModulusMu2D == b.shearModulusMu2D : true
        }
        let specialEdgesSame = zip(baseline.distanceConstraints, candidate.distanceConstraints).allSatisfy { a, b in
            a.region != .membrane ? a.extensionalRigidityEA == b.extensionalRigidityEA : true
        }
        let changedTriangles = zip(baseline.triangleConstraints, candidate.triangleConstraints).enumerated().filter { $0.element.0.shearModulusMu2D != $0.element.1.shearModulusMu2D }.map(\.offset)
        let changedEdges = zip(baseline.distanceConstraints, candidate.distanceConstraints).enumerated().filter { $0.element.0.extensionalRigidityEA != $0.element.1.extensionalRigidityEA }.map(\.offset)
        let tri0 = baseline.triangleConstraints[0]
        let result = NeckStatic(
            date: "2026-09-23", sourceCommit: commit, shape: asset.shape,
            normalReferenceFrozen: baseline.inflationReferenceGeometry == nil && candidate.inflationReferenceGeometry == nil,
            allTriangleDmAndReferenceAreasUnchanged: dmSame,
            allRestLengthsAndIndicesUnchanged: edgeSame,
            knotLipTriangleModuliUnchanged: protectedSame,
            neckAndKnotEdgeEAUnchanged: specialEdgesSame,
            positiveQVertices: domain.materialVertexQ.filter { $0 > 0 }.count,
            softenedTriangles: changedTriangles.count,
            softenedMembraneEdges: changedEdges.count,
            triangle0Indices: [tri0.i0, tri0.i1, tri0.i2],
            triangle0Q: domain.triangleQ[0],
            triangle0BaselineMu: tri0.shearModulusMu2D,
            triangle0CandidateMu: candidate.triangleConstraints[0].shearModulusMu2D,
            shoulderSMeters: domain.shoulderSMeters
        )
        guard result.normalReferenceFrozen && dmSame && edgeSame && protectedSame && specialEdgesSame,
              !changedTriangles.isEmpty && !changedEdges.isEmpty,
              changedTriangles == domain.touchedTriangleIndices,
              changedEdges == domain.touchedMembraneEdgeIndices,
              result.triangle0Q == 0.0 && result.triangle0BaselineMu == result.triangle0CandidateMu else {
            throw ProbeFailure.scene("\(asset.shape): static material-domain check failed")
        }
        return result
    }

    static func fill(_ frame: Int) -> (Double, String) {
        if frame <= 60 { return (0.5 + 0.5 * Double(frame) / 60.0, "inflate") }
        if frame <= 120 { return (1.0, "max-hold") }
        if frame <= 180 { return (1.0 - 0.5 * Double(frame - 120) / 60.0, "deflate") }
        return (0.5, "normal-hold")
    }
    static func cut(_ value: NeckCut, positions: [Vec2]) -> Vec2 {
        positions[value.edge[0]] * value.weights[0] + positions[value.edge[1]] * value.weights[1]
    }
    static func sectionMetrics(_ domain: NeckDomain, positions: [Vec2]) -> ([String: Double], [String: Double]) {
        var widths: [String: Double] = [:]
        var mids: [String: Vec2] = [:]
        for name in sections {
            let section = domain.sections[name]!
            let left = cut(section.left, positions: positions)
            let right = cut(section.right, positions: positions)
            widths[name] = (right - left).length
            mids[name] = (left + right) * 0.5
        }
        var lengths: [String: Double] = ["root": 0.0]
        var total = 0.0
        for index in 1..<neckSections.count {
            let previous = neckSections[index - 1]
            let current = neckSections[index]
            total += (mids[current]! - mids[previous]!).length
            lengths[current] = total
        }
        return (lengths, widths)
    }

    static func run(asset: ProbeAsset, reference: ReferenceShape, domain: NeckDomain, variant: String, commit: String, lastFrame: Int) throws -> NeckRun {
        var kernel = try Kernel(state: asset.makeMaterialState(frame: .normal), reference: reference)
        var frames: [NeckFrame] = []
        var previousAccepted = kernel.state.positions
        var firstFailure: NeckFailure?
        let saved = Set([0, 12, 60, 120, 180, 240])
        for frame in 0...lastFrame {
            let (amount, phase) = fill(frame)
            kernel.setFill(amount)
            kernel.setGrab(nil)
            let entry = kernel.state
            let result = frame == 0 ? nil : try kernel.stepGlobalMaterialExperiment(
                dt: dt, substeps: substeps, gravity: .zero, ground: nil,
                areaCoupling: .sharedCavity, selfContact: .boundaryIntegratedBarrier,
                shapeEnergy: .compressionResistant
            )
            let positions = result?.positions ?? kernel.state.positions
            let diagnostics = result?.diagnostics ?? kernel.currentDiagnostics()
            let boundary = Array(positions.prefix(asset.raw.vertexCount))
            let area = ProbeGeometry.netArea(positions, loops: asset.rings)
            let pressure = (diagnostics.areaGoal - area) / PrototypeDefaults.areaCompliance
            let (lengths, widths) = sectionMetrics(domain, positions: positions)
            let xs = boundary.map(\.x), ys = boundary.map(\.y)
            let crossings = ProbeGeometry.trueCrossings(positions, loops: asset.rings)
            let triangles = ProbeGeometry.triangleMeasurement(current: positions, reference: asset.materialNormal, triangles: asset.materialTriangles)
            let minJ = reference.triangleConstraints.map { $0.evaluate(positions: positions).determinantF }.min() ?? .nan
            let gap = minimumBoundaryGap(positions: positions, loops: asset.rings)
            frames.append(NeckFrame(
                frame: frame, fill: amount, phase: phase,
                stopReason: result?.stopReason.rawValue ?? "initial", failure: result?.failure?.rawValue,
                goalAreaSquareMeters: diagnostics.areaGoal, actualAreaSquareMeters: area,
                holeAreaSquareMeters: ProbeGeometry.holeArea(positions, loops: asset.rings),
                pressureNewtonsPerMeter: pressure, diagnosticPressureNewtonsPerMeter: diagnostics.constitutivePressure2D,
                neckLengthsMeters: lengths, sectionWidthsMeters: widths,
                rigidRemovedDeformationMeters: ProbeGeometry.rigidRemovedRMS(current: boundary, reference: asset.normal, masses: asset.masses),
                boundaryWidthMeters: (xs.max() ?? 0) - (xs.min() ?? 0),
                boundaryHeightMeters: (ys.max() ?? 0) - (ys.min() ?? 0),
                minimumMaterialJ: minJ, minimumBoundaryGapMeters: gap,
                strictCrossings: crossings.count, invertedTriangles: triangles.invertedCount,
                elapsedSeconds: result?.elapsedSeconds ?? 0.0,
                positionsMeters: saved.contains(frame) ? pairs(positions) : nil
            ))
            if let result {
                let accepted = (result.stopReason == .completed || result.stopReason == .converged) && result.failure == nil && crossings.isEmpty && triangles.invertedCount == 0
                if !accepted {
                    let lastOuter = result.outerDiagnostics.last
                    firstFailure = NeckFailure(
                        frame: frame, fill: amount, stopReason: result.stopReason.rawValue, failure: result.failure?.rawValue,
                        lastSubstepIndex: lastOuter?.substepIndex, lastOuterIteration: lastOuter?.outerIteration,
                        previousAcceptedPositionsMeters: pairs(previousAccepted), entryState: state(entry),
                        returnedPositionsMeters: pairs(positions), returnedVelocitiesMetersPerSecond: pairs(result.velocities)
                    )
                    break
                }
            }
            previousAccepted = positions
        }
        return NeckRun(date: "2026-09-23", sourceCommit: commit, shape: asset.shape, variant: variant,
                       lastFrameRequested: lastFrame, executionStatus: firstFailure == nil && frames.last?.frame == lastFrame ? "ran-to-requested-end" : "failed",
                       firstFailure: firstFailure, frames: frames)
    }

    static func minimumBoundaryGap(positions: [Vec2], loops: [AssetLoop]) -> Double {
        let edges = ProbeGeometry.boundaryEdges(loops)
        var minimum = Double.infinity
        for firstIndex in edges.indices {
            for second in edges[(firstIndex + 1)...] {
                let a = edges[firstIndex], b = second
                if a.a == b.a || a.a == b.b || a.b == b.a || a.b == b.b { continue }
                minimum = min(minimum, segmentDistance(positions[a.a], positions[a.b], positions[b.a], positions[b.b]))
            }
        }
        return minimum
    }
    static func segmentDistance(_ a: Vec2, _ b: Vec2, _ c: Vec2, _ d: Vec2) -> Double {
        let crosses = [Vec2.cross(b - a, c - a), Vec2.cross(b - a, d - a), Vec2.cross(d - c, a - c), Vec2.cross(d - c, b - c)]
        if crosses[0] * crosses[1] < 0 && crosses[2] * crosses[3] < 0 { return 0 }
        return min(pointSegmentDistance(a, c, d), pointSegmentDistance(b, c, d), pointSegmentDistance(c, a, b), pointSegmentDistance(d, a, b))
    }
    static func pointSegmentDistance(_ p: Vec2, _ a: Vec2, _ b: Vec2) -> Double {
        let edge = b - a
        let length2 = edge.lengthSquared
        if length2 == 0 { return (p - a).length }
        let t = max(0, min(1, Vec2.dot(p - a, edge) / length2))
        return (p - (a + edge * t)).length
    }
}
