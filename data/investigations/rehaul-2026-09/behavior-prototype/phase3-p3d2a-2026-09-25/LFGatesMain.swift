import Foundation

// P3-D2a gate runner (allocation layer, pure functions on the real SSF-Q67 meshes).
// Usage: lfgates <assets dir> <phi-tables.json> <out dir> <group...>
//   groups: lf0 lf2 lf3 order neck lf7 lf8 lf9 lf10 lf11 lf13 lf14 red preview all

nonisolated(unsafe) var lfRows: [LFGateRow] = []
nonisolated(unsafe) var lfLog = ""

func lfEmit(_ row: LFGateRow) {
    lfRows.append(row)
    let line = "\(row.pass ? "PASS" : "FAIL") \(row.gate) \(row.shape) \(row.setting): \(row.detail)"
    print(line)
    lfLog += line + "\n"
}

func lfNote(_ s: String) { print(s); lfLog += s + "\n" }

struct LFContext {
    let assets: URL
    let phi: [String: LFPhi]
    let out: URL
    var params: P3LFParameters
    var partitions: [String: P3LFPartition] = [:]

    init(assets: URL, phi: [String: LFPhi], out: URL) {
        self.assets = assets; self.phi = phi; self.out = out
        params = P3LFParameters()
        // Q72: until the Q72 neck assets land, the neck skin rest is taken as the Q72 value (normal about the deflated
        // shape with a slightly smaller width): lambda_neck,std = 1.05 (area stretch 1.1025). See README.
        params.neckStandardStretch = 1.05
    }

    mutating func partition(_ shape: String, mirror: Bool = false) throws -> P3LFPartition {
        let key = shape + (mirror ? "-mirror" : "")
        if let p = partitions[key] { return p }
        let p = try P3LFPartition.make(mesh: LFAssets.load(assets, shape, mirror: mirror), parameters: params)
        partitions[key] = p
        return p
    }

    mutating func map(_ shape: String, _ setting: P3LFSetting, variant: P3LFVariant = P3LFVariant(),
                      params override: P3LFParameters? = nil, mirror: Bool = false) throws -> P3LocalFillMap {
        let p = override ?? params
        let part = override == nil ? try partition(shape, mirror: mirror)
                                   : try P3LFPartition.make(mesh: LFAssets.load(assets, shape, mirror: mirror), parameters: p)
        return try P3LocalFillMap(partition: part, setting: setting, parameters: p, variant: variant)
    }

    func driver(_ map: P3LocalFillMap) -> LFDriver {
        LFDriver(map: map, phi: phi[map.mesh.shape.replacingOccurrences(of: "-mirror", with: "")])
    }
}

let lfSettings: [P3LFSaturation] = [.baseline, .kappa, .beta]

@main
struct LFGatesMain {
    static func main() throws {
        let a = CommandLine.arguments
        var ctx = LFContext(assets: URL(fileURLWithPath: a[1]), phi: try LFPhi.load(URL(fileURLWithPath: a[2])),
                            out: URL(fileURLWithPath: a[3]))
        try FileManager.default.createDirectory(at: ctx.out, withIntermediateDirectories: true)
        let groups = Set(a.dropFirst(4))
        let all = groups.contains("all")
        let t0 = Date()
        func want(_ g: String) -> Bool { all || groups.contains(g) }
        if ProcessInfo.processInfo.environment["LF_DEBUG"] == "lf14" { try LFDebug.lf14(&ctx); return }
        if let d = ProcessInfo.processInfo.environment["LF_DEBUG"], let st = P3LFSaturation(rawValue: d) { try LFDebug.notes(&ctx, st); return }
        if want("lf0") { try LFGatesStatic.lf0(&ctx) }
        if want("lf2") { try LFGatesStatic.lf2(&ctx) }
        if want("lf3") { try LFGatesStatic.lf3All(&ctx) }
        if want("lf9b") { try LFGatesStatic.lf9b(&ctx) }
        if want("order") { try LFGatesDynamic.order(&ctx) }
        if want("neck") { try LFGatesDynamic.neck(&ctx) }
        if want("lf7") { _ = try LFGatesDynamic.lf7(&ctx); for st in lfSettings { _ = try LFGatesDynamic.lf7Sym(&ctx, setting: P3LFSetting(st)) } }
        if want("review") { try LFGatesReview.all(&ctx) }
        if want("lf8") { _ = try LFGatesDynamic.lf8(&ctx) }
        if want("lf9") { try LFGatesDynamic.lf9(&ctx) }
        if want("lf10") { try LFGatesDynamic.lf10(&ctx) }
        if want("lf11") { _ = try LFGatesDynamic.lf11(&ctx) }
        if want("lf13") { try LFGatesDynamic.lf13(&ctx) }
        if groups.contains("tie") { try LFGatesDynamic.tie(&ctx); return }
        if want("lf14") { _ = try LFGatesDynamic.lf14(&ctx) }
        if want("red") { try LFGatesRed.all(&ctx) }
        if want("preview") { try LFPreview.all(&ctx) }
        lfNote("elapsed \(fmt(Date().timeIntervalSince(t0), 1)) s")
        let name = groups.sorted().joined(separator: "-")
        try lfLog.write(to: ctx.out.appendingPathComponent("gates-\(name).txt"), atomically: true, encoding: .utf8)
        // non-finite readings (never reached, empty windows) are written as null
        let rows: [[String: Any]] = lfRows.map { ["gate": $0.gate, "shape": $0.shape, "setting": $0.setting, "pass": $0.pass,
                                                   "detail": $0.detail,
                                                   "numbers": $0.numbers.mapValues { $0.isFinite ? $0 as Any : NSNull() }] }
        try JSONSerialization.data(withJSONObject: rows, options: [.sortedKeys, .prettyPrinted])
            .write(to: ctx.out.appendingPathComponent("gates-\(name).json"))
    }
}
