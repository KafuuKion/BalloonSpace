import Foundation
import Metal
import XCTest
import BalloonCore
@testable import BalloonSpace

/// A7放气态轮廓平滑的改前探针。
///
/// 与旧`DeflatedSilhouetteAliasingTests`不同，这里不把资产关键帧当作运行时结果：每个形状都先由
/// `PhysicsWorld`在标准态稳定240帧，再执行`.toEmpty`并静置480帧。随后分别量快照中的物理轮廓，
/// 以及生产渲染路径经过预平滑与Catmull-Rom细分后的实际轮廓。
final class DeflatedRenderSmoothingInvestigationTests: XCTestCase {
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

    private static let shapes = ["bunny", "rabbit-cookie", "heart", "round", "donut", "notes", "treble"]
    private static let imageSize = 900

    private var output: URL {
        if let path = ProcessInfo.processInfo.environment["BALLOON_A7_OUTPUT"], !path.isEmpty {
            return URL(fileURLWithPath: path)
        }
        return FileManager.default.temporaryDirectory.appendingPathComponent("balloon-a7-baseline")
    }

    private var repositoryRoot: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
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

    override func setUpWithError() throws {
        try super.setUpWithError()
        try XCTSkipUnless(ProcessInfo.processInfo.environment["BALLOON_A7_BASELINE"] == "1",
                          "A7调查套件，设BALLOON_A7_BASELINE=1才执行")
    }

    private func loops(points: [SIMD2<Float>], info: [LoopInfo]) -> [[SIMD2<Float>]] {
        info.map { loop in
            Array(points[loop.start..<(loop.start + loop.count)])
        }
    }

    private func loops(points: [Vector2], info: [LoopInfo]) -> [[SIMD2<Float>]] {
        loops(points: points.map { SIMD2(Float($0.x), Float($0.y)) }, info: info)
    }

    /// 与旧调查相同的定义：相邻转角叉积符号不同的顶点数除以环顶点总数。孔环单独闭合后汇总。
    private func cornerAlternation(_ loops: [[SIMD2<Float>]]) -> Double {
        var flips = 0
        var total = 0
        for points in loops where points.count >= 3 {
            var signs: [Int] = []
            signs.reserveCapacity(points.count)
            for k in points.indices {
                let prev = points[(k - 1 + points.count) % points.count]
                let current = points[k]
                let next = points[(k + 1) % points.count]
                let incoming = current - prev
                let outgoing = next - current
                let cross = incoming.x * outgoing.y - incoming.y * outgoing.x
                signs.append(cross > 0 ? 1 : (cross < 0 ? -1 : 0))
            }
            for k in signs.indices {
                let next = signs[(k + 1) % signs.count]
                if signs[k] != 0, next != 0, signs[k] != next { flips += 1 }
            }
            total += points.count
        }
        return total > 0 ? Double(flips) / Double(total) : 0
    }

    /// 绝对转角（0到180度）的均值与最大值。交替率只看符号，这两个量补充折角幅度。
    private func turnAngles(_ loops: [[SIMD2<Float>]]) -> (mean: Double, max: Double) {
        var values: [Double] = []
        for points in loops where points.count >= 3 {
            for k in points.indices {
                let prev = points[(k - 1 + points.count) % points.count]
                let current = points[k]
                let next = points[(k + 1) % points.count]
                let a = current - prev
                let b = next - current
                let cross = Double(a.x * b.y - a.y * b.x)
                let dot = Double(a.x * b.x + a.y * b.y)
                values.append(abs(atan2(cross, dot)) * 180 / .pi)
            }
        }
        guard !values.isEmpty else { return (0, 0) }
        return (values.reduce(0, +) / Double(values.count), values.max() ?? 0)
    }

