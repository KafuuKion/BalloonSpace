import Foundation
import Accelerate

// Decision 273 phase timing of the global sparse solve on the real systems of ../real-systems (same scenarios and capture
// frames, reused from RealSystemMain.swift compiled with -D PORTABLE_CHOLESKY_BENCH). One process times one backend;
// the Accelerate thread count is whatever the environment gives the process (run-bench.sh sets or unsets
// VECLIB_MAXIMUM_THREADS). Every sample is one wall-clock (CLOCK_UPTIME_RAW) measurement of one call; the process CPU
// time over all samples of a phase is recorded too, so CPU/wall above 1 shows that Accelerate used more than one thread.
//
// Phases per system:
//   symbolic      ordering and symbolic factorization from the finished lower-triangle CSC
//   numeric       numeric factorization (Accelerate: SparseFactor from the symbolic factor plus SparseCleanup, as Kernel)
//   denseSolve    one dense right-hand side (the base gradient)
//   lowRankSolve  all low-rank rows as the Kernel solves them (Accelerate: dense vectors; portable: sparse), per row
//   kernelSolve   Kernel.solveSparsePositiveDefinite: value accumulation, factorization, all right-hand sides, Schur
//   patternBuild  Kernel.makeGlobalSparsePattern: the kernel's Set/Dictionary pattern and slot assembly plus symbolic

struct BenchRecord: Codable {
    let label: String
    let backend: String
    let scenario: String
    let frame: Int
    let n: Int
    let nnzA: Int
    let lowRankRows: Int
    let samplesMicroseconds: [String: [Double]]
    let cpuOverWall: [String: Double]
}

func processCPUSeconds() -> Double { Double(clock()) / Double(CLOCKS_PER_SEC) }

/// `repetitions` timed calls after `warmup` untimed ones; returns the per-call wall samples and CPU/wall over them.
func sample(_ repetitions: Int, warmup: Int = 3, _ body: () -> Void) -> ([Double], Double) {
    for _ in 0..<warmup { body() }
    var samples: [Double] = []
    let cpuStart = processCPUSeconds()
    var wall = 0.0
    for _ in 0..<repetitions {
        let start = nanoseconds()
        body()
        let elapsed = Double(nanoseconds() - start) / 1000.0
        samples.append(elapsed)
        wall += elapsed
    }
    let cpu = (processCPUSeconds() - cpuStart) * 1e6
    return (samples, wall > 0 ? cpu / wall : 0.0)
}

