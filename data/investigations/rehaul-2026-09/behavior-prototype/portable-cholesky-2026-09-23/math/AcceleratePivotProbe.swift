import Accelerate
import Foundation

// Records how Accelerate's SparseFactor(SparseFactorizationCholesky) and PortableSparseCholesky treat degenerate
// pivots on small lower-triangle matrices, so that the one known difference (+inf pivots) is documented from a run.
// Built by run-math.sh with PortableSparseCholesky.swift and -framework Accelerate; run with VECLIB_MAXIMUM_THREADS=1.

struct ProbeCase {
    let name: String
    let n: Int
    let columnStarts: [Int]
    let rowIndices: [Int32]
    let values: [Double]
}

func describe(_ x: [Double]) -> String { "[" + x.map { "\($0)" }.joined(separator: ", ") + "]" }

func accelerate(_ probe: ProbeCase, _ rhs: [Double]) -> String {
    var starts = probe.columnStarts
    var rows = probe.rowIndices
    var values = probe.values
    var b = rhs
    var x = Array(repeating: 0.0, count: probe.n)
    return starts.withUnsafeMutableBufferPointer { c in
        rows.withUnsafeMutableBufferPointer { r in
            values.withUnsafeMutableBufferPointer { v in
                let attributes = SparseAttributes_t(transpose: false, triangle: SparseLowerTriangle, kind: SparseSymmetric, _reserved: 0, _allocatedBySparse: false)
                let structure = SparseMatrixStructure(rowCount: Int32(probe.n), columnCount: Int32(probe.n), columnStarts: c.baseAddress!,
                                                      rowIndices: r.baseAddress!, attributes: attributes, blockSize: 1)
                let factor = SparseFactor(SparseFactorizationCholesky, SparseMatrix_Double(structure: structure, data: v.baseAddress!))
                defer { SparseCleanup(factor) }
                guard factor.status == SparseStatusOK else { return "fail (status \(factor.status.rawValue))" }
                b.withUnsafeMutableBufferPointer { bb in
                    x.withUnsafeMutableBufferPointer { xx in
                        SparseSolve(factor, DenseVector_Double(count: Int32(probe.n), data: bb.baseAddress!),
                                    DenseVector_Double(count: Int32(probe.n), data: xx.baseAddress!))
                    }
                }
                return "ok " + describe(x)
            }
        }
    }
}

func portable(_ probe: ProbeCase, _ rhs: [Double]) -> String {
    guard var factor = try? PortableSparseCholesky(dimension: probe.n, columnStarts: probe.columnStarts, rowIndices: probe.rowIndices) else {
        return "analysis rejected"
    }
    guard factor.factorize(values: probe.values) else { return "fail" }
    return "ok " + describe(factor.solve(rhs))
}

@main
enum AcceleratePivotProbe {
    static func main() {
        let inf = Double.infinity
        let one = { (value: Double) in ProbeCase(name: "1x1 [\(value)]", n: 1, columnStarts: [0, 1], rowIndices: [0], values: [value]) }
        let cases: [ProbeCase] = [
            one(inf), one(0.0), one(-0.0), one(-1e-300), one(.nan), one(1e-300), one(5e-324),
            ProbeCase(name: "diag(inf, 2)", n: 2, columnStarts: [0, 1, 2], rowIndices: [0, 1], values: [inf, 2.0]),
            ProbeCase(name: "path 3x3, diagonal (2, inf, 2), off-diagonal 1", n: 3, columnStarts: [0, 2, 4, 5], rowIndices: [0, 1, 1, 2, 2],
                      values: [2.0, 1.0, inf, 1.0, 2.0]),
            ProbeCase(name: "[[inf,1],[1,2]]", n: 2, columnStarts: [0, 2, 3], rowIndices: [0, 1, 1], values: [inf, 1.0, 2.0]),
            ProbeCase(name: "[[2,1],[1,inf]]", n: 2, columnStarts: [0, 2, 3], rowIndices: [0, 1, 1], values: [2.0, 1.0, inf]),
            ProbeCase(name: "[[1,1],[1,1]] (singular)", n: 2, columnStarts: [0, 2, 3], rowIndices: [0, 1, 1], values: [1.0, 1.0, 1.0]),
            ProbeCase(name: "[[1,1],[1,1+4.5e-16]]", n: 2, columnStarts: [0, 2, 3], rowIndices: [0, 1, 1], values: [1.0, 1.0, 1.0 + 4.5e-16]),
            ProbeCase(name: "[[2,nan],[nan,2]]", n: 2, columnStarts: [0, 2, 3], rowIndices: [0, 1, 1], values: [2.0, .nan, 2.0]),
            ProbeCase(name: "[[2,inf],[inf,2]]", n: 2, columnStarts: [0, 2, 3], rowIndices: [0, 1, 1], values: [2.0, inf, 2.0]),
        ]
        for probe in cases {
            let rhs = Array(repeating: 1.0, count: probe.n)
            print("\(probe.name): accelerate \(accelerate(probe, rhs)) | portable \(portable(probe, rhs))")
        }
    }
}
