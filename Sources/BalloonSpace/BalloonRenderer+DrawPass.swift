import AppKit
import Metal
import QuartzCore
import simd
import BalloonCore

/// Metal渲染管线（P3外围）：消费`BalloonMeshBuffers`与`BalloonRenderMesh`，把每显示器每层的气球画进对应的`CAMetalLayer`。
///
/// 口径（算法设计5.10、开发指引第6节）：顶点位置是米制世界坐标，在顶点着色器里按相机换算到NDC；
/// 逐顶点透明度由拉伸比给出（球皮厚度t = t0/λ²，越薄越透），边缘再压暗一档做出体积感；

extension BalloonRenderer {
    /// 画一张表面：`balloons`是该显示器该层的气球，`origin`为表面左下角世界坐标（米），`sizeMeters`为表面尺寸（米）。
    /// 返回true表示提交了绘制（没有气球时不提交，省电）。
    @discardableResult
    func render(layer: CAMetalLayer, balloons: [BalloonSnapshot], windows: [WindowObstacle],
                origin: Vector2, sizeMeters: Vector2,
                connections: [ConnectionLine] = [], connectionHalfWidth: Double = 0.002,
                glows: [(a: Vector2, b: Vector2, halfWidth: Double, color: SIMD4<Float>)] = [],
                presentationMetrics: PresentationCadenceMeter? = nil) -> Bool {
        guard sizeMeters.x > 0, sizeMeters.y > 0, let drawable = layer.nextDrawable() else { return false }
        return draw(texture: drawable.texture, present: drawable, balloons: balloons, windows: windows,
                    origin: origin, sizeMeters: sizeMeters, connections: connections,
                    connectionHalfWidth: connectionHalfWidth, glows: glows, presentationMetrics: presentationMetrics)
    }

    /// 离屏渲染（验证与预览用）：画到给定纹理，不present。
    @discardableResult
    func render(texture: MTLTexture, balloons: [BalloonSnapshot], windows: [WindowObstacle],
                origin: Vector2, sizeMeters: Vector2,
                connections: [ConnectionLine] = [], connectionHalfWidth: Double = 0.002,
                glows: [(a: Vector2, b: Vector2, halfWidth: Double, color: SIMD4<Float>)] = [],
                glowOutwardFraction: Double = BalloonRenderer.spotOutwardFraction) -> Bool {
        draw(texture: texture, present: nil, balloons: balloons, windows: windows,
             origin: origin, sizeMeters: sizeMeters,
             connections: connections, connectionHalfWidth: connectionHalfWidth, glows: glows,
             glowOutwardFraction: glowOutwardFraction)
    }

