import Foundation

// Phase 3 batch P3-D1 gas dynamics. Asset bodies as in the phase-2 and P3-B runners: 271 face-only construction, knot
// distance rows only, the normal-state 1.x inertial mass spread over the latex triangle-area shares, air drag
// 0.5 rho 0.47 A_normal, tau 0.04, gravity 0; the body is registered as a P3-D1 gas body (WorldGas.swift) with the 1.x
// default gas settings (0.5 s transitions, over-inflation recovery at its default slider, leaks off). Friction is not in
// this batch (mu = 0).
// Modes:
//   cycle: round from the deflated keyframe (fill 0, n = N(0), nozzle open, untie not armed), frames of 1/120 s with 2
//          substeps; commands before frame 0 toStandard, before frame 180 toMax, before frame 360 toEmpty, 541 frames
//          (the protocol of oracle/cycle-1x.ndjson; record k is the state after frame k). One record per frame.
//   grab:  round normal, grabbed at the top outer vertex (P3-B HandAnchor.grab), cursor +x at 0.3 m/s commanded at every
//          piece end (h = 1/240 s, one piece per step) for 1.5 s; toMax at t = 0.2 s, toStandard at t = 0.9 s. One record
//          per piece.
//   move:  as grab with the move anchor (mass-weighted centroid) pressed at the top outer vertex.
//   cycle8, cycle32: the cycle with 8 and 32 substeps per frame (the ledger residual against the substeps).
//   coast: round normal, every particle at 0.3 m/s along +x, no hand and no air drag (the only forces are internal),
//          h = 1/240 s one piece per step for 1.5 s; toMax at t = 0.1 s, toStandard at t = 0.8 s. Growing mass conserves
//          the momentum (centroid velocity p0/M), shrinking mass keeps the centroid velocity. One record per piece.
// Every record carries the gas readings, the mass update rows, the ledger rows and the running energy residual
// Delta KE + Delta Pi + drag + material + hand dissipation + accretion loss - gas input work - hand work - outflow kinetic.

let g = 9.80665

struct GasRecord: Codable {
    let kind: String
    let index: Int
    let time: Double
    let command: String?
    let stopReason: String
    let splits: Int
    let pieces: Int
    let moles: Double
    let fill: Double
    let kernelFill: Double
    let branch: String
    let pressurePa: Double
    let pressureDeltaPa: Double
    let occupancy: Double
    let standardRatio: Double
    let limitRatio: Double
    let tied: Bool
    let events: [String]
    let inertialMassKg: Double
    let weightRatio: Double
    let netArea: Double
    let areaGoal: Double
    let gasInputWorkJ: Double
    let massAccretionLossJ: Double
    let massOutflowKineticJ: Double
    let dragJ: Double
    let materialJ: Double
    let handWorkJ: Double
    let handDissipationJ: Double
    let kineticJ: Double
    let storedJ: Double
    let residualJ: Double
    let bookedScaleJ: Double
    let momentum: [Double]
    let centroid: [Double]
    let centroidVelocity: [Double]
    let cursor: [Double]?
    let handSpring: [Double]?
    let handDamping: [Double]?
    let followError: Double?
    let crossings: Int
    let inverted: Int
    let cpuSeconds: Double
}

struct Header: Codable {
    let kind: String
    let mode: String
    let shape: String
    let dt: Double
    let substeps: Int
    let standardMoles: Double
    let limitMoles: Double
    let limitMoles1x: Double
    let initialMoles: Double
    let initialInertialMassKg: Double
    let sourceCommit: String
    let taskID: String
    let startedAt: String
}

func argument(_ name: String) -> String? {
    let arguments = CommandLine.arguments
    guard let index = arguments.firstIndex(of: name), index + 1 < arguments.count else { return nil }
    return arguments[index + 1]
}

func number(_ json: [String: Any], _ key: String) -> Double { (json[key] as! NSNumber).doubleValue }

