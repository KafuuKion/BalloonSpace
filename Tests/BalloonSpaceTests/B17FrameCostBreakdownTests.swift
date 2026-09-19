import Foundation
import Metal
import XCTest
import simd
import BalloonCore
@testable import BalloonSpace

/// B17性能收口的分解量具：把选中帧的GPU时间拆成「主目标附件传输」与「其余（着色与每pass固定开销）」。
///
/// 现有`testSelectionMaskReleaseGPUProbe`只报整条命令缓冲的`gpuEndTime - gpuStartTime`，无法回答多出来的
/// 3.5ms是画得更多还是搬得更多。本文件用两组互补测量回答：
///
/// 一、`testAttachmentTrafficCostOfSplittingMainTarget`不碰渲染器，直接按当前实现的pass结构在同尺寸、同格式、
/// 同采样数的多重采样目标上编码「几乎不着色」的pass序列，测两种结构的差：
///   P0 = 父版本结构：1个pass，clear进、multisampleResolve出（样本留在tile内存，主目标零传输）。
///   P3 = 当前结构：clear→store、load→store、load→store、load→multisampleResolve（主目标被写3次读3次）。
/// 每个pass画一个1像素三角形，避免空encoder被驱动整体省掉。P3 - P0就是「把主目标拆成4个pass」的纯传输代价。
/// 若这个差接近0，说明附件传输不是主因，应转去查mask的着色与每pass固定开销；若接近实测的3.5ms差额，
/// 则修正方向就是把主目标合回一个pass。
///
/// 二、`testSelectedVersusUnselectedFrameCost`用同一批冻结球在真实渲染器上跑选中与未选中两种帧，给出
/// 「选中带来的全部增量」，同时记录CPU墙钟时间，确认GPU探针没有把CPU等待算进去。
final class B17FrameCostBreakdownTests: XCTestCase {
    private struct FrozenSnapshot: Decodable {
        struct Nozzle: Decodable { var base: [Double]; var axis: [Double]; var isTied: Bool; var lipWidth: Double }
        var vertices: [[Double]]; var loopSizes: [Int]; var lambdaPerVertex: [Double]; var regionShape: [Double]
        var nozzle: Nozzle; var fillRatio: Double; var pressureDeltaPa: Double; var totalMoles: Double; var centroid: [Double]
    }

    private func frozenSnapshot(_ shape: String, selected: Bool) throws -> BalloonSnapshot {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let url = root.appendingPathComponent("data/investigations/deflated-render-smoothing/baseline/\(shape)-runtime-snapshot.json")
        let frozen = try JSONDecoder().decode(FrozenSnapshot.self, from: Data(contentsOf: url))
        return BalloonSnapshot(id: 1, shape: try XCTUnwrap(BalloonShape(rawValue: shape)), color: .ice, layer: .normal,
                               vertices: frozen.vertices.map { SIMD2(Float($0[0]), Float($0[1])) }, loopSizes: frozen.loopSizes,
                               lambdaPerVertex: frozen.lambdaPerVertex.map(Float.init), regionShape: frozen.regionShape.map(Float.init),
                               nozzle: NozzleSnapshot(base: SIMD2(Float(frozen.nozzle.base[0]), Float(frozen.nozzle.base[1])), axis: SIMD2(Float(frozen.nozzle.axis[0]), Float(frozen.nozzle.axis[1])), isTied: frozen.nozzle.isTied, lipWidth: Float(frozen.nozzle.lipWidth)),
                               contactNormals: [], isSelected: selected, isGrabbed: false, isPinned: false, isAutoInflating: false,
                               pressureDeltaPa: frozen.pressureDeltaPa, totalMoles: frozen.totalMoles, fillRatio: frozen.fillRatio,
                               dominantSpecies: .air, centroid: SIMD2(Float(frozen.centroid[0]), Float(frozen.centroid[1])))
    }

    private func probeBalloons(selected: Bool) throws -> [BalloonSnapshot] {
        let names = ["bunny", "rabbit-cookie", "heart", "round", "donut", "notes", "treble"]
        var balloons: [BalloonSnapshot] = []
        for i in 0..<12 {
            var balloon = try frozenSnapshot(names[i % names.count], selected: selected)
            balloon.id = i + 1
            let offset = SIMD2<Float>(Float(i % 4) * 0.78, Float(i / 4) * 0.62)
            balloon.vertices = balloon.vertices.map { $0 + offset }
            balloon.centroid += offset
            balloons.append(balloon)
        }
        return balloons
    }

