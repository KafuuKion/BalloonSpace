import XCTest
import CoreGraphics
import AppKit
@testable import BalloonSpace

/// 图案图像库（需求1下半的批次1，决策176）。
final class PatternImageTests: XCTestCase {

    // MARK: - sha256（认出重复导入用）

    /// 不引CryptoKit（这个目标里没链），所以自己写了一份，必须用已知值钉住。
    func testSHA256MatchesKnownVectors() {
        XCTAssertEqual(PatternImageLibrary.sha256Hex(Data()),
                       "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
        XCTAssertEqual(PatternImageLibrary.sha256Hex(Data("abc".utf8)),
                       "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        // 跨64字节分组边界：长度55、56、64、65都要对（填充规则在这几处换分支）
        for n in [55, 56, 64, 65, 200] {
            let d = Data(repeating: 0x61, count: n)
            XCTAssertEqual(PatternImageLibrary.sha256Hex(d).count, 64, "长度\(n)")
        }
        XCTAssertEqual(PatternImageLibrary.sha256Hex(Data(repeating: 0x61, count: 64)),
                       "ffe054fe7ae0cb6dc65c3af9b61d5209f439851db43d0ba5997337df154668eb")
    }

    // MARK: - 动态分辨率（需求方2026-09-17对Q52的定案）

    /// 片边长按「库里最大那张图的长边」向上取2的幂，夹在上下限之间。
    /// 需求方要求「尽可能允许足够高的分辨率」，所以上限给到2048而不是512。
    func testSliceSideFollowsTheLargestImage() {
        func image(_ w: Int, _ h: Int) -> PatternImage {
            PatternImage(name: "x", pixelWidth: w, pixelHeight: h, sha256: "",
                         isMonochrome: true, hasAlpha: true)
        }
        XCTAssertEqual(PatternImageLibrary.sliceSide(for: []), 256, "空库取下限")
        XCTAssertEqual(PatternImageLibrary.sliceSide(for: [image(100, 80)]), 256, "小图不必升")
        XCTAssertEqual(PatternImageLibrary.sliceSide(for: [image(256, 256)]), 256)
        XCTAssertEqual(PatternImageLibrary.sliceSide(for: [image(257, 100)]), 512)
        XCTAssertEqual(PatternImageLibrary.sliceSide(for: [image(100, 700)]), 1024, "按长边，不按宽")
        XCTAssertEqual(PatternImageLibrary.sliceSide(for: [image(4000, 4000)]), 2048, "夹在上限")
        // 取库里最大的那一张
        XCTAssertEqual(PatternImageLibrary.sliceSide(for: [image(100, 100), image(1500, 200)]), 2048)
    }

    /// 显存占用要能报出来：装配是一次性的、常驻显存，逐帧代价只有采样，
    /// 所以这个数字是唯一需要盯的成本。
    func testTextureBytesIsReported() {
        XCTAssertEqual(PatternImageLibrary.textureBytes(sliceSide: 256, imageCount: 0),
                       256 * 256 * 4, "空库也有第0片的全透明占位")
        XCTAssertEqual(PatternImageLibrary.textureBytes(sliceSide: 2048, imageCount: 63),
                       2048 * 2048 * 4 * 64)
    }

    // MARK: - 单色判定（决定这张图能不能整张换色）

    private func makeImage(_ draw: (CGContext, Int) -> Void, side: Int = 64) -> CGImage {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8,
                            bytesPerRow: side * 4, space: space,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        draw(ctx, side)
        return ctx.makeImage()!
    }

    /// 纯黑白线稿算单色：它正是最适合整张换色的那一类。
    func testGreyscaleCountsAsMonochrome() {
        let img = makeImage { ctx, side in
            ctx.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
            ctx.fill(CGRect(x: 8, y: 8, width: side - 16, height: side - 16))
        }
        let stats = try! XCTUnwrap(PatternImageLibrary.analyse(img))
        XCTAssertTrue(stats.isMonochrome)
        XCTAssertTrue(stats.hasAlpha, "四周留了透明边")
    }

    /// 单一色相（深浅不同）算单色。
    func testSingleHueCountsAsMonochrome() {
        let img = makeImage { ctx, side in
            ctx.setFillColor(CGColor(red: 0.2, green: 0.4, blue: 0.9, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: side, height: side / 2))
            ctx.setFillColor(CGColor(red: 0.1, green: 0.2, blue: 0.45, alpha: 1))
            ctx.fill(CGRect(x: 0, y: side / 2, width: side, height: side / 2))
        }
        XCTAssertTrue(try XCTUnwrap(PatternImageLibrary.analyse(img)).isMonochrome)
    }

    /// 撞色的多色图不算单色：整张换色会把它换坏，只能原色或乘色。
    func testOppositeHuesAreNotMonochrome() {
        let img = makeImage { ctx, side in
            ctx.setFillColor(CGColor(red: 0.95, green: 0.1, blue: 0.1, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: side, height: side / 2))
            ctx.setFillColor(CGColor(red: 0.1, green: 0.9, blue: 0.2, alpha: 1))
            ctx.fill(CGRect(x: 0, y: side / 2, width: side, height: side / 2))
        }
        XCTAssertFalse(try XCTUnwrap(PatternImageLibrary.analyse(img)).isMonochrome)
    }

    /// 色相是**环量**：红色在0与1两端都出现。用方差会把纯红判成发散，
    /// 所以判据用的是圆均值向量长度。这一条钉住那个选择。
    func testHueWrapAroundDoesNotBreakTheJudgement() {
        let img = makeImage { ctx, side in
            // 两块都是红，色相分别落在0附近与1附近
            ctx.setFillColor(CGColor(red: 0.95, green: 0.08, blue: 0.05, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: side, height: side / 2))
            ctx.setFillColor(CGColor(red: 0.95, green: 0.05, blue: 0.10, alpha: 1))
            ctx.fill(CGRect(x: 0, y: side / 2, width: side, height: side / 2))
        }
        XCTAssertTrue(try XCTUnwrap(PatternImageLibrary.analyse(img)).isMonochrome,
                      "跨0与1两端的同一个红不该被判成多色")
    }

    /// 不带透明底的图要能认出来，界面才好提示「会印成一个矩形贴片」。
    func testOpaqueImageIsDetected() {
        let img = makeImage { ctx, side in
            ctx.setFillColor(CGColor(red: 0.3, green: 0.6, blue: 0.9, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: side, height: side))
        }
        XCTAssertFalse(try XCTUnwrap(PatternImageLibrary.analyse(img)).hasAlpha)
    }

    // MARK: - 持久化容缺

    /// 与`ColorPreset`同一理由（决策153）：合成的解码器要求每个键都在，
    /// 属性默认值救不了它。这一份将来加字段时不会把用户的整个库解坏。
    func testDecodesWithMissingKeys() throws {
        let json = #"{"name":"兔子"}"#
        let p = try JSONDecoder().decode(PatternImage.self, from: Data(json.utf8))
        XCTAssertEqual(p.name, "兔子")
        XCTAssertEqual(p.pixelWidth, 0)
        XCTAssertTrue(p.hasAlpha, "缺字段时按「有透明底」处理，不会误报提示")
        XCTAssertFalse(p.isMonochrome)
        // 完全空的对象也不该抛
        XCTAssertNoThrow(try JSONDecoder().decode(PatternImage.self, from: Data("{}".utf8)))
    }

    /// 高宽比给贴片算半高用。贴片是正方的片、图是原比例居中，两处都拉一次就会错两次。
    func testAspectIsWidthOverHeight() {
        XCTAssertEqual(PatternImage(name: "", pixelWidth: 200, pixelHeight: 100, sha256: "",
                                    isMonochrome: true, hasAlpha: true).aspect, 2.0)
        XCTAssertEqual(PatternImage(name: "", pixelWidth: 100, pixelHeight: 200, sha256: "",
                                    isMonochrome: true, hasAlpha: true).aspect, 0.5)
        XCTAssertEqual(PatternImage(name: "", pixelWidth: 100, pixelHeight: 0, sha256: "",
                                    isMonochrome: true, hasAlpha: true).aspect, 1.0, "除零要兜住")
    }

    // MARK: - 导入

    func testImportRejectsNonImageAndDetectsDuplicates() throws {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("pattern-import-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let junk = dir.appendingPathComponent("junk.png")
        try Data("not an image".utf8).write(to: junk)
        guard case .failed = PatternImageLibrary.importImage(from: junk, existing: []) else {
            return XCTFail("不是图像应当失败")
        }

        // 缺文件
        guard case .failed = PatternImageLibrary.importImage(
            from: dir.appendingPathComponent("nope.png"), existing: []) else {
            return XCTFail("读不到文件应当失败")
        }

        // 重复导入按sha256命中已有条目，不写第二份
        let png = dir.appendingPathComponent("dot.png")
        let img = makeImage { ctx, side in
            ctx.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
            ctx.fill(CGRect(x: 4, y: 4, width: side - 8, height: side - 8))
        }
        let rep = NSBitmapImageRep(cgImage: img)
        try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: png)
        let digest = PatternImageLibrary.sha256Hex(try Data(contentsOf: png))
        let already = PatternImage(name: "已有", pixelWidth: 64, pixelHeight: 64,
                                   sha256: digest, isMonochrome: true, hasAlpha: true)
        guard case let .alreadyPresent(hit) = PatternImageLibrary.importImage(from: png, existing: [already]) else {
            return XCTFail("同一张图应当命中已有条目")
        }
        XCTAssertEqual(hit.id, already.id)
    }

    /// 库满时要报满，而不是静默丢掉。
    func testImportRefusesWhenLibraryIsFull() throws {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("pattern-full-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let png = dir.appendingPathComponent("a.png")
        let img = makeImage { ctx, side in
            ctx.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: side, height: side))
        }
        try XCTUnwrap(NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])).write(to: png)
        let full = (0..<PatternImageLibrary.maxImages).map {
            PatternImage(name: "\($0)", pixelWidth: 8, pixelHeight: 8, sha256: "s\($0)",
                         isMonochrome: true, hasAlpha: true)
        }
        guard case let .failed(reason) = PatternImageLibrary.importImage(from: png, existing: full) else {
            return XCTFail("满了应当失败")
        }
        XCTAssertTrue(reason.contains("已满"), reason)
    }
}