@main
struct GasDynamicsMain {
    static func main() throws {
        let mode = argument("--mode") ?? "cycle"
        let assets = argument("--assets")!
        let massDirectory = argument("--mass-dir")!
        let output = argument("--output")!
        let commit = argument("--commit") ?? "working-tree"
        let task = argument("--task") ?? "P3-D1-GSD"
        let shape = "round"
        let json = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: "\(massDirectory)/\(shape)-standard-mass.json"))) as! [String: Any]
        let inertial = number(json, "inertial_mass_kg")
        let isCoast = mode == "coast"
        let airDrag = isCoast ? 0.0 : 0.5 * number(json, "default_air_density_kg_m3") * 0.47 * number(json, "normal_net_area_m2")
        let url = URL(fileURLWithPath: assets).appendingPathComponent("\(shape).balloonmesh")
        let asset = try AssetAdapter.load(url)
        let registration = try WorldGasRegistration.load(url: url)
        let original = try asset.makeSharedInflationReference()
        var reference = original
        reference.distanceConstraints = original.distanceConstraints.filter { $0.region == .knot }
        let isCycle = mode.hasPrefix("cycle")
        let frame: AssetFrame = isCycle ? .deflated : .normal
        var particles = asset.makeMaterialState(frame: frame)
        particles.previousPositions = particles.positions
        if isCoast { particles.velocities = particles.velocities.map { _ in Vec2(x: 0.3, y: 0.0) } }
        let latexMass = asset.materialMasses.reduce(0.0, +)
        for vertex in particles.inverseMasses.indices { particles.inverseMasses[vertex] *= latexMass / inertial }
        var kernel = try Kernel(state: particles, reference: reference, parameters: KernelParameters(dampingRate: 0.0, airDragCoefficient: airDrag, materialRelaxationTime: 0.04))
        kernel.setFill(frame == .deflated ? 0.0 : 0.5)
        // The Kernel builds its inflation reference at fill 0.5; refresh it for the start fill so the stored energy of the
        // start state (the ledger's Pi_0) is the one of the deflated reference (P3-0 README, limitations).
        kernel.updateActiveInflationReference()
        let triangles = asset.materialTriangles
        let reference0 = asset.materialPositions(for: frame)
        var world = try World(bodies: [kernel], weightRatios: [number(json, "weight_to_inertia_ratio")])
        world.registerGas(body: 0, registration: registration, tied: !isCycle)

        let (dt, substeps) = isCycle ? (1.0 / 120.0, mode == "cycle8" ? 8 : (mode == "cycle32" ? 32 : 2)) : (1.0 / 240.0, 1)
        let count = isCycle ? 541 : 360
        let top = asset.rings[0].indices.max { reference0[$0].y < reference0[$1].y }!
        let cursor0 = reference0[top]
        let handKind: HandKind = mode == "move" ? .move : .grab
        var moveOffset = Vec2.zero
        if !isCycle && !isCoast {
            let anchor = mode == "move" ? HandAnchor.move(kernel: world.bodies[0].kernel, gravity: g) : HandAnchor.grab(kernel: world.bodies[0].kernel, point: cursor0, gravity: g)
            moveOffset = anchor.target - cursor0
            world.beginHand(handKind, anchor, body: 0)
        }
        let commands: [Int: (String, WorldGasTarget)] = isCycle
            ? [0: ("toStandard", .standard), 180: ("toMax", .maximum), 360: ("toEmpty", .empty)]
            : (isCoast ? [24: ("toMax", .maximum), 192: ("toStandard", .standard)] : [48: ("toMax", .maximum), 216: ("toStandard", .standard)])

        FileManager.default.createFile(atPath: output, contents: nil)
        let handle = try FileHandle(forWritingTo: URL(fileURLWithPath: output))
        defer { try? handle.close() }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        func write<T: Encodable>(_ value: T) throws {
            var data = try encoder.encode(value)
            data.append(0x0A)
            handle.write(data)
        }
        let cell0 = world.gas.cell(0)!
        try write(Header(kind: "header", mode: mode, shape: shape, dt: dt, substeps: substeps, standardMoles: cell0.standardMoles,
                         limitMoles: cell0.limitMoles, limitMoles1x: registration.limitMoles1x, initialMoles: cell0.moles,
                         initialInertialMassKg: HandAnchor.inertialMass(world.bodies[0].kernel), sourceCommit: commit, taskID: task,
                         startedAt: ISO8601DateFormatter().string(from: Date())))
        func kinetic() -> Double {
            let s = world.bodies[0].kernel.state
            return zip(s.velocities, s.inverseMasses).reduce(0.0) { $0 + ($1.1 > 0 ? 0.5 * $1.0.lengthSquared / $1.1 : 0.0) }
        }
        let kinetic0 = kinetic()
        let stored0 = world.storedEnergy(positions: [world.bodies[0].kernel.state.positions])
        var dissipation = 0.0, input = 0.0, scale = 0.0
        var status = "completed"
        var eventsSeen = 0
        for k in 0..<count {
            let command = commands[k]
            if let command { world.gasRamp(body: 0, to: command.1) }
            var cursor: Vec2? = nil
            if !isCycle && !isCoast {
                let t = Double(k + 1) * dt
                let c = cursor0 + Vec2(x: 0.3 * t, y: 0.0)
                world.moveHand(handKind, to: c + moveOffset, body: 0)
                cursor = c
            }
            let started = clock()
            let result = world.step(dt: dt, substeps: substeps, gravity: .zero)
            let cpu = Double(clock() - started) / Double(CLOCKS_PER_SEC)
            var gasWork = 0.0, accretion = 0.0, outflow = 0.0, drag = 0.0, material = 0.0, handWork = 0.0, handDissipation = 0.0
            // Command events (auto tie, tie, open) and piece events (auto untie) since the last record.
            let events = world.gas.events[eventsSeen...].map(\.kind.rawValue)
            eventsSeen = world.gas.events.count
            for s in result.segments {
                let gas = s.gas!
                gasWork += s.gasInputWork
                accretion += gas.massAccretionLoss
                outflow += gas.massOutflowKinetic
                drag += s.dragDissipation
                material += s.materialDissipation
                handWork += s.handWork
                handDissipation += s.handDissipation
            }
            dissipation += drag + material + handDissipation + accretion
            input += gasWork + handWork + outflow
            scale += abs(gasWork) + abs(handWork) + abs(outflow) + drag + abs(material) + handDissipation + accretion
            let state = world.bodies[0].kernel.state
            let stored = world.storedEnergy(positions: [state.positions])
            let ke = kinetic()
            guard let last = result.segments.last, let reading = last.gas?.readings.first else {
                status = "stopped:\(result.stopReason.rawValue) at \(k)"
                print("STOP \(status)")
                break
            }
            let masses = state.inverseMasses.map { $0 > 0 ? 1.0 / $0 : 0.0 }
            let total = masses.reduce(0.0, +)
            let centroid = zip(state.positions, masses).reduce(Vec2.zero) { $0 + $1.0 * $1.1 } / total
            let momentum = zip(state.velocities, masses).reduce(Vec2.zero) { $0 + $1.0 * $1.1 }
            let hand = last.handReadings.first
            let crossings = ProbeGeometry.trueCrossings(state.positions, loops: asset.rings).count
            let inverted = ProbeGeometry.triangleMeasurement(current: state.positions, reference: reference0, triangles: triangles).invertedCount
            try write(GasRecord(
                kind: isCycle ? "frame" : "piece", index: k, time: world.time, command: command?.0, stopReason: result.stopReason.rawValue,
                splits: result.splits, pieces: result.segments.count, moles: reading.moles, fill: reading.fill, kernelFill: world.bodies[0].kernel.fill,
                branch: reading.branch.rawValue, pressurePa: reading.pressure, pressureDeltaPa: reading.pressureDelta, occupancy: reading.occupancy,
                standardRatio: reading.standardRatio, limitRatio: reading.limitRatio, tied: reading.tied, events: events,
                inertialMassKg: reading.inertialMass, weightRatio: reading.weightRatio,
                netArea: Geometry.netArea(positions: state.positions, rings: world.bodies[0].kernel.reference.rings), areaGoal: world.bodies[0].kernel.areaGoal,
                gasInputWorkJ: gasWork, massAccretionLossJ: accretion, massOutflowKineticJ: outflow, dragJ: drag, materialJ: material,
                handWorkJ: handWork, handDissipationJ: handDissipation, kineticJ: ke, storedJ: stored,
                residualJ: ke - kinetic0 + stored - stored0 + dissipation - input, bookedScaleJ: scale,
                momentum: [momentum.x, momentum.y], centroid: [centroid.x, centroid.y], centroidVelocity: [momentum.x / total, momentum.y / total],
                cursor: cursor.map { [$0.x, $0.y] }, handSpring: hand.map { [$0.spring.x, $0.spring.y] }, handDamping: hand.map { [$0.damping.x, $0.damping.y] },
                followError: hand.map { ($0.anchor - $0.target).length }, crossings: crossings, inverted: inverted, cpuSeconds: cpu
            ))
            if k % 60 == 0 {
                print("k=\(k) t=\(String(format: "%.3f", world.time)) n=\(String(format: "%.5f", reading.moles)) fill=\(String(format: "%.4f", reading.fill)) dP=\(String(format: "%.1f", reading.pressureDelta)) M=\(String(format: "%.5f", reading.inertialMass)) cross=\(crossings) inv=\(inverted) residual=\(String(format: "%.3e", ke - kinetic0 + stored - stored0 + dissipation - input)) cpu=\(String(format: "%.3f", cpu))")
            }
            if !result.stopReason.isSuccess {
                status = "stopped:\(result.stopReason.rawValue) at \(k)"
                break
            }
        }
        print("DONE mode=\(mode) status=\(status) events=\(world.gas.events.map { "\($0.kind.rawValue)@\(String(format: "%.4f", $0.time))" })")
    }
}
