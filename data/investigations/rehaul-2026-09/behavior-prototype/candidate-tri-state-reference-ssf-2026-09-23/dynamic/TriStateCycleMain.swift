import Foundation

struct CycleCut: Decodable {
    let edge: [Int]
    let weights: [Double]
}
struct CycleSection: Decodable {
    let left: CycleCut
    let right: CycleCut
}
struct CycleDomain: Decodable {
    let shape: String
    let sections: [String: CycleSection]
}
struct CycleState: Encodable {
    let positionsMeters: [[Double]]
    let previousPositionsMeters: [[Double]]
    let velocitiesMetersPerSecond: [[Double]]
    let inverseMassesPerKilogram: [Double]
}
struct CycleFailure: Encodable {
    let frame: Int
    let fill: Double
    let stopReason: String
    let failure: String?
    let lastSubstepIndex: Int?
    let lastOuterIteration: Int?
    let previousAcceptedPositionsMeters: [[Double]]
    let entryState: CycleState
    let returnedPositionsMeters: [[Double]]
    let returnedVelocitiesMetersPerSecond: [[Double]]
}
struct CycleHeader: Encodable {
    let record: String
    let date: String
    let sourceCommit: String
    let kernelSourceCommit: String
    let runnerSHA256: String
    let arm: String
    let shape: String
    let assetPath: String
    let domainPath: String?
    let requestedLastFrame: Int
    let dt: Double
    let substeps: Int
    let vertexCount: Int
    let materialVertexCount: Int
    let loops: [[Int]]
    let rootPair: [Int]
    let knotPair: [Int]
    let lipPair: [Int]
    let savedFrames: [Int]
}
struct CycleFrame: Encodable {
    let record: String
    let frame: Int
    let fill: Double
    let phase: String
    let targetAssetState: String
    let stopReason: String
    let failure: String?
    let rawGoalAreaSquareMeters: Double
    let kernelAreaGoalSquareMeters: Double
    let materialReferenceAreaSquareMeters: Double
    let actualNetAreaSquareMeters: Double
    let holeAreaSquareMeters: Double
    let actualPressureNewtonsPerMeter: Double
    let kernelDiagnosticPressureNewtonsPerMeter: Double
    let actualNeckLengthsMeters: [String: Double]
    let actualSectionWidthsMeters: [String: Double]
    let rawReferenceNeckLengthsMeters: [String: Double]
    let rawReferenceSectionWidthsMeters: [String: Double]
    let materialReferenceNeckLengthsMeters: [String: Double]
    let materialReferenceSectionWidthsMeters: [String: Double]
    let minimumMaterialJacobianRelativeToActiveReference: Double
    let invertedTriangles: Int
    let strictCrossings: Int
    let minimumNonAdjacentBoundaryGapMeters: Double
    let rigidRemovedDeformationFromTargetAssetMeters: Double
    let boundarySpeedRMSMetersPerSecond: Double
    let boundarySpeedMaxMetersPerSecond: Double
    let maximumFrameDisplacementMeters: Double
    let maximumFrameDisplacementVertex: Int
    let elapsedSeconds: Double
    let actualPairWidthsMeters: [String: Double]
    let rawReferencePairWidthsMeters: [String: Double]
    let materialReferencePairWidthsMeters: [String: Double]
    let positionsMeters: [[Double]]?
    let rawReferencePositionsMeters: [[Double]]?
    let materialReferencePositionsMeters: [[Double]]?
}
struct CycleRun: Encodable {
    let record: String
    let date: String
    let sourceCommit: String
    let kernelSourceCommit: String
    let arm: String
    let shape: String
    let framesWritten: Int
    let kernelElapsedSecondsSum: Double
    let requestedLastFrame: Int
    let executionStatus: String
    let firstFailure: CycleFailure?
}
struct FailureRecord: Encodable {
    let record: String
    let failure: CycleFailure
}
struct CycleStatic: Encodable {
    let date: String
    let sourceCommit: String
    let kernelSourceCommit: String
    let shape: String
    let originalDistanceCounts: [String: Int]
    let candidateDistanceCounts: [String: Int]
    let knotConstraintsUnchanged: Bool
    let uniformTriangleMuUnchanged: Bool
    let triangleReferenceUnchanged: Bool
    let areaConstraintsUnchanged: Bool
    let inflationGeometryUnchanged: Bool
    let materialMassesUnchanged: Bool
    let contactScaleUnchanged: Bool
    let triangleMu2D: Double
    let normalRawAreaSquareMeters: Double
    let maxRawAreaSquareMeters: Double
    let maxMaterialReferenceAreaSquareMeters: Double
}