    @discardableResult
    func draw(texture: MTLTexture, present: MTLDrawable?, balloons: [BalloonSnapshot], windows: [WindowObstacle],
                      origin: Vector2, sizeMeters: Vector2, connections: [ConnectionLine] = [],
                      connectionHalfWidth: Double = 0.002,
                      glows: [(a: Vector2, b: Vector2, halfWidth: Double, color: SIMD4<Float>)] = [],
                      glowOutwardFraction: Double = BalloonRenderer.spotOutwardFraction,
                      presentationMetrics: PresentationCadenceMeter? = nil) -> Bool {
        guard sizeMeters.x > 0, sizeMeters.y > 0 else { return false }
        ensureInkTexture()
        let patternSettings = patternOverlaySettings ?? .current
        let sampleCount = patternSettings.antialiasSampleCount > 1 ? 4 : 1
        let edrTarget = texture.pixelFormat == .rgba16Float

        var uniforms = Uniforms(originAndScale: SIMD4(Float(origin.x), Float(origin.y),
                                                      Float(1.0 / sizeMeters.x), Float(1.0 / sizeMeters.y)),
                                color: SIMD4(1, 1, 1, 1),
                                colorB: SIMD4(1, 1, 1, 1),
                                material: BalloonRenderer.materialParameters("crystal", alpha: 1),
                                centerAndLights: SIMD4(0, 0, 0, 0),
                                extra: SIMD4(0, 0, 0, 0),
                                surfaceA: SIMD4(40, 0.62, 8, 0.13),
                                surfaceB: SIMD4(3, 0.18, 0, 0),
                                patternA: .zero, patternB: .zero, patternC: .zero,
                                overlayInfo: .zero,
                                overlayPlacement: (.zero, .zero, .zero, .zero),
                                overlayShape: (.zero, .zero, .zero, .zero),
                                overlayTint: (.zero, .zero, .zero, .zero),
                                tint0: .zero, tint1: .zero, tint2: .zero,
                                lightPositions: BalloonRenderer.emptyLightSlots,
                                lightColors: BalloonRenderer.emptyLightSlots,
                                liquidOrigins: (.zero, .zero, .zero, .zero, .zero, .zero),
                                liquidNormals: (.zero, .zero, .zero, .zero, .zero, .zero))

        scratch.removeAll(keepingCapacity: true)
        selectionScratch.removeAll(keepingCapacity: true)
        connectionScratch.removeAll(keepingCapacity: true)
        glowScratch.removeAll(keepingCapacity: true)
        wetOutletScratch.removeAll(keepingCapacity: true)
        r141ReferenceContourIndices.removeAll(keepingCapacity: true)

        var draws: [(offset: Int, shape: String, selected: Bool, color: SIMD4<Float>, id: BalloonID,
                     surface: MaterialSurface, pattern: PatternSurface,
                     center: SIMD2<Float>, decor: BalloonDecor,
                     lights: [(position: SIMD2<Float>, radius: Float, intensity: Float, color: SIMD3<Float>)],
                     liquidSurfaces: [LiquidSurfaceSnapshot]?, liquidSeal: SIMD4<Float>,
                     wetOutletOffset: Int?)] = []
        var outlineBalloons: [(outline: BalloonSnapshot, widthSource: BalloonSnapshot)] = []
        let lightSourceRadii = interBalloonLightingEnabled && lightingGain > 0 && maxLightsPerBalloon > 0 && balloons.count > 2
            ? balloons.map(BalloonRenderer.equivalentRadius) : nil
        let preparedGeometries = prepareGeometries(balloons, windows: windows)
        for (balloonIndex, b) in balloons.enumerated() {
            guard shapes[b.shape.rawValue] != nil, let asset = assets[b.shape.rawValue] else { continue }
            guard b.vertices.count == asset.vertexCount, let geometry = preparedGeometries[balloonIndex] else { continue }
            guard geometry.renderFailure == nil else { return false }
            let offset = scratch.count
            scratch.append(contentsOf: geometry.vertices)
            if b.isSelected {
                var outline = b
                outline.vertices = geometry.outlineVertices
                outline.loopSizes = geometry.outlineLoopSizes
                outlineBalloons.append((outline, b))
            }
            let rgba = SIMD4(Float(b.color.red), Float(b.color.green), Float(b.color.blue),
                             b.isSelected ? Float(1.0) : Float(0.94))
            var surface = BalloonRenderer.materialSurface(b.color.material, alpha: b.color.alpha)
            let seed = b.decor == BalloonDecor.none ? BalloonRenderer.patternSeed(for: b.id)
                                                    : BalloonRenderer.patternSeed(fromDecorSeed: b.decor.seed)
            let pattern = BalloonRenderer.patternSurface(b.color.pattern, base: rgba, seed: seed,
                                                        uvCentre: uvCentres[b.shape.rawValue] ?? SIMD2(0.5, 0.5))
            if pattern.isPatterned {
                surface.opacity.z = Swift.min(surface.opacity.z * 1.25, surface.opacity.y)
            }
            let liquidSurfaces = liquidSurfaceVisible ? b.liquidSurfaces : nil
            var wetOffset: Int? = nil
            if liquidSurfaces?.isEmpty == false, let seal = sharedWetSealVertexIndices[b.id] {
                guard let polygon = ReferenceInteriorSampling.sharedWetOutlet(vertices: b.vertices, asset: asset, seal: seal) else {
                    return false
                }
                let byteBase = wetOutletScratch.count * MemoryLayout<SIMD2<Float>>.stride
                wetOutletScratch.append(SIMD2<Float>(Float(polygon.count), 0))
                wetOutletScratch.append(contentsOf: polygon)
                wetOffset = byteBase
            }
            draws.append((offset, b.shape.rawValue, b.isSelected, rgba, b.id, surface, pattern,
                          b.areaCentroid, b.decor,
                          lights(for: b, among: balloons, sourceRadii: lightSourceRadii), liquidSurfaces,
                          liquidSurfaces?.isEmpty == false ? ReferenceInteriorSampling.liquidSeal(vertices: b.vertices, asset: asset, effectiveIndices: sharedWetSealVertexIndices[b.id]) : .zero,
                          wetOffset))
        }

        // Build selection-mask CPU vertices & scissor regions before acquiring in-flight semaphore.
        struct SelectionMaskJob {
            var scissor: MTLScissorRect
            var layerRanges: [(color: SIMD4<Float>, colorB: SIMD4<Float>, start: Int, count: Int)]
            var sampleTransform: SIMD4<Float>
            var balloonColor: SIMD4<Float>
            var cropOrigin: SIMD2<Float>
            var cropInvSize: SIMD2<Float>
        }
        var selectionJobs: [SelectionMaskJob] = []
        if !outlineBalloons.isEmpty {
            selectionJobs.reserveCapacity(outlineBalloons.count)
            for pair in outlineBalloons {
                let solid = BalloonRenderer.selectionBandWidth(pair.widthSource, fraction: BalloonRenderer.selectionOuterBandFraction,
                                                               minimum: connectionHalfWidth)
                let glowWidth = BalloonRenderer.selectionBandWidth(pair.widthSource, fraction: BalloonRenderer.selectionGlowFraction,
                                                                   minimum: connectionHalfWidth * 3)
                let innerWidth = BalloonRenderer.selectionBandWidth(pair.widthSource, fraction: BalloonRenderer.selectionInnerBandFraction,
                                                                    minimum: connectionHalfWidth)
                let s0 = selectionScratch.count
                let gVerts = BalloonRenderer.selectionBand(pair.outline, width: glowWidth, side: -1, from: solid, fadeOutward: true)
                selectionScratch.append(contentsOf: gVerts)
                let s1 = selectionScratch.count
                let oVerts = BalloonRenderer.selectionBand(pair.outline, width: solid, side: -1)
                selectionScratch.append(contentsOf: oVerts)
                let s2 = selectionScratch.count
                let iVerts = BalloonRenderer.selectionBand(pair.outline, width: innerWidth, side: 1)
                selectionScratch.append(contentsOf: iVerts)
                let totalCount = selectionScratch.count - s0
                guard totalCount > 0 else { continue }
                var minX = Float.greatestFiniteMagnitude, maxX = -Float.greatestFiniteMagnitude
                var minY = Float.greatestFiniteMagnitude, maxY = -Float.greatestFiniteMagnitude
                for k in s0..<selectionScratch.count {
                    let p = selectionScratch[k].position
                    minX = Swift.min(minX, p.x); maxX = Swift.max(maxX, p.x)
                    minY = Swift.min(minY, p.y); maxY = Swift.max(maxY, p.y)
                }
                let x0 = Swift.max(0, Swift.min(texture.width - 1, Int(floor((Double(minX) - origin.x) / sizeMeters.x * Double(texture.width))) - 1))
                let x1 = Swift.max(x0 + 1, Swift.min(texture.width, Int(ceil((Double(maxX) - origin.x) / sizeMeters.x * Double(texture.width))) + 1))
                let y0 = Swift.max(0, Swift.min(texture.height - 1, Int(floor((origin.y + sizeMeters.y - Double(maxY)) / sizeMeters.y * Double(texture.height))) - 1))
                let y1 = Swift.max(y0 + 1, Swift.min(texture.height, Int(ceil((origin.y + sizeMeters.y - Double(minY)) / sizeMeters.y * Double(texture.height))) + 1))
                let scissor = MTLScissorRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
                let cropOrigin = SIMD2<Float>(Float(origin.x + Double(x0) / Double(texture.width) * sizeMeters.x),
                                              Float(origin.y + Double(texture.height - y1) / Double(texture.height) * sizeMeters.y))
                let cropInvSize = SIMD2<Float>(Float(Double(texture.width) / (Double(scissor.width) * sizeMeters.x)),
                                               Float(Double(texture.height) / (Double(scissor.height) * sizeMeters.y)))
                selectionJobs.append(SelectionMaskJob(
                    scissor: scissor,
                    layerRanges: [
                        (SIMD4(1, 0, 0, Float(BalloonRenderer.selectionGlowAlpha)), SIMD4(1, 0, 0, 0), s0, gVerts.count),
                        (SIMD4(0, 1, 0, Float(BalloonRenderer.selectionOuterAlpha)), SIMD4(0, 1, 0, Float(BalloonRenderer.selectionOuterAlpha)), s1, oVerts.count),
                        (SIMD4(0, 0, 1, Float(BalloonRenderer.selectionInnerAlpha)), SIMD4(0, 0, 1, Float(BalloonRenderer.selectionInnerAlpha)), s2, iVerts.count)
                    ],
                    sampleTransform: SIMD4(Float(x0) / Float(texture.width), Float(y0) / Float(texture.height),
                                           Float(texture.width) / Float(scissor.width), Float(texture.height) / Float(scissor.height)),
                    balloonColor: SIMD4(Float(pair.outline.color.red), Float(pair.outline.color.green), Float(pair.outline.color.blue), 1),
                    cropOrigin: cropOrigin,
                    cropInvSize: cropInvSize
                ))
            }
        }

        // Build connection and glow vertices into reusable CPU scratch buffers.
        var lineRanges: [(a: SIMD4<Float>, b: SIMD4<Float>, start: Int, count: Int)] = []
        if !connections.isEmpty {
            for line in connections {
                let start = connectionScratch.count
                connectionScratch.append(contentsOf: BalloonRenderer.polylineBand(line.points, halfWidth: connectionHalfWidth))
                let n = connectionScratch.count - start
                if n > 0 { lineRanges.append((line.colorA, line.colorB, start, n)) }
            }
        }
        var spotRanges: [(color: SIMD4<Float>, start: Int, count: Int)] = []
        if !glows.isEmpty {
            for glow in glows {
                let axis = glow.b - glow.a
                let length = axis.length
                guard length > 1e-6, glow.halfWidth > 1e-6 else { continue }
                let tangent = axis * (1.0 / length)
                let normal = Vector2(x: -tangent.y, y: tangent.x)
                let start = glowScratch.count
                let outward = glow.halfWidth * glowOutwardFraction
                glowScratch.append(contentsOf:
                    BalloonRenderer.spotMesh(center: (glow.a + glow.b) * 0.5, tangent: tangent, normal: normal,
                                             halfLength: length * 0.5, depth: glow.halfWidth, outward: outward))
                let count = glowScratch.count - start
                if count > 0 { spotRanges.append((glow.color, start, count)) }
            }
        }

        // Compute aligned byte slices for the single per-frame arena upload.
        func align16(_ v: Int) -> Int { (v + 15) & ~15 }
        let vStride = MemoryLayout<BalloonMeshBuffers.Vertex>.stride
        let balloonBytes = align16(scratch.count * vStride)
        let selectionBytes = align16(selectionScratch.count * vStride)
        let connectionBytes = align16(connectionScratch.count * vStride)
        let glowBytes = align16(glowScratch.count * vStride)
        let wetBytes = align16(wetOutletScratch.count * MemoryLayout<SIMD2<Float>>.stride)
        let selectionBase = balloonBytes
        let connectionBase = selectionBase + selectionBytes
        let glowBase = connectionBase + connectionBytes
        let wetBase = glowBase + glowBytes
        let totalArenaBytes = wetBase + wetBytes

        inFlightSemaphore.wait()
        let currentSlot = ringSlot
        ringSlot = (ringSlot + 1) % 3
        var committed = false
        defer {
            if !committed { inFlightSemaphore.signal() }
        }

        var arenaAllocations = 0
        var arenaBuffer: MTLBuffer? = nil
        if totalArenaBytes > 0 {
            if let existing = ringBuffers[currentSlot], existing.length >= totalArenaBytes {
                arenaBuffer = existing
            } else {
                let allocLen = Swift.max(totalArenaBytes * 2, 1 << 20)
                guard let created = device.makeBuffer(length: allocLen, options: .storageModeShared) else { return false }
                ringBuffers[currentSlot] = created
                arenaBuffer = created
                arenaAllocations += 1
            }
            if let buf = arenaBuffer {
                let dst = buf.contents()
                if !scratch.isEmpty {
                    scratch.withUnsafeBytes { raw in
                        dst.copyMemory(from: raw.baseAddress!, byteCount: scratch.count * vStride)
                    }
                }
                if !selectionScratch.isEmpty {
                    selectionScratch.withUnsafeBytes { raw in
                        dst.advanced(by: selectionBase).copyMemory(from: raw.baseAddress!, byteCount: selectionScratch.count * vStride)
                    }
                }
                if !connectionScratch.isEmpty {
                    connectionScratch.withUnsafeBytes { raw in
                        dst.advanced(by: connectionBase).copyMemory(from: raw.baseAddress!, byteCount: connectionScratch.count * vStride)
                    }
                }
                if !glowScratch.isEmpty {
                    glowScratch.withUnsafeBytes { raw in
                        dst.advanced(by: glowBase).copyMemory(from: raw.baseAddress!, byteCount: glowScratch.count * vStride)
                    }
                }
                if !wetOutletScratch.isEmpty {
                    wetOutletScratch.withUnsafeBytes { raw in
                        dst.advanced(by: wetBase).copyMemory(from: raw.baseAddress!, byteCount: wetOutletScratch.count * MemoryLayout<SIMD2<Float>>.stride)
                    }
                }
            }
        }
        lastFrameBufferAllocations = arenaAllocations

        guard let commands = queue.makeCommandBuffer() else { return false }
        var drew = false

        // 1) Render cropped selection masks FIRST (before opening mainPass) so mainPass stays single-pass .memoryless MSAA!
        var preparedMasks: [PreparedSelectionMask] = []
        if !selectionJobs.isEmpty, let buf = arenaBuffer {
            preparedMasks.reserveCapacity(selectionJobs.count)
            for (maskIdx, job) in selectionJobs.enumerated() {
                guard let textures = selectionMaskTextures(ringSlot: currentSlot, maskIndex: maskIdx,
                                                           width: job.scissor.width, height: job.scissor.height,
                                                           sampleCount: sampleCount) else { continue }
                let maskPass = MTLRenderPassDescriptor()
                if let multisampleMask = textures.multisample {
                    maskPass.colorAttachments[0].texture = multisampleMask
                    maskPass.colorAttachments[0].resolveTexture = textures.resolve
                    maskPass.colorAttachments[0].storeAction = .multisampleResolve
                } else {
                    maskPass.colorAttachments[0].texture = textures.resolve
                    maskPass.colorAttachments[0].storeAction = .store
                }
                maskPass.colorAttachments[0].loadAction = .clear
                maskPass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
                guard let maskEncoder = commands.makeRenderCommandEncoder(descriptor: maskPass) else { return false }
                maskEncoder.setViewport(MTLViewport(originX: 0, originY: 0,
                                                    width: Double(job.scissor.width),
                                                    height: Double(job.scissor.height),
                                                    znear: 0, zfar: 1))
                maskEncoder.setRenderPipelineState(textures.multisample == nil ? selectionMaskPipeline : selectionMaskPipeline4x)
                maskEncoder.setVertexBuffer(buf, offset: selectionBase, index: 0)
                var maskUniforms = uniforms
                maskUniforms.makeNeutral()
                maskUniforms.originAndScale = SIMD4(job.cropOrigin.x, job.cropOrigin.y, job.cropInvSize.x, job.cropInvSize.y)
                for layer in job.layerRanges where layer.count > 0 {
                    maskUniforms.color = layer.color
                    maskUniforms.colorB = layer.colorB
                    maskEncoder.setVertexBufferOffset(selectionBase + layer.start * vStride, index: 0)
                    maskEncoder.setVertexBytes(&maskUniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
                    maskEncoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: layer.count)
                }
                maskEncoder.endEncoding()
                let scaleX = Float(job.scissor.width) / Float(max(1, textures.width))
                let scaleY = Float(job.scissor.height) / Float(max(1, textures.height))
                let scaledTransform = SIMD4(
                    job.sampleTransform.x, job.sampleTransform.y,
                    job.sampleTransform.z * scaleX, job.sampleTransform.w * scaleY
                )
                preparedMasks.append(PreparedSelectionMask(texture: textures.resolve, destinationScissor: job.scissor,
                                                           sampleTransform: scaledTransform, color: job.balloonColor))
                drew = true
            }
        }

        // 2) Single main render pass using .memoryless 4x MSAA resolving directly to `texture`.
        let mainPass = MTLRenderPassDescriptor()
        let useMS: Bool
        if sampleCount > 1, let ms = multisampleTexture(matching: texture, sampleCount: sampleCount) {
            useMS = true
            mainPass.colorAttachments[0].texture = ms
            mainPass.colorAttachments[0].resolveTexture = texture
            mainPass.colorAttachments[0].storeAction = .multisampleResolve
        } else {
            useMS = false
            mainPass.colorAttachments[0].texture = texture
            mainPass.colorAttachments[0].storeAction = .store
        }
        mainPass.colorAttachments[0].loadAction = .clear
        mainPass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: mainPass) else { return false }

