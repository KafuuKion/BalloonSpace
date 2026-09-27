import AppKit
import CoreGraphics
import Foundation
import Metal
import XCTest
import BalloonCore
import BalloonMeshKit
@testable import BalloonSpace

/// Reconstructs the render fields that `World2FixedScene.renderSnapshotBalloons()` derives
/// from the saved Q82 boundary, then renders those positions offscreen. Gas and interaction
/// fields absent from the boundary JSON remain explicit diagnostic approximations. This is
/// not a live app frame or interactive product acceptance.
final class Q82NotesMetalSnapshotRenderTests: XCTestCase {
    private struct Point: Decodable { var x: Double; var y: Double }
    private struct Frame: Decodable { var piece: Int; var vertices: [Point] }
    private struct BoundaryFile: Decodable { var boundaryCount: Int; var frames: [Frame] }

    private var root: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    }

    func testRenderCommittedBoundaryFramesThroughBalloonRenderer() throws {
        guard let renderer = BalloonRenderer(), let device = MTLCreateSystemDefaultDevice() else {
            throw XCTSkip("Metal设备不可用")
        }
        let phase = "data/investigations/rehaul-2026-09/behavior-prototype/phase3-product-integration-2026-09-27"
        let inputURL = ProcessInfo.processInfo.environment["P3LF_Q82_RENDER_BOUNDARY_INPUT"]
            .map { URL(fileURLWithPath: $0) }
            ?? root.appendingPathComponent("\(phase)/data/q82-product-scale-boundary.json")
        let meshURL = root.appendingPathComponent(".claude/worktrees/v2-neck-chain-2026-09-26/data/investigations/rehaul-2026-09/behavior-prototype/neck-chain-7shapes-2026-09-26/assets/notes/notes.balloonmesh")
        let outputBaseURL = ProcessInfo.processInfo.environment["P3LF_Q82_RENDER_OUTPUT_PREFIX"]
            .map { URL(fileURLWithPath: $0) }
            ?? root.appendingPathComponent("\(phase)/screenshots/q82-notes-metal-snapshot-diagnostic")
        let input = try JSONDecoder().decode(BoundaryFile.self, from: Data(contentsOf: inputURL))
        let frames = input.frames.filter { [0, 60, 120].contains($0.piece) }
        let asset = try BalloonMeshAsset.load(Data(contentsOf: meshURL))
        XCTAssertEqual(frames.map(\.piece), [0, 60, 120])
        XCTAssertEqual(input.boundaryCount, asset.vertexCount)
        renderer.register(asset: asset)

        let size = 960
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: size, height: size, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .shared
        let texture = try XCTUnwrap(device.makeTexture(descriptor: descriptor))
        let allPoints = frames.flatMap(\.vertices)
        let minX = try XCTUnwrap(allPoints.map(\.x).min()), maxX = try XCTUnwrap(allPoints.map(\.x).max())
        let minY = try XCTUnwrap(allPoints.map(\.y).min()), maxY = try XCTUnwrap(allPoints.map(\.y).max())
        let span = max(maxX - minX, maxY - minY) * 1.12
        let origin = Vector2(x: (minX + maxX - span) * 0.5, y: (minY + maxY - span) * 0.5)

        try FileManager.default.createDirectory(at: outputBaseURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        for frame in frames {
            XCTAssertEqual(frame.vertices.count, asset.loops[0].count)
            let boundary = frame.vertices.map { Vector2(x: $0.x, y: $0.y) }
            let points = boundary.map { SIMD2(Float($0.x), Float($0.y)) }
            let center = boundary.reduce(Vector2.zero, +) / Double(boundary.count)

            // Same per-vertex stretch calculation as World2FixedScene.renderSnapshotBalloons(),
            // using the asset's unstretched edge lengths and its default scale of 1.
            var lambda = [Float](repeating: 1, count: asset.vertexCount)
            for loop in asset.loops {
                for i in loop.start..<(loop.start + loop.count) {
                    let prev = i == loop.start ? loop.start + loop.count - 1 : i - 1
                    let next = i + 1 == loop.start + loop.count ? loop.start : i + 1
                    let firstRest = asset.unstretchedEdgeLength[prev]
                    let secondRest = asset.unstretchedEdgeLength[i]
                    let first = (boundary[i] - boundary[prev]).length / firstRest
                    let second = (boundary[next] - boundary[i]).length / secondRest
                    lambda[i] = Float(min(max((first + second) * 0.5, 0), asset.lambdaMax))
                }
            }

            // Match product ordering: chambers first, then throats. Each shape parameter is
            // looked up from the saved mesh's area table using this frame's polygon area.
            let regions: [(String, [Int])] = asset.chambers.map { ($0.name, $0.vertexIDs) }
                + asset.throats.map { ($0.name, $0.vertexIDs) }
            let regionShape: [Float] = try regions.map { name, vertexIDs in
                guard let table = asset.areaTables.first(where: { $0.regionName == name }), vertexIDs.count >= 3 else {
                    throw NSError(domain: "Q82 render snapshot", code: 1,
                                  userInfo: [NSLocalizedDescriptionKey: "缺少\(name)面积表或有效区域边界"])
                }
                var twiceArea = 0.0
                for edge in vertexIDs.indices {
                    let a = boundary[vertexIDs[edge]]
                    let b = boundary[vertexIDs[(edge + 1) % vertexIDs.count]]
                    twiceArea += a.x * b.y - a.y * b.x
                }
                let area = abs(twiceArea) * 0.5
                guard area.isFinite, area > 0 else {
                    throw NSError(domain: "Q82 render snapshot", code: 2,
                                  userInfo: [NSLocalizedDescriptionKey: "\(name)物理面积无效"])
                }
                return Float(table.shapeParameter(forArea: area))
            }

            // Match product nozzle geometry from current boundary knot/lip points.
            let knot = asset.nozzle.knot, lips = asset.nozzle.lips
            guard knot.count == 2, lips.count == 2 else {
                throw NSError(domain: "Q82 render snapshot", code: 3,
                              userInfo: [NSLocalizedDescriptionKey: "网格缺少两点气嘴结口或唇口"])
            }
            let knotMid = (boundary[knot[0]] + boundary[knot[1]]) * 0.5
            let lipMid = (boundary[lips[0]] + boundary[lips[1]]) * 0.5
            let nozzleAxis = (lipMid - knotMid).normalized(or: asset.nozzle.axis)
            let lipWidth = (boundary[lips[0]] - boundary[lips[1]]).length
            // The boundary JSON has no gas-cell or interaction readback. These values only
            // satisfy renderer snapshot shape; pressure, moles, fill, species, tied state,
            // selection, contacts, and user color/layer are diagnostic placeholders.
            let snapshot = BalloonSnapshot(
                id: 1, shape: .notes, color: .ice, layer: .normal,
                vertices: points, loopSizes: asset.loops.map(\.count),
                lambdaPerVertex: lambda, regionShape: regionShape,
                nozzle: NozzleSnapshot(base: SIMD2(Float(knotMid.x), Float(knotMid.y)),
                                        axis: SIMD2(Float(nozzleAxis.x), Float(nozzleAxis.y)),
                                        isTied: true, lipWidth: Float(lipWidth)),
                contactNormals: [], isSelected: false, isGrabbed: false, isPinned: false,
                isAutoInflating: false, pressureDeltaPa: 0, totalMoles: 1, fillRatio: 1,
                dominantSpecies: .air, centroid: SIMD2(Float(center.x), Float(center.y)))
            XCTAssertTrue(renderer.render(texture: texture, balloons: [snapshot], windows: [],
                                          origin: origin, sizeMeters: Vector2(x: span, y: span)),
                          "piece \(frame.piece)应提交离屏Metal绘制")
            var bytes = [UInt8](repeating: 0, count: size * size * 4)
            bytes.withUnsafeMutableBytes { raw in
                texture.getBytes(raw.baseAddress!, bytesPerRow: size * 4,
                                 from: MTLRegionMake2D(0, 0, size, size), mipmapLevel: 0)
            }
            let provider = CGDataProvider(data: Data(bytes) as CFData)!
            let image = CGImage(width: size, height: size, bitsPerComponent: 8, bitsPerPixel: 32,
                                bytesPerRow: size * 4, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGBitmapInfo.byteOrder32Little.union(
                                    CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue)),
                                provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
            let png = try XCTUnwrap(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
            let path = URL(fileURLWithPath: "\(outputBaseURL.path)-\(frame.piece).png")
            try png.write(to: path)
            print("Q82_METAL_PNG piece=\(frame.piece) path=\(path.path) bytes=\(png.count)")
        }
    }
}
