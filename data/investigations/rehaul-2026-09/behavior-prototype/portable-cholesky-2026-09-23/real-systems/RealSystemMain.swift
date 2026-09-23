import Foundation
import Accelerate

// Real-system A/B of the global sparse solve (decision 273): Accelerate (single-threaded) against PortableSparseCholesky.
//
// --mode systems: drives real World steps (single round/treble/notes/donut dropped on the ground, and the D2 two-round
//   head-on collision as one joint island), captures the GlobalEnergySystem assembled at the committed state with the
//   real inertial target (the system of the kernel path's first outer iteration) at fixed frames, and solves each with
//   both backends. One JSON line per captured system, appended as the run progresses.
// --mode steps: runs the same scenarios with the backend chosen by BALLOON_SPARSE_BACKEND and records per-frame CPU
//   time and the final positions, for the whole-step timing and the trajectory comparison between backends.

struct Scenario {
    let name: String
    var world: World
    let captureFrames: Set<Int>
    let frames: Int
    let gravity: Vec2
}

enum HarnessError: Error { case usage(String) }

func argument(_ name: String, _ arguments: [String]) -> String? {
    guard let index = arguments.firstIndex(of: name), index + 1 < arguments.count else { return nil }
    return arguments[index + 1]
}

func encodeLine<T: Encodable>(_ value: T) throws -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    var data = try encoder.encode(value)
    data.append(0x0A)
    return data
}

func nanoseconds() -> UInt64 { clock_gettime_nsec_np(CLOCK_UPTIME_RAW) }

let dt = 1.0 / 120.0
let substeps = 2
let tau = 0.04

/// 271/272 face-only construction (shared inflation reference, knot distance rows, normal material state) with the 270
/// mass and drag method. `totalMass` nil uses the round ratio of total inertial to latex mass (treble, donut have no audit).
func makeBody(_ asset: ProbeAsset, totalMass: Double, translation: Vec2, velocity: Vec2) throws -> Kernel {
    let original = try asset.makeSharedInflationReference()
    var reference = original
    reference.distanceConstraints = original.distanceConstraints.filter { $0.region == .knot }
    var state = asset.makeMaterialState(frame: .normal, translation: translation)
    let latexMass = asset.materialMasses.reduce(0.0, +)
    for vertex in state.inverseMasses.indices { state.inverseMasses[vertex] *= latexMass / totalMass }
    state.velocities = Array(repeating: velocity, count: state.positions.count)
    let normalArea = ProbeGeometry.netArea(asset.materialNormal, loops: asset.rings)
    let airDrag = 0.5 * 1.204317574558035 * 0.47 * normalArea
    return try Kernel(state: state, reference: reference, parameters: KernelParameters(dampingRate: 0.0, airDragCoefficient: airDrag, materialRelaxationTime: tau))
}

func massInput(_ path: String) throws -> Double {
    let input = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: path))) as! [String: Any]
    return (input["standard_inertial_mass_total_kg"] as! NSNumber).doubleValue
}

func makeScenarios(assets: String, prototype: String) throws -> [Scenario] {
    func load(_ name: String) throws -> ProbeAsset {
        try AssetAdapter.load(URL(fileURLWithPath: assets).appendingPathComponent("\(name).balloonmesh"))
    }
    let roundMass = try massInput(prototype + "/world-contact-2026-09-23/two-ball/round-normal-asset-values.json")
    let notesMass = try massInput(prototype + "/physics-1x-mass-drag-audit/notes-normal-asset-values.json")
    let round = try load("round")
    let ratio = roundMass / round.materialMasses.reduce(0.0, +)
    var scenarios: [Scenario] = []
    // Single ball dropped from 2 mm above the ground with a sideways velocity; landing within the first frames.
    for name in ["round", "treble", "notes", "donut"] {
        let asset = try load(name)
        let totalMass = name == "round" ? roundMass : (name == "notes" ? notesMass : ratio * asset.materialMasses.reduce(0.0, +))
        let body = try makeBody(asset, totalMass: totalMass, translation: .zero, velocity: Vec2(x: 0.3, y: 0.0))
        let bottom = body.state.positions.map(\.y).min()!
        let world = try World(bodies: [body], configuration: WorldConfiguration(ground: Ground(y: bottom - 0.002)))
        scenarios.append(Scenario(name: "\(name)-drop", world: world, captureFrames: [1, 4, 8, 16, 32, 48], frames: 48, gravity: Vec2(x: 0.0, y: -9.81)))
    }
    // D2(b): two round balls 20 mm apart, head-on at a relative 1 m/s, zero gravity, drag on; captured as one island.
    let outer = round.rings[0].indices
    let width = outer.map { round.materialNormal[$0].x }.max()! - outer.map { round.materialNormal[$0].x }.min()!
    let a = try makeBody(round, totalMass: roundMass, translation: .zero, velocity: Vec2(x: 0.5, y: 0.0))
    let b = try makeBody(round, totalMass: roundMass, translation: Vec2(x: width + 0.020, y: 0.0), velocity: Vec2(x: -0.5, y: 0.0))
    scenarios.append(Scenario(name: "two-round", world: try World(bodies: [a, b]), captureFrames: [1, 3, 4, 5, 6, 8, 10, 14, 20], frames: 20, gravity: .zero))
    return scenarios
}

