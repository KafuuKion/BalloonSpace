import Foundation

// SSF-Q67 batch, numerical check at the limit (Q68): P3-D1 bodies (the phase3-p3d1-gas-2026-09-24 GasDynamicsMain
// construction: 271 face-only reference, knot rows only, the 1.x standard inertial mass on the latex triangle shares,
// air drag 0.5 rho 0.47 A_normal, tau 0.04, gravity 0, 1.x default gas settings) on an SSF-Q67 asset, frames of 1/120 s
// with 2 substeps.
// Modes:
//   tomax:   normal state at n_std (tied), toMax before frame 0 (the 1.x default 0.5 s transition), then the limit at rest
//            until the end (default 420 frames = 3.5 s); the over-inflation recovery is off (slider 0) so that the body
//            stays at n_max.
//   tomax10: the same with a 10 s transition (majorChangeTransitionDuration 10), default 1560 frames.
//   cycle:   deflated state (fill 0, nozzle open), toStandard before frame 0, toMax before frame 180, toEmpty before frame
//            360, 541 frames (the P3-D1 cycle protocol).
// One NDJSON record per frame; the last stdout line is the summary. The Newton census of the segments is written by the
// newton-budget nb arm when NB_CENSUS is set (build.sh).
// Usage: limit --shape s --assets dir --mass-dir dir --mode m --output out.ndjson [--frames n] [--task id] [--commit c]

struct FrameRecord: Codable {
    let frame: Int
    let time: Double
    let stopReason: String
    let splits: Int
    let pieces: Int
    let moles: Double
    let fill: Double
    let branch: String
    let pressureDeltaPa: Double
    let limitRatio: Double
    let crossings: Int
    let inverted: Int
    let minTriangleRatio: Double
    let maxSpeed: Double
    let residualJ: Double
    let gasInputWorkJ: Double
    let storedJ: Double
    let dissipationJ: Double
    let cpuSeconds: Double
}

func argument(_ name: String) -> String? {
    let a = CommandLine.arguments
    guard let i = a.firstIndex(of: name), i + 1 < a.count else { return nil }
    return a[i + 1]
}

func number(_ json: [String: Any], _ key: String) -> Double { (json[key] as! NSNumber).doubleValue }

