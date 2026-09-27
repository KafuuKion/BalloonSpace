import AppKit
import CoreGraphics
import Foundation
import Metal
import XCTest
import BalloonCore
import BalloonMeshKit
@testable import BalloonSpace

/// Independent offscreen rendering of saved Q82 physical boundary points.
/// This is not a live app frame or interactive product acceptance.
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
        let inputURL = root.appendingPathComponent("\(phase)/data/q82-product-scale-boundary.json")
        let meshURL = root.appendingPathComponent(".claude/worktrees/v2-neck-chain-2026-09-26/data/investigations/rehaul-2026-09/behavior-prototype/neck-chain-7shapes-2026-09-26/assets/notes/notes.balloonmesh")
        let outputURL = root.appendingPathComponent("\(phase)/screenshots")
        let input = try JSONDecoder().decode(BoundaryFile.self, from: Data(contentsOf: inputURL))
        let asset = try BalloonMeshAsset.load(Data(contentsOf: meshURL))
        XCTAssertEqual(input.frames.map(\.piece), [0, 60, 120])
        XCTAssertEqual(input.boundaryCount, asset.vertexCount)
        renderer.register(asset: asset)

        let size = 960
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: size, height: size, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .shared
        let texture = try XCTUnwrap(device.makeTexture(descriptor: descriptor))
        let allPoints = input.frames.flatMap(\.vertices)
        let minX = try XCTUnwrap(allPoints.map(\.x).min()), maxX = try XCTUnwrap(allPoints.map(\.x).max())
        let minY = try XCTUnwrap(allPoints.map(\.y).min()), maxY = try XCTUnwrap(allPoints.map(\.y).max())
        let span = max(maxX - minX, maxY - minY) * 1.12
        let origin = Vector2(x: (minX + maxX - span) * 0.5, y: (minY + maxY - span) * 0.5)

        try FileManager.default.createDirectory(at: outputURL, withIntermediateDirectories: true)
        for frame in input.frames {
            XCTAssertEqual(frame.vertices.count, asset.loops[0].count)
            let points = frame.vertices.map { SIMD2(Float($0.x), Float($0.y)) }
            let center = points.reduce(SIMD2<Float>.zero, +) / Float(points.count)
            let nozzlePoints = asset.nozzle.knot.map { points[$0] }
            let nozzleBase = nozzlePoints.reduce(SIMD2<Float>.zero, +) / Float(nozzlePoints.count)
            let snapshot = BalloonSnapshot(
                id: 1, shape: .notes, color: .ice, layer: .normal,
                vertices: points, loopSizes: asset.loops.map(\.count),
                lambdaPerVertex: Array(repeating: 1, count: points.count), regionShape: [0],
                nozzle: NozzleSnapshot(base: nozzleBase,
                                        axis: SIMD2(Float(asset.nozzle.axis.x), Float(asset.nozzle.axis.y)),
                                        isTied: true, lipWidth: 0.008),
                contactNormals: [], isSelected: false, isGrabbed: false, isPinned: false,
                isAutoInflating: false, pressureDeltaPa: 0, totalMoles: 1, fillRatio: 1,
                dominantSpecies: .air, centroid: center)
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
            let path = outputURL.appendingPathComponent("q82-notes-metal-boundary-\(frame.piece).png")
            try png.write(to: path)
            print("Q82_METAL_PNG piece=\(frame.piece) path=\(path.path) bytes=\(png.count)")
        }
    }
}