struct SystemRecord: Codable {
    let scenario: String
    let frame: Int
    let bodies: Int
    let n: Int
    let nnzA: Int
    let nnzL: Int
    let accelerateFactorDoubles: Int
    let k0Rows: Int
    let lowRankRows: Int
    let maxLowRankRowEntries: Int
    let crossRows: Int
    let groundRows: Int
    let selfRows: Int
    let relativeSolutionDifference: Double
    let accelerateRelativeResidual: Double
    let portableRelativeResidual: Double
    let repetitions: Int
    let accelerateSymbolicMicroseconds: Double
    let portableSymbolicMicroseconds: Double
    let accelerateSolveMicroseconds: Double
    let portableSolveMicroseconds: Double
    let accelerateAnalysisMicroseconds: Double
    let portableAnalysisMicroseconds: Double
    let accelerateFactorMicroseconds: Double
    let portableFactorMicroseconds: Double
    let portableTriangularSolvesMicroseconds: Double
}

/// Median of repeated timings in microseconds.
func medianMicroseconds(_ repetitions: Int, _ body: () -> Void) -> Double {
    var samples: [Double] = []
    for _ in 0..<repetitions {
        let start = nanoseconds()
        body()
        samples.append(Double(nanoseconds() - start) / 1000.0)
    }
    samples.sort()
    return samples[samples.count / 2]
}

