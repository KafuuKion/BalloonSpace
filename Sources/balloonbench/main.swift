import Foundation
import BalloonCore

// 密排试验与性能基准（开发指引3.4、P1.9）。
// 用法：swift run -c release balloonbench [--count 60,200] [--seconds 60] [--out data/perf]
// 场景：N只标准气球出生在13.6英寸MacBook Air屏幕的1:8等效区域（2.317 m × 1.506 m）内，持续互压60 s。
// 输出：每场景一份逐帧csv（frame,ms,maxEdgeLambda,kineticEnergy）与一份汇总Markdown，数字均为本机实测。

struct Options {
    var counts: [Int] = [20, 60, 200]
    var seconds: Double = 60
    var outDir: String = "data/perf"
    var fps: Double = 60
    /// 每隔多少帧在标准错误打印一行诊断（0为不打印）。
    var trace: Int = 0
}

func parse() -> Options {
    var o = Options()
    var args = Array(CommandLine.arguments.dropFirst())
    while !args.isEmpty {
        let a = args.removeFirst()
        switch a {
        case "--count":
            if !args.isEmpty { o.counts = args.removeFirst().split(separator: ",").compactMap { Int($0) } }
        case "--seconds":
            if !args.isEmpty { o.seconds = Double(args.removeFirst()) ?? o.seconds }
        case "--out":
            if !args.isEmpty { o.outDir = args.removeFirst() }
        case "--fps":
            if !args.isEmpty { o.fps = Double(args.removeFirst()) ?? o.fps }
        case "--trace":
            if !args.isEmpty { o.trace = Int(args.removeFirst()) ?? 1 }
        default:
            break
        }
    }
    return o
}

func hostDescription() -> String {
    var size = 0
    sysctlbyname("machdep.cpu.brand_string", nil, &size, nil, 0)
    var buf = [CChar](repeating: 0, count: max(size, 1))
    sysctlbyname("machdep.cpu.brand_string", &buf, &size, nil, 0)
    let cpu = String(cString: buf)
    let mem = ProcessInfo.processInfo.physicalMemory / (1024 * 1024 * 1024)
    let os = ProcessInfo.processInfo.operatingSystemVersionString
    #if DEBUG
    let cfg = "debug"
    #else
    let cfg = "release (-O)"
    #endif
    return "\(cpu), \(mem) GB, macOS \(os), swift build -c \(cfg)"
}

struct Stats {
    var median: Double
    var p99: Double
    var max: Double
    var cliffs: Int
    var mean: Double
}

func stats(_ ms: [Double]) -> Stats {
    let sorted = ms.sorted()
    let n = sorted.count
    func q(_ f: Double) -> Double { sorted[min(n - 1, Int(Double(n - 1) * f))] }
    return Stats(median: q(0.5), p99: q(0.99), max: sorted.last ?? 0, cliffs: ms.filter { $0 > 16.7 }.count,
                 mean: ms.reduce(0, +) / Double(max(n, 1)))
}

let options = parse()
let fm = FileManager.default
try? fm.createDirectory(atPath: options.outDir, withIntermediateDirectories: true)
let dateFormatter = DateFormatter()
dateFormatter.dateFormat = "yyyy-MM-dd"
let dateTag = dateFormatter.string(from: Date())
let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.317, height: 1.506))
let obstacles = ObstacleSnapshot(timestamp: 0, displays: [display], windows: [])

var summary = "# 密排试验与物理耗时（\(dateTag)）\n\n"
summary += "- 机器与构建：\(hostDescription())\n"
summary += "- 场景：N只标准圆形气球（64顶点，1腔 + 气嘴区）出生在13.6英寸屏幕1:8等效区域2.317 m × 1.506 m（3.49 m²）内，60 Hz tick、4子步，持续\(Int(options.seconds)) s；默认设置（重力、浮力、阻力、气球间摩擦80、窗口摩擦60）。\n"
summary += "- 指标：物理线程每帧`PhysicsWorld.step`耗时（含快照生成）的中位数、99分位、最大值、峭壁数（>16.7 ms）；稳定性：全程最大边λ、末帧总动能。逐帧数据见同目录csv。\n\n"
summary += "| 气球数 | 中位数 ms | 99分位 ms | 最大 ms | 峭壁数 | 平均 ms | 单核占用（平均/16.7 ms） | 全程最大边λ | 末帧动能 J | 末帧最大顶点速度 m/s | 总面积/标准面积 |\n|---|---|---|---|---|---|---|---|---|---|---|\n"

