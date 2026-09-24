// ssf: command line entry of the Swift SSF port (decision 274 generator and certifier).
//
//   ssf generate <normal.balloonmesh> <out.balloonmesh> [<out.ssf.json>] [--compat] [--params '<json>']
//               [--ignore-area-table]     (diagnostics only: write the asset although the area table fails)
//   ssf certify <asset.balloonmesh> [--sidecar s.json] [--reference normal.balloonmesh] [--mode manual] [--sigma-b x]
//               [--compat] [--out cert.json] [--lambda-fraction f] [--no-neck-max]   (SSF-Q67 design, default 0.995 and
//               the Q67 neck checks C11, C12; batch and certcases take lambdaFraction and neckMax in certify / the case)
//               certifier rules: product (default) or, with --compat, the Python rules (see SSFCertifier.swift);
//               never taken from the sidecar
//   ssf batch <jobs.json> <outdir>       generate and certify a list of jobs (stage A, product mode, red regeneration);
//                                        certify.rules, else the job's generation mode, gives the certifier rules
//   ssf certcases <cases.json> <outdir>  certify saved assets (the Python red-control and stage C cases); each case's
//                                        rules field (product if absent) gives the certifier rules
//   ssf edge <out.json>                  BEM edge normal-velocity check with red controls F6/F8, multi-hole thin web
//   ssf poisson                          R1: bare Poisson closure time of the q0 = 0.1 annulus
//   ssf selftest <out.json>              certifier unit fixtures (C3 CCD linear, collinear and quadratic branches)
// Exit code 0 on success, 2 on a generation failure (single generate), 1 on usage or I/O errors.

import Foundation

func die(_ m: String) -> Never {
    FileHandle.standardError.write((m + "\n").data(using: .utf8)!)
    exit(1)
}

func loadJSON(_ p: String) -> JSON {
    do { return try JSONParser.parse(file: p) } catch { die("cannot read \(p): \(error)") }
}

func certRules(_ j: JSON?, default d: CertRules) -> CertRules {
    guard let s = j?.string else { return d }
    guard let r = CertRules(rawValue: s) else { die("unknown certifier rules \(s)") }
    return r
}

func option(_ args: [String], _ name: String) -> String? {
    guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
    return args[i + 1]
}

func faults(from j: JSON?) -> GenFaults {
    var f = GenFaults()
    guard let j = j else { return f }
    if let v = j["rhoA"], !v.isNull { f.rhoA = v.double }
    f.bandFlip = j["bandFlip"]?.bool ?? false
    f.hprimeKnotRatio = j["hprimeKnotRatio"]?.bool ?? false
    f.bem.dataAboutBodyCentre = j["bemDataAboutC"]?.bool ?? false
    f.bem.gauss = j["bemGauss"].map { $0.int } ?? 16
    f.bem.vSimNoTranslation = j["vSimNoTranslation"]?.bool ?? false
    return f
}

func params(mode: String, overrides: JSON?, faultsJSON: JSON?) -> GenParams {
    var p = mode == "compat" ? GenParams.compat : GenParams.product
    if let o = overrides { p.apply(o) }
    p.faults = faults(from: faultsJSON)
    return p
}

func failureJSON(_ e: GenerationFailure) -> JSON {
    .obj([("generationFailure", .string(e.code)), ("detail", .obj(e.detail.map { ($0.0, .num($0.1)) }))])
}

let args = Array(CommandLine.arguments.dropFirst())
guard let cmd = args.first else { die("usage: ssf generate|certify|batch|certcases|edge|poisson|selftest ...") }