    private func targetTexture(_ device: MTLDevice, side: Int) throws -> MTLTexture {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: side, height: side, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .shared
        return try XCTUnwrap(device.makeTexture(descriptor: descriptor))
    }

    private func stats(_ samples: [Double]) -> (median: Double, p95: Double) {
        let sorted = samples.sorted()
        return (sorted[sorted.count / 2], sorted[Int(Double(sorted.count - 1) * 0.95)])
    }

    // MARK: - 一、主目标拆pass的纯附件传输代价

    /// 与渲染器无关的独立测量：同样是1800×1800、bgra8Unorm、4×MSAA的私有多重采样目标，
    /// 只改pass结构，不改绘制量。差值就是附件传输。
    func testAttachmentTrafficCostOfSplittingMainTarget() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["BALLOON_B17_GPU_PROBE"] == "1")
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice())
        let queue = try XCTUnwrap(device.makeCommandQueue())
        let side = 1800
        let resolveTarget = try targetTexture(device, side: side)

        let msDescriptor = MTLTextureDescriptor()
        msDescriptor.textureType = .type2DMultisample
        msDescriptor.pixelFormat = .bgra8Unorm
        msDescriptor.width = side
        msDescriptor.height = side
        msDescriptor.sampleCount = 4
        msDescriptor.storageMode = .private
        msDescriptor.usage = [.renderTarget]
        let multisample = try XCTUnwrap(device.makeTexture(descriptor: msDescriptor))

        // 最小着色：一个覆盖1像素的三角形，只为让encoder不被当作空pass整体省掉。
        let source = """
        #include <metal_stdlib>
        using namespace metal;
        vertex float4 probe_vertex(uint vid [[vertex_id]]) {
            float2 p[3] = { float2(-1.0, -1.0), float2(-0.999, -1.0), float2(-1.0, -0.999) };
            return float4(p[vid], 0.0, 1.0);
        }
        fragment float4 probe_fragment() { return float4(0.0, 0.0, 0.0, 0.0); }
        """
        let library = try device.makeLibrary(source: source, options: nil)
        let pipelineDescriptor = MTLRenderPipelineDescriptor()
        pipelineDescriptor.vertexFunction = library.makeFunction(name: "probe_vertex")
        pipelineDescriptor.fragmentFunction = library.makeFunction(name: "probe_fragment")
        pipelineDescriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
        pipelineDescriptor.rasterSampleCount = 4
        let pipeline = try device.makeRenderPipelineState(descriptor: pipelineDescriptor)

        /// `extraSplits`为0时是父版本结构（单pass、resolve出）；为3时是当前实现的结构。
        func measure(extraSplits: Int) -> (median: Double, p95: Double) {
            var samples: [Double] = []
            for frame in 0..<36 {
                guard let commands = queue.makeCommandBuffer() else { continue }
                let passCount = extraSplits + 1
                for index in 0..<passCount {
                    let pass = MTLRenderPassDescriptor()
                    pass.colorAttachments[0].texture = multisample
                    pass.colorAttachments[0].loadAction = index == 0 ? .clear : .load
                    pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
                    if index == passCount - 1 {
                        pass.colorAttachments[0].resolveTexture = resolveTarget
                        pass.colorAttachments[0].storeAction = .multisampleResolve
                    } else {
                        pass.colorAttachments[0].storeAction = .store
                    }
                    guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { continue }
                    encoder.setRenderPipelineState(pipeline)
                    encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
                    encoder.endEncoding()
                }
                var gpu = 0.0
                commands.addCompletedHandler { gpu = $0.gpuEndTime - $0.gpuStartTime }
                commands.commit()
                commands.waitUntilCompleted()
                if frame >= 6, gpu > 0 { samples.append(gpu * 1000) }
            }
            return stats(samples)
        }

        let single = measure(extraSplits: 0)
        let split = measure(extraSplits: 3)
        let perRoundTrip = (split.median - single.median) / 3
        // 附件字节数：1800×1800像素 × 4样本 × 4字节。
        let attachmentMB = Double(side * side * 4 * 4) / 1_048_576
        let text = """
        # B17主目标拆pass的附件传输代价

        - 与渲染器无关的独立测量。1800×1800、bgra8Unorm、4×MSAA私有多重采样纹理，每pass只画一个1像素三角形。
        - 附件一份大小：\(String(format: "%.2f", attachmentMB)) MB（1800×1800×4样本×4字节）。
        - 父版本结构（单pass，clear进、multisampleResolve出）：中位\(String(format: "%.3f", single.median))ms，95分位\(String(format: "%.3f", single.p95))ms。
        - 当前结构（clear→store、load→store、load→store、load→multisampleResolve）：中位\(String(format: "%.3f", split.median))ms，95分位\(String(format: "%.3f", split.p95))ms。
        - 差额：\(String(format: "%.3f", split.median - single.median))ms，折合每次store+load往返\(String(format: "%.3f", perRoundTrip))ms。

        """
        if let path = ProcessInfo.processInfo.environment["BALLOON_B17_SPLIT_OUTPUT"], !path.isEmpty {
            try text.write(to: URL(fileURLWithPath: path), atomically: true, encoding: .utf8)
        }
        print(text)
    }

    // MARK: - 二、选中与未选中的整帧对照

    /// 同一批冻结球，只改`isSelected`。未选中走原单编码器路径，选中走覆盖图路径。
    /// 同时记录CPU墙钟，确认GPU探针取的是GPU时间跨度而不是CPU等待。
    func testSelectedVersusUnselectedFrameCost() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["BALLOON_B17_GPU_PROBE"] == "1")
        let renderer = try XCTUnwrap(BalloonRenderer())
        for asset in RenderPreview.loadAssets() { renderer.register(asset: asset) }
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice())
        let target = try targetTexture(device, side: 1800)

        func measure(selected: Bool) throws -> (gpu: (median: Double, p95: Double), wall: (median: Double, p95: Double)) {
            let balloons = try probeBalloons(selected: selected)
            var gpuSamples: [Double] = []
            var wallSamples: [Double] = []
            for frame in 0..<36 {
                let begin = CFAbsoluteTimeGetCurrent()
                XCTAssertTrue(renderer.render(texture: target, balloons: balloons, windows: [],
                                              origin: Vector2(x: -0.4, y: -0.4), sizeMeters: Vector2(x: 3.6, y: 2.5)))
                let wall = (CFAbsoluteTimeGetCurrent() - begin) * 1000
                if frame >= 6 {
                    gpuSamples.append(renderer.lastGPUSeconds * 1000)
                    wallSamples.append(wall)
                }
            }
            return (stats(gpuSamples), stats(wallSamples))
        }

        let unselected = try measure(selected: false)
        let selected = try measure(selected: true)
        let text = """
        # B17选中与未选中的整帧对照

        - `swift test -c release`，1800×1800离屏，12只同一批冻结球，4×MSAA，6帧预热加30帧记录。
        - 未选中（原单编码器路径）：GPU中位\(String(format: "%.3f", unselected.gpu.median))ms，95分位\(String(format: "%.3f", unselected.gpu.p95))ms；CPU墙钟中位\(String(format: "%.3f", unselected.wall.median))ms。
        - 选中（覆盖图路径）：GPU中位\(String(format: "%.3f", selected.gpu.median))ms，95分位\(String(format: "%.3f", selected.gpu.p95))ms；CPU墙钟中位\(String(format: "%.3f", selected.wall.median))ms。
        - 选中带来的GPU增量：\(String(format: "%.3f", selected.gpu.median - unselected.gpu.median))ms。

        """
        if let path = ProcessInfo.processInfo.environment["BALLOON_B17_COMPARE_OUTPUT"], !path.isEmpty {
            try text.write(to: URL(fileURLWithPath: path), atomically: true, encoding: .utf8)
        }
        print(text)
    }
}