func captureSystem(_ scenario: Scenario, frame: Int, repetitions: Int) throws -> SystemRecord {
    let world = scenario.world
    let bodyIndices = Array(world.bodies.indices)
    let layout = world.makeLayout(bodyIndices: bodyIndices)
    let h = dt / Double(substeps)
    let starts = bodyIndices.map { world.bodies[$0].kernel.state.positions }
    let targets = bodyIndices.map { world.bodies[$0].kernel.globalInertialTarget(h: h, gravity: scenario.gravity) }
    let positions = world.islandPositions(layout: layout, bodyPositions: starts)
    let (system, counts) = world.assemble(layout: layout, positions: positions, substepStart: starts, inertialTarget: targets, h: h)

    func pattern(_ backend: SparseBackend) -> GlobalSparsePattern {
        Kernel.makeGlobalSparsePattern(rowDOFs: layout.rowDOFs, dofCount: layout.dofCount, includeDragCoupling: layout.includeDragCoupling, backend: backend)!
    }
    var accelerate = pattern(.accelerate)
    var portable = pattern(.portable)
    defer { if let symbolic = accelerate.symbolicFactorization { SparseCleanup(symbolic) } }
    guard let a = Kernel.solveSparsePositiveDefinite(system: system, pattern: &accelerate),
          let p = Kernel.solveSparsePositiveDefinite(system: system, pattern: &portable) else {
        throw HarnessError.usage("\(scenario.name) frame \(frame): a backend failed to solve")
    }
    let scale = a.solution.reduce(0.0) { $0 + $1 * $1 }.squareRoot()
    let difference = zip(a.solution, p.solution).reduce(0.0) { $0 + ($1.0 - $1.1) * ($1.0 - $1.1) }.squareRoot()

    let accelerateSymbolic = medianMicroseconds(repetitions) {
        let fresh = pattern(.accelerate)
        if let symbolic = fresh.symbolicFactorization { SparseCleanup(symbolic) }
    }
    let portableSymbolic = medianMicroseconds(repetitions) { _ = pattern(.portable) }
    let accelerateSolve = medianMicroseconds(repetitions) { _ = Kernel.solveSparsePositiveDefinite(system: system, pattern: &accelerate) }
    let portableSolve = medianMicroseconds(repetitions) { _ = Kernel.solveSparsePositiveDefinite(system: system, pattern: &portable) }

    // Breakdown on the same pattern and values: ordering and symbolic analysis alone (without the kernel's pattern
    // assembly), numeric factorization alone, and the portable dense plus sparse triangular solves.
    var values = Array(repeating: 0.0, count: portable.rowIndices.count)
    for dof in 0..<layout.dofCount { values[portable.diagonalSlots[dof]] += system.baseDiagonal[dof] }
    for index in portable.dragCouplingSlots.indices { values[portable.dragCouplingSlots[index]] += system.dragOffDiagonal[index] }
    for row in system.rows {
        let slots = portable.rowPairSlots[row.patternIndex]
        var pairIndex = 0
        for first in row.jacobian.indices {
            for second in 0...first {
                values[slots[pairIndex]] += row.inverseCompliance * row.jacobian[first].value * row.jacobian[second].value
                pairIndex += 1
            }
        }
    }
    let n = layout.dofCount
    var columnStarts = portable.columnStarts
    var rowIndices = portable.rowIndices
    let attributes = SparseAttributes_t(
        transpose: false, triangle: SparseLowerTriangle, kind: SparseSymmetric, _reserved: 0, _allocatedBySparse: false
    )
    let accelerateAnalysis = medianMicroseconds(repetitions) {
        columnStarts.withUnsafeMutableBufferPointer { c in
            rowIndices.withUnsafeMutableBufferPointer { r in
                let structure = SparseMatrixStructure(
                    rowCount: Int32(n), columnCount: Int32(n), columnStarts: c.baseAddress!, rowIndices: r.baseAddress!,
                    attributes: attributes, blockSize: 1
                )
                SparseCleanup(SparseFactor(SparseFactorizationCholesky, structure))
            }
        }
    }
    let portableAnalysis = medianMicroseconds(repetitions) {
        _ = try? PortableSparseCholesky(dimension: n, columnStarts: portable.columnStarts, rowIndices: portable.rowIndices)
    }
    let accelerateFactor = medianMicroseconds(repetitions) {
        columnStarts.withUnsafeMutableBufferPointer { c in
            rowIndices.withUnsafeMutableBufferPointer { r in
                values.withUnsafeMutableBufferPointer { v in
                    let structure = SparseMatrixStructure(
                        rowCount: Int32(n), columnCount: Int32(n), columnStarts: c.baseAddress!, rowIndices: r.baseAddress!,
                        attributes: attributes, blockSize: 1
                    )
                    SparseCleanup(SparseFactor(accelerate.symbolicFactorization!, SparseMatrix_Double(structure: structure, data: v.baseAddress!)))
                }
            }
        }
    }
    var factor = portable.portableFactorization!
    let factorTime = medianMicroseconds(repetitions) { _ = factor.factorize(values: values) }
    let sparse = system.lowRankRows.map { row in (indices: row.jacobian.map(\.dof), values: row.jacobian.map(\.value)) }
    let solveTime = medianMicroseconds(repetitions) {
        _ = factor.solve(system.baseGradient)
        _ = factor.solve(sparseRightHandSides: sparse)
    }
    return SystemRecord(
        scenario: scenario.name, frame: frame, bodies: bodyIndices.count, n: layout.dofCount, nnzA: portable.rowIndices.count,
        nnzL: factor.factorNonzeroCount,
        accelerateFactorDoubles: accelerate.symbolicFactorization.map { $0.factorSize_Double / 8 } ?? 0,
        k0Rows: system.rows.count, lowRankRows: system.lowRankRows.count,
        maxLowRankRowEntries: system.lowRankRows.map(\.jacobian.count).max() ?? 0,
        crossRows: counts.crossRows, groundRows: counts.groundRows, selfRows: counts.selfRows,
        relativeSolutionDifference: scale > 0.0 ? difference / scale : difference,
        accelerateRelativeResidual: a.relativeResidual, portableRelativeResidual: p.relativeResidual,
        repetitions: repetitions,
        accelerateSymbolicMicroseconds: accelerateSymbolic, portableSymbolicMicroseconds: portableSymbolic,
        accelerateSolveMicroseconds: accelerateSolve, portableSolveMicroseconds: portableSolve,
        accelerateAnalysisMicroseconds: accelerateAnalysis, portableAnalysisMicroseconds: portableAnalysis,
        accelerateFactorMicroseconds: accelerateFactor,
        portableFactorMicroseconds: factorTime, portableTriangularSolvesMicroseconds: solveTime
    )
}