        if !draws.isEmpty, let buf = arenaBuffer {
            encoder.setRenderPipelineState(edrTarget ? (useMS ? pipelineEDR4x : pipelineEDR)
                                                     : (useMS ? pipelineSDR4x : pipelineSDR))
            encoder.setVertexBuffer(buf, offset: 0, index: 0)
            if let ink = inkTextures { encoder.setFragmentTexture(ink, index: 0) }
            var emptyWetOutlet = SIMD2<Float>.zero
            for d in draws {
                guard let resources = shapes[d.shape] else { continue }
                encoder.setFragmentTexture(resources.liquidRegionTexture, index: 1)
                uniforms.color = d.color
                uniforms.colorB = d.color
                uniforms.material = d.surface.opacity
                uniforms.surfaceA = d.surface.surfaceA
                uniforms.surfaceB = d.surface.surfaceB
                uniforms.patternA = d.pattern.patternA
                uniforms.patternB = d.pattern.patternB
                uniforms.patternC = d.pattern.patternC
                if edrTarget { uniforms.patternC.w = 1 }
                uniforms.tint0 = d.pattern.tints.0
                uniforms.tint0.w = sparkleHighlightsEnabled ? 1 : 0
                uniforms.tint1 = d.pattern.tints.1
                uniforms.tint2 = d.pattern.tints.2
                var liquidOrigins = (SIMD4<Float>.zero, SIMD4<Float>.zero, SIMD4<Float>.zero,
                                     SIMD4<Float>.zero, SIMD4<Float>.zero, SIMD4<Float>.zero)
                var liquidNormals = liquidOrigins
                if liquidSurfaceVisible, let surfaces = d.liquidSurfaces {
                    withUnsafeMutableBytes(of: &liquidOrigins) { originRaw in
                        withUnsafeMutableBytes(of: &liquidNormals) { normalRaw in
                            let origins = originRaw.bindMemory(to: SIMD4<Float>.self)
                            let normals = normalRaw.bindMemory(to: SIMD4<Float>.self)
                            for surface in surfaces where surface.region >= 0 && surface.region < 6 {
                                origins[surface.region] = SIMD4(surface.origin.x, surface.origin.y, surface.waveAmplitude, 1)
                                normals[surface.region] = SIMD4(surface.normal.x, surface.normal.y, surface.waveLength, surface.fillFraction)
                            }
                        }
                    }
                }
                if liquidSurfaceVisible, sharedWetPlaneEnabled, sharedWetSealVertexIndices[d.id] != nil,
                   let first = d.liquidSurfaces?.first,
                   d.liquidSurfaces?.allSatisfy({ $0.origin == first.origin && $0.normal == first.normal &&
                       $0.waveAmplitude == first.waveAmplitude && $0.waveLength == first.waveLength &&
                       $0.fillFraction == first.fillFraction }) == true {
                    liquidOrigins.0 = SIMD4(first.origin.x, first.origin.y, first.waveAmplitude, 2)
                    liquidNormals.0 = SIMD4(first.normal.x, first.normal.y, first.waveLength, first.fillFraction)
                }
                uniforms.liquidOrigins = liquidOrigins
                uniforms.liquidNormals = liquidNormals
                uniforms.liquidSeal = d.liquidSeal
                if let wetOff = d.wetOutletOffset {
                    encoder.setFragmentBuffer(buf, offset: wetBase + wetOff, index: 2)
                } else {
                    encoder.setFragmentBytes(&emptyWetOutlet, length: MemoryLayout<SIMD2<Float>>.stride, index: 2)
                }
                let overlays = resolvedOverlays(shape: d.shape, decor: d.decor, balloonColor: d.color)
                if overlays.isEmpty {
                    uniforms.overlayInfo = .zero
                } else {
                    let bbox = bboxAspects[d.shape] ?? 1
                    uniforms.overlayInfo = SIMD4(Float(Swift.min(overlays.count, 4)),
                                                 patternSettings.inkCoverage, bbox,
                                                 patternSettings.stretchFade)
                    var place = (SIMD4<Float>.zero, SIMD4<Float>.zero, SIMD4<Float>.zero, SIMD4<Float>.zero)
                    var shape4 = (SIMD4<Float>.zero, SIMD4<Float>.zero, SIMD4<Float>.zero, SIMD4<Float>.zero)
                    var tint4 = (SIMD4<Float>.zero, SIMD4<Float>.zero, SIMD4<Float>.zero, SIMD4<Float>.zero)
                    let centre = uvCentres[d.shape] ?? SIMD2(0.5, 0.5)
                    let curvature = d.decor == BalloonDecor.none
                        ? Double(BalloonRenderer.overlayCurvatureForTesting)
                        : Double(patternSettings.curvature)
                    withUnsafeMutableBytes(of: &place) { rp in
                        withUnsafeMutableBytes(of: &shape4) { rs in
                            withUnsafeMutableBytes(of: &tint4) { rt in
                                let p = rp.bindMemory(to: SIMD4<Float>.self)
                                let q = rs.bindMemory(to: SIMD4<Float>.self)
                                let t = rt.bindMemory(to: SIMD4<Float>.self)
                                for (i, o) in overlays.enumerated() where i < 4 {
                                    let k = Float(CurvedSurfaceMapping.stretch(
                                        boundaryDistance: Double(o.boundaryDistance), curvature: curvature))
                                    let arc = centre + (o.anchor - centre) * k
                                    let halfU = o.halfWidth * k
                                    let halfV = halfU / Swift.max(o.imageAspect, 1e-4)
                                    p[i] = SIMD4(arc.x, arc.y, halfU, o.rotation)
                                    q[i] = SIMD4(halfV, Float(o.slice), o.opacity, Float(o.tintMode))
                                    t[i] = o.tint
                                }
                            }
                        }
                    }
                    uniforms.overlayPlacement = place
                    uniforms.overlayShape = shape4
                    uniforms.overlayTint = tint4
                }
                uniforms.centerAndLights = SIMD4(d.center.x, d.center.y, Float(d.lights.count),
                                                 lightingGain * BalloonRenderer.diffuseGainAtFullSlider)
                uniforms.extra = SIMD4(d.surface.opacity.x * specularGain * d.surface.specularScale,
                                       BalloonRenderer.keyLightDirection.x,
                                       BalloonRenderer.keyLightDirection.y, d.selected ? 1 : 0)
                uniforms.opticalGrid = .zero; uniforms.opticalFrame = .zero
                uniforms.pressureVisualHeight = pressureVisualHeightRequests[d.id]?.uniform(now: ProcessInfo.processInfo.systemUptime) ?? .zero
                var positions = BalloonRenderer.emptyLightSlots
                var colors = BalloonRenderer.emptyLightSlots
                withUnsafeMutableBytes(of: &positions) { rawP in
                    withUnsafeMutableBytes(of: &colors) { rawC in
                        let p = rawP.bindMemory(to: SIMD4<Float>.self)
                        let c = rawC.bindMemory(to: SIMD4<Float>.self)
                        for (i, light) in d.lights.enumerated() where i < 8 {
                            p[i] = SIMD4(light.position.x, light.position.y, light.radius, light.intensity)
                            c[i] = SIMD4(light.color.x, light.color.y, light.color.z, 0)
                        }
                    }
                }
                uniforms.lightPositions = positions
                uniforms.lightColors = colors
                encoder.setVertexBufferOffset(d.offset * vStride, index: 0)
                encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
                encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
                let contour = r141ReferenceContourIndices[d.id]
                encoder.drawIndexedPrimitives(type: .triangle, indexCount: contour?.count ?? resources.indexCount,
                                              indexType: .uint32, indexBuffer: contour?.buffer ?? resources.indexBuffer, indexBufferOffset: 0)
            }
            drew = true
        }

