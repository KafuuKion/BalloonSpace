import Foundation
import CoreText
import BalloonCore
import BalloonMeshKit

// balloonc：离线资产管线（技术架构3.3、开发指引第5节与10.3）。
// 用法：swift run -c release balloonc [--all | round heart ...] [--assets balloon-assets] [--out Resources/meshes]
//       [--preview data/assets/preview] [--overrides balloon-assets/overrides] [--report data/assets/balloonc-report.md]
// 输入：balloon-assets/<shape>-<任一颜色>-front.svg（几何相同，取ice），可选 overrides/<shape>.json。
// 输出：<shape>.balloonmesh（JSON，技术架构第6节v1.1）、预览PNG（deflated/standard/max/regions）、报告Markdown。

struct OverridesFile: Codable {
    var vertexCount: Int?
    var holeVertexCount: Int?
    var sectorCount: Int?
    /// 强制（或强制不）走扇区划分（决策171、174）。nil表示按「环形度」自动判定。
    var forceSectorPartition: Bool?
    /// 每个喉道两侧的顶点区间（重采样后外环编号，含角点）：[[[a, b], [c, d]], ...]
    var throatSides: [[[Int]]]?
    var lambdaStdByRegion: [String: Double]?
    /// 按区域名的球皮厚度因子（乘在膜张力上；气嘴未指定时自动定厚）。
    var thicknessByRegion: [String: Double]?
    /// 气嘴结口端逐级增厚倍数[结边, 唇边]（默认[2, 4]）。
    var nozzleTipThickening: [Double]?
    /// 气嘴λ上限相对λ_std的倍数（默认2.0）。
    var nozzleMaxStretchRatio: Double?
    /// 颈根过渡带长度（米，默认颈根宽×2）。
    var nozzleTransitionLength: Double?
    /// 颈方向覆盖[dx, dy]（默认主体轮廓在基点处的外法向）。
    var nozzleDirection: [Double]?
    /// 卷边起点在颈长上的位置（默认0.85，即只有末端15%是加厚的吹嘴）。
    var nozzleKnotPosition: Double?
    /// 唇（卷边）宽与结处腰身宽相对颈根宽的比例（默认0.9、0.85，见`NozzleSynthesis.NeckSpec`）。
    /// 逐形状可调是为了让细颈形状（rabbit-cookie）的唇不至于收成针尖。
    var nozzleLipWidthRatio: Double?
    var nozzleKnotWidthRatio: Double?
    /// 覆盖米每像素（默认按总面积等于12英寸圆）。
    var metersPerPixel: Double?
    /// 合成颈的根宽与长度（米）；默认根宽 = 结口装饰宽，长 = 装饰高×1.5。
    var neckWidth: Double?
    var neckLength: Double?
    /// 极限气量对应的λ占λ_max的比例（决策156）。给了就写进资产的每个腔，
    /// 极限与标准的线性尺寸比 = 这个值 × λ_max/λ_std。不给则按腔类型取默认。
    var maxLambdaFraction: Double?
    /// 放气态团块腔的椭圆目标：长短轴比（长轴沿颈轴）。给了就把「按1/λ_std等比缩小」换成
    /// 「按主轴比拉成等面积椭圆」（需求方原话「round放气态应接近椭圆」）。不给则逐位保持原行为。
    var deflatedEllipseAxisRatio: Double?
    var note: String?
}

struct Options {
    var shapes: [String] = []
    var assets = "balloon-assets"
    var out = "Resources/meshes"
    var preview = "data/assets/preview"
    var overrides = "balloon-assets/overrides"
    var report = "data/assets/balloonc-report.md"
    var color = "ice"
    var trace = false
    /// 只跑运行时形态对照预览（决策79验收用），不重跑资产管线。
    var runtimePreview = false
    var runtimePreviewOut = "data/assets/preview-runtime"
    /// 只量结口小三角的几何，不重跑资产管线（见`KnotReport`）。
    var knotReport = false
}

