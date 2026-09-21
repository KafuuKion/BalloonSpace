import Foundation

struct StandardStepSummary: Codable {
    let failure: String?
    let completedSubsteps: Int
    let actualArea: Double
    let areaGoal: Double
    let constitutivePressure2D: Double
    let solverAreaPressure: Double
    let minimumDeterminantF: Double
    let minimumTriangleIndex: Int
    let boundaryProperCrossings: Int
    let positions: [StartupPoint]
}

struct StartupCaseReport: Codable {
    let date: String
    let sourceCommit: String
    let shape: String
    let caseName: String
    let fill: Double
    let dt: Double
    let substeps: Int
    let iterations: Int
    let driverMode: String
    let boundaryVertices: Int
    let totalParticles: Int
    let triangleCount: Int
    let standardStep: StandardStepSummary?
    let diagnostic: StartupDiagnosticTrace
}

@main
enum StartupDiagnosticMain {
    static func main() throws {
        let args = CommandLine.arguments
        guard let assetsIndex = args.firstIndex(of: "--assets"), assetsIndex + 1 < args.count,
              let outputIndex = args.firstIndex(of: "--output"), outputIndex + 1 < args.count else {
            fputs("usage: startup-diagnostic --assets <Resources/meshes> --output <directory> [--commit <revision>]\n", stderr)
            exit(2)
        }
        let assetsURL = URL(fileURLWithPath: args[assetsIndex + 1], isDirectory: true)
        let outputURL = URL(fileURLWithPath: args[outputIndex + 1], isDirectory: true)
        let sourceCommit = args.firstIndex(of: "--commit").flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil } ?? "unrecorded"
        try FileManager.default.createDirectory(at: outputURL, withIntermediateDirectories: true)

        let cases: [(name: String, fill: Double, substeps: Int, mode: StartupDriverMode, stopOnFirstInvalid: Bool, omitKnot: Bool, standardComparable: Bool)] = [
            ("baseline", 0.5 / 60.0, 2, .full, true, false, true),
            ("fill-zero", 0.0, 2, .full, true, false, true),
            ("substeps-eight", 0.5 / 60.0, 8, .full, true, false, true),
            ("area-skipped", 0.5 / 60.0, 2, .skipArea, false, false, false),
            ("triangle-full-strength", 0.5 / 60.0, 2, .triangleFullStrength, false, false, false),
            ("area-before-triangle", 0.5 / 60.0, 2, .areaBeforeTriangle, false, false, false),
            ("fill-zero-knot-omitted", 0.0, 2, .full, true, true, true)
        ]
        for shape in ["round", "treble"] {
            let asset = try AssetAdapter.load(assetsURL.appendingPathComponent("\(shape).balloonmesh"))
            for configuration in cases {
                var reference = try asset.makeLocalShapeReference()
                if configuration.omitKnot {
                    reference.distanceConstraints.removeAll { constraint in
                        if case .knot = constraint.region { return true }
                        return false
                    }
                }
                let standardSummary: StandardStepSummary?
                if configuration.standardComparable {
                    var standard = try Kernel(state: asset.makeMaterialState(frame: .deflated), reference: reference)
                    standard.setFill(configuration.fill)
                    let standardResult = standard.step(
                        dt: PrototypeDefaults.timeStep,
                        substeps: configuration.substeps,
                        iterations: PrototypeDefaults.iterations,
                        gravity: .zero,
                        ground: nil
                    )
                    let minimum = minimumTriangle(positions: standardResult.positions, constraints: reference.triangleConstraints)
                    let crossingCount = ProbeGeometry.trueCrossings(standardResult.positions, loops: asset.rings).count
                    standardSummary = StandardStepSummary(
                        failure: standardResult.failure?.rawValue,
                        completedSubsteps: standardResult.diagnostics.substepsCompleted,
                        actualArea: standardResult.diagnostics.actualNetArea,
                        areaGoal: standardResult.diagnostics.areaGoal,
                        constitutivePressure2D: standardResult.diagnostics.constitutivePressure2D,
                        solverAreaPressure: standardResult.diagnostics.solverAreaPressure,
                        minimumDeterminantF: minimum.value,
                        minimumTriangleIndex: minimum.index,
                        boundaryProperCrossings: crossingCount,
                        positions: standardResult.positions.map(StartupPoint.init)
                    )
                } else {
                    standardSummary = nil
                }

                var diagnostic = try Kernel(state: asset.makeMaterialState(frame: .deflated), reference: reference)
                diagnostic.setFill(configuration.fill)
                let trace = diagnostic.diagnosticStep(
                    dt: PrototypeDefaults.timeStep,
                    substeps: configuration.substeps,
                    iterations: PrototypeDefaults.iterations,
                    gravity: .zero,
                    driverMode: configuration.mode,
                    stopOnFirstInvalid: configuration.stopOnFirstInvalid
                )
                let report = StartupCaseReport(
                    date: "2026-09-21",
                    sourceCommit: sourceCommit,
                    shape: shape,
                    caseName: configuration.name,
                    fill: configuration.fill,
                    dt: PrototypeDefaults.timeStep,
                    substeps: configuration.substeps,
                    iterations: PrototypeDefaults.iterations,
                    driverMode: configuration.mode.rawValue,
                    boundaryVertices: asset.raw.vertexCount,
                    totalParticles: asset.materialNormal.count,
                    triangleCount: asset.materialTriangles.count,
                    standardStep: standardSummary,
                    diagnostic: trace
                )
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                try encoder.encode(report).write(to: outputURL.appendingPathComponent("\(shape)-\(configuration.name).json"))
                let final = trace.samples.last!
                print("CASE shape=\(shape) name=\(configuration.name) standardFailure=\(standardSummary?.failure ?? "not-run") diagnosticFirstBad=\(trace.firstBadStage ?? "none") finalTopology=\(final.topologyValid) finalMinDetF=\(final.minimumDeterminantF) crossings=\(final.boundaryProperCrossings) areaResidual=\(final.actualArea - final.areaGoal)")
            }
        }
    }

    private static func minimumTriangle(positions: [Vec2], constraints: [TriangleShapeConstraint]) -> (index: Int, value: Double) {
        var result = (index: -1, value: Double.infinity)
        for (index, constraint) in constraints.enumerated() {
            let value = constraint.evaluate(positions: positions).determinantF
            if value < result.value { result = (index, value) }
        }
        return result
    }
}
