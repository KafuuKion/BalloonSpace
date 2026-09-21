import Foundation

struct SelfContactOuterRecord: Codable {
    let substepIndex: Int
    let outerIteration: Int
    let phiBefore: Double
    let phiAfter: Double
    let acceptedStepScale: Double
    let linearResidualNorm: Double
    let relativeLinearResidual: Double
    let cpuSeconds: Double
}

struct SelfContactCrossingRecord: Codable {
    let edgeA: [Int]
    let edgeB: [Int]
}

struct SelfContactFrameRecord: Codable {
    let frame: Int
    let fill: Double
    let stopReason: String
    let failure: String?
    let completedSubsteps: Int
    let areaGoalSquareMeters: Double
    let actualNetAreaSquareMeters: Double
    let areaResidualSquareMeters: Double
    let areaGrowthFromInitialSquareMeters: Double
    let constitutivePressureNewtonsPerMeter: Double
    let trueCrossings: [SelfContactCrossingRecord]
    let minimumNonAdjacentBoundaryGapMeters: Double
    let invertedTriangles: Int
    let minimumDeterminantFRelativeToCurrentX: Double
    let boundaryRigidRemovedDeformationFromCurrentXMeters: Double
    let neckRootWidthMeters: Double?
    let neckAxialLengthMeters: Double?
    let neckLipWidthMeters: Double?
    let feasibilityLimitedUpdateCount: Int
    let minimumFeasibilityStepScale: Double
    let elapsedSeconds: Double
    let positionsMeters: [[Double]]
    let outerDiagnostics: [SelfContactOuterRecord]
}

struct SelfContactModeRecord: Codable {
    let selfContact: String
    let initialNetAreaSquareMeters: Double
    let initialPositionsMeters: [[Double]]
    let frames: [SelfContactFrameRecord]
}

struct SelfContactFirst2Report: Codable {
    let date: String
    let sourceCommit: String
    let purpose: String
    let shape: String
    let budget: [String: Double]
    let modes: [SelfContactModeRecord]
    let neckPressureGateStatus: String
}

@main
enum SelfContactFirst2Main {
    static func main() throws {
        let arguments = CommandLine.arguments
        guard let assetsIndex = arguments.firstIndex(of: "--assets"), assetsIndex + 1 < arguments.count,
              let outputIndex = arguments.firstIndex(of: "--output"), outputIndex + 1 < arguments.count else {
            throw ProbeFailure.usage
        }
        let assetsURL = URL(fileURLWithPath: arguments[assetsIndex + 1], isDirectory: true)
        let outputURL = URL(fileURLWithPath: arguments[outputIndex + 1])
        let commit = arguments.firstIndex(of: "--commit").flatMap { $0 + 1 < arguments.count ? arguments[$0 + 1] : nil } ?? "unrecorded"
        let asset = try AssetAdapter.load(assetsURL.appendingPathComponent("treble.balloonmesh"))
        let reference = try asset.makeSharedInflationReference()
        let inflationGeometry = reference.inflationReferenceGeometry!
        let modes: [(String, GlobalMaterialSelfContact)] = [("disabled", .disabled), ("barrier", .barrier)]
        var modeRecords: [SelfContactModeRecord] = []

        for (modeName, selfContact) in modes {
            var kernel = try Kernel(state: asset.makeMaterialState(frame: .deflated), reference: reference)
            let initialPositions = kernel.state.positions
            let initialArea = ProbeGeometry.netArea(initialPositions, loops: asset.rings)
            var frames: [SelfContactFrameRecord] = []
            for frame in 1...2 {
                let fill = 0.5 * Double(frame) / 60.0
                kernel.setFill(fill)
                let result = try kernel.stepGlobalMaterialExperiment(
                    dt: 1.0 / 120.0,
                    substeps: 2,
                    gravity: .zero,
                    ground: nil,
                    areaCoupling: .sharedCavity,
                    selfContact: selfContact
                )
                let currentX = inflationGeometry.positions(at: fill)
                let boundaryPositions = Array(result.positions.prefix(asset.raw.vertexCount))
                let crossings = ProbeGeometry.trueCrossings(result.positions, loops: asset.rings).map {
                    SelfContactCrossingRecord(edgeA: [$0.edgeA0, $0.edgeA1], edgeB: [$0.edgeB0, $0.edgeB1])
                }
                let triangleMeasurement = ProbeGeometry.triangleMeasurement(
                    current: result.positions,
                    reference: asset.materialNormal,
                    triangles: asset.materialTriangles
                )
                let minF = reference.triangleConstraints.map {
                    $0.evaluate(positions: result.positions, metric: $0.metric(referencePositions: currentX)).determinantF
                }.min() ?? .nan
                let outer = result.outerDiagnostics.map {
                    SelfContactOuterRecord(
                        substepIndex: $0.substepIndex,
                        outerIteration: $0.outerIteration,
                        phiBefore: $0.energyBefore,
                        phiAfter: $0.energyAfter,
                        acceptedStepScale: $0.acceptedStepScale,
                        linearResidualNorm: $0.linearResidualNorm,
                        relativeLinearResidual: $0.relativeLinearResidual,
                        cpuSeconds: $0.cpuSeconds
                    )
                }
                frames.append(SelfContactFrameRecord(
                    frame: frame,
                    fill: fill,
                    stopReason: result.stopReason.rawValue,
                    failure: result.failure?.rawValue,
                    completedSubsteps: result.diagnostics.substepsCompleted,
                    areaGoalSquareMeters: result.diagnostics.areaGoal,
                    actualNetAreaSquareMeters: result.diagnostics.actualNetArea,
                    areaResidualSquareMeters: result.diagnostics.areaResidual,
                    areaGrowthFromInitialSquareMeters: result.diagnostics.actualNetArea - initialArea,
                    constitutivePressureNewtonsPerMeter: result.diagnostics.constitutivePressure2D,
                    trueCrossings: crossings,
                    minimumNonAdjacentBoundaryGapMeters: minimumBoundaryGap(positions: result.positions, rings: reference.rings),
                    invertedTriangles: triangleMeasurement.invertedCount,
                    minimumDeterminantFRelativeToCurrentX: minF,
                    boundaryRigidRemovedDeformationFromCurrentXMeters: ProbeGeometry.rigidRemovedRMS(
                        current: boundaryPositions,
                        reference: Array(currentX.prefix(asset.raw.vertexCount)),
                        masses: asset.masses
                    ),
                    neckRootWidthMeters: result.diagnostics.neck?.rootWidth,
                    neckAxialLengthMeters: result.diagnostics.neck?.axialLength,
                    neckLipWidthMeters: result.diagnostics.neck?.tipWidth,
                    feasibilityLimitedUpdateCount: result.diagnostics.feasibilityLimitedUpdateCount,
                    minimumFeasibilityStepScale: result.diagnostics.minimumFeasibilityStepScale,
                    elapsedSeconds: result.elapsedSeconds,
                    positionsMeters: result.positions.map { [$0.x, $0.y] },
                    outerDiagnostics: outer
                ))
                let allowed = result.stopReason == .completed || result.stopReason == .converged
                if result.failure != nil || !allowed || !crossings.isEmpty || triangleMeasurement.invertedCount > 0 { break }
            }
            modeRecords.append(SelfContactModeRecord(
                selfContact: modeName,
                initialNetAreaSquareMeters: initialArea,
                initialPositionsMeters: initialPositions.map { [$0.x, $0.y] },
                frames: frames
            ))
        }

        let report = SelfContactFirst2Report(
            date: "2026-09-21",
            sourceCommit: commit,
            purpose: "same-binary replay of the real treble shared-cavity first two inflation frames with self contact disabled versus barrier",
            shape: asset.shape,
            budget: ["dtSeconds": 1.0 / 120.0, "substeps": 2, "outerIterationsPerSubstep": 8],
            modes: modeRecords,
            neckPressureGateStatus: "not-satisfied: fill-dependent reference geometry directly changes the neck reference metric"
        )
        try ProbeOutput.writeJSON(report, to: outputURL)
        for mode in modeRecords {
            for frame in mode.frames {
                print("CONTACT mode=\(mode.selfContact) frame=\(frame.frame) stop=\(frame.stopReason) failure=\(frame.failure ?? "none") growth=\(frame.areaGrowthFromInitialSquareMeters) residual=\(frame.areaResidualSquareMeters) p=\(frame.constitutivePressureNewtonsPerMeter) gap=\(frame.minimumNonAdjacentBoundaryGapMeters) crossings=\(frame.trueCrossings.count) inverted=\(frame.invertedTriangles) minF=\(frame.minimumDeterminantFRelativeToCurrentX) limited=\(frame.feasibilityLimitedUpdateCount) minScale=\(frame.minimumFeasibilityStepScale) elapsed=\(frame.elapsedSeconds)")
            }
        }
    }