        // Composite selection masks inside the SAME single mainPass!
        if !preparedMasks.isEmpty {
            encoder.setRenderPipelineState(edrTarget ? (useMS ? selectionCompositeEDR4x : selectionCompositeEDR)
                                                     : (useMS ? selectionCompositeSDR4x : selectionCompositeSDR))
            var compositeUniforms = uniforms
            compositeUniforms.makeNeutral()
            for mask in preparedMasks {
                encoder.setScissorRect(mask.destinationScissor)
                compositeUniforms.color = mask.color
                compositeUniforms.patternA = mask.sampleTransform
                encoder.setVertexBytes(&compositeUniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
                encoder.setFragmentBytes(&compositeUniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
                encoder.setFragmentTexture(mask.texture, index: 2)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            }
            encoder.setScissorRect(MTLScissorRect(x: 0, y: 0, width: texture.width, height: texture.height))
        }

        // Draw connections and window glows inside the SAME single mainPass using lightweight flatEffect PSOs!
        if (!lineRanges.isEmpty || !spotRanges.isEmpty), let buf = arenaBuffer {
            encoder.setRenderPipelineState(edrTarget ? (useMS ? flatEffectEDR4x : flatEffectEDR)
                                                     : (useMS ? flatEffectSDR4x : flatEffectSDR))
            encoder.setVertexBuffer(buf, offset: 0, index: 0)
            uniforms.makeNeutral()
            for r in lineRanges {
                uniforms.color = r.a
                uniforms.colorB = r.b
                encoder.setVertexBufferOffset(connectionBase + r.start * vStride, index: 0)
                encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: r.count)
                drew = true
            }
            if !spotRanges.isEmpty {
                uniforms.material = SIMD4(1, 0, 1, 1)
                for r in spotRanges {
                    uniforms.color = r.color
                    uniforms.colorB = r.color
                    encoder.setVertexBufferOffset(glowBase + r.start * vStride, index: 0)
                    encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
                    encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: r.count)
                    drew = true
                }
            }
        }