    /// 以资产环类型计算填充面积：外环面积相加，孔环面积相减，不依赖环绕方向。
    private func filledArea(_ loops: [[SIMD2<Float>]], info: [LoopInfo]) -> Double {
        zip(loops, info).reduce(0) { sum, pair in
            let (points, loop) = pair
            var twiceArea = 0.0
            for k in points.indices {
                let p = points[k]
                let q = points[(k + 1) % points.count]
                twiceArea += Double(p.x * q.y - q.x * p.y)
            }
            let magnitude = abs(twiceArea) * 0.5
            return sum + (loop.kind == .hole ? -magnitude : magnitude)
        }
    }

    /// 按生产路径生成实际送入三角网格的轮廓顺序。`appendInserted`把插值点统一追加在数组尾部，
    /// 所以这里按`p1 -> p2`边与`t`重建每个环，不能直接把完整顶点数组当成轮廓。
    private func renderedLoops(snapshot: BalloonSnapshot, asset: BalloonMeshAsset,
                               renderer: BalloonRenderer) -> (smoothed: [[SIMD2<Float>]], subdivided: [[SIMD2<Float>]]) {
        let mesh = BalloonRenderMesh.build(asset: asset, level: renderer.subdivisionLevel)
        var vertices = BalloonMeshBuffers.build(snapshot: snapshot, asset: asset, windows: [], indices: []).vertices
        mesh.smoothBoundary(&vertices, passes: renderer.smoothingPasses, weight: renderer.smoothingWeight,
                            skipping: Set(asset.nozzle.vertices))
        let smoothed = mesh.loops.map { loop in
            (0..<loop.count).map { vertices[loop.start + $0].position }
        }
        mesh.appendInserted(to: &vertices)

        var insertedByEdge: [String: [(Float, Int)]] = [:]
        for (offset, point) in mesh.inserted.enumerated() {
            insertedByEdge["\(point.p1):\(point.p2)", default: []].append((point.t, mesh.boundaryCount + mesh.interiorCount + offset))
        }
        let subdivided = mesh.loops.map { loop in
            var result: [SIMD2<Float>] = []
            result.reserveCapacity(loop.count * 4)
            for k in 0..<loop.count {
                let i = loop.start + k
                let j = loop.start + (k + 1) % loop.count
                result.append(vertices[i].position)
                for (_, index) in insertedByEdge["\(i):\(j)", default: []].sorted(by: { $0.0 < $1.0 }) {
                    result.append(vertices[index].position)
                }
            }
            return result
        }
        return (smoothed, subdivided)
    }

    private func writeContour(_ loops: [[SIMD2<Float>]], to url: URL) throws {
        var rows = ["loop,index,x_m,y_m"]
        for (loopIndex, points) in loops.enumerated() {
            for (pointIndex, point) in points.enumerated() {
                rows.append(String(format: "%d,%d,%.9f,%.9f", loopIndex, pointIndex, point.x, point.y))
            }
        }
        try (rows.joined(separator: "\n") + "\n").write(to: url, atomically: true, encoding: .utf8)
    }