for count in options.counts {
    var settings = PhysicsSettings()
    settings.maxBalloonCount = 200
    let world = PhysicsWorld(settings: settings, rng: RandomSource(seed: 20260914))
    _ = world.step(realElapsed: 0, obstacles: obstacles, commands: [.addBalloon(shape: .round, color: .ice, count: count)])
    let frames = Int(options.seconds * options.fps)
    var ms: [Double] = []
    ms.reserveCapacity(frames)
    var csv = "frame,ms,maxEdgeLambda,kineticEnergy,maxSpeed\n"
    var maxLambda = 0.0
    var lastKE = 0.0
    var lastMaxSpeed = 0.0
    var lastAreaRatio = 0.0
    let lambdaMax = BalloonCalibration.lambdaMax
    for f in 0..<frames {
        let t0 = DispatchTime.now().uptimeNanoseconds
        let snap = world.step(realElapsed: 1.0 / options.fps, obstacles: obstacles, commands: [])
        let dt = Double(DispatchTime.now().uptimeNanoseconds - t0) / 1e6
        ms.append(dt)
        // 稳定性指标每10帧采样一次（避免采样本身影响耗时统计）
        if f % 10 == 0 || f == frames - 1 || (options.trace > 0 && f % options.trace == 0) {
            var lam = 0.0
            var ke = 0.0
            var vmax = 0.0
            var area = 0.0
            var std = 0.0
            var worst: BalloonID = -1
            for b in snap.balloons {
                if let body = world.debugBody(of: b.id) {
                    let l = body.edgeLambdas().max() ?? 0
                    let v = body.maxSpeed()
                    if l > lam || v > vmax { worst = b.id }
                    lam = max(lam, l)
                    ke += body.kineticEnergy()
                    vmax = max(vmax, v)
                    for r in body.regions where !r.isThroat {
                        area += r.area
                        std += r.standardArea
                    }
                }
            }
            if options.trace > 0 && f % options.trace == 0 {
                FileHandle.standardError.write(String(format: "f=%d %.2fms maxLam=%.3f maxV=%.3f KE=%.3e area/std=%.4f worst=%d\n", f, dt, lam, vmax, ke, std > 0 ? area / std : 0, worst).data(using: .utf8)!)
            }
            maxLambda = max(maxLambda, lam)
            lastKE = ke
            lastMaxSpeed = vmax
            lastAreaRatio = std > 0 ? area / std : 0
            csv += "\(f),\(String(format: "%.4f", dt)),\(String(format: "%.4f", lam)),\(String(format: "%.4e", ke)),\(String(format: "%.3f", vmax))\n"
        } else {
            csv += "\(f),\(String(format: "%.4f", dt)),,,\n"
        }
    }
    let s = stats(ms)
    let path = "\(options.outDir)/dense-pack-\(count)-\(dateTag).csv"
    try? csv.write(toFile: path, atomically: true, encoding: .utf8)
    let stable = maxLambda <= lambdaMax * 1.2 ? "" : "（超出λ_max×1.2）"
    summary += String(format: "| %d | %.3f | %.3f | %.3f | %d | %.3f | %.1f%% | %.3f%@ | %.3e | %.3f | %.3f |\n",
                      count, s.median, s.p99, s.max, s.cliffs, s.mean, s.mean / 16.7 * 100, maxLambda, stable, lastKE, lastMaxSpeed, lastAreaRatio)
    FileHandle.standardError.write("count \(count): median \(String(format: "%.3f", s.median)) ms, p99 \(String(format: "%.3f", s.p99)) ms, cliffs \(s.cliffs), maxLambda \(String(format: "%.3f", maxLambda))\n".data(using: .utf8)!)
}
summary += "\n验收口径（开发指引P1.9）：无发散（边λ≤λ_max×1.2 = \(String(format: "%.3f", BalloonCalibration.lambdaMax * 1.2))，动能有界）。\n"
let summaryPath = "\(options.outDir)/dense-pack-summary-\(dateTag).md"
try? summary.write(toFile: summaryPath, atomically: true, encoding: .utf8)
print(summary)
