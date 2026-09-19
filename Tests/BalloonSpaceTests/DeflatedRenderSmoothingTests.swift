import Foundation
import XCTest
import BalloonCore
@testable import BalloonSpace

final class DeflatedRenderSmoothingTests: XCTestCase {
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

    private var baseline: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("data/investigations/deflated-render-smoothing/baseline")
    }

    private func frozenTreble() throws -> BalloonSnapshot {
        let data = try Data(contentsOf: baseline.appendingPathComponent("treble-runtime-snapshot.json"))
        let frozen = try JSONDecoder().decode(FrozenSnapshot.self, from: data)
        return BalloonSnapshot(id: 1, shape: .treble, color: .ice, layer: .normal,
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

    private func asDoubleLoops(_ points: [SIMD2<Float>], info: [LoopInfo]) -> [[SIMD2<Double>]] {
        info.map { loop in
            (0..<loop.count).map { k in
                let point = points[loop.start + k]
                return SIMD2(Double(point.x), Double(point.y))
            }
        }
    }

    private func alternation(_ loops: [[SIMD2<Double>]]) -> Double {
        var flips = 0
        var count = 0
        for points in loops where points.count >= 3 {
            let signs = points.indices.map { k -> Int in
                let a = points[k] - points[(k - 1 + points.count) % points.count]
                let b = points[(k + 1) % points.count] - points[k]
                let cross = a.x * b.y - a.y * b.x
                return cross > 0 ? 1 : (cross < 0 ? -1 : 0)
            }
            for k in signs.indices where signs[k] != 0 && signs[(k + 1) % signs.count] != 0
                && signs[k] != signs[(k + 1) % signs.count] { flips += 1 }
            count += points.count
        }
        return Double(flips) / Double(count)
    }

    private func area(_ loops: [[SIMD2<Double>]]) -> Double {
        loops.enumerated().reduce(0) { sum, item in
            let (loop, points) = item
            var twice = 0.0
            for k in points.indices {
                let p = points[k], q = points[(k + 1) % points.count]
                twice += p.x * q.y - q.x * p.y
            }
            let magnitude = abs(twice) * 0.5
            return sum + (loop == 0 ? magnitude : -magnitude)
        }
    }

    /// 失败表示当前生产预平滑仍保留肉眼可见的交替锯齿，或把放气态面积缩小超过0.5%。
    /// 前者要求增加低通，后者要求逐环保面积；两个判据分别改变实现动作。
    func testTrebleProductionBoundaryNeedsAreaPreservingLowPass() throws {
        let snapshot = try frozenTreble()
        let asset = try XCTUnwrap(RenderPreview.loadAssets().first { $0.shape == "treble" })
        let renderer = try XCTUnwrap(BalloonRenderer())
        let mesh = BalloonRenderMesh.build(asset: asset, level: renderer.subdivisionLevel)
        let physical = asDoubleLoops(snapshot.vertices, info: asset.loops)
        let savedIterations = DeflatedRenderSmoothing.additionalIterations
        defer { DeflatedRenderSmoothing.additionalIterations = savedIterations }
        var chosenAlternation = 0.0
        var chosenAreaError = 0.0
        print("| 附加低通遍数 | treble转角交替率 | 面积相对误差 |")
        print("|---:|---:|---:|")
        for iterations in [2, 6, 12] {
            DeflatedRenderSmoothing.additionalIterations = iterations
            let geometry = renderer.prepareGeometry(snapshot: snapshot, asset: asset, mesh: mesh, windows: [])
            let current = asDoubleLoops(Array(geometry.vertices.prefix(asset.vertexCount).map(\.position)), info: asset.loops)
            let candidateAlternation = alternation(current)
            let candidateAreaError = abs(area(current) / area(physical) - 1)
            print(String(format: "| %d | %.4f | %.6f |", iterations, candidateAlternation, candidateAreaError))
            if iterations == 6 {
                chosenAlternation = candidateAlternation
                chosenAreaError = candidateAreaError
            }
        }
        XCTAssertLessThanOrEqual(chosenAlternation, 0.20)
        XCTAssertLessThanOrEqual(chosenAreaError, 0.005)
    }

    /// A7强度为0的标准态与极限态必须逐顶点复现A7接入前的生产几何。
    func testStandardAndMaxStatesRemainUnchanged() throws {
        let asset = try XCTUnwrap(RenderPreview.loadAssets().first { $0.shape == "treble" })
        let renderer = try XCTUnwrap(BalloonRenderer())
        let mesh = BalloonRenderMesh.build(asset: asset, level: renderer.subdivisionLevel)
        for shapeValue: Float in [0, 1] {
            var snapshot = try frozenTreble()
            snapshot.regionShape = snapshot.regionShape.map { _ in shapeValue }
            var expected = BalloonMeshBuffers.build(snapshot: snapshot, asset: asset, windows: [], indices: []).vertices
            mesh.smoothBoundary(&expected, passes: renderer.smoothingPasses, weight: renderer.smoothingWeight,
                                skipping: Set(asset.nozzle.vertices))
            mesh.appendInserted(to: &expected)
            let actual = renderer.prepareGeometry(snapshot: snapshot, asset: asset, mesh: mesh, windows: [])
            XCTAssertEqual(actual.vertices, expected)
            XCTAssertEqual(actual.outlineVertices, snapshot.vertices)
            XCTAssertEqual(actual.outlineLoopSizes, snapshot.loopSizes)
        }
    }

    /// A7附加低通不得再移动气嘴与接触点。接触点保留A7前生产预平滑的位置，g=0行为不变。
    func testNozzleAndContactVerticesStayFixed() throws {
        let asset = try XCTUnwrap(RenderPreview.loadAssets().first { $0.shape == "treble" })
        let renderer = try XCTUnwrap(BalloonRenderer())
        let mesh = BalloonRenderMesh.build(asset: asset, level: renderer.subdivisionLevel)
        var snapshot = try frozenTreble()
        let contact = (0..<asset.vertexCount).first { !asset.nozzle.vertices.contains($0) }!
        snapshot.contactNormals = [ContactNormalSnapshot(vertex: contact, normal: SIMD2(1, 0), windowID: nil)]
        var legacy = BalloonMeshBuffers.build(snapshot: snapshot, asset: asset, windows: [], indices: []).vertices
        mesh.smoothBoundary(&legacy, passes: renderer.smoothingPasses, weight: renderer.smoothingWeight,
                            skipping: Set(asset.nozzle.vertices))
        let geometry = renderer.prepareGeometry(snapshot: snapshot, asset: asset, mesh: mesh, windows: [])
        for index in Set(asset.nozzle.vertices + [contact]) {
            XCTAssertEqual(geometry.vertices[index].position, legacy[index].position)
        }
    }
}