@main
enum TriStateCycleMain {
    static let dt = 1.0 / 120.0
    static let substeps = 2
    static let lastFrame = 270
    static let mode: GlobalMaterialInflationReferenceMode = .normalAreaAboveNormal
    static let sections = ["root", "q25", "q50", "q75", "shoulder", "knot", "lip"]
    static let neckSections = ["root", "q25", "q50", "q75", "shoulder"]
    static let savedFrames: Set<Int> = Set([0, 1, 2, 3, 269] + Array(stride(from: 0, through: 270, by: 10)))
    static let referenceFrames: Set<Int> = [0, 90, 180, 270]
    nonisolated(unsafe) static var kernelCommit = "unrecorded"

    static func main() throws {
        let args = CommandLine.arguments
        guard let runMode = argument("--mode", in: args),
              let shape = argument("--shape", in: args),
              let assetsPath = argument("--assets", in: args),
              let outputPath = argument("--output", in: args) else { throw ProbeFailure.usage }
        let commit = argument("--commit", in: args) ?? "unrecorded"
        kernelCommit = argument("--kernel-commit", in: args) ?? "unrecorded"
        let arm = argument("--arm", in: args) ?? "unlabelled"
        let runnerSHA = argument("--runner-sha256", in: args) ?? "unrecorded"
        let domainPath = argument("--domain", in: args)
        let assetURL = URL(fileURLWithPath: assetsPath).appendingPathComponent("\(shape).balloonmesh")
        let asset = try AssetAdapter.load(assetURL)
        var domain: CycleDomain? = nil
        if let domainPath {
            let decoded = try JSONDecoder().decode(CycleDomain.self, from: Data(contentsOf: URL(fileURLWithPath: domainPath)))
            guard decoded.shape == shape else { throw ProbeFailure.scene("domain shape mismatch") }
            domain = decoded
        }
        let original = try asset.makeSharedInflationReference()
        var reference = original
        reference.distanceConstraints = original.distanceConstraints.filter { $0.region == .knot }
        let audit = try checkStatic(asset: asset, original: original, candidate: reference, commit: commit)
        if runMode == "static" {
            try write(audit, to: outputPath)
            print("TRI-STATE-STATIC shape=\(shape) distances=\(audit.candidateDistanceCounts) rawMaxArea=\(audit.maxRawAreaSquareMeters) materialMaxArea=\(audit.maxMaterialReferenceAreaSquareMeters)")
            return
        }
        guard runMode == "prefix" || runMode == "full" else { throw ProbeFailure.usage }
        let requested = runMode == "prefix" ? 3 : lastFrame
        let header = CycleHeader(record: "header", date: "2026-09-23", sourceCommit: commit, kernelSourceCommit: kernelCommit,
            runnerSHA256: runnerSHA, arm: arm, shape: shape, assetPath: assetURL.path, domainPath: domainPath,
            requestedLastFrame: requested, dt: dt, substeps: substeps, vertexCount: asset.raw.vertexCount,
            materialVertexCount: asset.materialNormal.count, loops: asset.rings.map { [$0.start, $0.count, $0.kind == "outer" ? 0 : 1] },
            rootPair: [asset.rootPair.0, asset.rootPair.1], knotPair: [asset.knotPair.0, asset.knotPair.1],
            lipPair: [asset.lipPair.0, asset.lipPair.1], savedFrames: savedFrames.sorted())
        FileManager.default.createFile(atPath: outputPath, contents: nil)
        guard let sink = FileHandle(forWritingAtPath: outputPath) else { throw ProbeFailure.scene("cannot open output") }
        try appendLine(header, to: sink)
        let report = try run(asset: asset, reference: reference, domain: domain, commit: commit, arm: arm, requestedLastFrame: requested, sink: sink)
        try appendLine(report, to: sink)
        try sink.close()
        if let failure = report.firstFailure, let failurePath = argument("--failure-output", in: args) {
            try write(failure, to: failurePath)
        }
        print("TRI-STATE-CYCLE arm=\(arm) shape=\(shape) mode=\(runMode) status=\(report.executionStatus) frames=\(report.framesWritten) kernelElapsed=\(report.kernelElapsedSecondsSum) failure=\(report.firstFailure?.stopReason ?? "none")")
    }

