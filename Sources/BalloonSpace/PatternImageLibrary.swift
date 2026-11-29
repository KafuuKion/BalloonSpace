import AppKit
import CoreGraphics
import ImageIO
import Metal
import UniformTypeIdentifiers

/// 图案图像库（需求1下半，方案见`docs/pattern-overlay-design.md` §2，决策176）。
///
/// 用户导入的透明底图像进这个**全局库**，气球类型配置只引用库里的条目（`id`）。
/// 三条理由（方案§2.1）：同一张图通常要给多个类型用，复制多份既费内存又让改图变成改N处；
/// 库里才有地方放「单色判定」这类导入时算一次的统计量；删图时能报出还有谁在用它。
struct PatternImage: Identifiable, Codable, Equatable {
    var id: UUID
    /// 用户可改的名称（需求原文「允许为每类气球配置每个叠加图像的名称」）。
    var name: String
    /// 原图像素尺寸，界面显示与高宽比修正都要用。
    var pixelWidth: Int
    var pixelHeight: Int
    /// 图像内容的sha256，用来认出「同一张图重复导入」。
    var sha256: String
    /// 是否**单色**（所有不透明像素的色相集中在一处）。
    /// 单色图可以整张换色（用alpha当蒙版重新上色），多色图只能原色或乘色（方案§4.1）。
    var isMonochrome: Bool
    /// 是否带alpha通道。不带的会被印成一个矩形贴片，界面要提示。
    var hasAlpha: Bool

    init(id: UUID = UUID(), name: String, pixelWidth: Int, pixelHeight: Int,
         sha256: String, isMonochrome: Bool, hasAlpha: Bool) {
        self.id = id
        self.name = name
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.sha256 = sha256
        self.isMonochrome = isMonochrome
        self.hasAlpha = hasAlpha
    }

    /// 缺字段回退：与`ColorPreset`同一理由（决策153），合成的解码器要求每个键都在，
    /// 属性默认值救不了它；这一份将来加字段时不会把用户的整个库解坏。
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "图案"
        pixelWidth = try c.decodeIfPresent(Int.self, forKey: .pixelWidth) ?? 0
        pixelHeight = try c.decodeIfPresent(Int.self, forKey: .pixelHeight) ?? 0
        sha256 = try c.decodeIfPresent(String.self, forKey: .sha256) ?? ""
        isMonochrome = try c.decodeIfPresent(Bool.self, forKey: .isMonochrome) ?? false
        hasAlpha = try c.decodeIfPresent(Bool.self, forKey: .hasAlpha) ?? true
    }

    /// 宽高比W/H。贴片的半高由它与半宽算出来，图案才不会被拉扁（方案§3.5）。
    var aspect: Double {
        pixelHeight > 0 ? Double(pixelWidth) / Double(pixelHeight) : 1
    }
}

/// 导入结果：要么是新条目，要么命中了已有的同一张图。
enum PatternImportOutcome: Equatable {
    case imported(PatternImage)
    case alreadyPresent(PatternImage)
    case restored(PatternImage)
    case failed(String)
}

/// 库的落盘与纹理装配。
///
/// **图像原文件拷进App Support，不存用户的原路径**（方案§2.1）：
/// 用户把源文件挪走或删掉之后，气球不该突然变成白球。
enum PatternImageLibrary {
    static let didRestore = Notification.Name("BalloonSpacePatternImageDidRestore")

    /// 纹理数组每一片的边长**动态决定**（需求方2026-09-17对Q52的定案：
    /// 「提高允许的分辨率，因为用户可能会选择一只非常大的气球，在高分辨率显示器上显示。
    /// 除非它会造成非常显著的性能问题，否则尽可能允许足够高的分辨率。
    /// 或者存原图，但实际上动态决定分辨率」）。
    ///
    /// 做法就是后者：**原图原样存在库目录里**（导入时只重编码成PNG，不缩），
    /// 装配纹理时按「库里最大那张图的长边」向上取到2的幂，再夹在上下限之间。
    /// 取2的幂是因为纹理数组要求每片同尺寸，而非2的幂在某些驱动上采样更慢。
    ///
    /// **为什么可以给得这么大**：纹理数组是一次性装配、常驻显存，逐帧代价只有采样，
    /// 与片的边长无关（采样次数由屏幕像素数决定，不由纹理分辨率决定）。
    /// 真正的代价只有显存：`maxSliceSide`取2048时，一片4 MB，库满64张约256 MB——
    /// 所以**装配时按实际需要选**，而不是一律用上限。
    static var minSliceSide = 256
    static var maxSliceSide = 2048
    /// 库的条目上限（需求方2026-09-17接受）。
    static var maxImages = 64