extension B17FrameCostBreakdownTests {
    /// 量具自身的稳定性：同一进程内按留档协议（6帧预热加30帧记录）重复5组，再跑一组长采样。
    /// 若5组中位彼此接近而与留档的4.382ms相差很大，说明留档数字不是当前构建的可复现读数；
    /// 若5组本身就散开，说明这个中位不能用来判断任何修改的好坏，必须先修量具。
    func testProbeMedianStabilityAcrossRepeats() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["BALLOON_B17_GPU_PROBE"] == "1")
        let renderer = try XCTUnwrap(BalloonRenderer())
        for asset in RenderPreview.loadAssets() { renderer.register(asset: asset) }
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice())
        let target = try targetTexture(device, side: 1800)
        let balloons = try probeBalloons(selected: true)

        func block(warmup: Int, samples count: Int) -> (median: Double, p95: Double, wall: Double) {
            var gpuSamples: [Double] = []
            var wallSamples: [Double] = []
            for frame in 0..<(warmup + count) {
                let begin = CFAbsoluteTimeGetCurrent()
                _ = renderer.render(texture: target, balloons: balloons, windows: [],
                                    origin: Vector2(x: -0.4, y: -0.4), sizeMeters: Vector2(x: 3.6, y: 2.5))
                let wall = (CFAbsoluteTimeGetCurrent() - begin) * 1000
                if frame >= warmup {
                    gpuSamples.append(renderer.lastGPUSeconds * 1000)
                    wallSamples.append(wall)
                }
            }
            let s = stats(gpuSamples)
            return (s.median, s.p95, stats(wallSamples).median)
        }

        var lines: [String] = []
        for repeatIndex in 1...5 {
            let r = block(warmup: 6, samples: 30)
            lines.append("- 第\(repeatIndex)组（6预热+30采样）：GPU中位\(String(format: "%.3f", r.median))ms，95分位\(String(format: "%.3f", r.p95))ms，CPU墙钟中位\(String(format: "%.3f", r.wall))ms。")
        }
        let long = block(warmup: 100, samples: 200)
        lines.append("- 长采样（100预热+200采样）：GPU中位\(String(format: "%.3f", long.median))ms，95分位\(String(format: "%.3f", long.p95))ms，CPU墙钟中位\(String(format: "%.3f", long.wall))ms。")

        let text = "# B17 GPU探针的重复稳定性\n\n- 同一进程、同一渲染器、同一批12只冻结选中球，1800×1800、4×MSAA。\n\n" + lines.joined(separator: "\n") + "\n"
        if let path = ProcessInfo.processInfo.environment["BALLOON_B17_STABILITY_OUTPUT"], !path.isEmpty {
            try text.write(to: URL(fileURLWithPath: path), atomically: true, encoding: .utf8)
        }
        print(text)
    }
}

