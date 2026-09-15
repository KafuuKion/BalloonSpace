import AppKit
import Metal
import QuartzCore
import simd
import BalloonCore

/// Metal渲染管线（P3外围）：消费`BalloonMeshBuffers`与`BalloonRenderMesh`，把每显示器每层的气球画进对应的`CAMetalLayer`。
///
/// 口径（算法设计5.10、开发指引第6节）：顶点位置是米制世界坐标，在顶点着色器里按相机换算到NDC；
/// 逐顶点透明度由拉伸比给出（球皮厚度t = t0/λ²，越薄越透），边缘再压暗一档做出体积感；
/// 轮廓的Catmull-Rom细分在`BalloonRenderMesh`里完成（决策65、72）。光照留到P7。
final class BalloonRenderer {
    /// 与着色器里的`Uniforms`逐字节对应。
    private struct Uniforms {
        var originAndScale: SIMD4<Float>  // xy：该表面左下角的世界坐标（米）；zw：米到NDC的比例
        var color: SIMD4<Float>           // rgb：气球颜色；a：整体不透明度倍率
        /// 材质参数（IF-1）：x不透明度倍率、y边缘压暗下限、z中心提亮上限、w用户指定的透明度。
        var material: SIMD4<Float>
    }

    private struct ShapeResources {
        var mesh: BalloonRenderMesh
        var indexBuffer: MTLBuffer
        var indexCount: Int
    }

    private let device: MTLDevice
    private let queue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState
    /// 每形状的索引缓冲与细分网格（资产注册时建一次）。
    private var shapes: [String: ShapeResources] = [:]
    /// 每形状的资产（供`BalloonMeshBuffers.build`用）。
    private var assets: [String: BalloonMeshAsset] = [:]
    /// 复用的顶点暂存与GPU缓冲（每帧重写，避免每帧分配）。
    private var scratch: [BalloonMeshBuffers.Vertex] = []
    private var vertexBuffers: [MTLBuffer] = []
    private var bufferIndex = 0
    /// 上一帧的GPU耗时（秒），供性能记录用。
    private(set) var lastGPUSeconds: Double = 0
    /// 细分级别（决策65：一到两级）。
    var subdivisionLevel = 2
    /// 轮廓预平滑的遍数与权重（决策72：去掉颈根带末端的折角；插值样条本身穿过折角点，去不掉）。
    var smoothingPasses = 2
    var smoothingWeight: Float = 0.35

    static let shaderSource = """
    #include <metal_stdlib>
    using namespace metal;

    struct Uniforms {
        float4 originAndScale;
        float4 color;
        float4 material;
    };

    struct VertexIn {
        float2 position;
        float2 uv;
        float lambda;
        float boundaryDistance;
        float regionShape;
    };

    struct VertexOut {
        float4 position [[position]];
        float4 color;
    };

    vertex VertexOut balloonVertex(uint vid [[vertex_id]],
                                   const device VertexIn *vertices [[buffer(0)]],
                                   constant Uniforms &u [[buffer(1)]]) {
        VertexIn v = vertices[vid];
        float2 local = (v.position - u.originAndScale.xy) * u.originAndScale.zw;
        VertexOut out;
        out.position = float4(local * 2.0 - 1.0, 0.0, 1.0);
        // 球皮厚度t = t0 / λ²：越薄越透。λ_std≈4.35处约为0.6，极限处更透。
        float lambda = max(v.lambda, 1.0);
        float thickness = 1.0 / (lambda * lambda);
        float alpha = clamp(0.18 + 11.0 * thickness, 0.20, 0.92) * u.color.a * u.material.x;
        // 用户指定的透明度只作用于气球中间部分，轮廓边缘保持不透明（需求4.1.4.2）
        float centerness = clamp(v.boundaryDistance, 0.0, 1.0);
        alpha *= mix(1.0, u.material.w, centerness);
        alpha = clamp(alpha, 0.0, 1.0);
        // 边缘压暗：到边界距离越小越暗，做出鼓起的体积感（正式光照在P7）。上下限由材质给出。
        float shade = mix(u.material.y, u.material.z, centerness);
        out.color = float4(u.color.rgb * shade, alpha);
        return out;
    }

    fragment float4 balloonFragment(VertexOut in [[stage_in]]) {
        return float4(in.color.rgb * in.color.a, in.color.a);
    }
    """