    /// 按库里的图选片边长：最大长边向上取2的幂，夹在上下限之间。
    static func sliceSide(for images: [PatternImage]) -> Int {
        let longest = images.map { max($0.pixelWidth, $0.pixelHeight) }.max() ?? 0
        guard longest > 0 else { return minSliceSide }
        var side = minSliceSide
        while side < longest && side < maxSliceSide { side *= 2 }
        return min(side, maxSliceSide)
    }

    /// 装配后占的显存（字节），界面与`--overlay-atlas`报它。
    static func textureBytes(sliceSide side: Int, imageCount: Int) -> Int {
        side * side * 4 * (imageCount + 1)
    }

    static var directory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent(NC7OrdinaryAppCandidate.applicationSupportName + "/patterns", isDirectory: true)
    }

    static func fileURL(for id: UUID) -> URL {
        directory.appendingPathComponent("\(id.uuidString).png")
    }

    static func data(for id: UUID) -> Data? {
        #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
        do { return try NC7StableCheckpoint.readPattern(id)?.png }
        catch { NC7StableCheckpoint.failClosed(error) }
        #else
        return try? Data(contentsOf: fileURL(for: id))
        #endif
    }

    static func missingImageIDs(in images: [PatternImage]) -> Set<UUID> {
        #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
        do { return try NC7StableCheckpoint.missingPatternIDs(in: images) }
        catch { NC7StableCheckpoint.failClosed(error) }
        #else
        return Set(images.lazy.filter { !FileManager.default.fileExists(atPath: fileURL(for: $0.id).path) }
            .map(\.id))
        #endif
    }

    // MARK: - 导入

    /// 读入一个图像文件，算出统计量，拷进库目录。`existing`用来认出重复导入。
    static func importImage(from source: URL, name: String? = nil,
                            existing: [PatternImage]) -> PatternImportOutcome {
        guard let data = try? Data(contentsOf: source) else {
            return .failed("读不到文件")
        }
        let sourceDigest = sha256Hex(data)
        if let outcome = reuse(matching: sourceDigest, in: existing, bytes: data) {
            return outcome
        }
        #if !BALLOONSPACE_NC7_ORDINARY1X_DAILY
        guard existing.count < maxImages else {
            return .failed("图像库已满（上限\(maxImages)张）")
        }
        #endif
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
            return .failed("不是能识别的图像格式")
        }
        // Reuse an archived image by the same PNG digest that the settings store records.
        #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
        let encoded = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(encoded as CFMutableData,
            UTType.png.identifier as CFString, 1, nil) else { return .failed("PNG编码失败") }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return .failed("PNG编码失败") }
        let png = encoded as Data
        let digest = sha256Hex(png)
        if let outcome = reuse(matching: digest, in: existing, bytes: png) {
            return outcome
        }
        guard existing.count < maxImages else {
            return .failed("图像库已满（上限\(maxImages)张）")
        }
        #else
        let digest = sourceDigest
        #endif
        guard let stats = analyse(image) else { return .failed("图像内容读不出来") }
        let entry = PatternImage(name: name ?? source.deletingPathExtension().lastPathComponent,
                                 pixelWidth: image.width, pixelHeight: image.height,
                                 sha256: digest,
                                 isMonochrome: stats.isMonochrome, hasAlpha: stats.hasAlpha)
        #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
        do { _ = try NC7StableCheckpoint.savePattern(id: entry.id, png: png) }
        catch { return .failed("稳定图案保存失败：\(error)") }
        #else
        guard writePNG(image, to: fileURL(for: entry.id)) else { return .failed("写入库目录失败") }
        #endif
        return .imported(entry)
    }

    private static func reuse(matching digest: String, in existing: [PatternImage],
                              bytes: Data) -> PatternImportOutcome? {
        let matches = existing.filter { $0.sha256 == digest }
        guard let first = matches.first else { return nil }
        #if BALLOONSPACE_NC7_ORDINARY1X_DAILY
        var firstRestored: PatternImage?
        defer {
            if firstRestored != nil {
                NotificationCenter.default.post(name: didRestore, object: nil)
            }
        }
        do {
            // Older libraries can have distinct, referenced IDs for the same PNG.
            for image in matches {
                if try NC7StableCheckpoint.restoreMissingPattern(id: image.id, png: bytes) {
                    firstRestored = firstRestored ?? image
                }
            }
        } catch {
            return .failed("稳定图案恢复失败：\(error)")
        }
        if let firstRestored { return .restored(firstRestored) }
        #endif
        return .alreadyPresent(first)
    }

    /// 单色判定与alpha判定（方案§4.1）：单色图可以整张换色，多色图不行。
    /// 判据是「所有**足够不透明**的像素，色相的环形分布集中在一处」——
    /// 用色相的圆均值向量长度，而不是方差：色相是环量，红色在0与1两端都出现，方差会把它判成发散。
    static func analyse(_ image: CGImage) -> (isMonochrome: Bool, hasAlpha: Bool)? {
        let w = min(image.width, 128), h = min(image.height, 128)
        guard w > 0, h > 0 else { return nil }
        var buffer = [UInt8](repeating: 0, count: w * h * 4)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: &buffer, width: w, height: h, bitsPerComponent: 8,
                                  bytesPerRow: w * 4, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            return nil
        }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        var sawTransparent = false
        var sx = 0.0, sy = 0.0, weight = 0.0
        for i in stride(from: 0, to: buffer.count, by: 4) {
            let a = Double(buffer[i + 3]) / 255.0
            if a < 0.95 { sawTransparent = true }
            guard a > 0.5 else { continue }
            // 预乘过，除回去才是本来的颜色
            let r = Double(buffer[i]) / 255.0 / a
            let g = Double(buffer[i + 1]) / 255.0 / a
            let b = Double(buffer[i + 2]) / 255.0 / a
            let mx = max(r, max(g, b)), mn = min(r, min(g, b))
            let sat = mx > 1e-6 ? (mx - mn) / mx : 0
            // 灰与近灰不参与色相统计：一张黑白线稿的色相是噪声，不该据此判成多色
            guard sat > 0.15 else { continue }
            let hue = hueOf(r: r, g: g, b: b)
            let angle = hue * 2 * Double.pi
            // 按饱和度加权：淡色像素对「这张图是什么颜色」的贡献本来就小
            sx += cos(angle) * sat
            sy += sin(angle) * sat
            weight += sat
        }
        // 没有任何有彩像素（纯黑白线稿）也算单色：它正是最适合整张换色的那一类
        guard weight > 1e-9 else { return (true, sawTransparent) }
        let concentration = (sx * sx + sy * sy).squareRoot() / weight
        return (concentration > 0.85, sawTransparent)
    }

    private static func hueOf(r: Double, g: Double, b: Double) -> Double {
        let mx = max(r, max(g, b)), mn = min(r, min(g, b))
        let d = mx - mn
        guard d > 1e-9 else { return 0 }
        var h: Double
        if mx == r { h = (g - b) / d + (g < b ? 6 : 0) }
        else if mx == g { h = (b - r) / d + 2 }
        else { h = (r - g) / d + 4 }
        return h / 6
    }

    private static func writePNG(_ image: CGImage, to url: URL) -> Bool {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            return false
        }
        CGImageDestinationAddImage(dest, image, nil)
        return CGImageDestinationFinalize(dest)
    }

    /// 不引CryptoKit（它在这个目标里没链），自己写一份sha256。只用来认重复导入，不是安全用途。
    static func sha256Hex(_ data: Data) -> String {
        var h: [UInt32] = [0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
                           0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19]
        let k: [UInt32] = [
            0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
            0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
            0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
            0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
            0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
            0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
            0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
            0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2]
        var message = [UInt8](data)
        let bitLength = UInt64(message.count) * 8
        message.append(0x80)
        while message.count % 64 != 56 { message.append(0) }
        for i in (0..<8).reversed() { message.append(UInt8((bitLength >> (UInt64(i) * 8)) & 0xFF)) }
        for chunk in stride(from: 0, to: message.count, by: 64) {
            var w = [UInt32](repeating: 0, count: 64)
            for i in 0..<16 {
                let o = chunk + i * 4
                w[i] = (UInt32(message[o]) << 24) | (UInt32(message[o + 1]) << 16)
                     | (UInt32(message[o + 2]) << 8) | UInt32(message[o + 3])
            }
            for i in 16..<64 {
                let s0 = rotr(w[i - 15], 7) ^ rotr(w[i - 15], 18) ^ (w[i - 15] >> 3)
                let s1 = rotr(w[i - 2], 17) ^ rotr(w[i - 2], 19) ^ (w[i - 2] >> 10)
                w[i] = w[i - 16] &+ s0 &+ w[i - 7] &+ s1
            }
            var a = h[0], b = h[1], c = h[2], d = h[3], e = h[4], f = h[5], g = h[6], hh = h[7]
            for i in 0..<64 {
                let S1 = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25)
                let ch = (e & f) ^ (~e & g)
                let t1 = hh &+ S1 &+ ch &+ k[i] &+ w[i]
                let S0 = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22)
                let maj = (a & b) ^ (a & c) ^ (b & c)
                let t2 = S0 &+ maj
                hh = g; g = f; f = e; e = d &+ t1
                d = c; c = b; b = a; a = t1 &+ t2
            }
            h[0] = h[0] &+ a; h[1] = h[1] &+ b; h[2] = h[2] &+ c; h[3] = h[3] &+ d
            h[4] = h[4] &+ e; h[5] = h[5] &+ f; h[6] = h[6] &+ g; h[7] = h[7] &+ hh
        }
        return h.map { String(format: "%08x", $0) }.joined()
    }

    private static func rotr(_ x: UInt32, _ n: UInt32) -> UInt32 { (x >> n) | (x << (32 - n)) }

    // MARK: - 纹理装配

    /// 把库里的图装进一个`type2DArray`纹理，并给出「图像id到片索引」的映射。
    ///
    /// **用纹理数组而不是图集**（方案§2.2）：数组的每一片有自己的边界，
    /// 采样时`address::clamp_to_zero`在片内生效，不会像图集那样在双线性插值时
    /// 从邻居那一格里取到别人的像素（那会在图案边缘漏出一圈别的图的颜色）。
    ///
    /// **第0片永远是1×1那张全透明的占位**：Metal对未绑定纹理的采样是未定义行为，
    /// 而着色器的层循环是运行时条件，编译器不保证不取纹理。库为空时也必须有东西可绑。
    static func buildTextureArray(device: MTLDevice, images: [PatternImage])
        -> (texture: MTLTexture, sliceOf: [UUID: Int], sliceSide: Int)? {
        let side = sliceSide(for: images)
        let count = images.count + 1
        let d = MTLTextureDescriptor()
        d.textureType = .type2DArray
        d.pixelFormat = .rgba8Unorm
        d.width = side
        d.height = side
        d.arrayLength = count
        d.mipmapLevelCount = 1
        d.usage = [.shaderRead]
        d.storageMode = .managed
        guard let texture = device.makeTexture(descriptor: d) else { return nil }

        // 第0片：全透明占位
        let blank = [UInt8](repeating: 0, count: side * side * 4)
        texture.replace(region: MTLRegionMake2D(0, 0, side, side), mipmapLevel: 0, slice: 0,
                        withBytes: blank, bytesPerRow: side * 4, bytesPerImage: side * side * 4)

        var sliceOf: [UUID: Int] = [:]
        for (i, entry) in images.enumerated() {
            let slice = i + 1
            guard let pixels = rasterise(entry, side: side) else { continue }
            texture.replace(region: MTLRegionMake2D(0, 0, side, side), mipmapLevel: 0, slice: slice,
                            withBytes: pixels, bytesPerRow: side * 4, bytesPerImage: side * side * 4)
            sliceOf[entry.id] = slice
        }
        return (texture, sliceOf, side)
    }

    /// 把一张库里的图画进`side × side`的**预乘**RGBA缓冲，保持原高宽比、居中、四周留透明。
    ///
    /// 保持高宽比而不是拉满：片是正方的，拉满会把图案压扁，而贴片的半高本来就按
    /// `PatternImage.aspect`算（方案§3.5），两处都拉一次就会错两次。
    static func rasterise(_ entry: PatternImage, side: Int) -> [UInt8]? {
        guard let data = data(for: entry.id),
              let src = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: &pixels, width: side, height: side, bitsPerComponent: 8,
                                  bytesPerRow: side * 4, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .high
        let aspect = entry.aspect
        var w = Double(side), h = Double(side)
        if aspect >= 1 { h = w / aspect } else { w = h * aspect }
        let rect = CGRect(x: (Double(side) - w) / 2, y: (Double(side) - h) / 2, width: w, height: h)
        ctx.draw(image, in: rect)
        return pixels
    }
}