func parseArgs() -> Options {
    var o = Options()
    var args = Array(CommandLine.arguments.dropFirst())
    let all = ["round", "heart", "bunny", "donut", "treble", "notes", "rabbit-cookie"]
    while !args.isEmpty {
        let a = args.removeFirst()
        switch a {
        case "--all": o.shapes = all
        case "--assets": o.assets = args.removeFirst()
        case "--out": o.out = args.removeFirst()
        case "--preview": o.preview = args.removeFirst()
        case "--overrides": o.overrides = args.removeFirst()
        case "--report": o.report = args.removeFirst()
        case "--color": o.color = args.removeFirst()
        case "--trace": o.trace = true
        case "--runtime-preview": o.runtimePreview = true
        case "--runtime-preview-out": o.runtimePreviewOut = args.removeFirst()
        case "--knot-report": o.knotReport = true
        default: o.shapes.append(a)
        }
    }
    if o.shapes.isEmpty { o.shapes = all }
    return o
}

let options = parseArgs()
if options.knotReport {
    try KnotReport.run(shapes: options.shapes, meshDir: options.out)
    exit(0)
}
if options.runtimePreview {
    let fm = FileManager.default
    try? fm.createDirectory(atPath: options.runtimePreviewOut, withIntermediateDirectories: true)
    print("# 运行时形态与关键形态对照（决策79）\n")
    print("| 形状 | 形态 | RMS偏离 mm | 最大偏离 mm | 关键形态外接半径 mm | 运行时外接半径 mm | 差 |")
    print("|---|---|---|---|---|---|---|")
    for shape in options.shapes {
        let url = URL(fileURLWithPath: "\(options.out)/\(shape).balloonmesh")
        guard let data = try? Data(contentsOf: url), let asset = try? BalloonMeshAsset.load(data) else {
            print("| \(shape) | 缺资产 | | | | | |")
            continue
        }
        let loops = asset.loops.isEmpty ? [asset.vertexCount] : asset.loops.map { $0.count }
        for sample in try RuntimePreview.samples(asset: asset) {
            let out = URL(fileURLWithPath: "\(options.runtimePreviewOut)/\(shape)-\(sample.label).png")
            try RuntimePreview.render(sample, shape: shape, loops: loops, to: out)
            print(String(format: "| %@ | %@ | %.2f | %.2f | %.1f | %.1f | %+.1f%% |", shape, sample.label,
                         sample.rms * 1000, sample.worst * 1000, sample.keyframeExtent * 1000, sample.runtimeExtent * 1000,
                         (sample.runtimeExtent / max(sample.keyframeExtent, 1e-9) - 1) * 100))
        }
    }
    exit(0)
}
if options.trace {
    KeyframeGenerator.traceHandler = { stage, frame, balloon, gas in
        guard frame % 15 == 0 || (frame > 85 && frame % 3 == 0) else { return }
        let lams = balloon.edgeLambdas()
        var line = String(format: "  trace %@ f=%d maxV=%.3f lam=%.2f..%.2f total=%.4f", stage, frame, balloon.maxSpeed(), lams.min() ?? 0, lams.max() ?? 0, gas.totalMoles)
        for (li, range) in balloon.loopRanges.enumerated() {
            let ids = Array(range.start..<(range.start + range.count))
            line += String(format: " loop%d=%.5f", li, PolygonMath.signedArea(of: balloon.positions, indices: ids))
        }
        for (ci, r) in balloon.regions.enumerated() {
            line += String(format: " %@=%.5f(%.0f)", r.name, r.area, gas.chamberPressures[ci])
            if frame == 0 { line += String(format: "{lamStd=%.2f t=%.2f k0=%.0f}", r.lambdaStd, r.thicknessScale, r.perimeter0 / max(r.deflatedArea, 1e-12)) }
            if r.isThroat {
                line += String(format: "[imp=%.0f tgt=%.2e lamT=%.2f lamMean=%.2f t=%.2f]", r.imposedPressure, r.targetArea ?? -1, ((r.targetArea ?? 0) / max(r.deflatedArea, 1e-12)).squareRoot(), r.lambdaMean, r.thicknessScale)
            }
        }
        if let nz = balloon.nozzle {
            let ids = balloon.regions[nz.regionIndex].vertexIDs
            line += String(format: " cornerW=%.4f knotW=%.4f lipW=%.4f", balloon.positions[ids[0]].distance(to: balloon.positions[ids[5]]), balloon.positions[nz.knotA].distance(to: balloon.positions[nz.knotB]), balloon.positions[nz.lipA].distance(to: balloon.positions[nz.lipB]))
        }
        FileHandle.standardError.write((line + "\n").data(using: .utf8)!)
    }
}
let fm = FileManager.default
for dir in [options.out, options.preview] { try? fm.createDirectory(atPath: dir, withIntermediateDirectories: true) }
let standardCircleArea = Double.pi * 0.1524 * 0.1524
var report = "# balloonc运行报告\n\n- 日期：\(ISO8601DateFormatter().string(from: Date()))\n- 尺寸口径：默认把主体材料面积（外环减孔）缩放到12英寸圆的面积\(String(format: "%.4f", standardCircleArea)) m²，覆盖文件可给`metersPerPixel`。\n\n| 形状 | 顶点 | 环 | 腔 | 喉道 | 气嘴顶点 | 合成颈 | 标准面积 m² | 极限/标准面积比 | 未充气/标准面积比 | 内部顶点 | 三角形 | 警告 | 结果 |\n|---|---|---|---|---|---|---|---|---|---|---|---|---|---|\n"
var failures = 0
for shape in options.shapes {
    let svgPath = "\(options.assets)/\(shape)-\(options.color)-front.svg"
    do {
        let document = try SVGOutlineReader.read(fileURL: URL(fileURLWithPath: svgPath))
        let ex = document.outline
        var overrides = PartitionOverrides.none
        var partOpts = Partitioner.Options()
        var metersPerPixel = (standardCircleArea / max(ex.bodyAreaPx, 1e-9)).squareRoot()
        let ovPath = "\(options.overrides)/\(shape).json"
        let ov: OverridesFile? = fm.contents(atPath: ovPath).flatMap { try? JSONDecoder().decode(OverridesFile.self, from: $0) }
        if let ov {
            if let v = ov.vertexCount { partOpts.vertexCount = v }
            if let v = ov.holeVertexCount { partOpts.holeVertexCount = v }
            overrides.sectorCount = ov.sectorCount
            overrides.forceSectorPartition = ov.forceSectorPartition
            if let ts = ov.throatSides { overrides.throatSides = ts.map { $0.map { ($0[0])...($0[1]) } } }
            overrides.lambdaStdByRegion = ov.lambdaStdByRegion ?? [:]
            if let m = ov.metersPerPixel { metersPerPixel = m }
        }
        var outer = ex.outer.map { $0 * metersPerPixel }
        let holes = ex.holes.map { $0.map { $0 * metersPerPixel } }
        var hint = NozzleHint(base: ex.nozzleBase * metersPerPixel, direction: ex.nozzleDirection)
        if let nd = ov?.nozzleDirection, nd.count == 2 { hint.direction = Vector2(x: nd[0], y: nd[1]).normalized(or: ex.nozzleDirection) }
        // 合成短颈（资产只有小尖与结口装饰）：根宽 = 装饰宽（覆盖可改），长 = 装饰高×1.5
        // 没有结口装饰时（Q56，2.x SSF第二轮决定6）：在退回的最低点基点处合成同一种标准颈，调用同一个
        // `NozzleSynthesis.insertNeck`，只是颈尺寸不再能从装饰量出，改用全局标准颈：根宽取需求方2026-09-18
        // 统一的21.5 mm，长取根宽×1.5；覆盖文件的颈宽颈长与结口参数照常生效。有装饰的路径逐字节不变。
        // 颈长的×1.5是本轮新选的值，不是有装饰时的比例：有装饰时×1.5乘的是装饰高，无覆盖编译的颈长/根宽约1.05。
        let standardNeckRootWidth = 0.0215
        let standardNeckLengthPerRootWidth = 1.5
        var neckNote = "无合成颈"
        do {
            let neckWidth: Double
            let neckLength: Double
            if ex.decalFound {
                neckWidth = (ov?.neckWidth ?? (ex.decalWidthPx ?? 20) * metersPerPixel)
                neckLength = (ov?.neckLength ?? (ex.decalHeightPx ?? 30) * metersPerPixel * 1.5)
            } else {
                neckWidth = ov?.neckWidth ?? standardNeckRootWidth
                neckLength = ov?.neckLength ?? neckWidth * standardNeckLengthPerRootWidth
            }
            var spec = NozzleSynthesis.NeckSpec(rootWidth: neckWidth, length: neckLength)
            if let kp = ov?.nozzleKnotPosition { spec.knotPosition = min(max(kp, 0.2), 0.95) }
            if let lr = ov?.nozzleLipWidthRatio { spec.lipWidthRatio = min(max(lr, 0.2), 1.0) }
            if let kr = ov?.nozzleKnotWidthRatio { spec.knotWidthRatio = min(max(kr, 0.2), 1.0) }
            let synthesized = NozzleSynthesis.insertNeck(outline: outer, base: hint.base, direction: hint.direction, spec: spec)
            outer = synthesized.outline
            hint = synthesized.hint
            neckNote = String(format: "根%.1f 唇%.1f 长%.1f mm%@%@", spec.rootWidth * 1000, spec.rootWidth * spec.lipWidthRatio * 1000,
                              spec.length * 1000, (ov?.neckWidth != nil || ov?.neckLength != nil) ? "（覆盖）" : "",
                              ex.decalFound ? "" : "（无装饰，最低点标准颈）")
        }
        let input = OutlineInput(outer: outer, holes: holes, nozzle: hint)
        let sha = (try? Data(contentsOf: URL(fileURLWithPath: svgPath))).map { d -> String in
            // 简单校验：用manifest里的sha256更准确；这里给出字节数与首尾摘要以便追溯
            "bytes=\(d.count)"
        }
        // 分步执行：划分与三帧先出预览（即使面积表不单调也能审阅），面积表通过才写资产
        var plan = try Partitioner.partition(input, overrides: overrides, options: partOpts)
        if let tip = ov?.nozzleTipThickening { plan.nozzle.tipThickening = tip }
        if let ratio = ov?.nozzleMaxStretchRatio { plan.nozzle.maxStretchRatio = ratio }
        if let tl = ov?.nozzleTransitionLength { plan.nozzle.transitionLength = tl }
        if let th = ov?.thicknessByRegion {
            for i in plan.chambers.indices { plan.chambers[i].thicknessScale = th[plan.chambers[i].name] }
            for i in plan.throats.indices { plan.throats[i].thicknessScale = th[plan.throats[i].name] }
        }
        // 极限λ比例（决策156）：必须在`KeyframeGenerator.generate`之前写进plan，
        // 极限帧才会按新比例生成；运行期读同一个字段，两边才对得上
        if let f = ov?.maxLambdaFraction {
            for i in plan.chambers.indices { plan.chambers[i].maxLambdaFraction = f }
        }
        var kfOptions = KeyframeGenerator.Options()
        kfOptions.deflatedEllipseAxisRatio = ov?.deflatedEllipseAxisRatio
        let kf = try KeyframeGenerator.generate(plan: plan, options: kfOptions)
        let allPts = kf.deflated + kf.standard + kf.max
        let b = Preview.bounds(allPts)
        try Preview.regions(plan: plan, to: URL(fileURLWithPath: "\(options.preview)/\(shape)-regions.png"))
        try Preview.keyframe(kf.deflated, plan: plan, bounds: b, label: "\(shape) deflated", to: URL(fileURLWithPath: "\(options.preview)/\(shape)-deflated.png"))
        try Preview.keyframe(kf.standard, plan: plan, bounds: b, label: "\(shape) standard", to: URL(fileURLWithPath: "\(options.preview)/\(shape)-standard.png"))
        try Preview.keyframe(kf.max, plan: plan, bounds: b, label: "\(shape) max", to: URL(fileURLWithPath: "\(options.preview)/\(shape)-max.png"))
        var aStd = 0.0, aMax = 0.0, aDefl = 0.0
        for ch in plan.chambers {
            aStd += PolygonMath.signedArea(of: kf.standard, indices: ch.vertexIDs)
            aMax += PolygonMath.signedArea(of: kf.max, indices: ch.vertexIDs)
            aDefl += PolygonMath.signedArea(of: kf.deflated, indices: ch.vertexIDs)
        }
        var regionNote = ""
        for (ri, ids) in (plan.chambers.map { ($0.name, $0.vertexIDs) } + plan.throats.map { ($0.name, $0.vertexIDs) }) {
            let s0 = PolygonMath.signedArea(of: kf.standard, indices: ids), s1 = PolygonMath.signedArea(of: kf.max, indices: ids), sd = PolygonMath.signedArea(of: kf.deflated, indices: ids)
            regionNote += String(format: "%@: defl %.2e std %.2e max %.2e; ", ri, sd, s0, s1)
        }
        FileHandle.standardError.write("\(shape): regions \(regionNote)\n".data(using: .utf8)!)
        let tables: [AreaTable]
        do {
            tables = try AreaTableBuilder.build(plan: plan, keyframes: kf)
        } catch let MeshKitError.areaTableNotMonotonic(region, index) {
            // 把出错区域的65点面积表打到stderr，便于判断是插值凹陷还是形态本身回落
            if let ids = (plan.chambers.map { ($0.name, $0.vertexIDs) } + plan.throats.map { ($0.name, $0.vertexIDs) }).first(where: { $0.0 == region })?.1 {
                let vals = (0..<AreaTable.sampleCount).map { k -> String in
                    let s = -1.0 + 2.0 * Double(k) / Double(AreaTable.sampleCount - 1)
                    return String(format: "%d:%.3e", k, PolygonMath.signedArea(of: AreaTableBuilder.blend(kf, s: s), indices: ids))
                }
                FileHandle.standardError.write("\(shape): area table \(region) (fails at \(index)): \(vals.joined(separator: " "))\n".data(using: .utf8)!)
            }
            throw MeshKitError.areaTableNotMonotonic(region: region, index: index)
        }
        let interior = try Triangulator.build(positions: plan.positions, loops: plan.loops)
        let (balloon, _) = try KeyframeGenerator.makeBalloon(plan: plan)
        let asset = BalloonMeshAsset(shape: shape, sourceSVG: "\(shape)-\(options.color)-front.svg", sourceSHA256: sha, plan: plan, keyframes: kf,
                                     unstretchedEdgeLength: balloon.restEdgeLengths, lambdaMax: LatexLaw.calibrated.lambdaMax,
                                     areaTables: tables, interior: interior)
        try asset.jsonData().write(to: URL(fileURLWithPath: "\(options.out)/\(shape).balloonmesh"))
        let warn = (plan.warnings + (ex.decalFound ? [] : ["no knot decal found; standard neck synthesized at lowest point"])).joined(separator: "；")
        report += String(format: "| %@ | %d | %d | %d | %d | %@ | %@ | %.4f | %.2f | %.3f | %d | %d | %@ | 生成 |\n", shape, asset.vertexCount, asset.loops.count,
                         asset.chambers.count, asset.throats.count - 1, "\(asset.nozzle.vertices)", neckNote, aStd, aMax / max(aStd, 1e-12), aDefl / max(aStd, 1e-12),
                         asset.interior.interiorPoints.count, asset.interior.triangles.count, warn.isEmpty ? "无" : warn)
        _ = regionNote
        FileHandle.standardError.write("\(shape): ok (\(asset.chambers.count) chambers, \(asset.throats.count - 1) throats, warnings: \(plan.warnings.count))\n".data(using: .utf8)!)
    } catch {
        failures += 1
        report += "| \(shape) | | | | | | | | | | | | \(error) | **失败** |\n"
        FileHandle.standardError.write("\(shape): FAILED \(error)\n".data(using: .utf8)!)
    }
}
report += "\n审阅要点：regions图看腔与喉道划分是否符合形状直觉（喉道应在细颈处、每侧≥3条膜边），deflated图看未充气形态是否像平铺气球（细长部位应收成窄条），max图看极限形态是否均匀鼓起且孔不闭合。需要调整时在`balloon-assets/overrides/<shape>.json`写覆盖（字段见`Sources/balloonc/main.swift`的`OverridesFile`）后重跑。\n"
try? report.write(toFile: options.report, atomically: true, encoding: .utf8)
print(report)
exit(failures == 0 ? 0 : 1)