    private struct BoundaryEdge {
        let vertices: (Int, Int)
    }

    private static func minimumBoundaryGap(positions: [Vec2], rings: [Ring]) -> Double {
        var edges: [BoundaryEdge] = []
        for ring in rings {
            for offset in ring.indices.indices {
                edges.append(BoundaryEdge(vertices: (ring.indices[offset], ring.indices[(offset + 1) % ring.indices.count])))
            }
        }
        var minimum = Double.infinity
        for firstIndex in edges.indices {
            for secondIndex in edges.indices where secondIndex > firstIndex {
                let first = edges[firstIndex].vertices
                let second = edges[secondIndex].vertices
                if first.0 == second.0 || first.0 == second.1 || first.1 == second.0 || first.1 == second.1 { continue }
                minimum = min(minimum, segmentDistance(positions[first.0], positions[first.1], positions[second.0], positions[second.1]))
            }
        }
        return minimum
    }

    private static func segmentDistance(_ a: Vec2, _ b: Vec2, _ c: Vec2, _ d: Vec2) -> Double {
        if strictOpposite(Vec2.cross(b - a, c - a), Vec2.cross(b - a, d - a)) &&
            strictOpposite(Vec2.cross(d - c, a - c), Vec2.cross(d - c, b - c)) {
            return 0.0
        }
        return min(pointSegmentDistance(a, c, d), pointSegmentDistance(b, c, d), pointSegmentDistance(c, a, b), pointSegmentDistance(d, a, b))
    }

    private static func strictOpposite(_ first: Double, _ second: Double) -> Bool {
        (first < 0.0 && second > 0.0) || (first > 0.0 && second < 0.0)
    }

    private static func pointSegmentDistance(_ point: Vec2, _ start: Vec2, _ end: Vec2) -> Double {
        let edge = end - start
        let lengthSquared = edge.lengthSquared
        guard lengthSquared > 0.0 else { return (point - start).length }
        let projection = max(0.0, min(1.0, Vec2.dot(point - start, edge) / lengthSquared))
        return (point - (start + edge * projection)).length
    }
}
