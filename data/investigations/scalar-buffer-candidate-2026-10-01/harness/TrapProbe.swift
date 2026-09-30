import Foundation

@main struct SparseBufferTrapProbe {
    static func main() {
        precondition(CommandLine.arguments.count == 3)
        let scenario = CommandLine.arguments[1], buffered = CommandLine.arguments[2] == "buffered"
        var indices: [Int32] = [0, 1, 1], diagonal = [0, 2], dragSlots: [Int] = [], materialSlots: [[Int]] = []
        var base = [2.0, 3.0], drag = [0.0], rows: [GlobalEnergyRow] = []
        switch scenario {
        case "signed-zero-drag-valid": drag = [-0.0]
        case "nonzero-drag-no-slots": drag = [1]
        case "nan-drag-no-slots": drag = [.nan]
        case "negative-diagonal-slot": diagonal = [-1, 2]
        case "upper-diagonal-slot": diagonal = [0, 3]
        case "invalid-drag-slot": dragSlots = [3]; drag = [1]
        case "short-diagonal-source": base = []
        case "empty-values": indices = []
        case "short-material-slots", "bad-material-target", "invalid-row-pattern-index":
            rows = [.init(patternIndex: scenario == "invalid-row-pattern-index" ? 1 : 0, residual: 0, inverseCompliance: 1,
                jacobian: [.init(dof: 0, value: 1), .init(dof: 1, value: 2)])]
            materialSlots = scenario == "short-material-slots" ? [[0]] : [[0, 99, 2]]
        default: preconditionFailure("unknown trap scenario")
        }
        let system = GlobalEnergySystem(energy: 0, gradient: [0, 0], baseGradient: [0, 0], rows: rows,
            baseDiagonal: base, dragOffDiagonal: drag, lowRankRows: [])
        let pattern = GlobalSparsePattern(columnStarts: [0, 2, 3], rowIndices: indices, diagonalSlots: diagonal,
            dragCouplingSlots: dragSlots, rowPairSlots: materialSlots, symbolicFactorization: nil, portableFactorization: nil)
        FileHandle.standardError.write(Data("TRAP_PROBE_START \(scenario) \(buffered)\n".utf8))
        let result = Kernel.initialSparseBaseValues(system: system, pattern: pattern, buffered: buffered)
        FileHandle.standardError.write(Data("TRAP_PROBE_COMPLETED \(result.map(\.bitPattern))\n".utf8))
    }
}