func benchSystem(_ scenario: Scenario, frame: Int, label: String, backend: SparseBackend, repetitions: Int) throws -> BenchRecord {
    let world = scenario.world
    let bodyIndices = Array(world.bodies.indices)
    let layout = world.makeLayout(bodyIndices: bodyIndices)
    let h = dt / Double(substeps)
    let starts = bodyIndices.map { world.bodies[$0].kernel.state.positions }
    let targets = bodyIndices.map { world.bodies[$0].kernel.globalInertialTarget(h: h, gravity: scenario.gravity) }
    let positions = world.islandPositions(layout: layout, bodyPositions: starts)
    let (system, _) = world.assemble(layout: layout, positions: positions, substepStart: starts, inertialTarget: targets, h: h)
    func makePattern() -> GlobalSparsePattern {
        Kernel.makeGlobalSparsePattern(rowDOFs: layout.rowDOFs, dofCount: layout.dofCount, includeDragCoupling: layout.includeDragCoupling, backend: backend)!
    }
    var pattern = makePattern()
    defer { if let symbolic = pattern.symbolicFactorization { SparseCleanup(symbolic) } }
    let n = layout.dofCount
    var values = Array(repeating: 0.0, count: pattern.rowIndices.count)
    for dof in 0..<n { values[pattern.diagonalSlots[dof]] += system.baseDiagonal[dof] }
    for index in pattern.dragCouplingSlots.indices { values[pattern.dragCouplingSlots[index]] += system.dragOffDiagonal[index] }
    for row in system.rows {
        let slots = pattern.rowPairSlots[row.patternIndex]
        var pairIndex = 0
        for first in row.jacobian.indices {
            for second in 0...first {
                values[slots[pairIndex]] += row.inverseCompliance * row.jacobian[first].value * row.jacobian[second].value
                pairIndex += 1
            }
        }
    }
    let lowRank = system.lowRankRows.count
    var samples: [String: [Double]] = [:]
    var ratios: [String: Double] = [:]
    func record(_ name: String, _ result: ([Double], Double), perCall divisor: Int = 1) {
        samples[name] = result.0.map { $0 / Double(divisor) }
        ratios[name] = result.1
    }
    record("patternBuild", sample(repetitions) {
        let fresh = makePattern()
        if let symbolic = fresh.symbolicFactorization { SparseCleanup(symbolic) }
    })
    record("kernelSolve", sample(repetitions) { _ = Kernel.solveSparsePositiveDefinite(system: system, pattern: &pattern) })

    switch backend {
    case .accelerate:
        var columnStarts = pattern.columnStarts
        var rowIndices = pattern.rowIndices
        let attributes = SparseAttributes_t(transpose: false, triangle: SparseLowerTriangle, kind: SparseSymmetric, _reserved: 0, _allocatedBySparse: false)
        let symbolic = pattern.symbolicFactorization!
        var base = system.baseGradient
        var lowRankVectors = system.lowRankRows.map { row in
            var vector = Array(repeating: 0.0, count: n)
            for entry in row.jacobian { vector[entry.dof] = entry.value }
            return vector
        }
        var output = Array(repeating: 0.0, count: n)
        columnStarts.withUnsafeMutableBufferPointer { c in
            rowIndices.withUnsafeMutableBufferPointer { r in
                values.withUnsafeMutableBufferPointer { v in
                    let structure = SparseMatrixStructure(rowCount: Int32(n), columnCount: Int32(n), columnStarts: c.baseAddress!,
                                                          rowIndices: r.baseAddress!, attributes: attributes, blockSize: 1)
                    record("symbolic", sample(repetitions) { SparseCleanup(SparseFactor(SparseFactorizationCholesky, structure)) })
                    let matrix = SparseMatrix_Double(structure: structure, data: v.baseAddress!)
                    record("numeric", sample(repetitions) { SparseCleanup(SparseFactor(symbolic, matrix)) })
                    let factor = SparseFactor(symbolic, matrix)
                    precondition(factor.status == SparseStatusOK)
                    output.withUnsafeMutableBufferPointer { o in
                        let solution = DenseVector_Double(count: Int32(n), data: o.baseAddress!)
                        base.withUnsafeMutableBufferPointer { b in
                            let rhs = DenseVector_Double(count: Int32(n), data: b.baseAddress!)
                            record("denseSolve", sample(repetitions) { SparseSolve(factor, rhs, solution) })
                        }
                        if lowRank > 0 {
                            record("lowRankSolve", sample(repetitions) {
                                for index in lowRankVectors.indices {
                                    lowRankVectors[index].withUnsafeMutableBufferPointer { b in
                                        SparseSolve(factor, DenseVector_Double(count: Int32(n), data: b.baseAddress!), solution)
                                    }
                                }
                            }, perCall: lowRank)
                        }
                    }
                    SparseCleanup(factor)
                }
            }
        }
    case .portable:
        let columnStarts = pattern.columnStarts
        let rowIndices = pattern.rowIndices
        record("symbolic", sample(repetitions) { _ = try? PortableSparseCholesky(dimension: n, columnStarts: columnStarts, rowIndices: rowIndices) })
        var factor = pattern.portableFactorization!
        record("numeric", sample(repetitions) { _ = factor.factorize(values: values) })
        precondition(factor.factorize(values: values))
        record("denseSolve", sample(repetitions) { _ = factor.solve(system.baseGradient) })
        let sparse = system.lowRankRows.map { row in (indices: row.jacobian.map(\.dof), values: row.jacobian.map(\.value)) }
        if lowRank > 0 {
            record("lowRankSolve", sample(repetitions) { _ = factor.solve(sparseRightHandSides: sparse) }, perCall: lowRank)
        }
    }
    return BenchRecord(label: label, backend: backend.rawValue, scenario: scenario.name, frame: frame, n: n,
                       nnzA: pattern.rowIndices.count, lowRankRows: lowRank, samplesMicroseconds: samples, cpuOverWall: ratios)
}

@main
enum BenchMain {
    static func main() throws {
        setvbuf(stdout, nil, _IOLBF, 0)
        let arguments = CommandLine.arguments
        guard let assets = argument("--assets", arguments), let prototype = argument("--prototype", arguments),
              let output = argument("--output", arguments), let label = argument("--label", arguments) else {
            throw HarnessError.usage("--assets <Resources/meshes> --prototype <behavior-prototype> --output <ndjson> --label <arm> [--repetitions N]")
        }
        let repetitions = Int(argument("--repetitions", arguments) ?? "31")!
        let backend = SparseBackend.selected
        FileManager.default.createFile(atPath: output, contents: nil)
        let handle = try FileHandle(forWritingTo: URL(fileURLWithPath: output))
        defer { try? handle.close() }
        var scenarios = try makeScenarios(assets: assets, prototype: prototype)
        for index in scenarios.indices {
            for frame in 1...scenarios[index].frames {
                if scenarios[index].captureFrames.contains(frame) {
                    let record = try benchSystem(scenarios[index], frame: frame, label: label, backend: backend, repetitions: repetitions)
                    try handle.write(contentsOf: encodeLine(record))
                }
                let result = scenarios[index].world.step(dt: dt, substeps: substeps, gravity: scenarios[index].gravity)
                if result.failure != nil { break }
            }
            print("\(label) \(scenarios[index].name) done")
        }
    }
}