extension B17FrameCostBreakdownTests {
    /// 独立于渲染器临时量具的对照：同一批真实选中带顶点上，逐字复刻`prepareSelectionMask`原来的
    /// 「`map { $0.position }`加4次`map(\.x)`再min/max」与改后的单次遍历，先断言两者包围框完全相同，
    /// 再报告各自耗时。`map(\.x)`这种key path版本不会被特化，是这一段慢下来的原因。
    func testBoundingBoxKeyPathVersusSingleLoop() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["BALLOON_B17_GPU_PROBE"] == "1")
        let balloons = try probeBalloons(selected: true)
        var batches: [[BalloonMeshBuffers.Vertex]] = []
        for b in balloons {
            let solid = BalloonRenderer.selectionBandWidth(b, fraction: BalloonRenderer.selectionOuterBandFraction, minimum: 0.002)
            let glow = BalloonRenderer.selectionBandWidth(b, fraction: BalloonRenderer.selectionGlowFraction, minimum: 0.006)
            let inner = BalloonRenderer.selectionBandWidth(b, fraction: BalloonRenderer.selectionInnerBandFraction, minimum: 0.002)
            var all = BalloonRenderer.selectionBand(b, width: glow, side: -1, from: solid, fadeOutward: true)
            all += BalloonRenderer.selectionBand(b, width: solid, side: -1)
            all += BalloonRenderer.selectionBand(b, width: inner, side: 1)
            batches.append(all)
        }
        let vertexCount = batches.reduce(0) { $0 + $1.count }

        func keyPathBounds(_ all: [BalloonMeshBuffers.Vertex]) -> SIMD4<Float> {
            let world = all.map { $0.position }
            return SIMD4(world.map(\.x).min()!, world.map(\.x).max()!, world.map(\.y).min()!, world.map(\.y).max()!)
        }
        func loopBounds(_ all: [BalloonMeshBuffers.Vertex]) -> SIMD4<Float> {
            var minX = Float.greatestFiniteMagnitude, maxX = -Float.greatestFiniteMagnitude
            var minY = Float.greatestFiniteMagnitude, maxY = -Float.greatestFiniteMagnitude
            for v in all {
                let p = v.position
                minX = Swift.min(minX, p.x); maxX = Swift.max(maxX, p.x)
                minY = Swift.min(minY, p.y); maxY = Swift.max(maxY, p.y)
            }
            return SIMD4(minX, maxX, minY, maxY)
        }

        for all in batches {
            XCTAssertEqual(keyPathBounds(all), loopBounds(all), "两种包围框算法必须给出完全相同的结果")
        }

        // 结果必须被消费，否则优化器会把整段循环删掉，量出来的就是0。
        var sink = SIMD4<Float>(repeating: 0)
        func time(_ body: ([BalloonMeshBuffers.Vertex]) -> SIMD4<Float>) -> Double {
            var samples: [Double] = []
            for _ in 0..<30 {
                let begin = CFAbsoluteTimeGetCurrent()
                for all in batches { sink += body(all) }
                samples.append((CFAbsoluteTimeGetCurrent() - begin) * 1000)
            }
            return stats(samples).median
        }
        let keyPath = time(keyPathBounds)
        let loop = time(loopBounds)
        XCTAssertTrue(sink.x.isFinite, "消费累加器，防止上面的计时循环被优化掉")
        let text = """
        # B17选中带包围框的两种算法对照

        - 12只冻结选中球的三层选中带，合计\(vertexCount)个顶点。两种算法在每只球上包围框逐位相同。
        - 原实现（`map { $0.position }` + 4次`map(\\.x)/map(\\.y)`再min/max）：中位\(String(format: "%.3f", keyPath))ms。
        - 改后（单次遍历，直接取`position.x`/`position.y`）：中位\(String(format: "%.3f", loop))ms。
        - 倍数：\(String(format: "%.1f", keyPath / Swift.max(loop, 1e-9)))×。

        """
        if let path = ProcessInfo.processInfo.environment["BALLOON_B17_BOUNDS_OUTPUT"], !path.isEmpty {
            try text.write(to: URL(fileURLWithPath: path), atomically: true, encoding: .utf8)
        }
        print(text)
    }
}

