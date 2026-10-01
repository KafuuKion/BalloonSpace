import AppKit
import Foundation
import Metal
import XCTest
import BalloonCore
@testable import BalloonSpace

/// Fixed asset geometry exercises the actual Metal shader without stepping a physics world.
/// Alpha references below are the existing edge contract and the unchanged lambda >= 3 contract.
final class DeflatedOpacityTests: XCTestCase {
    private let side = 512
    // Two 8-bit alpha steps cover target quantization and raster interpolation rounding.
    private let tolerance = 2.0 / 255.0
    private var root: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    }
    private struct Probe {
        var x: Int
        var y: Int
        var ids: [Int]
        var weights: [Double]
        var centerness: Double
    }
    private struct Scene {
        var asset: BalloonMeshAsset
        var mesh: BalloonRenderMesh
        var snapshot: BalloonSnapshot
        var vertices: [BalloonMeshBuffers.Vertex]
        var origin: Vector2
        var span: Double
        var probes: [Probe]
    }
    private func renderer() throws -> BalloonRenderer {
        guard let renderer = BalloonRenderer() else { throw XCTSkip("Metal设备不可用") }
        renderer.lightingGain = 0
        renderer.specularGain = 0
        return renderer
    }
    private func load(_ shape: BalloonShape) throws -> BalloonMeshAsset {
        try BalloonMeshAsset.load(Data(contentsOf: root.appendingPathComponent("Resources/meshes/\(shape.rawValue).balloonmesh")))
    }
    private func scene(_ renderer: BalloonRenderer, asset: BalloonMeshAsset, lambda: Float,
                       alpha: Double = 1, material: String = "crystal", pattern: String = "none") throws -> Scene {
        renderer.register(asset: asset)
        let points = asset.keyframes.standard.map { SIMD2(Float($0.x), Float($0.y)) }
        let color = BalloonColor(key: "fixed-opacity", red: 0.30, green: 0.65, blue: 0.90,
                                 alpha: alpha, material: material, pattern: pattern)
        let snapshot = BalloonSnapshot(id: 1, shape: try XCTUnwrap(BalloonShape(rawValue: asset.shape)), color: color, layer: .normal,
            vertices: points, loopSizes: asset.loops.map(\.count), lambdaPerVertex: Array(repeating: lambda, count: asset.vertexCount),
            regionShape: Array(repeating: 0, count: asset.chambers.count + asset.throats.count),
            nozzle: NozzleSnapshot(base: points[asset.nozzle.knot[0]], axis: SIMD2(0, -1), isTied: true, lipWidth: 0.01),
            contactNormals: [], isSelected: false, isGrabbed: false, isPinned: false, isAutoInflating: false,
            pressureDeltaPa: 0, totalMoles: 1, fillRatio: 1, dominantSpecies: .air, centroid: .zero)
        let mesh = BalloonRenderMesh.build(asset: asset, level: renderer.subdivisionLevel)
        let vertices = renderer.prepareGeometry(snapshot: snapshot, asset: asset, mesh: mesh, windows: []).vertices
        // A uniform render lambda must survive geometry preparation, including interior and inserted vertices.
        for vertex in vertices { XCTAssertEqual(vertex.lambda, min(lambda, Float(asset.lambdaMax)), accuracy: 0.0001, asset.shape) }
        let minX = Double(try XCTUnwrap(vertices.map { $0.position.x }.min()))
        let maxX = Double(try XCTUnwrap(vertices.map { $0.position.x }.max()))
        let minY = Double(try XCTUnwrap(vertices.map { $0.position.y }.min()))
        let maxY = Double(try XCTUnwrap(vertices.map { $0.position.y }.max()))
        let span = max(maxX - minX, maxY - minY) * 1.15
        let origin = Vector2(x: (minX + maxX - span) / 2, y: (minY + maxY - span) / 2)
        var probes: [Probe] = []
        func pixel(_ p: SIMD2<Float>) -> SIMD2<Double> {
            SIMD2((Double(p.x) - origin.x) / span * Double(side), (1 - (Double(p.y) - origin.y) / span) * Double(side))
        }
        for start in stride(from: 0, to: mesh.indices.count, by: 3) {
            let ids = (0..<3).map { Int(mesh.indices[start + $0]) }
            let triangle = ids.map { pixel(vertices[$0].position) }
            let middle = triangle.reduce(SIMD2<Double>.zero, +) / 3
            let x = Int(floor(middle.x)), y = Int(floor(middle.y))
            guard x >= 0, y >= 0, x < side, y < side else { continue }
            // The whole pixel lies in one triangle. All MSAA samples have full coverage and the
            // interpolation reference does not depend on the implementation's MSAA sample locations.
            let corners = [SIMD2(Double(x), Double(y)), SIMD2(Double(x + 1), Double(y)),
                           SIMD2(Double(x), Double(y + 1)), SIMD2(Double(x + 1), Double(y + 1))]
            guard corners.allSatisfy({ p in barycentric(p, triangle)?.allSatisfy { $0 >= 0 } == true }),
                  let weights = barycentric(SIMD2(Double(x) + 0.5, Double(y) + 0.5), triangle) else { continue }
            let cn = zip(ids, weights).reduce(0.0) { $0 + pow(Double(max(0, min(1, vertices[$1.0].boundaryDistance))), 0.45) * $1.1 }
            probes.append(Probe(x: x, y: y, ids: ids, weights: weights, centerness: cn))
        }
        probes.sort { $0.centerness < $1.centerness }
        XCTAssertFalse(probes.isEmpty, "\(asset.shape)必须有完整覆盖的球皮像素")
        return Scene(asset: asset, mesh: mesh, snapshot: snapshot, vertices: vertices, origin: origin, span: span, probes: probes)
    }
    private func barycentric(_ p: SIMD2<Double>, _ t: [SIMD2<Double>]) -> [Double]? {
        let a = t[1] - t[0], b = t[2] - t[0], q = p - t[0]
        let det = a.x * b.y - a.y * b.x
        guard abs(det) > 1e-10 else { return nil }
        let u = (q.x * b.y - q.y * b.x) / det
        let v = (a.x * q.y - a.y * q.x) / det
        return [1 - u - v, u, v]
    }
    private func render(_ renderer: BalloonRenderer, _ scene: Scene, label: String) throws -> [UInt8] {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: side, height: side, mipmapped: false)
        descriptor.storageMode = .shared
        descriptor.usage = [.renderTarget, .shaderRead]
        let texture = try XCTUnwrap(renderer.device.makeTexture(descriptor: descriptor))
        XCTAssertTrue(renderer.render(texture: texture, balloons: [scene.snapshot], windows: [], origin: scene.origin,
                                      sizeMeters: Vector2(x: scene.span, y: scene.span)))
        var bytes = [UInt8](repeating: 0, count: side * side * 4)
        bytes.withUnsafeMutableBytes { texture.getBytes($0.baseAddress!, bytesPerRow: side * 4, from: MTLRegionMake2D(0, 0, side, side), mipmapLevel: 0) }
        if let output = ProcessInfo.processInfo.environment["BALLOON_DEFLATED_OPACITY_OUTPUT_DIR"] {
            let directory = URL(fileURLWithPath: output)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let provider = try XCTUnwrap(CGDataProvider(data: Data(bytes) as CFData))
            let bitmap = CGBitmapInfo.byteOrder32Little.union(CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue))
            let image = try XCTUnwrap(CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: bitmap, provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
            let png = try XCTUnwrap(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
            try png.write(to: directory.appendingPathComponent("\(label).png"))
            // Same opaque white background for inspection, composited only from the Metal texture.
            RenderPreview.write(texture: texture, width: side, height: side, to: directory.appendingPathComponent("\(label)-white.png"))
            let rows: [[String: Any]] = scene.probes.map { ["x": $0.x, "y": $0.y, "centerness": $0.centerness, "alpha": pixelAlpha(bytes, $0), "edgeContract": reference(scene, $0, useEdgeOpacity: true), "standardContract": reference(scene, $0, useEdgeOpacity: false)] }
            let record: [String: Any] = ["label": label, "shape": scene.asset.shape, "lambda": scene.snapshot.lambdaPerVertex[0],
                "material": scene.snapshot.color.material, "pattern": scene.snapshot.color.pattern, "userAlpha": scene.snapshot.color.alpha,
                "side": side, "origin": [scene.origin.x, scene.origin.y], "span": scene.span, "probes": rows]
            try JSONSerialization.data(withJSONObject: record, options: [.sortedKeys, .prettyPrinted]).write(to: directory.appendingPathComponent("\(label).json"))
        }
        return bytes
    }
    private func pixelAlpha(_ bytes: [UInt8], _ probe: Probe) -> Double { Double(bytes[(probe.y * side + probe.x) * 4 + 3]) / 255 }
    private func reference(_ scene: Scene, _ probe: Probe, useEdgeOpacity: Bool) -> Double {
        var material = BalloonRenderer.materialParameters(scene.snapshot.color.material, alpha: scene.snapshot.color.alpha)
        if scene.snapshot.color.pattern != "none" { material.z = min(material.z * 1.25, material.y) }
        return zip(probe.ids, probe.weights).reduce(0) { result, entry in
            let vertex = scene.vertices[entry.0]
            let lambda = max(Double(vertex.lambda), 1)
            let base = min(max(0.18 + 11 / (lambda * lambda), 0.20), 1) * 0.94 * Double(material.x)
            let cn = pow(Double(min(max(vertex.boundaryDistance, 0), 1)), 0.45)
            let opacity = useEdgeOpacity ? Double(material.y) : Double(material.y) * (1 - cn) + Double(material.z) * cn
            let user = 1 + (Double(material.w) - 1) * cn
            return result + min(max(base * opacity * user, 0), 1) * entry.1
        }
    }
    func testLowStretchCrystalCenterUsesExistingEdgeOpacityForEveryShape() throws {
        let renderer = try renderer()
        for shape in BalloonShape.allCases {
            for pattern in ["none", "agate", "cloud"] {
                let scene = try scene(renderer, asset: load(shape), lambda: 1, pattern: pattern)
                let bytes = try render(renderer, scene, label: "low-\(shape.rawValue)-\(pattern)")
                let center = try XCTUnwrap(scene.probes.last)
                let edge = try XCTUnwrap(scene.probes.first)
                // Nonzero centerness ensures the old constant crystal center multiplier is a real red control.
                XCTAssertGreaterThan(center.centerness, edge.centerness, shape.rawValue)
                XCTAssertEqual(pixelAlpha(bytes, center), reference(scene, center, useEdgeOpacity: true), accuracy: tolerance, "\(shape.rawValue)/\(pattern)低拉伸中心应使用已有边缘遮盖力")
                XCTAssertEqual(pixelAlpha(bytes, edge), reference(scene, edge, useEdgeOpacity: true), accuracy: tolerance, shape.rawValue)
                try assertHolesRemainTransparent(scene, bytes)
            }
        }
    }
    func testLowStretchCenterStillHonorsUserAlpha() throws {
        let renderer = try renderer()
        for shape in BalloonShape.allCases {
            let asset = try load(shape)
            let half = try scene(renderer, asset: asset, lambda: 1, alpha: 0.5)
            let full = try scene(renderer, asset: asset, lambda: 1)
            let bytesHalf = try render(renderer, half, label: "low-half-\(shape.rawValue)")
            let bytesFull = try render(renderer, full, label: "low-full-\(shape.rawValue)")
            let center = try XCTUnwrap(half.probes.last)
            let edge = try XCTUnwrap(half.probes.first)
            XCTAssertEqual(pixelAlpha(bytesHalf, center), reference(half, center, useEdgeOpacity: true), accuracy: tolerance, shape.rawValue)
            XCTAssertEqual(pixelAlpha(bytesHalf, edge), reference(half, edge, useEdgeOpacity: true), accuracy: tolerance, shape.rawValue)
            XCTAssertLessThan(pixelAlpha(bytesHalf, center), pixelAlpha(bytesFull, center) - tolerance, "用户透明度仍应降低球皮中心遮盖力")
        }
    }
    func testStretchTransitionIsContinuousAndRestoresStandardCenter() throws {
        let renderer = try renderer()
        let asset = try load(.round)
        let lambdas: [Float] = [1.349, 1.35, 1.351] + (1...32).map { 1.35 + Float($0) * 1.65 / 33 } + [2.999, 3, 3.001]
        var previous: (lambda: Float, alpha: Double)?
        var firstAlpha = 0.0
        for (index, lambda) in lambdas.enumerated() {
            let scene = try scene(renderer, asset: asset, lambda: lambda)
            let bytes = try render(renderer, scene, label: "transition-\(index)")
            let center = try XCTUnwrap(scene.probes.last)
            let alpha = pixelAlpha(bytes, center)
            if index == 0 { firstAlpha = alpha }
            if let previous {
                let material = BalloonRenderer.materialParameters("crystal", alpha: 1)
                // Below 3.001, the existing thickness alpha curve is saturated. The derivative
                // bound is thus the existing edge-center gap times smoothstep's maximum slope.
                let bound = 0.94 * Double(material.y - material.z) * 1.5 / 1.65 * Double(lambda - previous.lambda) + tolerance
                XCTAssertLessThanOrEqual(abs(alpha - previous.alpha), bound, "lambda=\(lambda)不能跳变")
                XCTAssertLessThanOrEqual(alpha, previous.alpha + tolerance, "lambda升高时不能反向增加中心遮盖力")
            }
            previous = (lambda, alpha)
            if lambda >= 3 { XCTAssertEqual(alpha, reference(scene, center, useEdgeOpacity: false), accuracy: tolerance) }
        }
        XCTAssertGreaterThan(firstAlpha, try XCTUnwrap(previous).alpha + tolerance, "低拉伸与标准态不能继续使用同一中心倍率")
    }
    func testStandardMaterialsAndPatternsKeepExistingAlphaContract() throws {
        let renderer = try renderer()
        let round = try load(.round)
        for material in ["crystal", "pearl", "matte", "metal"] {
            for pattern in ["none", "agate", "cloud"] {
                for lambda: Float in [3, 4.35] {
                    let scene = try scene(renderer, asset: round, lambda: lambda, alpha: 0.5, material: material, pattern: pattern)
                    let bytes = try render(renderer, scene, label: "standard-\(material)-\(pattern)-\(lambda)")
                    for probe in scene.probes {
                        XCTAssertEqual(pixelAlpha(bytes, probe), reference(scene, probe, useEdgeOpacity: false), accuracy: tolerance, "\(material)/\(pattern)/\(lambda) @ \(probe.x),\(probe.y)")
                    }
                }
            }
        }
        for shape in BalloonShape.allCases {
            let scene = try scene(renderer, asset: load(shape), lambda: 4.35, pattern: "agate")
            let bytes = try render(renderer, scene, label: "standard-agate-\(shape.rawValue)")
            for probe in scene.probes { XCTAssertEqual(pixelAlpha(bytes, probe), reference(scene, probe, useEdgeOpacity: false), accuracy: tolerance, shape.rawValue) }
            try assertHolesRemainTransparent(scene, bytes)
        }
    }
    func testLowStretchMaterialsWithNoPositiveEdgeGapKeepExistingAlpha() throws {
        let renderer = try renderer()
        let asset = try load(.round)
        for material in ["matte", "metal"] {
            for pattern in ["none", "agate", "cloud"] {
                let scene = try scene(renderer, asset: asset, lambda: 1, alpha: 0.5, material: material, pattern: pattern)
                let bytes = try render(renderer, scene, label: "low-unchanged-\(material)-\(pattern)")
                for probe in scene.probes { XCTAssertEqual(pixelAlpha(bytes, probe), reference(scene, probe, useEdgeOpacity: false), accuracy: tolerance, material) }
            }
        }
    }
    private func assertHolesRemainTransparent(_ scene: Scene, _ bytes: [UInt8]) throws {
        for loop in scene.asset.loops where loop.kind == .hole {
            let polygon = (loop.start..<(loop.start + loop.count)).map { scene.vertices[$0].position }
            func inside(_ p: SIMD2<Float>) -> Bool {
                var result = false
                for i in polygon.indices {
                    let a = polygon[i], b = polygon[(i + 1) % polygon.count]
                    if (a.y > p.y) != (b.y > p.y), p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x { result.toggle() }
                }
                return result
            }
            var count = 0
            // Check a lattice in the actual hole polygon, with a full pixel of clearance.
            for y in stride(from: 2, to: side - 2, by: 8) {
                for x in stride(from: 2, to: side - 2, by: 8) {
                    let corners = [(x - 1, y - 1), (x + 2, y - 1), (x - 1, y + 2), (x + 2, y + 2)]
                    guard corners.allSatisfy({ corner in
                        inside(SIMD2(Float(scene.origin.x + Double(corner.0) / Double(side) * scene.span),
                                     Float(scene.origin.y + (1 - Double(corner.1) / Double(side)) * scene.span)))
                    }) else { continue }
                    XCTAssertEqual(bytes[(y * side + x) * 4 + 3], 0, "\(scene.asset.shape)孔内像素\(x),\(y)必须透明")
                    count += 1
                }
            }
            XCTAssertGreaterThan(count, 0, "每个孔都必须取得实际内部像素")
        }
    }
}
