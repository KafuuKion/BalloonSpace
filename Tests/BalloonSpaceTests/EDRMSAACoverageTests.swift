import Foundation
import Metal
import XCTest
import BalloonCore
@testable import BalloonSpace

/// B10：同一份冻结快照下，比较SDR与EDR目标的原始alpha覆盖值。
///
/// 输出默认写入临时目录；只有设`BALLOON_EDR_MSAA_OUTPUT_DIR`时才留档到调查目录。
final class EDRMSAACoverageTests: XCTestCase {
    private static let frozenShapes = ["round", "heart", "bunny", "donut", "treble", "notes", "rabbit-cookie"]

    private struct FrozenSnapshot: Decodable {
        struct Nozzle: Decodable {
            var base: [Double]
            var axis: [Double]
            var isTied: Bool
            var lipWidth: Double
        }
        var vertices: [[Double]]
        var loopSizes: [Int]
        var lambdaPerVertex: [Double]
        var regionShape: [Double]
        var nozzle: Nozzle
        var fillRatio: Double
        var pressureDeltaPa: Double
        var totalMoles: Double
        var centroid: [Double]
    }

    private enum Axis: String, CaseIterable {
        case horizontal
        case vertical
    }

    private struct Transition: Hashable {
        var axis: Axis
        var x: Int
        var y: Int
        var width: Double
        var normalAdjustedWidth: Double?
    }

    private struct TransitionPoint: Hashable {
        var axis: Axis
        var x: Int
        var y: Int
    }

