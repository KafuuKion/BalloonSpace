import Foundation

// Boundary drag BD5 (docs/handoff/v2-boundary-drag-design-2026-09-24.md section 9): the decision 270 and 271 notes full
// release on the current Kernel, the fixture of
// candidate-coupled-material-step/notes-objective-material-dissipation-full-2026-09-23/MaterialDissipationFullMain.swift:
// notes normal, fill 0.5, inertia 0.030843 kg and C = 0.0207021 kg/m of the 1.x standard state, dampingRate 0, face
// construction with the knot distance rows only, sharedCavity, boundaryIntegratedBarrier, compressionResistant, supports
// 84 and 83 fixed, grab on vertex 41 moved 200 mm along the head direction in 24 frames (1 m/s), held 240 frames, released
// 120 frames; zero gravity, no ground, 1/120 s frames of two 1/240 s substeps (stepGlobalMaterialExperiment, one call
// per substep as the archived runner). Flags: --form-share phi_f (0 = decision 270), --tau (0 or 0.04), --visc (v_n = v_t)
// and --rot-damp k_w (defaults 0.003 and 0.6 when phi_f > 0, as the World). Writes one JSON with the per-frame boundary
// speed RMS, the rigid-removed deformation RMS against normal and the grab force, and prints the summary.

struct FrameRow: Codable {
    let frame: Int
    let phase: String
    let boundarySpeedRMS: Double
    let rigidRemovedDeformation: Double
    let grabForce: Double?
    let maximumParticleDisplacement: Double
    let crossings: Int
    let inverted: Int
}

struct Summary: Codable {
    let formDragShare: Double
    let tau: Double
    let viscousSpeed: Double
    let rotationalDampingRate: Double
    let frames: [FrameRow]
    let stops: Int
    let holdEndDeformation: Double
    let holdEndGrabForce: Double
    let holdEndSpeed: Double
    let releaseEndDeformation: Double
    let releaseEndSpeed: Double
    let peakGrabForce: Double
    let maximumFrameDisplacement: Double
    let maximumFrameDisplacementFrame: Int
    let cpuSeconds: Double
}

func argument(_ name: String) -> String? {
    let arguments = CommandLine.arguments
    guard let index = arguments.firstIndex(of: name), index + 1 < arguments.count else { return nil }
    return arguments[index + 1]
}

