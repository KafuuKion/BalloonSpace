import Foundation

// 参考试验驱动程序：编译进合并文件后作为`main`运行，把A到E的结果以JSON写到标准输出。
// 参数：要运行的试验字母，如 `A B C`；不给则全跑。`--time` 额外输出每个试验耗时。

struct HarnessOutput: Encodable {
    var fps: Double
    var substeps: Int
    var dtSubstep: Double
    var swiftVersion: String
    var A: ReferenceExperiments.ResultA?
    var B: ReferenceExperiments.ResultB?
    var C: ReferenceExperiments.ResultC?
    var D: [ReferenceExperiments.ResultD]?
    var E: [ReferenceExperiments.ResultE]?
    var elapsedSeconds: [String: Double]
    var derived: [String: Double]
}

func nowSeconds() -> Double {
    Double(DispatchTime.now().uptimeNanoseconds) / 1e9
}

func runHarness() {
    let args = CommandLine.arguments.dropFirst()
    let wanted = Set(args.filter { !$0.hasPrefix("--") }.map { $0.uppercased() })
    let all = wanted.isEmpty
    var out = HarnessOutput(
        fps: ReferenceExperiments.fps,
        substeps: ReferenceExperiments.substeps,
        dtSubstep: ReferenceExperiments.dt,
        swiftVersion: "unknown",
        elapsedSeconds: [:],
        derived: [:]
    )
    let d = DerivedDefaults.derive(law: .calibrated, lambdaStd: BalloonCalibration.lambdaStd)
    out.derived = [
        "standardVolume": d.standardVolume, "unstretchedRadius": d.unstretchedRadius,
        "standardOverpressure": d.standardOverpressure, "standardMoles": d.standardMoles,
        "maxVolume": d.maxVolume, "maxOverpressureReference": d.maxOverpressureReference, "maxMoles": d.maxMoles,
        "singleInflateVolume": d.singleInflateVolume, "singleDeflateVolume": d.singleDeflateVolume,
        "skinLeakRate": d.skinLeakRate, "nozzleLeakRate": d.nozzleLeakRate, "autoInflateRate": d.autoInflateRate,
        "overInflationRecoveryRateAt100": d.overInflationRecoveryRateAt100,
        "pressurePeakLambda": d.pressurePeak.lambda, "pressurePeak": d.pressurePeak.pressure,
        "pressureDipLambda": d.pressureDip.lambda, "pressureDip": d.pressureDip.pressure,
        "lambdaStd": BalloonCalibration.lambdaStd, "lambdaMax": BalloonCalibration.lambdaMax,
        "t0": BalloonCalibration.unstretchedThickness,
    ]
    #if swift(>=6.0)
    out.swiftVersion = "6.x"
    #elseif swift(>=5.10)
    out.swiftVersion = "5.10"
    #else
    out.swiftVersion = "<5.10"
    #endif

    func timed<T>(_ name: String, _ body: () -> T) -> T {
        let t0 = nowSeconds()
        let r = body()
        out.elapsedSeconds[name] = nowSeconds() - t0
        return r
    }
    if all || wanted.contains("A") { out.A = timed("A") { ReferenceExperiments.experimentA() } }
    if all || wanted.contains("B") { out.B = timed("B") { ReferenceExperiments.experimentB() } }
    if all || wanted.contains("C") { out.C = timed("C") { ReferenceExperiments.experimentC() } }
    if all || wanted.contains("D") { out.D = timed("D") { ReferenceExperiments.experimentD() } }
    if all || wanted.contains("E") { out.E = timed("E") { ReferenceExperiments.experimentE() } }

    let enc = JSONEncoder()
    enc.outputFormatting = [.sortedKeys]
    enc.nonConformingFloatEncodingStrategy = .convertToString(positiveInfinity: "inf", negativeInfinity: "-inf", nan: "nan")
    do {
        let data = try enc.encode(out)
        FileHandle.standardOutput.write(data)
        FileHandle.standardOutput.write("\n".data(using: .utf8)!)
    } catch {
        FileHandle.standardError.write("encode failed: \(error)\n".data(using: .utf8)!)
        exit(1)
    }
}

runHarness()