    private var repositoryRoot: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    }

    private var output: URL {
        if let path = ProcessInfo.processInfo.environment["BALLOON_EDR_MSAA_OUTPUT_DIR"], !path.isEmpty {
            return URL(fileURLWithPath: path)
        }
        return FileManager.default.temporaryDirectory.appendingPathComponent("balloon-probe-edr-msaa-coverage-\(ProcessInfo.processInfo.processIdentifier)")
    }

    private func frozenSnapshot(_ shape: String) throws -> BalloonSnapshot {
        let url = repositoryRoot.appendingPathComponent("data/investigations/deflated-render-smoothing/baseline/\(shape)-runtime-snapshot.json")
        let frozen = try JSONDecoder().decode(FrozenSnapshot.self, from: Data(contentsOf: url))
        return BalloonSnapshot(id: 1, shape: try XCTUnwrap(BalloonShape(rawValue: shape)), color: .ice, layer: .normal,
                               vertices: frozen.vertices.map { SIMD2(Float($0[0]), Float($0[1])) },
                               loopSizes: frozen.loopSizes,
                               lambdaPerVertex: frozen.lambdaPerVertex.map(Float.init),
                               regionShape: frozen.regionShape.map(Float.init),
                               nozzle: NozzleSnapshot(base: SIMD2(Float(frozen.nozzle.base[0]), Float(frozen.nozzle.base[1])),
                                                      axis: SIMD2(Float(frozen.nozzle.axis[0]), Float(frozen.nozzle.axis[1])),
                                                      isTied: frozen.nozzle.isTied,
                                                      lipWidth: Float(frozen.nozzle.lipWidth)),
                               contactNormals: [], isSelected: false, isGrabbed: false, isPinned: false,
                               isAutoInflating: false, pressureDeltaPa: frozen.pressureDeltaPa,
                               totalMoles: frozen.totalMoles, fillRatio: frozen.fillRatio,
                               dominantSpecies: .air,
                               centroid: SIMD2(Float(frozen.centroid[0]), Float(frozen.centroid[1])))
    }

    private func makeRenderer() throws -> (BalloonRenderer, MTLDevice) {
        guard let renderer = BalloonRenderer(), let device = MTLCreateSystemDefaultDevice() else {
            throw XCTSkip("没有可用的Metal设备")
        }
        for asset in RenderPreview.loadAssets() { renderer.register(asset: asset) }
        return (renderer, device)
    }

    private func texture(device: MTLDevice, size: Int, format: MTLPixelFormat) -> MTLTexture {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: size, height: size, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .shared
        return device.makeTexture(descriptor: descriptor)!
    }

    private func frame(for balloon: BalloonSnapshot) -> (origin: Vector2, size: Vector2) {
        let xs = balloon.vertices.map { Double($0.x) }
        let ys = balloon.vertices.map { Double($0.y) }
        let span = max((xs.max()! - xs.min()!), (ys.max()! - ys.min()!)) * 1.2
        return (Vector2(x: (xs.min()! + xs.max()!) / 2 - span / 2, y: (ys.min()! + ys.max()!) / 2 - span / 2),
                Vector2(x: span, y: span))
    }

    private func readAlpha(_ texture: MTLTexture, size: Int) -> [Float] {
        if texture.pixelFormat == .rgba16Float {
            var raw = [Float16](repeating: 0, count: size * size * 4)
            raw.withUnsafeMutableBytes { buffer in
                texture.getBytes(buffer.baseAddress!, bytesPerRow: size * 8, from: MTLRegionMake2D(0, 0, size, size), mipmapLevel: 0)
            }
            return (0..<(size * size)).map { Float(raw[4 * $0 + 3]) }
        }
        var raw = [UInt8](repeating: 0, count: size * size * 4)
        raw.withUnsafeMutableBytes { buffer in
            texture.getBytes(buffer.baseAddress!, bytesPerRow: size * 4, from: MTLRegionMake2D(0, 0, size, size), mipmapLevel: 0)
        }
        return (0..<(size * size)).map { Float(raw[4 * $0 + 3]) / 255 }
    }

    /// 与旧CV相同：每四条水平、垂直扫描线取0.5交叉，瞬时宽度为`1/|Δalpha|`。
    /// 同时用局部alpha梯度计算扫描方向在法线上的投影，消除扫描线与边法线夹角带来的宽度放大。
    private func transitions(alpha: [Float], size: Int) -> [Transition] {
        var result: [Transition] = []
        func append(axis: Axis, x: Int, y: Int, a: Float, b: Float) {
            guard (a < 0.5) != (b < 0.5) else { return }
            let delta = Double(abs(b - a))
            let width = delta > 1.0 / 20.0 ? 1.0 / delta : 20.0
            let left = max(0, x - 1), right = min(size - 1, x + 1)
            let down = max(0, y - 1), up = min(size - 1, y + 1)
            let gx = Double(alpha[y * size + right] - alpha[y * size + left])
            let gy = Double(alpha[up * size + x] - alpha[down * size + x])
            let gradient = hypot(gx, gy)
            let projection = axis == .horizontal ? abs(gx) / gradient : abs(gy) / gradient
            let adjusted = gradient > 1e-6 && projection > 1e-6 ? width * projection : nil
            result.append(Transition(axis: axis, x: x, y: y, width: width, normalAdjustedWidth: adjusted))
        }
        for y in stride(from: 0, to: size, by: 4) {
            for x in 0..<(size - 1) { append(axis: .horizontal, x: x, y: y, a: alpha[y * size + x], b: alpha[y * size + x + 1]) }
        }
        for x in stride(from: 0, to: size, by: 4) {
            for y in 0..<(size - 1) { append(axis: .vertical, x: x, y: y, a: alpha[y * size + x], b: alpha[(y + 1) * size + x]) }
        }
        return result
    }

    private func meanAndCV(_ values: [Double]) -> (mean: Double, cv: Double) {
        guard !values.isEmpty else { return (0, 0) }
        let mean = values.reduce(0, +) / Double(values.count)
        let variance = values.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(values.count)
        return (mean, variance.squareRoot() / mean)
    }

    private func coverageStats(renderer: BalloonRenderer, device: MTLDevice, snapshot: BalloonSnapshot,
                               size: Int, format: MTLPixelFormat, samples: Int) -> (mean: Double, cv: Double, count: Int) {
        let view = frame(for: snapshot)
        BalloonRenderer.antialiasSampleCount = samples
        let target = texture(device: device, size: size, format: format)
        renderer.render(texture: target, balloons: [snapshot], windows: [], origin: view.origin, sizeMeters: view.size)
        let values = transitions(alpha: readAlpha(target, size: size), size: size).map(\.width)
        let stats = meanAndCV(values)
        return (stats.mean, stats.cv, values.count)
    }

    /// 同一份冻结heart、同一像素坐标：EDR原始alpha回量化到8位后应和SDR一致；
    /// 用生产已有的金属材质固定球皮内部alpha为1，只让alpha通道表示轮廓覆盖，
    /// 再把旧CV和法线投影校正后的CV并列留档，确认它是否主要量到网格方向。
    func testRawAlphaAtMatchingSDRandEDRSamplePoints() throws {
        let size = 900
        var snapshot = try frozenSnapshot("heart")
        snapshot.color = BalloonColor(key: "b10-opaque-probe", red: 1, green: 1, blue: 1, material: "metal")
        let (renderer, device) = try makeRenderer()
        let view = frame(for: snapshot)
        let savedSamples = BalloonRenderer.antialiasSampleCount
        defer { BalloonRenderer.antialiasSampleCount = savedSamples }
        BalloonRenderer.antialiasSampleCount = 4

        func render(_ format: MTLPixelFormat) -> [Float] {
            let target = texture(device: device, size: size, format: format)
            renderer.render(texture: target, balloons: [snapshot], windows: [], origin: view.origin, sizeMeters: view.size)
            return readAlpha(target, size: size)
        }
        let sdr = render(.bgra8Unorm)
        let edr = render(.rgba16Float)
        let edrAsSDR = edr.map { Float((Double($0) * 255).rounded() / 255) }
        var allDifferences: [Double] = []
        var partialDifferences: [Double] = []
        allDifferences.reserveCapacity(sdr.count)
        for index in sdr.indices {
            let left = sdr[index], right = edrAsSDR[index]
            let difference = abs(Double(left - right))
            allDifferences.append(difference)
            if (left > 0 && left < 1) || (right > 0 && right < 1) {
                partialDifferences.append(difference)
            }
        }
        XCTAssertLessThanOrEqual(allDifferences.max() ?? .infinity, 1.0 / 255.0 + 1e-6,
                                 "EDR alpha量化回8位后不得偏离SDR超过一个8位码值")

        let sdrTransitions = transitions(alpha: sdr, size: size)
        let edrTransitions = transitions(alpha: edr, size: size)
        let sdrByPoint = Dictionary(uniqueKeysWithValues: sdrTransitions.map { (TransitionPoint(axis: $0.axis, x: $0.x, y: $0.y), $0) })
        let edrByPoint = Dictionary(uniqueKeysWithValues: edrTransitions.map { (TransitionPoint(axis: $0.axis, x: $0.x, y: $0.y), $0) })
        let shared = sdrByPoint.keys.compactMap { key -> (Transition, Transition)? in
            guard let left = sdrByPoint[key], let right = edrByPoint[key] else { return nil }
            return (left, right)
        }
        XCTAssertGreaterThan(shared.count, 100, "同一几何应产生足够多可比较的0.5交叉点")

        func row(_ label: String, _ items: [Transition]) -> String {
            let original = meanAndCV(items.map(\.width))
            let adjusted = meanAndCV(items.compactMap(\.normalAdjustedWidth))
            return String(format: "| %@ | %d | %.4f | %.4f | %.4f | %.4f |", label, items.count, original.mean, original.cv, adjusted.mean, adjusted.cv)
        }
        let sharedWidths = shared.map { abs($0.0.width - $0.1.width) }
        let text = [
            "# B10 EDR与SDR原始alpha同点比较",
            "",
            "- 快照：`baseline/heart-runtime-snapshot.json`，900px，4×MSAA；生产已有的金属材质使球皮内部alpha固定为1，因此alpha只表示轮廓覆盖。",
            "- EDR原始alpha回量化为8位后：全像素最大差 \(String(format: "%.6f", allDifferences.max() ?? 0))，均值差 \(String(format: "%.6f", allDifferences.reduce(0, +) / Double(allDifferences.count)))；含至少一侧半透明的像素数 \(partialDifferences.count)，其最大差 \(String(format: "%.6f", partialDifferences.max() ?? 0))。",
            "- 旧CV按水平、垂直扫描记录0.5交叉。法线投影校正列为`瞬时宽度 × |扫描方向在局部alpha梯度方向的投影|`，用于揭示扫描线与轮廓夹角引入的宽度放大，不能单独作为覆盖质量指标。",
            "- SDR和EDR相同像素交叉点：\(shared.count)，两格式瞬时宽度绝对差均值 \(String(format: "%.6f", sharedWidths.reduce(0, +) / Double(sharedWidths.count)))，最大 \(String(format: "%.6f", sharedWidths.max() ?? 0))。",
            "",
            "| 格式/扫描方向 | 交叉点数 | 旧宽度均值(px) | 旧CV | 法线投影校正均值(px) | 校正CV |",
            "|---|---:|---:|---:|---:|---:|",
            row("SDR全部", sdrTransitions),
            row("SDR水平", sdrTransitions.filter { $0.axis == .horizontal }),
            row("SDR垂直", sdrTransitions.filter { $0.axis == .vertical }),
            row("EDR全部", edrTransitions),
            row("EDR水平", edrTransitions.filter { $0.axis == .horizontal }),
            row("EDR垂直", edrTransitions.filter { $0.axis == .vertical }),
            ""
        ].joined(separator: "\n")
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        try text.write(to: output.appendingPathComponent("opaque-raw-alpha-matching-points.md"), atomically: true, encoding: String.Encoding.utf8)
        print(text)
    }

    /// 覆盖判据只使用内部alpha为1的生产金属材质。它要求4×MSAA确实拉宽轮廓覆盖过渡，
    /// 并以1×结果做对照，避免旧的「球皮透明度和高光穿过0.5」误判为抗锯齿问题。
    func testOpaqueCoverageMetricRequiresMSAA() throws {
        let size = 900
        var snapshot = try frozenSnapshot("heart")
        snapshot.color = BalloonColor(key: "b10-opaque-probe", red: 1, green: 1, blue: 1, material: "metal")
        let (renderer, device) = try makeRenderer()
        let savedSamples = BalloonRenderer.antialiasSampleCount
        defer { BalloonRenderer.antialiasSampleCount = savedSamples }

        let sdr1x = coverageStats(renderer: renderer, device: device, snapshot: snapshot, size: size, format: .bgra8Unorm, samples: 1)
        let sdr4x = coverageStats(renderer: renderer, device: device, snapshot: snapshot, size: size, format: .bgra8Unorm, samples: 4)
        let edr4x = coverageStats(renderer: renderer, device: device, snapshot: snapshot, size: size, format: .rgba16Float, samples: 4)
        XCTAssertLessThan(sdr1x.mean, 1.10, "1×对照应是接近单像素的硬边")
        XCTAssertGreaterThan(sdr4x.mean, 1.50, "4×MSAA必须把SDR轮廓覆盖过渡拉宽")
        XCTAssertGreaterThan(edr4x.mean, 1.50, "4×MSAA必须把EDR轮廓覆盖过渡拉宽")
        XCTAssertLessThan(abs(sdr4x.mean - edr4x.mean), 0.05, "同一几何的SDR与EDR覆盖过渡不应分叉")

        let text = [
            "# B10 EDR MSAA覆盖判据",
            "",
            "- 场景：冻结heart，900px，生产金属材质，内部alpha为1。该判据只读轮廓覆盖，不读水晶材质与高光造成的内部alpha梯度。",
            "- 4×MSAA的通过门槛是过渡宽度均值大于1.50px；关闭MSAA时会退回约1px，故能作为故意破坏的红检。",
            "",
            "| 目标 | MSAA | 宽度均值(px) | CV | 0.5交叉点 |",
            "|---|---:|---:|---:|---:|",
            String(format: "| SDR bgra8Unorm | 1× | %.4f | %.4f | %d |", sdr1x.mean, sdr1x.cv, sdr1x.count),
            String(format: "| SDR bgra8Unorm | 4× | %.4f | %.4f | %d |", sdr4x.mean, sdr4x.cv, sdr4x.count),
            String(format: "| EDR rgba16Float | 4× | %.4f | %.4f | %d |", edr4x.mean, edr4x.cv, edr4x.count),
            ""
        ].joined(separator: "\n")
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        try text.write(to: output.appendingPathComponent("opaque-coverage-metric.md"), atomically: true, encoding: String.Encoding.utf8)
        print(text)
    }

    /// 七形状均直接读取A7冻结快照，不重新推进物理。这里是B10判据选阈值的实测表。
    func testFrozenShapesMeasureEDRCoverage() throws {
        let size = 900
        let (renderer, device) = try makeRenderer()
        let savedSamples = BalloonRenderer.antialiasSampleCount
        defer { BalloonRenderer.antialiasSampleCount = savedSamples }
        var rows = ["| 形状 | SDR4×均值(px) | EDR4×均值(px) | 差值(px) | EDR4×CV | 交叉点 |", "|---|---:|---:|---:|---:|---:|"]
        for shape in Self.frozenShapes {
            var snapshot = try frozenSnapshot(shape)
            snapshot.color = BalloonColor(key: "b10-opaque-probe", red: 1, green: 1, blue: 1, material: "metal")
            let sdr = coverageStats(renderer: renderer, device: device, snapshot: snapshot, size: size, format: .bgra8Unorm, samples: 4)
            let edr = coverageStats(renderer: renderer, device: device, snapshot: snapshot, size: size, format: .rgba16Float, samples: 4)
            XCTAssertGreaterThan(edr.count, 20, "\(shape)应有可测的轮廓交叉点")
            XCTAssertGreaterThan(edr.mean, 1.50, "\(shape)在EDR下的4×MSAA必须拉宽轮廓覆盖过渡")
            XCTAssertLessThan(abs(sdr.mean - edr.mean), 0.05, "\(shape)的SDR与EDR覆盖过渡不应分叉")
            rows.append(String(format: "| %@ | %.4f | %.4f | %.4f | %.4f | %d |", shape, sdr.mean, edr.mean, abs(sdr.mean - edr.mean), edr.cv, edr.count))
        }
        let text = ([
            "# B10 七形状冻结快照的EDR覆盖量测",
            "",
            "- 每个快照来自`deflated-render-smoothing/baseline`，未重跑物理。生产金属材质固定内部alpha为1；各格式均为4×MSAA。",
            "- 本表用于确认格式间没有覆盖分叉，并为B10最终门槛选择实际最小值。",
            ""
        ] + rows + [""]).joined(separator: "\n")
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        try text.write(to: output.appendingPathComponent("seven-frozen-shapes-coverage.md"), atomically: true, encoding: String.Encoding.utf8)
        print(text)
    }
}
