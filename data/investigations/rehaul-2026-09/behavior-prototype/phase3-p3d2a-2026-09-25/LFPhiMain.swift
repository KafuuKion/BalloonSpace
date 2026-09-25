import Foundation

// P3-D2a input tables: P3-D1 fill map Phi(n) (softness 50, standard air, dry) of the single-chamber SSF-Q67 assets, so the
// allocation-layer gates can drive A_row(n) = A(Phi(n)) with ramps linear in moles (1.x rampTotal) and 1.x puffs.
// Read only use of WorldGas.swift (WorldGasRegistration) and P3GasMediumMath.swift (P3FillMap).

@main
struct LFPhiMain {
    static func main() throws {
        let dir = URL(fileURLWithPath: CommandLine.arguments[1])
        let out = URL(fileURLWithPath: CommandLine.arguments[2])
        var rows: [[String: Any]] = []
        for shape in ["round", "notes", "bunny", "heart", "treble", "rabbit-cookie"] {
            let reg = try WorldGasRegistration.load(url: dir.appendingPathComponent("\(shape).balloonmesh"))
            let map = P3FillMap(response: reg.response, softness: 50, ambientPressure: P3GasConstants.standardAtmosphere, liquidVolume: 0)
            let nStd = reg.response.standardMoles, nMax = reg.response.limitMoles
            let m = 4000
            var ns: [Double] = [], fs: [Double] = []
            for i in 0...m {
                let n = nMax * Double(i) / Double(m)
                ns.append(n); fs.append(map.fill(forMoles: n))
            }
            let puff = 771.12e-6 * P3GasConstants.standardAtmosphere / P3GasConstants.rt
            rows.append(["shape": shape, "nStd": nStd, "nMax": nMax, "n": ns, "fill": fs, "puffMoles": puff, "puffSeconds": 0.1])
            print(shape, "nStd", nStd, "nMax", nMax, "puff", puff, "Phi(nStd)", map.fill(forMoles: nStd))
        }
        try JSONSerialization.data(withJSONObject: rows, options: [.sortedKeys]).write(to: out)
    }
}
