// MARK: pixels / normals / timing (merged into RenderLightHarness.swift)
extension RenderLightHarness {
    static let ppm = 900.0
    static let side = 768

    static func makeRenderer(_ c: Catalog, float: Bool) throws -> BalloonRenderer {
        guard let r = BalloonRenderer() else { throw NSError(domain: "rl", code: 2) }
        for a in c.renderAssets { r.register(asset: a) }
        r.floatReferenceLighting = float
        return r
    }

    static func texture(_ device: MTLDevice) -> MTLTexture {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: side, height: side, mipmapped: false)
        d.storageMode = .shared; d.usage = [.renderTarget, .shaderRead]
        return device.makeTexture(descriptor: d)!
    }

    static func renderBytes(_ r: BalloonRenderer, _ b: BalloonSnapshot, _ tex: MTLTexture, _ origin: Vector2) -> [UInt8] {
        let size = Vector2(x: Double(side) / ppm, y: Double(side) / ppm)
        r.render(texture: tex, balloons: [b], windows: [], origin: origin, sizeMeters: size)
        var bytes = [UInt8](repeating: 0, count: side * side * 4)
        tex.getBytes(&bytes, bytesPerRow: side * 4, from: MTLRegionMake2D(0, 0, side, side), mipmapLevel: 0)
        return bytes
    }

    static let materials: [(String, BalloonColor)] = [
        ("crystal", BalloonColor(key: "rl-crystal", red: 0.55, green: 0.78, blue: 0.95)),
        ("metal", BalloonColor(key: "rl-metal", red: 0.85, green: 0.18, blue: 0.22, material: "metal")),
        ("pearl", BalloonColor(key: "rl-pearl", red: 0.95, green: 0.85, blue: 0.55, material: "pearl")),
    ]

    struct Stats {
        var hist = [Int](repeating: 0, count: 256)
        var covered = 0, frames = 0
        var lapExcessMax = 0, lapExcessOver2 = 0
        var worstFrame = "", worstDiff = 0
        mutating func merge(_ o: Stats) {
            for i in 0..<256 { hist[i] += o.hist[i] }
            covered += o.covered; frames += o.frames
            lapExcessMax = max(lapExcessMax, o.lapExcessMax); lapExcessOver2 += o.lapExcessOver2
            if o.worstDiff > worstDiff { worstDiff = o.worstDiff; worstFrame = o.worstFrame }
        }
        var maxDiff: Int { hist.lastIndex { $0 > 0 } ?? 0 }
        func percentile(_ q: Double) -> Int {
            let target = Double(covered) * q
            var acc = 0
            for i in 0..<256 { acc += hist[i]; if Double(acc) >= target { return i } }
            return 255
        }
        var over1: Int { hist[2...].reduce(0, +) }
        var over4: Int { hist[5...].reduce(0, +) }
        func line(_ label: String) -> String {
            String(format: "%@ frames %d covered px %d: max %d/255, p99.9 %d/255, p99.99 %d/255, >1/255: %d (%.2e), >4/255: %d; laplacian excess max %d/255, px with excess >2/255: %d; worst %@",
                   label, frames, covered, maxDiff, percentile(0.999), percentile(0.9999), over1, Double(over1) / Double(max(covered, 1)), over4,
                   lapExcessMax, lapExcessOver2, worstFrame)
        }
    }

    static func compare(_ a: [UInt8], _ b: [UInt8], into s: inout Stats, label: String) -> [UInt8] {
        var diffImage = [UInt8](repeating: 0, count: side * side)
        var worst = 0
        a.withUnsafeBufferPointer { a in b.withUnsafeBufferPointer { b in
            for p in 0..<(side * side) {
                let o = p * 4
                guard a[o + 3] > 0 || b[o + 3] > 0 else { continue }
                var d = 0
                for k in 0..<4 { d = max(d, abs(Int(a[o + k]) - Int(b[o + k]))) }
                s.hist[d] += 1; s.covered += 1
                diffImage[p] = UInt8(d)
                worst = max(worst, d)
            }
            // second differences: new must not be rougher than old
            for y in 1..<(side - 1) {
                for x in 1..<(side - 1) {
                    let o = (y * side + x) * 4
                    guard a[o + 3] > 0 || b[o + 3] > 0 else { continue }
                    var la = 0, lb = 0
                    for k in 0..<4 {
                        for (dl, dr) in [(-4, 4), (-side * 4, side * 4)] {
                            la = max(la, abs(Int(a[o + dl + k]) + Int(a[o + dr + k]) - 2 * Int(a[o + k])))
                            lb = max(lb, abs(Int(b[o + dl + k]) + Int(b[o + dr + k]) - 2 * Int(b[o + k])))
                        }
                    }
                    let ex = lb - la
                    if ex > s.lapExcessMax { s.lapExcessMax = ex }
                    if ex > 2 { s.lapExcessOver2 += 1 }
                }
            }
        }}
        s.frames += 1
        if worst > s.worstDiff { s.worstDiff = worst; s.worstFrame = label }
        return diffImage
    }

    static func writeCrop(_ a: [UInt8], _ b: [UInt8], centre: SIMD2<Float>, origin: Vector2, url: URL) {
        let half = 48, zoom = 4
        let cx = Int((Double(centre.x) - origin.x) * ppm), cy = side - 1 - Int((Double(centre.y) - origin.y) * ppm)
        let w = 2 * half * zoom
        var out = [UInt8](repeating: 255, count: w * 3 * w * 4)
        for py in 0..<(2 * half) {
            for px in 0..<(2 * half) {
                let sx = cx - half + px, sy = cy - half + py
                guard sx >= 0, sy >= 0, sx < side, sy < side else { continue }
                let o = (sy * side + sx) * 4
                var d = 0
                for k in 0..<3 { d = max(d, abs(Int(a[o + k]) - Int(b[o + k]))) }
                for panel in 0..<3 {
                    // BGRA premultiplied over white
                    var rgb: (Int, Int, Int)
                    if panel == 2 { let v = min(255, d * 32); rgb = (255 - v, 255 - v, 255) }
                    else {
                        let s = panel == 0 ? a : b
                        let al = Int(s[o + 3])
                        rgb = (Int(s[o + 2]) + (255 - al), Int(s[o + 1]) + (255 - al), Int(s[o]) + (255 - al))
                        rgb = (min(rgb.0, 255), min(rgb.1, 255), min(rgb.2, 255))
                    }
                    for zy in 0..<zoom { for zx in 0..<zoom {
                        let X = panel * w + px * zoom + zx, Y = py * zoom + zy
                        let q = (Y * w * 3 + X) * 4
                        out[q] = UInt8(rgb.0); out[q + 1] = UInt8(rgb.1); out[q + 2] = UInt8(rgb.2); out[q + 3] = 255
                    }}
                }
            }
        }
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let provider = CGDataProvider(data: Data(out) as CFData),
              let image = CGImage(width: w * 3, height: w, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 3 * 4, space: cs,
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: provider,
                                  decode: nil, shouldInterpolate: false, intent: .defaultIntent),
              let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(dest, image, nil)
        CGImageDestinationFinalize(dest)
    }

    struct NormalStats {
        var frames = 0
        var maxEdgeOld: Float = 0, maxEdgeNew: Float = 0, maxEdgeExcess: Float = 0, edgeExcessAt = ""
        var maxStepOld: Float = 0, maxStepNew: Float = 0, maxStepExcess: Float = 0, stepExcessAt = ""
        var maxNormalDiff: Float = 0, normalDiffAt = ""
        mutating func merge(_ o: NormalStats) {
            frames += o.frames
            maxEdgeOld = max(maxEdgeOld, o.maxEdgeOld); maxEdgeNew = max(maxEdgeNew, o.maxEdgeNew)
            if o.maxEdgeExcess > maxEdgeExcess { maxEdgeExcess = o.maxEdgeExcess; edgeExcessAt = o.edgeExcessAt }
            maxStepOld = max(maxStepOld, o.maxStepOld); maxStepNew = max(maxStepNew, o.maxStepNew)
            if o.maxStepExcess > maxStepExcess { maxStepExcess = o.maxStepExcess; stepExcessAt = o.stepExcessAt }
            if o.maxNormalDiff > maxNormalDiff { maxNormalDiff = o.maxNormalDiff; normalDiffAt = o.normalDiffAt }
        }
        func line(_ label: String) -> String {
            String(format: "%@ frames %d: |n_new-n_old| max %.2e (%@); mesh-edge jump old max %.4f new max %.4f, excess max %.2e (%@); frame-to-frame step old max %.4f new max %.4f, excess max %.2e (%@)",
                   label, frames, Double(maxNormalDiff), normalDiffAt, Double(maxEdgeOld), Double(maxEdgeNew), Double(maxEdgeExcess), edgeExcessAt,
                   Double(maxStepOld), Double(maxStepNew), Double(maxStepExcess), stepExcessAt)
        }
    }

    static func runPixels(_ c: Catalog, families: [String], out: URL) throws {
        let old = try makeRenderer(c, float: false), new = try makeRenderer(c, float: true)
        let texA = texture(old.device), texB = texture(new.device)
        let crops = out.appendingPathComponent("crops", isDirectory: true)
        try FileManager.default.createDirectory(at: crops, withIntermediateDirectories: true)
        var total = Stats(), totalN = NormalStats()
        var report = ""
        for fam in families {
            let shape = BalloonShape(rawValue: fam)!
            let asset = c.renderAssets.first { $0.shape == fam }!
            let mesh = BalloonRenderMesh.build(asset: asset, level: old.subdivisionLevel)
            let frames = try familySequence(shape, c)
            var edges = Set<UInt64>()
            for t in asset.interior.triangles { for k in 0..<3 { let a = t[k], b = t[(k + 1) % 3]; edges.insert(UInt64(min(a, b)) << 32 | UInt64(max(a, b))) } }
            let edgeList = edges.map { (Int($0 >> 32), Int($0 & 0xffffffff)) }
            var famStats = Stats(), famN = NormalStats()
            var matStats = [String: Stats]()
            var prevOld: [SIMD2<Float>]? = nil, prevNew: [SIMD2<Float>]? = nil
            var phaseCount = [String: Int]()
            for (fi, fr) in frames.enumerated() {
                let gOld = old.prepareGeometry(snapshot: fr.balloon, asset: asset, mesh: mesh, windows: [])
                let gNew = new.prepareGeometry(snapshot: fr.balloon, asset: asset, mesh: mesh, windows: [])
                let nOld = gOld.vertices.map(\.inPlaneNormal), nNew = gNew.vertices.map(\.inPlaneNormal)
                var ns = NormalStats(); ns.frames = 1
                let at = "\(fam) f\(fi) \(fr.phase)"
                for i in nOld.indices {
                    let d = simd_length(nOld[i] - nNew[i])
                    if d > ns.maxNormalDiff { ns.maxNormalDiff = d; ns.normalDiffAt = at + " v\(i)" }
                }
                for (a, b) in edgeList where a < nOld.count && b < nOld.count {
                    let eo = simd_length(nOld[a] - nOld[b]), en = simd_length(nNew[a] - nNew[b])
                    ns.maxEdgeOld = max(ns.maxEdgeOld, eo); ns.maxEdgeNew = max(ns.maxEdgeNew, en)
                    if en - eo > ns.maxEdgeExcess { ns.maxEdgeExcess = en - eo; ns.edgeExcessAt = at + " e\(a)-\(b)" }
                }
                if let po = prevOld, let pn = prevNew, po.count == nOld.count {
                    for i in nOld.indices {
                        let so = simd_length(nOld[i] - po[i]), sn = simd_length(nNew[i] - pn[i])
                        ns.maxStepOld = max(ns.maxStepOld, so); ns.maxStepNew = max(ns.maxStepNew, sn)
                        if sn - so > ns.maxStepExcess { ns.maxStepExcess = sn - so; ns.stepExcessAt = at + " v\(i)" }
                    }
                }
                prevOld = nOld; prevNew = nNew
                famN.merge(ns)
                // pixels
                let b0 = fr.balloon
                let xs = b0.vertices.map(\.x), ys = b0.vertices.map(\.y)
                let centre = Vector2(x: Double(xs.min()! + xs.max()!) / 2, y: Double(ys.min()! + ys.max()!) / 2)
                let origin = Vector2(x: centre.x - Double(side) / ppm / 2, y: centre.y - Double(side) / ppm / 2)
                phaseCount[fr.phase, default: 0] += 1
                let cropThis = phaseCount[fr.phase] == 12 || (fr.phase == "deflate" && phaseCount[fr.phase] == 170)
                for (mname, color) in materials {
                    var b = b0; b.color = color
                    let A = renderBytes(old, b, texA, origin), B = renderBytes(new, b, texB, origin)
                    var s = Stats()
                    _ = compare(A, B, into: &s, label: "\(at) \(mname)")
                    matStats[mname, default: Stats()].merge(s)
                    famStats.merge(s)
                    if cropThis && mname != "pearl" {
                        var spots: [(String, SIMD2<Float>)] = []
                        if let nz = asset.nozzle.vertices.first, nz < b0.vertices.count { spots.append(("knot", b0.vertices[nz])) }
                        // most concave outer-boundary vertex
                        let n0 = b0.loopSizes[0]
                        var worstTurn: Float = 0, worstV = 0
                        for i in 0..<n0 {
                            let p = b0.vertices[(i + n0 - 1) % n0], q = b0.vertices[i], r = b0.vertices[(i + 1) % n0]
                            let e1 = q - p, e2 = r - q
                            let cr = (e1.x * e2.y - e1.y * e2.x) / max(simd_length(e1) * simd_length(e2), 1e-12)
                            if cr < worstTurn { worstTurn = cr; worstV = i }
                        }
                        spots.append(("concave", b0.vertices[worstV]))
                        if b0.loopSizes.count > 1 { spots.append(("hole", b0.vertices[n0])) }
                        for (sname, p) in spots {
                            writeCrop(A, B, centre: p, origin: origin,
                                      url: crops.appendingPathComponent("\(fam)-\(fr.phase)-f\(fi)-\(mname)-\(sname).png"))
                        }
                    }
                }
            }
            for (mname, _) in materials { let l = matStats[mname]!.line("  \(fam) \(mname)"); print(l); report += l + "\n" }
            let l1 = famStats.line("\(fam) all"), l2 = famN.line("\(fam) normals")
            print(l1); print(l2); report += l1 + "\n" + l2 + "\n"
            total.merge(famStats); totalN.merge(famN)
        }
        let l1 = total.line("ALL pixels"), l2 = totalN.line("ALL normals")
        print(l1); print(l2); report += l1 + "\n" + l2 + "\n"
        var histLine = "histogram (diff: count):"
        for i in 0..<256 where total.hist[i] > 0 { histLine += " \(i):\(total.hist[i])" }
        print(histLine); report += histLine + "\n"
        try report.write(to: out.appendingPathComponent("pixels-report.txt"), atomically: true, encoding: .utf8)
    }

    static func threadNanos() -> UInt64 { clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) }

    static func runTiming(_ c: Catalog, counts: [Int], frames: Int, out: URL) throws {
        var report = ""
        let rounds = Int(env["BS_RL_ROUNDS"] ?? "3")!
        for n in counts {
            let seq = try crowdSequence(n, c, frames: frames)
            var prepOld: [Double] = [], prepNew: [Double] = [], drawOld: [Double] = [], drawNew: [Double] = []
            for round in 0..<rounds {
                let old = try makeRenderer(c, float: false), new = try makeRenderer(c, float: true)
                let texA = texture(old.device), texB = texture(new.device)
                let meshes = Dictionary(uniqueKeysWithValues: c.renderAssets.map { ($0.shape, BalloonRenderMesh.build(asset: $0, level: old.subdivisionLevel)) })
                let assets = Dictionary(uniqueKeysWithValues: c.renderAssets.map { ($0.shape, $0) })
                let size = Vector2(x: Double(side) / ppm, y: Double(side) / ppm)
                // geometry only (the part this change touches), then the whole draw call
                for (fi, balloons) in seq.enumerated() {
                    let order: [(BalloonRenderer, Bool)] = (fi + round) % 2 == 0 ? [(old, false), (new, true)] : [(new, true), (old, false)]
                    for (r, isNew) in order {
                        let t0 = threadNanos()
                        for b in balloons { _ = r.prepareGeometry(snapshot: b, asset: assets[b.shape.rawValue]!, mesh: meshes[b.shape.rawValue]!, windows: []) }
                        let dt = Double(threadNanos() - t0) / 1e6
                        if isNew { prepNew.append(dt) } else { prepOld.append(dt) }
                    }
                }
                let old2 = try makeRenderer(c, float: false), new2 = try makeRenderer(c, float: true)
                for (fi, balloons) in seq.enumerated() {
                    let order: [(BalloonRenderer, MTLTexture, Bool)] = (fi + round) % 2 == 0 ? [(old2, texA, false), (new2, texB, true)] : [(new2, texB, true), (old2, texA, false)]
                    for (r, tex, isNew) in order {
                        let t0 = threadNanos()
                        r.render(texture: tex, balloons: balloons, windows: [], origin: Vector2(x: 0, y: 0), sizeMeters: size * 4)
                        let dt = Double(threadNanos() - t0) / 1e6
                        if isNew { drawNew.append(dt) } else { drawOld.append(dt) }
                    }
                }
            }
            func summary(_ v: [Double]) -> String {
                let s = v.sorted()
                return String(format: "mean %.3f median %.3f p90 %.3f", s.reduce(0, +) / Double(s.count), s[s.count / 2], s[s.count * 9 / 10])
            }
            var load = [Double](repeating: 0, count: 3); getloadavg(&load, 3)
            let line = String(format: "%2d balloons (%d frames x %d rounds, load avg %.1f %.1f %.1f): prepareGeometry CPU ms/frame old %@ | new %@; whole render() thread CPU ms/frame old %@ | new %@",
                              n, seq.count, rounds, load[0], load[1], load[2], summary(prepOld), summary(prepNew), summary(drawOld), summary(drawNew))
            print(line); report += line + "\n"
        }
        try report.write(to: out.appendingPathComponent("timing-report.txt"), atomically: true, encoding: .utf8)
    }
}