        encoder.endEncoding()
        let presentsDrawable = present != nil
        let sem = inFlightSemaphore
        commands.addCompletedHandler { [weak self] buffer in
            sem.signal()
            self?.recordGPUCompletion(buffer.gpuEndTime - buffer.gpuStartTime,
                                      onscreen: presentsDrawable && buffer.status == .completed)
        }
        if let present {
            if let meter = presentationMetrics {
                meter.recordSubmission()
                present.addPresentedHandler { drawable in
                    meter.recordPresented(time: drawable.presentedTime)
                }
            }
            commands.present(present)
        }
        let clearsEmptyFrame = balloons.isEmpty && connections.isEmpty && glows.isEmpty
        if present == nil && pipelineObservationEnabled { pipelineOffscreenCompletion = nil }
        commands.commit()
        committed = true
        if present == nil {
            commands.waitUntilCompleted()
            if pipelineObservationEnabled {
                pipelineOffscreenCompletion = (CACurrentMediaTime(), (drew || clearsEmptyFrame) && commands.status == .completed)
            }
            recordGPUCompletion(commands.gpuEndTime - commands.gpuStartTime, onscreen: false)
        }
        return drew || (clearsEmptyFrame && (present != nil || commands.status == .completed))
    }

    func selectionMaskTextures(ringSlot: Int, maskIndex: Int, width: Int, height: Int, sampleCount: Int) -> SelectionMaskTextures? {
        while selectionMasksBySlot[ringSlot].count <= maskIndex { selectionMasksBySlot[ringSlot].append(nil) }
        // Bucket to 64 px multiples so small drag/deformation scissor jitter never reallocates 2 MTLTextures per frame.
        let bucketW = max(64, (width + 63) & ~63)
        let bucketH = max(64, (height + 63) & ~63)
        if let existing = selectionMasksBySlot[ringSlot][maskIndex],
           existing.sampleCount == sampleCount,
           existing.width >= width, existing.height >= height,
           existing.width <= bucketW * 2, existing.height <= bucketH * 2 {
            return existing
        }
        let resolveDescriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm,
                                                                           width: bucketW, height: bucketH, mipmapped: false)
        resolveDescriptor.usage = [.renderTarget, .shaderRead]
        resolveDescriptor.storageMode = .private
        guard let resolve = device.makeTexture(descriptor: resolveDescriptor) else { return nil }
        var multisample: MTLTexture?
        if sampleCount > 1 {
            let descriptor = MTLTextureDescriptor()
            descriptor.textureType = .type2DMultisample
            descriptor.pixelFormat = .rgba8Unorm
            descriptor.width = bucketW
            descriptor.height = bucketH
            descriptor.sampleCount = sampleCount
            descriptor.storageMode = device.supportsFamily(.apple1) ? .memoryless : .private
            descriptor.usage = [.renderTarget]
            guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
            multisample = texture
        }
        let textures = SelectionMaskTextures(resolve: resolve, multisample: multisample,
                                             width: bucketW, height: bucketH, sampleCount: sampleCount)
        selectionMasksBySlot[ringSlot][maskIndex] = textures
        return textures
    }

    func multisampleTexture(matching resolveTarget: MTLTexture, sampleCount: Int) -> MTLTexture? {
        let key = MultisampleKey(width: resolveTarget.width, height: resolveTarget.height,
                                 format: resolveTarget.pixelFormat, sampleCount: sampleCount)
        if let existing = multisampleCache[key] {
            return existing
        }
        let descriptor = MTLTextureDescriptor()
        descriptor.textureType = .type2DMultisample
        descriptor.pixelFormat = resolveTarget.pixelFormat
        descriptor.width = resolveTarget.width
        descriptor.height = resolveTarget.height
        descriptor.sampleCount = sampleCount
        descriptor.storageMode = device.supportsFamily(.apple1) ? .memoryless : .private
        descriptor.usage = [.renderTarget]
        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        if multisampleCache.count >= 8 { multisampleCache.removeAll(keepingCapacity: true) }
        multisampleCache[key] = texture
        return texture
    }
}