@main
struct LimitMain {
    static func main() throws {
        let shape = argument("--shape") ?? "round"
        let mode = argument("--mode") ?? "tomax"
        let assets = argument("--assets")!
        let massDirectory = argument("--mass-dir")!
        let output = argument("--output")!
        let json = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: "\(massDirectory)/\(shape)-standard-mass.json"))) as! [String: Any]
        let inertial = number(json, "inertial_mass_kg")
        let airDrag = 0.5 * number(json, "default_air_density_kg_m3") * 0.47 * number(json, "normal_net_area_m2")
        let url = URL(fileURLWithPath: assets).appendingPathComponent("\(shape).balloonmesh")
        let asset = try AssetAdapter.load(url)
        let registration = try WorldGasRegistration.load(url: url)
        let original = try asset.makeSharedInflationReference()
        var reference = original
        reference.distanceConstraints = original.distanceConstraints.filter { $0.region == .knot }
        let isCycle = mode == "cycle"
        let frame: AssetFrame = isCycle ? .deflated : .normal
        var particles = asset.makeMaterialState(frame: frame)
        particles.previousPositions = particles.positions
        let latexMass = asset.materialMasses.reduce(0.0, +)
        for v in particles.inverseMasses.indices { particles.inverseMasses[v] *= latexMass / inertial }
        var kernel = try Kernel(state: particles, reference: reference, parameters: KernelParameters(dampingRate: 0.0, airDragCoefficient: airDrag, materialRelaxationTime: 0.04))
        kernel.setFill(isCycle ? 0.0 : 0.5)
        kernel.updateActiveInflationReference()
        let triangles = asset.materialTriangles
        let rest = asset.materialNormal
        var world = try World(bodies: [kernel], weightRatios: [number(json, "weight_to_inertia_ratio")])
        if !isCycle {
            // hold the limit: the over-inflation recovery (1.x default slider) is off, so n stays at N(1) after the ramp
            var s = WorldGasSettings()
            s.overInflationRecoverySlider = 0.0
            if mode == "tomax10" { s.majorChangeTransitionDuration = 10.0 }
            world.setGasSettings(s)
        }
        world.registerGas(body: 0, registration: registration, tied: !isCycle)
        let count = Int(argument("--frames") ?? "") ?? (isCycle ? 541 : (mode == "tomax10" ? 1560 : 420))
        let commands: [Int: WorldGasTarget] = isCycle ? [0: .standard, 180: .maximum, 360: .empty] : [0: .maximum]
        FileManager.default.createFile(atPath: output, contents: nil)
        let handle = try FileHandle(forWritingTo: URL(fileURLWithPath: output))
        defer { try? handle.close() }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.nonConformingFloatEncodingStrategy = .convertToString(positiveInfinity: "inf", negativeInfinity: "-inf", nan: "nan")
        func kinetic() -> Double {
            let s = world.bodies[0].kernel.state
            return zip(s.velocities, s.inverseMasses).reduce(0.0) { $0 + ($1.1 > 0 ? 0.5 * $1.0.lengthSquared / $1.1 : 0.0) }
        }
        let kinetic0 = kinetic()
        let stored0 = world.storedEnergy(positions: [world.bodies[0].kernel.state.positions])
        var dissipation = 0.0, input = 0.0
        var status = "completed"
        var failures = 0, splitFrames = 0, maxSplits = 0, maxCrossings = 0, maxInverted = 0
        var minRatio = Double.infinity, maxFill = 0.0, maxDP = 0.0, maxCPU = 0.0, cpuTotal = 0.0
        var firstLimitFrame: Int? = nil
        var ledgerNaN = 0
        var last: FrameRecord? = nil
        for k in 0..<count {
            var gasWork = 0.0
            if let c = commands[k] { world.gasRamp(body: 0, to: c) }
            let started = clock()
            let result = world.step(dt: 1.0 / 120.0, substeps: 2, gravity: .zero)
            let cpu = Double(clock() - started) / Double(CLOCKS_PER_SEC)
            for s in result.segments {
                let gas = s.gas!
                dissipation += s.dragDissipation + s.materialDissipation + s.handDissipation + gas.massAccretionLoss
                // World.gasInputWork is 0 * (0 / 0) = nan on a piece whose input is nonzero but below the ulp of n (n1 == n0,
                // the last piece of a ramp); such pieces are counted and booked as 0 (ledger diagnostics only)
                let w = s.gasInputWork.isFinite ? s.gasInputWork : 0.0
                if !s.gasInputWork.isFinite { ledgerNaN += 1 }
                input += w + s.handWork + gas.massOutflowKinetic
                gasWork += w
            }
            let state = world.bodies[0].kernel.state
            let crossings = ProbeGeometry.trueCrossings(state.positions, loops: asset.rings).count
            let tm = ProbeGeometry.triangleMeasurement(current: state.positions, reference: rest, triangles: triangles)
            var ratio = Double.infinity
            for t in triangles {
                let a = Geometry.signedArea(positions: state.positions, indices: t), b = Geometry.signedArea(positions: rest, indices: t)
                ratio = min(ratio, a / b)
            }
            let speed = state.velocities.reduce(0.0) { max($0, $1.length) }
            let stored = world.storedEnergy(positions: [state.positions])
            let residual = kinetic() - kinetic0 + stored - stored0 + dissipation - input
            guard let reading = result.segments.last?.gas?.readings.first else {
                status = "stopped:\(result.stopReason.rawValue) at \(k)"
                failures += 1
                break
            }
            let rec = FrameRecord(frame: k, time: world.time, stopReason: result.stopReason.rawValue, splits: result.splits, pieces: result.segments.count,
                                  moles: reading.moles, fill: reading.fill, branch: reading.branch.rawValue, pressureDeltaPa: reading.pressureDelta,
                                  limitRatio: reading.limitRatio, crossings: crossings, inverted: tm.invertedCount, minTriangleRatio: ratio, maxSpeed: speed,
                                  residualJ: residual, gasInputWorkJ: gasWork, storedJ: stored, dissipationJ: dissipation, cpuSeconds: cpu)
            var data = try encoder.encode(rec)
            data.append(0x0A)
            handle.write(data)
            last = rec
            if result.splits > 0 { splitFrames += 1 }
            maxSplits = max(maxSplits, result.splits)
            maxCrossings = max(maxCrossings, crossings)
            maxInverted = max(maxInverted, tm.invertedCount)
            minRatio = min(minRatio, ratio)
            maxFill = max(maxFill, reading.fill)
            maxDP = max(maxDP, reading.pressureDelta)
            maxCPU = max(maxCPU, cpu)
            cpuTotal += cpu
            if firstLimitFrame == nil && reading.fill >= 1.0 - 1e-9 { firstLimitFrame = k }
            if !result.stopReason.isSuccess {
                failures += 1
                status = "stopped:\(result.stopReason.rawValue) at \(k)"
                break
            }
        }
        let summary: [String: String] = [
            "shape": shape, "mode": mode, "status": status, "frames": "\(last.map { $0.frame + 1 } ?? 0)", "failures": "\(failures)",
            "splitFrames": "\(splitFrames)", "maxSplits": "\(maxSplits)", "maxCrossings": "\(maxCrossings)", "maxInverted": "\(maxInverted)",
            "minTriangleRatio": String(format: "%.4f", minRatio), "maxFill": String(format: "%.6f", maxFill), "firstLimitFrame": "\(firstLimitFrame.map(String.init) ?? "none")",
            "maxPressureDeltaKPa": String(format: "%.2f", maxDP / 1e3), "finalLimitRatio": String(format: "%.5f", last?.limitRatio ?? .nan),
            "finalMaxSpeed": String(format: "%.3e", last?.maxSpeed ?? .nan), "finalResidualJ": String(format: "%.3e", last?.residualJ ?? .nan),
            "ledgerNaNPieces": "\(ledgerNaN)", "maxCPUFrame": String(format: "%.4f", maxCPU), "cpuTotal": String(format: "%.2f", cpuTotal)]
        let s = try JSONSerialization.data(withJSONObject: summary, options: [.sortedKeys])
        print(String(data: s, encoding: .utf8)!)
    }
}