switch cmd {
case "generate":
    guard args.count >= 3 else { die("usage: ssf generate <normal> <out> [<sidecar>] [--compat] [--params json]") }
    let mode = args.contains("--compat") ? "compat" : "product"
    let ov = option(args, "--params").map { try? JSONParser.parse($0.data(using: .utf8)!) } ?? nil
    var p = params(mode: mode, overrides: ov, faultsJSON: nil)
    if args.contains("--ignore-area-table") { p.ignoreAreaTable = true }
    do {
        let r = try generateSSF(args[1], p)
        try JSONWriter.save(r.asset, to: args[2])
        if args.count >= 4, !args[3].hasPrefix("--") { try JSONWriter.save(r.sidecar, to: args[3], pretty: true) }
    } catch let e as GenerationFailure {
        FileHandle.standardError.write("generation failed: \(e)\n".data(using: .utf8)!)
        exit(2)
    } catch { die("\(error)") }

case "certify":
    guard args.count >= 2 else { die("usage: ssf certify <asset> ...") }
    var o = CertOptions()
    o.mode = option(args, "--mode") ?? "generator"
    o.sidecar = option(args, "--sidecar").map(loadJSON)
    o.reference = option(args, "--reference").map(loadJSON)
    o.sigmaB = option(args, "--sigma-b").flatMap(Double.init)
    o.rules = args.contains("--compat") ? .compat : .product
    if let f = option(args, "--lambda-fraction").flatMap(Double.init) { o.lambdaFraction = f }
    if args.contains("--no-neck-max") { o.neckMax = false }
    let c = certify(loadJSON(args[1]), o)
    if let out = option(args, "--out") {
        do { try JSONWriter.save(c, to: out, pretty: true) } catch { die("\(error)") }
    }
    print(JSONWriter.compact(.obj([("passedAll", c["passedAll"]!), ("passedAllWithC2", c["passedAllWithC2"] ?? .null), ("failed", c["failed"]!)])))

case "batch":
    // jobs: [{name, path, mode: compat|product, params?, faults?, certify?: {mode, reference?, sigmaB?, rules?}}]
    guard args.count >= 3 else { die("usage: ssf batch <jobs.json> <outdir>") }
    let jobs = loadJSON(args[1]).array
    let outdir = args[2]
    try? FileManager.default.createDirectory(atPath: outdir, withIntermediateDirectories: true)
    var summary: [JSON] = []
    let tAll = Date()
    for job in jobs {
        let name = job["name"]!.string!
        let p = params(mode: job["mode"]?.string ?? "product", overrides: job["params"], faultsJSON: job["faults"])
        var e: [(String, JSON)] = [("name", .string(name)), ("mode", .string(job["mode"]?.string ?? "product"))]
        do {
            let r = try generateSSF(job["path"]!.string!, p)
            let ap = "\(outdir)/\(name).balloonmesh", sp = "\(outdir)/\(name).ssf.json"
            try JSONWriter.save(r.asset, to: ap)
            try JSONWriter.save(r.sidecar, to: sp, pretty: true)
            e += [("asset", .string(ap)), ("sidecar", .string(sp)), ("secondsGenerate", .num(r.seconds)),
                  ("holeRatioMax", .nums(r.holeRatioMax)), ("netRatioMax", .num(r.netRatioMax)), ("s_m", .num(r.sm)),
                  ("kappa", .nums(r.kappa)), ("rhoHEff", .nums(r.rhoEff))]
            if let cj = job["certify"] {
                var o = CertOptions()
                o.mode = cj["mode"]?.string ?? "generator"
                o.sidecar = r.sidecar
                o.reference = cj["reference"].flatMap { $0.string }.map(loadJSON)
                o.sigmaB = cj["sigmaB"]?.number
                o.rules = certRules(cj["rules"], default: job["mode"]?.string == "compat" ? .compat : .product)
                if let f = cj["lambdaFraction"]?.number { o.lambdaFraction = f }
                if let b = cj["neckMax"], !b.isNull { o.neckMax = b.bool }
                let t1 = Date()
                let c = certify(r.asset, o)
                let cp = "\(outdir)/\(name).cert.json"
                try JSONWriter.save(c, to: cp, pretty: true)
                e += [("secondsCertify", .num(Date().timeIntervalSince(t1))), ("certificate", .string(cp)),
                      ("passedAll", c["passedAll"]!), ("passedAllWithC2", c["passedAllWithC2"] ?? .null), ("failed", c["failed"]!)]
            }
        } catch let g as GenerationFailure {
            e.append(("result", failureJSON(g)))
        } catch { e.append(("error", .string("\(error)"))) }
        summary.append(.obj(e))
        print(name, JSONWriter.compact(.obj(e.filter { ["failed", "result", "secondsGenerate", "secondsCertify"].contains($0.0) })))
        fflush(stdout)
    }
    let s: JSON = .obj([("jobs", .array(summary)), ("secondsTotal", .num(Date().timeIntervalSince(tAll)))])
    do { try JSONWriter.save(s, to: "\(outdir)/summary.json", pretty: true) } catch { die("\(error)") }

case "certcases":
    // cases: [{id, asset, sidecar?, mode, reference?, sigmaB?, rules?}]
    guard args.count >= 3 else { die("usage: ssf certcases <cases.json> <outdir>") }
    let cases = loadJSON(args[1]).array
    let outdir = args[2]
    try? FileManager.default.createDirectory(atPath: outdir, withIntermediateDirectories: true)
    var summary: [JSON] = []
    var refCache: [String: JSON] = [:]
    for cs in cases {
        let id = cs["id"]!.string!
        var o = CertOptions()
        o.mode = cs["mode"]?.string ?? "generator"
        if let s = cs["sidecar"]?.string { o.sidecar = loadJSON(s) }
        if let r = cs["reference"]?.string {
            if refCache[r] == nil { refCache[r] = loadJSON(r) }
            o.reference = refCache[r]
        }
        o.sigmaB = cs["sigmaB"]?.number
        o.rules = certRules(cs["rules"], default: .product)
        if let f = cs["lambdaFraction"]?.number { o.lambdaFraction = f }
        if let b = cs["neckMax"], !b.isNull { o.neckMax = b.bool }
        let a = loadJSON(cs["asset"]!.string!)
        let t1 = Date()
        let c = certify(a, o)
        let dt = Date().timeIntervalSince(t1)
        let cp = "\(outdir)/\(id).cert.json"
        do { try JSONWriter.save(c, to: cp, pretty: true) } catch { die("\(error)") }
        summary.append(.obj([("id", .string(id)), ("certificate", .string(cp)), ("seconds", .num(dt)), ("passedAll", c["passedAll"]!),
                             ("passedAllWithC2", c["passedAllWithC2"] ?? .null), ("failed", c["failed"]!)]))
    }
    do { try JSONWriter.save(.array(summary), to: "\(outdir)/summary.json", pretty: true) } catch { die("\(error)") }
    print("certified", cases.count)

case "edge":
    guard args.count >= 2 else { die("usage: ssf edge <out.json> <input>...") }
    let out = runEdgeChecks(inputs: Array(args.dropFirst(2)))
    do { try JSONWriter.save(out, to: args[1], pretty: true) } catch { die("\(error)") }

case "selftest":
    guard args.count >= 2 else { die("usage: ssf selftest <out.json>") }
    let (r, ok) = ccdSelfTest()
    do { try JSONWriter.save(r, to: args[1], pretty: true) } catch { die("\(error)") }
    print("selftest", ok ? "passed" : "FAILED")
    if !ok { exit(3) }

case "poisson":
    print(JSONWriter.pretty(poissonClosure(q0: 0.1)))

default:
    die("unknown command \(cmd)")
}