    init?() {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { return nil }
        self.device = device
        self.queue = queue
        do {
            let library = try device.makeLibrary(source: BalloonRenderer.shaderSource, options: nil)
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name: "balloonVertex")
            descriptor.fragmentFunction = library.makeFunction(name: "balloonFragment")
            let attachment = descriptor.colorAttachments[0]!
            attachment.pixelFormat = .bgra8Unorm
            // 预乘alpha的source-over：片元已经乘好alpha
            attachment.isBlendingEnabled = true
            attachment.rgbBlendOperation = .add
            attachment.alphaBlendOperation = .add
            attachment.sourceRGBBlendFactor = .one
            attachment.sourceAlphaBlendFactor = .one
            attachment.destinationRGBBlendFactor = .oneMinusSourceAlpha
            attachment.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            self.pipeline = try device.makeRenderPipelineState(descriptor: descriptor)
        } catch {
            NSLog("BalloonRenderer: 管线创建失败 \\(error)")
            return nil
        }
    }

    /// 注册资产（`WorldCommand.registerMesh`同时做）：建一次细分网格与索引缓冲。
    func register(asset: BalloonMeshAsset) {
        let mesh = BalloonRenderMesh.build(asset: asset, level: subdivisionLevel)
        let bytes = mesh.indices.count * MemoryLayout<UInt32>.stride
        guard bytes > 0, let buffer = device.makeBuffer(bytes: mesh.indices, length: bytes, options: .storageModeShared) else { return }
        shapes[asset.shape] = ShapeResources(mesh: mesh, indexBuffer: buffer, indexCount: mesh.indices.count)
        assets[asset.shape] = asset
    }

    var registeredShapes: Set<String> { Set(assets.keys) }

    /// 材质到着色参数（需求4.1.4.2的四选一；正式光照在P7，这里只调不透明度与明暗曲线）。
    /// 返回(不透明度倍率, 边缘压暗下限, 中心提亮上限, 用户透明度)。
    static func materialParameters(_ material: String, alpha: Double) -> SIMD4<Float> {
        let a = Float(min(max(alpha, 0), 1))
        switch material {
        case "pearl":  return SIMD4(1.10, 0.80, 1.12, a)
        case "metal":  return SIMD4(1.35, 0.55, 1.25, a)
        case "matte":  return SIMD4(1.25, 0.88, 1.00, a)
        default:       return SIMD4(1.00, 0.72, 1.06, a)   // crystal
        }
    }

    /// 画一张表面：`balloons`是该显示器该层的气球，`origin`为表面左下角世界坐标（米），`sizeMeters`为表面尺寸（米）。
    /// 返回true表示提交了绘制（没有气球时不提交，省电）。
    @discardableResult
    func render(layer: CAMetalLayer, balloons: [BalloonSnapshot], windows: [WindowObstacle],
                origin: Vector2, sizeMeters: Vector2,
                connections: [(Vector2, Vector2)] = [], connectionHalfWidth: Double = 0.002) -> Bool {
        guard sizeMeters.x > 0, sizeMeters.y > 0, let drawable = layer.nextDrawable() else { return false }
        return draw(texture: drawable.texture, present: drawable, balloons: balloons, windows: windows,
                    origin: origin, sizeMeters: sizeMeters, connections: connections, connectionHalfWidth: connectionHalfWidth)
    }

    /// 离屏渲染（验证与预览用）：画到给定纹理，不present。
    @discardableResult
    func render(texture: MTLTexture, balloons: [BalloonSnapshot], windows: [WindowObstacle],
                origin: Vector2, sizeMeters: Vector2) -> Bool {
        draw(texture: texture, present: nil, balloons: balloons, windows: windows, origin: origin, sizeMeters: sizeMeters)
    }

    @discardableResult
    private func draw(texture: MTLTexture, present: MTLDrawable?, balloons: [BalloonSnapshot], windows: [WindowObstacle],
                      origin: Vector2, sizeMeters: Vector2, connections: [(Vector2, Vector2)] = [],
                      connectionHalfWidth: Double = 0.002) -> Bool {
        guard sizeMeters.x > 0, sizeMeters.y > 0 else { return false }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        pass.colorAttachments[0].storeAction = .store
        guard let commands = queue.makeCommandBuffer(), let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return false }
        encoder.setRenderPipelineState(pipeline)

        var uniforms = Uniforms(originAndScale: SIMD4(Float(origin.x), Float(origin.y),
                                                      Float(1.0 / sizeMeters.x), Float(1.0 / sizeMeters.y)),
                                color: SIMD4(1, 1, 1, 1),
                                material: BalloonRenderer.materialParameters("crystal", alpha: 1))
        var drew = false
        // 一帧一个顶点缓冲：所有气球的顶点先拼进暂存数组再一次上传，按偏移分别绘制。
        // 早先按气球轮转三个缓冲，一帧超过三只时后面的会覆盖前面还没被GPU读走的数据（既是竞态也白白上传）。
        scratch.removeAll(keepingCapacity: true)
        var draws: [(offset: Int, shape: String, color: SIMD4<Float>, material: SIMD4<Float>)] = []
        for b in balloons {
            guard let resources = shapes[b.shape.rawValue], let asset = assets[b.shape.rawValue] else { continue }
            guard b.vertices.count == asset.vertexCount else { continue }
            let offset = scratch.count
            let buffers = BalloonMeshBuffers.build(snapshot: b, asset: asset, windows: windows, indices: [])
            scratch.append(contentsOf: buffers.vertices)
            resources.mesh.smoothBoundary(&scratch, from: offset, passes: smoothingPasses, weight: smoothingWeight)
            resources.mesh.appendInserted(to: &scratch, from: offset)
            draws.append((offset, b.shape.rawValue,
                          SIMD4(Float(b.color.red), Float(b.color.green), Float(b.color.blue),
                                b.isSelected ? 1.0 : 0.94),
                          BalloonRenderer.materialParameters(b.color.material, alpha: b.color.alpha)))
        }
        if !draws.isEmpty {
            let stride = MemoryLayout<BalloonMeshBuffers.Vertex>.stride
            let bytes = scratch.count * stride
            if let vertexBuffer = buffer(forBytes: bytes) {
                scratch.withUnsafeBytes { raw in
                    vertexBuffer.contents().copyMemory(from: raw.baseAddress!, byteCount: bytes)
                }
                encoder.setVertexBuffer(vertexBuffer, offset: 0, index: 0)
                for d in draws {
                    guard let resources = shapes[d.shape] else { continue }
                    uniforms.color = d.color
                    uniforms.material = d.material
                    encoder.setVertexBufferOffset(d.offset * stride, index: 0)
                    encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
                    encoder.drawIndexedPrimitives(type: .triangle, indexCount: resources.indexCount,
                                                  indexType: .uint32, indexBuffer: resources.indexBuffer, indexBufferOffset: 0)
                }
                drew = true
            }
        }
        // 连接线（橡皮筋与气嘴绑定）：与气球同一管线，画成细长四边形
        if !connections.isEmpty {
            var lineVertices: [BalloonMeshBuffers.Vertex] = []
            lineVertices.reserveCapacity(connections.count * 6)
            for (a, b) in connections {
                let d = b - a
                let len = d.length
                if len < 1e-9 { continue }
                let n = Vector2(x: -d.y / len, y: d.x / len) * connectionHalfWidth
                let corners = [a + n, a - n, b + n, b - n]
                let quad = [0, 1, 2, 2, 1, 3].map { k -> BalloonMeshBuffers.Vertex in
                    BalloonMeshBuffers.Vertex(position: SIMD2(Float(corners[k].x), Float(corners[k].y)),
                                              uv: SIMD2(0, 0), lambda: 1, boundaryDistance: 1, regionShape: 0)
                }
                lineVertices.append(contentsOf: quad)
            }
            if !lineVertices.isEmpty {
                let bytes = lineVertices.count * MemoryLayout<BalloonMeshBuffers.Vertex>.stride
                if let vb = device.makeBuffer(bytes: lineVertices, length: bytes, options: .storageModeShared) {
                    uniforms.color = SIMD4(0.95, 0.95, 0.98, 0.75)
                    uniforms.material = BalloonRenderer.materialParameters("matte", alpha: 1)
                    encoder.setVertexBuffer(vb, offset: 0, index: 0)
                    encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
                    encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: lineVertices.count)
                    drew = true
                }
            }
        }
        encoder.endEncoding()
        commands.addCompletedHandler { [weak self] buffer in
            let gpu = buffer.gpuEndTime - buffer.gpuStartTime
            if gpu > 0 { self?.lastGPUSeconds = gpu }
        }
        if let present { commands.present(present) }
        commands.commit()
        if present == nil { commands.waitUntilCompleted() }
        return drew
    }

    /// 轮转使用的顶点缓冲（三重缓冲，避免与GPU读取冲突）。
    private func buffer(forBytes bytes: Int) -> MTLBuffer? {
        if vertexBuffers.count < 3 {
            guard let b = device.makeBuffer(length: Swift.max(bytes, 1 << 16), options: .storageModeShared) else { return nil }
            vertexBuffers.append(b)
            return b
        }
        bufferIndex = (bufferIndex + 1) % vertexBuffers.count
        if vertexBuffers[bufferIndex].length < bytes {
            guard let b = device.makeBuffer(length: bytes * 2, options: .storageModeShared) else { return nil }
            vertexBuffers[bufferIndex] = b
        }
        return vertexBuffers[bufferIndex]
    }
}