struct StepRecord: Codable {
    let scenario: String
    let backend: String
    let frames: Int
    let stopReasons: [String]
    let outerIterations: Int
    let maxRelativeLinearResidual: Double
    let totalCPUSeconds: Double
    let totalWallSeconds: Double
    let frameCPUSeconds: [Double]
    let finalPositions: [[[Double]]]
}

// bench/BenchMain.swift reuses the scenarios above and is compiled with -D PORTABLE_CHOLESKY_BENCH.
#if !PORTABLE_CHOLESKY_BENCH
@main
enum RealSystemMain {
    static func main() throws {
        setvbuf(stdout, nil, _IOLBF, 0)
        // The Accelerate side of every comparison is single-threaded (its threaded factorization is not reproducible).
        setenv("VECLIB_MAXIMUM_THREADS", "1", 1)
        let arguments = CommandLine.arguments
        guard let mode = argument("--mode", arguments), let assets = argument("--assets", arguments),
              let prototype = argument("--prototype", arguments), let output = argument("--output", arguments) else {
            throw HarnessError.usage("--mode systems|steps --assets <Resources/meshes> --prototype <behavior-prototype> --output <ndjson> [--repetitions N]")
        }
        let repetitions = Int(argument("--repetitions", arguments) ?? "15")!
        FileManager.default.createFile(atPath: output, contents: nil)
        let handle = try FileHandle(forWritingTo: URL(fileURLWithPath: output))
        defer { try? handle.close() }
        var scenarios = try makeScenarios(assets: assets, prototype: prototype)
        for index in scenarios.indices {
            var frameCPU: [Double] = []
            var reasons: [String] = []
            var outer = 0
            var maxResidual = 0.0
            let wallStart = nanoseconds()
            for frame in 1...scenarios[index].frames {
                if mode == "systems" && scenarios[index].captureFrames.contains(frame) {
                    let record = try captureSystem(scenarios[index], frame: frame, repetitions: repetitions)
                    try handle.write(contentsOf: encodeLine(record))
                    print("\(record.scenario) f\(frame) n=\(record.n) nnzA=\(record.nnzA) nnzL=\(record.nnzL) lowRank=\(record.lowRankRows) diff=\(String(format: "%.2e", record.relativeSolutionDifference)) res=\(String(format: "%.1e/%.1e", record.accelerateRelativeResidual, record.portableRelativeResidual)) solve=\(String(format: "%.0f/%.0f", record.accelerateSolveMicroseconds, record.portableSolveMicroseconds))us factor=\(String(format: "%.0f/%.0f", record.accelerateFactorMicroseconds, record.portableFactorMicroseconds))us analysis=\(String(format: "%.0f/%.0f", record.accelerateAnalysisMicroseconds, record.portableAnalysisMicroseconds))us pattern+analysis=\(String(format: "%.0f/%.0f", record.accelerateSymbolicMicroseconds, record.portableSymbolicMicroseconds))us")
                }
                let started = clock()
                let result = scenarios[index].world.step(dt: dt, substeps: substeps, gravity: scenarios[index].gravity)
                frameCPU.append(Double(clock() - started) / Double(CLOCKS_PER_SEC))
                reasons.append(result.stopReason.rawValue)
                outer += result.segments.map(\.outer.count).reduce(0, +)
                maxResidual = max(maxResidual, result.segments.flatMap(\.outer).map(\.relativeLinearResidual).max() ?? 0.0)
                if result.failure != nil { break }
            }
            let wall = Double(nanoseconds() - wallStart) / 1e9
            if mode == "steps" {
                let record = StepRecord(
                    scenario: scenarios[index].name, backend: SparseBackend.selected.rawValue, frames: frameCPU.count,
                    stopReasons: reasons, outerIterations: outer, maxRelativeLinearResidual: maxResidual,
                    totalCPUSeconds: frameCPU.reduce(0.0, +), totalWallSeconds: wall, frameCPUSeconds: frameCPU,
                    finalPositions: scenarios[index].world.bodies.map { $0.kernel.state.positions.map { [$0.x, $0.y] } }
                )
                try handle.write(contentsOf: encodeLine(record))
                print("\(record.scenario) backend=\(record.backend) frames=\(record.frames) outer=\(outer) cpu=\(String(format: "%.4f", record.totalCPUSeconds))s wall=\(String(format: "%.4f", wall))s stops=\(Set(reasons).sorted())")
            }
        }
    }
}
#endif