extension B17FrameCostBreakdownTests {
    /// 连续长跑时按窗口报中位，检查选中帧的开销是否随帧数增长。
    /// `prepareSelectionMask`每球每帧新建一个`MTLBuffer`且不复用，实际应用是长期连续渲染而不是36帧，
    /// 若窗口中位逐段上升，说明这条分配路径会在真实运行中恶化，需要单独处理；若各窗口持平，则不是问题。
    func testSelectedFrameCostDoesNotGrowOverLongRun() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["BALLOON_B17_GPU_PROBE"] == "1")
        let renderer = try XCTUnwrap(BalloonRenderer())
        for asset in RenderPreview.loadAssets() { renderer.register(asset: asset) }
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice())
        let target = try targetTexture(device, side: 1800)
        let windowSize = 100
        var lines: [String] = []
        // 选中与未选中跑同样的长度：若两条路径一起漂移，那是无风扇机器的热或环境因素，
        // 不是选中路径的每帧分配；只有选中路径单独漂移才说明分配路径需要单独处理。
        for selected in [true, false] {
        let balloons = try probeBalloons(selected: selected)
        lines.append("\n**\(selected ? "选中" : "未选中")**\n")
        for window in 0..<6 {
            var gpu: [Double] = [], wall: [Double] = []
            for _ in 0..<windowSize {
                let begin = CFAbsoluteTimeGetCurrent()
                _ = renderer.render(texture: target, balloons: balloons, windows: [],
                                    origin: Vector2(x: -0.4, y: -0.4), sizeMeters: Vector2(x: 3.6, y: 2.5))
                let elapsed = (CFAbsoluteTimeGetCurrent() - begin) * 1000
                gpu.append(renderer.lastGPUSeconds * 1000)
                wall.append(elapsed)
            }
            let g = stats(gpu), w = stats(wall)
            lines.append("- 第\(window + 1)个窗口（第\(window * windowSize + 1)到\((window + 1) * windowSize)帧）：GPU中位\(String(format: "%.3f", g.median))ms，95分位\(String(format: "%.3f", g.p95))ms，CPU墙钟中位\(String(format: "%.3f", w.median))ms。")
        }
        }
        let text = "# B17长跑的窗口中位\n\n- 同一进程各连续渲染600帧，1800×1800、12只冻结球、4×MSAA，每100帧一个窗口。\n" + lines.joined(separator: "\n") + "\n"
        if let path = ProcessInfo.processInfo.environment["BALLOON_B17_LONGRUN_OUTPUT"], !path.isEmpty {
            try text.write(to: URL(fileURLWithPath: path), atomically: true, encoding: .utf8)
        }
        print(text)
    }
}