    /// 保存后续A/B所需的运行时输入，不依赖`BalloonSnapshot`是否实现Codable。
    private func writeSnapshot(_ snapshot: BalloonSnapshot, to url: URL) throws {
        let object: [String: Any] = [
            "id": snapshot.id,
            "shape": snapshot.shape.rawValue,
            "vertices": snapshot.vertices.map { [Double($0.x), Double($0.y)] },
            "loopSizes": snapshot.loopSizes,
            "lambdaPerVertex": snapshot.lambdaPerVertex.map(Double.init),
            "regionShape": snapshot.regionShape.map(Double.init),
            "nozzle": [
                "base": [Double(snapshot.nozzle.base.x), Double(snapshot.nozzle.base.y)],
                "axis": [Double(snapshot.nozzle.axis.x), Double(snapshot.nozzle.axis.y)],
                "isTied": snapshot.nozzle.isTied,
                "lipWidth": Double(snapshot.nozzle.lipWidth)
            ],
            "fillRatio": snapshot.fillRatio,
            "pressureDeltaPa": snapshot.pressureDeltaPa,
            "totalMoles": snapshot.totalMoles,
            "centroid": [Double(snapshot.centroid.x), Double(snapshot.centroid.y)]
        ]
        let data = try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: url, options: .atomic)
    }

    private func frame(for snapshot: BalloonSnapshot) -> (origin: Vector2, size: Vector2) {
        var minX = Double.infinity, minY = Double.infinity
        var maxX = -Double.infinity, maxY = -Double.infinity
        for point in snapshot.vertices {
            minX = min(minX, Double(point.x)); maxX = max(maxX, Double(point.x))
            minY = min(minY, Double(point.y)); maxY = max(maxY, Double(point.y))
        }
        let span = max(max(maxX - minX, maxY - minY) * 1.2, 1e-3)
        return (Vector2(x: (minX + maxX - span) / 2, y: (minY + maxY - span) / 2),
                Vector2(x: span, y: span))
    }

    private func readAlpha(_ texture: MTLTexture) -> [Float] {
        var bytes = [UInt8](repeating: 0, count: Self.imageSize * Self.imageSize * 4)
        bytes.withUnsafeMutableBytes { raw in
            texture.getBytes(raw.baseAddress!, bytesPerRow: Self.imageSize * 4,
                             from: MTLRegionMake2D(0, 0, Self.imageSize, Self.imageSize), mipmapLevel: 0)
        }
        return stride(from: 3, to: bytes.count, by: 4).map { Float(bytes[$0]) / 255 }
    }

    private func edgeTransition(_ alpha: [Float]) -> (mean: Double, cv: Double) {
        var widths: [Double] = []
        func scan(_ value: (Int) -> Float) {
            for i in 0..<(Self.imageSize - 1) {
                let a = value(i), b = value(i + 1)
                guard (a < 0.5) != (b < 0.5) else { continue }
                widths.append(min(20, 1 / max(Double(abs(b - a)), 1.0 / 20.0)))
            }
        }
        for y in stride(from: 0, to: Self.imageSize, by: 4) { scan { alpha[y * Self.imageSize + $0] } }
        for x in stride(from: 0, to: Self.imageSize, by: 4) { scan { alpha[$0 * Self.imageSize + x] } }
        guard !widths.isEmpty else { return (0, 0) }
        let mean = widths.reduce(0, +) / Double(widths.count)
        let variance = widths.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(widths.count)
        return (mean, variance.squareRoot() / mean)
    }

    private func flippedTriangles(mesh: BalloonRenderMesh, vertices: [BalloonMeshBuffers.Vertex],
                                  boundary: [SIMD2<Float>]) -> Int {
        var minX = Float.infinity, minY = Float.infinity, maxX = -Float.infinity, maxY = -Float.infinity
        for point in boundary {
            minX = min(minX, point.x); maxX = max(maxX, point.x)
            minY = min(minY, point.y); maxY = max(maxY, point.y)
        }
        let epsilon = Double(max(maxX - minX, 1e-6) * max(maxY - minY, 1e-6)) * 1e-5
        var count = 0
        for triangle in 0..<(mesh.indices.count / 3) {
            let a = vertices[Int(mesh.indices[3 * triangle])].position
            let b = vertices[Int(mesh.indices[3 * triangle + 1])].position
            let c = vertices[Int(mesh.indices[3 * triangle + 2])].position
            let area = Double((b.x - a.x) * (c.y - a.y) - (c.x - a.x) * (b.y - a.y)) * 0.5
            if area < -epsilon { count += 1 }
        }
        return count
    }

    /// 复用已保存的七形状运行时快照，直接比较A7关/开，不重复模拟物理。
    func testFrozenSnapshotsAfterSmoothing() throws {
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let assets = Dictionary(uniqueKeysWithValues: RenderPreview.loadAssets().map { ($0.shape, $0) })
        let renderer = try XCTUnwrap(BalloonRenderer())
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice())
        for asset in assets.values { renderer.register(asset: asset) }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm,
                                                                   width: Self.imageSize,
                                                                   height: Self.imageSize,
                                                                   mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .shared
        let texture = try XCTUnwrap(device.makeTexture(descriptor: descriptor))
        let savedIterations = DeflatedRenderSmoothing.additionalIterations
        defer { DeflatedRenderSmoothing.additionalIterations = savedIterations }
        var rows = ["shape\tphysical_alternation\tbefore_alternation\tafter_alternation\tfinal_outline_alternation\tbefore_mean_turn_deg\tafter_mean_turn_deg\tphysical_area_m2\tafter_area_m2\tafter_area_error\tbefore_flipped_triangles\tafter_flipped_triangles\tbefore_edge_mean_px\tafter_edge_mean_px\tbefore_edge_cv\tafter_edge_cv"]
        for name in Self.shapes {
            let asset = try XCTUnwrap(assets[name])
            let snapshot = try frozenSnapshot(name)
            let mesh = BalloonRenderMesh.build(asset: asset, level: renderer.subdivisionLevel)
            let physical = loops(points: snapshot.vertices, info: asset.loops)
            let camera = frame(for: snapshot)

            DeflatedRenderSmoothing.additionalIterations = 0
            let before = renderer.prepareGeometry(snapshot: snapshot, asset: asset, mesh: mesh, windows: [])
            let beforeBoundary = loops(points: Array(before.vertices.prefix(asset.vertexCount).map(\.position)), info: asset.loops)
            XCTAssertTrue(renderer.render(texture: texture, balloons: [snapshot], windows: [],
                                          origin: camera.origin, sizeMeters: camera.size))
            let beforePixels = edgeTransition(readAlpha(texture))
            RenderPreview.write(texture: texture, width: Self.imageSize, height: Self.imageSize,
                                to: output.appendingPathComponent("\(name)-before.png"))
            if name == "treble" || name == "notes" {
                var selectedBefore = snapshot
                selectedBefore.isSelected = true
                XCTAssertTrue(renderer.render(texture: texture, balloons: [selectedBefore], windows: [],
                                              origin: camera.origin, sizeMeters: camera.size))
                RenderPreview.write(texture: texture, width: Self.imageSize, height: Self.imageSize,
                                    to: output.appendingPathComponent("\(name)-before-selected.png"))
            }

            DeflatedRenderSmoothing.additionalIterations = 6
            let after = renderer.prepareGeometry(snapshot: snapshot, asset: asset, mesh: mesh, windows: [])
            let afterBoundary = loops(points: Array(after.vertices.prefix(asset.vertexCount).map(\.position)), info: asset.loops)
            var finalLoops: [[SIMD2<Float>]] = []
            var offset = 0
            for count in after.outlineLoopSizes {
                finalLoops.append(Array(after.outlineVertices[offset..<(offset + count)]))
                offset += count
            }
            XCTAssertTrue(renderer.render(texture: texture, balloons: [snapshot], windows: [],
                                          origin: camera.origin, sizeMeters: camera.size))
            let afterPixels = edgeTransition(readAlpha(texture))
            RenderPreview.write(texture: texture, width: Self.imageSize, height: Self.imageSize,
                                to: output.appendingPathComponent("\(name)-after.png"))
            var selected = snapshot
            selected.isSelected = true
            XCTAssertTrue(renderer.render(texture: texture, balloons: [selected], windows: [],
                                          origin: camera.origin, sizeMeters: camera.size))
            RenderPreview.write(texture: texture, width: Self.imageSize, height: Self.imageSize,
                                to: output.appendingPathComponent("\(name)-after-selected.png"))

            let physicalArea = filledArea(physical, info: asset.loops)
            let afterArea = filledArea(afterBoundary, info: asset.loops)
            let areaError = abs(afterArea / physicalArea - 1)
            let beforeFlips = flippedTriangles(mesh: mesh, vertices: before.vertices, boundary: snapshot.vertices)
            let afterFlips = flippedTriangles(mesh: mesh, vertices: after.vertices, boundary: snapshot.vertices)
            let physicalAlternation = cornerAlternation(physical)
            let beforeAlternation = cornerAlternation(beforeBoundary)
            let afterAlternation = cornerAlternation(afterBoundary)
            let finalAlternation = cornerAlternation(finalLoops)
            let beforeMeanTurn = turnAngles(beforeBoundary).mean
            let afterMeanTurn = turnAngles(afterBoundary).mean
            rows.append(String(format: "%@\t%.6f\t%.6f\t%.6f\t%.6f\t%.6f\t%.6f\t%.9f\t%.9f\t%.6f\t%d\t%d\t%.6f\t%.6f\t%.6f\t%.6f",
                               name, physicalAlternation, beforeAlternation, afterAlternation, finalAlternation,
                               beforeMeanTurn, afterMeanTurn, physicalArea, afterArea, areaError, beforeFlips, afterFlips,
                               beforePixels.mean, afterPixels.mean, beforePixels.cv, afterPixels.cv))
            XCTAssertLessThanOrEqual(afterMeanTurn, beforeMeanTurn + 1e-6, "\(name)平均折角不得变大")
            XCTAssertLessThanOrEqual(areaError, 0.005, "\(name)逐环面积恢复误差")
            XCTAssertLessThanOrEqual(afterFlips, beforeFlips, "\(name)运行时翻转三角不得增加")
            XCTAssertGreaterThanOrEqual(afterPixels.mean, beforePixels.mean * 0.9, "\(name)像素边缘过渡不得退化成硬边")
            XCTAssertLessThanOrEqual(afterPixels.cv, beforePixels.cv + 0.10, "\(name)像素边缘均匀度不得明显变差")
        }
        let text = rows.joined(separator: "\n") + "\n"
        try text.write(to: output.appendingPathComponent("metrics.tsv"), atomically: true, encoding: .utf8)
        print(text)
    }

    func testRuntimeDeflatedBaselineForSevenShapes() throws {
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let assets = Dictionary(uniqueKeysWithValues: RenderPreview.loadAssets().map { ($0.shape, $0) })
        XCTAssertEqual(Set(Self.shapes).subtracting(assets.keys), [], "七个资产必须齐全")

        guard let renderer = BalloonRenderer(), let device = MTLCreateSystemDefaultDevice() else {
            throw XCTSkip("没有可用的Metal设备")
        }
        for asset in assets.values { renderer.register(asset: asset) }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm,
                                                                   width: Self.imageSize,
                                                                   height: Self.imageSize,
                                                                   mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .shared
        let texture = try XCTUnwrap(device.makeTexture(descriptor: descriptor))

        var rows = ["shape\tasset_deflated_alternation\tasset_deflated_area_m2\truntime_physical_alternation\tphysical_mean_turn_deg\tphysical_max_turn_deg\truntime_physical_area_m2\trender_smoothed_alternation\tsmoothed_mean_turn_deg\tsmoothed_max_turn_deg\trender_smoothed_area_m2\trender_subdivided_alternation\tsubdivided_mean_turn_deg\tsubdivided_max_turn_deg\trender_subdivided_area_m2\tsmoothed_to_physical_area\tsubdivided_to_physical_area\tfill_ratio\tphysical_vertices\tsmoothed_vertices\tsubdivided_vertices"]
        var markdown = ["| 形状 | 资产未充气交替率 | 物理交替率 | 预平滑交替率 | 细分后交替率 | 物理平均/最大转角(°) | 预平滑平均/最大转角(°) | 物理面积(m²) | 预平滑面积(m²) | 细分面积(m²) |", "|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|"]
        for name in Self.shapes {
            let asset = try XCTUnwrap(assets[name])
            let shape = try XCTUnwrap(BalloonShape(rawValue: name))
            let snapshot = try XCTUnwrap(RenderPreview.settle(asset: asset, shape: shape, mode: .toEmpty, frames: 480))
            let physical = loops(points: snapshot.vertices, info: asset.loops)
            let rendered = renderedLoops(snapshot: snapshot, asset: asset, renderer: renderer)
            let historical = loops(points: asset.keyframes.deflated, info: asset.loops)

            let assetAlternation = cornerAlternation(historical)
            let assetArea = filledArea(historical, info: asset.loops)
            let physicalAlternation = cornerAlternation(physical)
            let physicalArea = filledArea(physical, info: asset.loops)
            let physicalTurns = turnAngles(physical)
            let smoothedAlternation = cornerAlternation(rendered.smoothed)
            let smoothedTurns = turnAngles(rendered.smoothed)
            let smoothedArea = filledArea(rendered.smoothed, info: asset.loops)
            let subdividedAlternation = cornerAlternation(rendered.subdivided)
            let subdividedTurns = turnAngles(rendered.subdivided)
            let subdividedArea = filledArea(rendered.subdivided, info: asset.loops)
            let smoothedRatio = physicalArea > 0 ? smoothedArea / physicalArea : 0
            let subdividedRatio = physicalArea > 0 ? subdividedArea / physicalArea : 0
            let smoothedCount = rendered.smoothed.reduce(0) { $0 + $1.count }
            let subdividedCount = rendered.subdivided.reduce(0) { $0 + $1.count }

            rows.append(String(format: "%@\t%.6f\t%.9f\t%.6f\t%.6f\t%.6f\t%.9f\t%.6f\t%.6f\t%.6f\t%.9f\t%.6f\t%.6f\t%.6f\t%.9f\t%.6f\t%.6f\t%.9f\t%d\t%d\t%d",
                               name, assetAlternation, assetArea, physicalAlternation,
                               physicalTurns.mean, physicalTurns.max, physicalArea,
                               smoothedAlternation, smoothedTurns.mean, smoothedTurns.max, smoothedArea,
                               subdividedAlternation, subdividedTurns.mean, subdividedTurns.max, subdividedArea,
                               smoothedRatio, subdividedRatio, snapshot.fillRatio,
                               snapshot.vertices.count, smoothedCount, subdividedCount))
            markdown.append(String(format: "| %@ | %.4f | %.4f | %.4f | %.4f | %.2f/%.2f | %.2f/%.2f | %.6f | %.6f | %.6f |",
                                   name, assetAlternation, physicalAlternation, smoothedAlternation,
                                   subdividedAlternation, physicalTurns.mean, physicalTurns.max,
                                   smoothedTurns.mean, smoothedTurns.max, physicalArea, smoothedArea, subdividedArea))

            try writeContour(physical, to: output.appendingPathComponent("\(name)-physical-outline.csv"))
            try writeContour(rendered.smoothed, to: output.appendingPathComponent("\(name)-render-smoothed-outline.csv"))
            try writeContour(rendered.subdivided, to: output.appendingPathComponent("\(name)-render-subdivided-outline.csv"))
            try writeSnapshot(snapshot, to: output.appendingPathComponent("\(name)-runtime-snapshot.json"))
            let camera = frame(for: snapshot)
            XCTAssertTrue(renderer.render(texture: texture, balloons: [snapshot], windows: [],
                                          origin: camera.origin, sizeMeters: camera.size))
            RenderPreview.write(texture: texture, width: Self.imageSize, height: Self.imageSize,
                                to: output.appendingPathComponent("\(name)-runtime-deflated.png"))
        }

        let tsv = rows.joined(separator: "\n") + "\n"
        let table = markdown.joined(separator: "\n") + "\n"
        try tsv.write(to: output.appendingPathComponent("metrics.tsv"), atomically: true, encoding: .utf8)
        try table.write(to: output.appendingPathComponent("runtime-table.md"), atomically: true, encoding: .utf8)
        print(table)
        XCTAssertEqual(rows.count - 1, 7)
    }
}