@main
enum NotesReleaseMain {
    static func main() throws {
        setvbuf(stdout, nil, _IOLBF, 0)
        setenv("VECLIB_MAXIMUM_THREADS", "1", 1)
        guard let assets = argument("--assets"), let massInput = argument("--mass-input"), let output = argument("--output") else {
            print("--assets --mass-input --output [--form-share --tau --visc --rot-damp]")
            exit(2)
        }
        let share = Double(argument("--form-share") ?? "1")!
        let tau = Double(argument("--tau") ?? "0.04")!
        let visc = Double(argument("--visc") ?? (share > 0.0 ? "0.003" : "0"))!
        let rot = Double(argument("--rot-damp") ?? (share > 0.0 ? "0.6" : "0"))!
        let json = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: massInput))) as! [String: Any]
        let totalMass = (json["standard_inertial_mass_total_kg"] as! NSNumber).doubleValue
        let airDrag = 0.5 * (json["default_air_density_kg_m3"] as! NSNumber).doubleValue * 0.47 * (json["normal_net_area_m2"] as! NSNumber).doubleValue
        let asset = try AssetAdapter.load(URL(fileURLWithPath: assets).appendingPathComponent("notes.balloonmesh"))
        let original = try asset.makeSharedInflationReference()
        var reference = original
        reference.distanceConstraints = original.distanceConstraints.filter { $0.region == .knot }
        let nearHead = Array(77...91), farHead = Array(27...41)
        func mean(_ values: [Vec2]) -> Vec2 { values.reduce(.zero, +) / Double(values.count) }
        let nearCenter = mean(nearHead.map { asset.normal[$0] })
        let grabVertex = farHead.max { ProbeGeometry.distance(asset.normal[$0], nearCenter) < ProbeGeometry.distance(asset.normal[$1], nearCenter) }!
        let supports = [84, 83]
        let grabStart = asset.normal[grabVertex]
        let direction = (nearCenter - grabStart) / (nearCenter - grabStart).length
        var state = asset.makeMaterialState(frame: .normal)
        let latexMass = asset.materialMasses.reduce(0.0, +)
        for vertex in state.inverseMasses.indices { state.inverseMasses[vertex] *= latexMass / totalMass }
        for vertex in supports { state.inverseMasses[vertex] = 0.0 }
        var kernel = try Kernel(state: state, reference: reference, parameters: KernelParameters(
            dampingRate: 0.0, airDragCoefficient: airDrag, materialRelaxationTime: tau, formDragShare: share,
            viscousNormalSpeed: visc, viscousTangentialSpeed: visc, rotationalDampingRate: rot
        ))
        let moveFrames = 24, holdFrames = 240, releaseFrames = 120
        let releaseStart = moveFrames + holdFrames, total = moveFrames + holdFrames + releaseFrames
        let h = 1.0 / 240.0
        var rows: [FrameRow] = []
        var stops = 0
        var cpu = 0.0
        for frame in 0...total {
            let phase: String
            let grab: GrabConstraint?
            if frame <= moveFrames {
                phase = "move"
                grab = GrabConstraint(vertex: grabVertex, target: grabStart + direction * (0.2 * Double(frame) / Double(moveFrames)))
            } else if frame <= releaseStart {
                phase = "hold"
                grab = GrabConstraint(vertex: grabVertex, target: grabStart + direction * 0.2)
            } else {
                phase = "release"
                grab = nil
            }
            kernel.setFill(0.5)
            kernel.setGrab(grab)
            let entry = kernel.state.positions
            if frame > 0 {
                for _ in 0..<2 {
                    let started = clock()
                    let step = try kernel.stepGlobalMaterialExperiment(
                        dt: h, substeps: 1, gravity: .zero, ground: nil, areaCoupling: .sharedCavity,
                        selfContact: .boundaryIntegratedBarrier, shapeEnergy: .compressionResistant
                    )
                    cpu += Double(clock() - started) / Double(CLOCKS_PER_SEC)
                    if step.failure != nil || !(step.stopReason == .completed || step.stopReason == .converged) { stops += 1 }
                }
            }
            let positions = kernel.state.positions, velocities = kernel.state.velocities
            let boundary = Array(positions.prefix(asset.raw.vertexCount)), boundaryVelocities = Array(velocities.prefix(asset.raw.vertexCount))
            let speed = sqrt(boundaryVelocities.reduce(0.0) { $0 + $1.lengthSquared } / Double(boundaryVelocities.count))
            let deformation = ProbeGeometry.rigidRemovedRMS(current: boundary, reference: asset.normal, masses: asset.masses)
            let force = grab.map { ProbeGeometry.distance(positions[grabVertex], $0.target) / $0.compliance }
            let displacement = zip(positions, entry).map { ($0 - $1).length }.max() ?? 0.0
            let crossings = ProbeGeometry.trueCrossings(positions, loops: asset.rings).count
            let inverted = ProbeGeometry.triangleMeasurement(current: positions, reference: asset.materialNormal, triangles: asset.materialTriangles).invertedCount
            rows.append(FrameRow(frame: frame, phase: phase, boundarySpeedRMS: speed, rigidRemovedDeformation: deformation, grabForce: force, maximumParticleDisplacement: displacement, crossings: crossings, inverted: inverted))
        }
        let peak = rows.compactMap(\.grabForce).max() ?? 0.0
        let maxDisplacement = rows.max { $0.maximumParticleDisplacement < $1.maximumParticleDisplacement }!
        let summary = Summary(
            formDragShare: share, tau: tau, viscousSpeed: share > 0.0 ? visc : 0.0, rotationalDampingRate: share > 0.0 ? rot : 0.0,
            frames: rows, stops: stops, holdEndDeformation: rows[releaseStart].rigidRemovedDeformation, holdEndGrabForce: rows[releaseStart].grabForce ?? .nan,
            holdEndSpeed: rows[releaseStart].boundarySpeedRMS, releaseEndDeformation: rows[total].rigidRemovedDeformation, releaseEndSpeed: rows[total].boundarySpeedRMS,
            peakGrabForce: peak, maximumFrameDisplacement: maxDisplacement.maximumParticleDisplacement, maximumFrameDisplacementFrame: maxDisplacement.frame, cpuSeconds: cpu
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(summary).write(to: URL(fileURLWithPath: output))
        print("NOTES-RELEASE share=\(share) tau=\(tau) visc=\(summary.viscousSpeed) rot=\(summary.rotationalDampingRate) stops=\(stops) crossings=\(rows.map(\.crossings).max()!) inverted=\(rows.map(\.inverted).max()!) f264: deformation=\(summary.holdEndDeformation) force=\(summary.holdEndGrabForce) speed=\(summary.holdEndSpeed) f384: deformation=\(summary.releaseEndDeformation) speed=\(summary.releaseEndSpeed) peakForce=\(peak) maxFrameDisplacement=\(maxDisplacement.maximumParticleDisplacement)@f\(maxDisplacement.frame) cpu=\(cpu)")
    }
}