    static func argument(_ name: String, in arguments: [String]) -> String? {
        arguments.firstIndex(of: name).flatMap { $0 + 1 < arguments.count ? arguments[$0 + 1] : nil }
    }
    static func pairs(_ values: [Vec2]) -> [[Double]] { values.map { [$0.x, $0.y] } }
    static func state(_ value: ParticleState) -> CycleState {
        CycleState(positionsMeters: pairs(value.positions), previousPositionsMeters: pairs(value.previousPositions), velocitiesMetersPerSecond: pairs(value.velocities), inverseMassesPerKilogram: value.inverseMasses)
    }
    static func write<T: Encodable>(_ value: T, to path: String) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.nonConformingFloatEncodingStrategy = .convertToString(positiveInfinity: "Infinity", negativeInfinity: "-Infinity", nan: "NaN")
        try encoder.encode(value).write(to: URL(fileURLWithPath: path), options: .atomic)
    }

    static func appendLine<T: Encodable>(_ value: T, to handle: FileHandle) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.nonConformingFloatEncodingStrategy = .convertToString(positiveInfinity: "Infinity", negativeInfinity: "-Infinity", nan: "NaN")
        var data = try encoder.encode(value)
        data.append(0x0A)
        try handle.write(contentsOf: data)
        try handle.synchronize()
    }
    static func pairWidths(_ asset: ProbeAsset, positions: [Vec2]) -> [String: Double] {
        ["root": (positions[asset.rootPair.0] - positions[asset.rootPair.1]).length,
         "knot": (positions[asset.knotPair.0] - positions[asset.knotPair.1]).length,
         "lip": (positions[asset.lipPair.0] - positions[asset.lipPair.1]).length]
    }
    static func checkStatic(asset: ProbeAsset, original: ReferenceShape, candidate: ReferenceShape, commit: String) throws -> CycleStatic {
        func counts(_ reference: ReferenceShape) -> [String: Int] {
            ["membrane": reference.distanceConstraints.filter { $0.region == .membrane }.count,
             "neck": reference.distanceConstraints.filter { $0.region == .neck }.count,
             "knot": reference.distanceConstraints.filter { $0.region == .knot }.count]
        }
        let originalKnot = original.distanceConstraints.filter { $0.region == .knot }
        let knotSame = candidate.distanceConstraints.count == originalKnot.count &&
            zip(candidate.distanceConstraints, originalKnot).allSatisfy { a, b in
                a.i == b.i && a.j == b.j && a.restLength == b.restLength && a.extensionalRigidityEA == b.extensionalRigidityEA && a.region == b.region
            }
        let mu = original.triangleConstraints[0].shearModulusMu2D
        let uniformMuSame = original.triangleConstraints.allSatisfy { $0.shearModulusMu2D == mu } && candidate.triangleConstraints.allSatisfy { $0.shearModulusMu2D == mu }
        let trianglesSame = candidate.triangleConstraints.count == original.triangleConstraints.count &&
            zip(original.triangleConstraints, candidate.triangleConstraints).allSatisfy { a, b in
                a.i0 == b.i0 && a.i1 == b.i1 && a.i2 == b.i2 && a.inv00 == b.inv00 && a.inv01 == b.inv01 && a.inv10 == b.inv10 && a.inv11 == b.inv11 && a.referenceArea == b.referenceArea
            }
        let areaSame = candidate.triangleAreaConstraints.count == original.triangleAreaConstraints.count &&
            zip(original.triangleAreaConstraints, candidate.triangleAreaConstraints).allSatisfy { a, b in
                a.i0 == b.i0 && a.i1 == b.i1 && a.i2 == b.i2 && a.deflatedArea == b.deflatedArea && a.normalArea == b.normalArea && a.maxArea == b.maxArea
            }
        let geometrySame = original.inflationReferenceGeometry != nil && candidate.inflationReferenceGeometry != nil &&
            original.inflationReferenceGeometry?.deflatedPositions == candidate.inflationReferenceGeometry?.deflatedPositions &&
            original.inflationReferenceGeometry?.normalPositions == candidate.inflationReferenceGeometry?.normalPositions &&
            original.inflationReferenceGeometry?.maxPositions == candidate.inflationReferenceGeometry?.maxPositions &&
            original.restPositions == candidate.restPositions &&
            original.fillCurve.deflatedArea == candidate.fillCurve.deflatedArea && original.fillCurve.normalArea == candidate.fillCurve.normalArea && original.fillCurve.maxArea == candidate.fillCurve.maxArea
        let massesSame = asset.makeMaterialState(frame: .deflated).inverseMasses == asset.materialMasses.map { 1.0 / $0 }
        let geometry = candidate.inflationReferenceGeometry!
        let rawNormal = geometry.positions(at: 0.5)
        let rawMax = geometry.positions(at: 1.0)
        let materialMax = geometry.materialPositions(from: rawMax, at: 1.0, rings: candidate.rings, mode: mode)
        let normalArea = ProbeGeometry.netArea(rawNormal, loops: asset.rings)
        let rawMaxArea = ProbeGeometry.netArea(rawMax, loops: asset.rings)
        let materialMaxArea = ProbeGeometry.netArea(materialMax, loops: asset.rings)
        let audit = CycleStatic(
            date: "2026-09-23", sourceCommit: commit, kernelSourceCommit: kernelCommit, shape: asset.shape,
            originalDistanceCounts: counts(original), candidateDistanceCounts: counts(candidate),
            knotConstraintsUnchanged: knotSame, uniformTriangleMuUnchanged: uniformMuSame,
            triangleReferenceUnchanged: trianglesSame, areaConstraintsUnchanged: areaSame,
            inflationGeometryUnchanged: geometrySame, materialMassesUnchanged: massesSame,
            contactScaleUnchanged: original.triangleConstraints[0].shearModulusMu2D == candidate.triangleConstraints[0].shearModulusMu2D,
            triangleMu2D: mu, normalRawAreaSquareMeters: normalArea,
            maxRawAreaSquareMeters: rawMaxArea, maxMaterialReferenceAreaSquareMeters: materialMaxArea
        )
        guard audit.originalDistanceCounts["membrane", default: 0] > 0 && audit.originalDistanceCounts["neck", default: 0] > 0 && audit.originalDistanceCounts["knot"] == 1 &&
              audit.candidateDistanceCounts["membrane"] == 0 && audit.candidateDistanceCounts["neck"] == 0 && audit.candidateDistanceCounts["knot"] == 1 &&
              knotSame && uniformMuSame && trianglesSame && areaSame && geometrySame && massesSame && audit.contactScaleUnchanged &&
              abs(materialMaxArea - normalArea) <= 1e-10 && rawMaxArea > materialMaxArea else {
            throw ProbeFailure.scene("\(asset.shape): shape-pressure static check failed")
        }
        return audit
    }

    static func control(_ frame: Int) -> (Double, String, AssetFrame) {
        if frame <= 60 { return (0.5 * Double(frame) / 60.0, "inflate-to-normal", frame < 30 ? .deflated : .normal) }
        if frame <= 90 { return (0.5, "normal-hold", .normal) }
        if frame <= 150 { return (0.5 + 0.5 * Double(frame - 90) / 60.0, "inflate-to-max", frame < 120 ? .normal : .max) }
        if frame <= 180 { return (1.0, "max-hold", .max) }
        if frame <= 240 { return (1.0 - Double(frame - 180) / 60.0, "deflate", frame < 210 ? .max : .deflated) }
        return (0.0, "deflated-hold", .deflated)
    }
    static func cut(_ value: CycleCut, positions: [Vec2]) -> Vec2 {
        positions[value.edge[0]] * value.weights[0] + positions[value.edge[1]] * value.weights[1]
    }
    static func sectionMetrics(_ domain: CycleDomain?, positions: [Vec2]) -> ([String: Double], [String: Double]) {
        guard let domain else { return ([:], [:]) }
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
            total += (mids[neckSections[index]]! - mids[neckSections[index - 1]]!).length
            lengths[neckSections[index]] = total
        }
        return (lengths, widths)
    }
    static func run(asset: ProbeAsset, reference: ReferenceShape, domain: CycleDomain?, commit: String, arm: String, requestedLastFrame: Int, sink: FileHandle) throws -> CycleRun {
        let geometry = reference.inflationReferenceGeometry!
        var kernel = try Kernel(state: asset.makeMaterialState(frame: .deflated), reference: reference)
        var framesWritten = 0
        var lastFrame = -1
        var elapsedSum = 0.0
        var previousAccepted = kernel.state.positions
        var firstFailure: CycleFailure?
        for frame in 0...requestedLastFrame {
            let (fill, phase, targetFrame) = control(frame)
            kernel.setFill(fill)
            kernel.setGrab(nil)
            let entry = kernel.state
            let result = frame == 0 ? nil : try kernel.stepGlobalMaterialExperiment(
                dt: dt, substeps: substeps, gravity: .zero, ground: nil,
                areaCoupling: .sharedCavity, selfContact: .boundaryIntegratedBarrier,
                shapeEnergy: .compressionResistant, inflationReferenceMode: mode
            )
            let positions = result?.positions ?? kernel.state.positions
            let velocities = result?.velocities ?? kernel.state.velocities
            let diagnostics = result?.diagnostics ?? kernel.currentDiagnostics()
            let rawX = geometry.positions(at: fill)
            let materialX = geometry.materialPositions(from: rawX, at: fill, rings: reference.rings, mode: mode)
            let rawGoal = reference.triangleAreaConstraints.reduce(0.0) { $0 + $1.evaluate(positions: rawX).signedArea }
            let actualArea = ProbeGeometry.netArea(positions, loops: asset.rings)
            let materialArea = ProbeGeometry.netArea(materialX, loops: asset.rings)
            let pressure = (rawGoal - actualArea) / PrototypeDefaults.areaCompliance
            let (actualLengths, actualWidths) = sectionMetrics(domain, positions: positions)
            let (rawLengths, rawWidths) = sectionMetrics(domain, positions: rawX)
            let (materialLengths, materialWidths) = sectionMetrics(domain, positions: materialX)
            let boundary = Array(positions.prefix(asset.raw.vertexCount))
            let boundaryVelocities = Array(velocities.prefix(asset.raw.vertexCount))
            let speedRMS = sqrt(boundaryVelocities.reduce(0.0) { $0 + $1.lengthSquared } / Double(boundaryVelocities.count))
            let speedMax = boundaryVelocities.map(\.length).max() ?? 0.0
            let moves = zip(positions, previousAccepted).map { ($0.0 - $0.1).length }
            let maximumMove = frame == 0 ? 0.0 : moves.max() ?? 0.0
            let maximumMoveVertex = frame == 0 ? 0 : (moves.firstIndex(of: maximumMove) ?? 0)
            let crossings = ProbeGeometry.trueCrossings(positions, loops: asset.rings)
            let triangleMeasurement = ProbeGeometry.triangleMeasurement(current: positions, reference: asset.materialNormal, triangles: asset.materialTriangles)
            let minJ = reference.triangleConstraints.map {
                $0.evaluate(positions: positions, metric: $0.metric(referencePositions: materialX)).determinantF
            }.min() ?? .nan
            let gap = minimumBoundaryGap(positions: positions, loops: asset.rings)
            let frameRecord = CycleFrame(
                record: "frame", frame: frame, fill: fill, phase: phase, targetAssetState: targetFrame.rawValue,
                stopReason: result?.stopReason.rawValue ?? "initial", failure: result?.failure?.rawValue,
                rawGoalAreaSquareMeters: rawGoal, kernelAreaGoalSquareMeters: diagnostics.areaGoal,
                materialReferenceAreaSquareMeters: materialArea, actualNetAreaSquareMeters: actualArea,
                holeAreaSquareMeters: ProbeGeometry.holeArea(positions, loops: asset.rings),
                actualPressureNewtonsPerMeter: pressure, kernelDiagnosticPressureNewtonsPerMeter: diagnostics.constitutivePressure2D,
                actualNeckLengthsMeters: actualLengths, actualSectionWidthsMeters: actualWidths,
                rawReferenceNeckLengthsMeters: rawLengths, rawReferenceSectionWidthsMeters: rawWidths,
                materialReferenceNeckLengthsMeters: materialLengths, materialReferenceSectionWidthsMeters: materialWidths,
                minimumMaterialJacobianRelativeToActiveReference: minJ, invertedTriangles: triangleMeasurement.invertedCount,
                strictCrossings: crossings.count, minimumNonAdjacentBoundaryGapMeters: gap,
                rigidRemovedDeformationFromTargetAssetMeters: ProbeGeometry.rigidRemovedRMS(current: boundary, reference: asset.positions(for: targetFrame), masses: asset.masses),
                boundarySpeedRMSMetersPerSecond: speedRMS, boundarySpeedMaxMetersPerSecond: speedMax,
                maximumFrameDisplacementMeters: maximumMove, maximumFrameDisplacementVertex: maximumMoveVertex,
                elapsedSeconds: result?.elapsedSeconds ?? 0.0,
                actualPairWidthsMeters: pairWidths(asset, positions: positions),
                rawReferencePairWidthsMeters: pairWidths(asset, positions: rawX),
                materialReferencePairWidthsMeters: pairWidths(asset, positions: materialX),
                positionsMeters: savedFrames.contains(frame) ? pairs(positions) : nil,
                rawReferencePositionsMeters: referenceFrames.contains(frame) ? pairs(rawX) : nil,
                materialReferencePositionsMeters: referenceFrames.contains(frame) ? pairs(materialX) : nil
            )
            try appendLine(frameRecord, to: sink)
            framesWritten += 1
            lastFrame = frame
            elapsedSum += result?.elapsedSeconds ?? 0.0
            if let result {
                let allowed = result.stopReason == .completed || result.stopReason == .converged
                if result.failure != nil || !allowed || !crossings.isEmpty || triangleMeasurement.invertedCount > 0 || minJ <= 0 || !diagnostics.isFinite || !diagnostics.ringOrientationValid || !diagnostics.topologyValid {
                    let lastOuter = result.outerDiagnostics.last
                    firstFailure = CycleFailure(frame: frame, fill: fill, stopReason: result.stopReason.rawValue,
                        failure: result.failure?.rawValue, lastSubstepIndex: lastOuter?.substepIndex,
                        lastOuterIteration: lastOuter?.outerIteration,
                        previousAcceptedPositionsMeters: pairs(previousAccepted), entryState: state(entry),
                        returnedPositionsMeters: pairs(positions), returnedVelocitiesMetersPerSecond: pairs(velocities))
                    if let failure = firstFailure {
                        let failureLine = FailureRecord(record: "failure", failure: failure)
                        try appendLine(failureLine, to: sink)
                    }
                    break
                }
            }
            previousAccepted = positions
        }
        return CycleRun(record: "summary", date: "2026-09-23", sourceCommit: commit, kernelSourceCommit: kernelCommit,
            arm: arm, shape: asset.shape, framesWritten: framesWritten, kernelElapsedSecondsSum: elapsedSum,
            requestedLastFrame: requestedLastFrame,
            executionStatus: firstFailure == nil && lastFrame == requestedLastFrame ? "ran-to-requested-end" : "failed",
            firstFailure: firstFailure)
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
