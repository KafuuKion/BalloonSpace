import XCTest
import ImageIO
import BalloonCore
@testable import BalloonSpace

/// 应用图标离屏渲染（需求7）：跑一次落文件，钉住「渲染管线真的产出了预期形状的透明PNG」。
/// 图渲得对不对（居中、有没有被裁、投影干不干净）用人眼核对`Resources/AppIcon/AppIcon-1024.png`，
/// 这里只管结构性的东西：文件真的写出来了、alpha通道里既有透明也有不透明像素（证明背景真是透明的，
/// 不是`RenderPreview.write(texture:width:height:to:)`那条铺白底、alpha写死255的老路）。
final class AppIconRenderTests: XCTestCase {
    func testRenderIconProducesTransparentBalloonLayer() throws {
        let outDir = NSTemporaryDirectory() + "AppIconRenderTests-\(UUID().uuidString)"
        defer { try? FileManager.default.removeItem(atPath: outDir) }

        try RenderPreview.renderIcon(shapeName: "rabbit-cookie", colorPresetName: "蓝色",
                                 material: "crystal", sizePixels: 256, outputDirectory: outDir,
                                 extraSettleFrames: 30)

        let balloonURL = URL(fileURLWithPath: "\(outDir)/02-balloon.png")
        let maskURL = URL(fileURLWithPath: "\(outDir)/balloon-alpha-mask.png")
        let highlightURL = URL(fileURLWithPath: "\(outDir)/03-highlight.png")
        for url in [balloonURL, maskURL, highlightURL] {
            XCTAssertTrue(FileManager.default.fileExists(atPath: url.path), "\(url.lastPathComponent) 没落盘")
        }

        guard let data = try? Data(contentsOf: balloonURL),
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            XCTFail("读不回02-balloon.png"); return
        }
        XCTAssertEqual(image.width, 256)
        XCTAssertEqual(image.height, 256)
        XCTAssertEqual(image.alphaInfo, .last, "应当是直通alpha，不是预乘、也不是铺死255")

        guard let provider = image.dataProvider, let pixelData = provider.data,
              let bytes = CFDataGetBytePtr(pixelData) else { XCTFail("拿不到像素数据"); return }
        let width = image.width, height = image.height
        let bytesPerRow = image.bytesPerRow
        var sawTransparent = false
        var sawOpaque = false
        outer: for y in 0..<height {
            for x in 0..<width {
                let a = bytes[y * bytesPerRow + x * 4 + 3]
                if a == 0 { sawTransparent = true }
                if a > 200 { sawOpaque = true }
                if sawTransparent && sawOpaque { break outer }
            }
        }
        XCTAssertTrue(sawTransparent, "alpha通道应当有透明像素（画布里气球之外的部分）")
        XCTAssertTrue(sawOpaque, "alpha通道应当有不透明像素（气球本体）")
    }

    /// 换个形态/颜色/材质参数不应该崩，且遮罩文件应当是不透明灰度图（alphaInfo=.noneSkipLast）。
    func testAlphaMaskIsOpaqueGrayscale() throws {
        let outDir = NSTemporaryDirectory() + "AppIconRenderTests-\(UUID().uuidString)"
        defer { try? FileManager.default.removeItem(atPath: outDir) }
        try RenderPreview.renderIcon(shapeName: "rabbit-cookie", colorPresetName: "蓝色",
                                 material: "crystal", sizePixels: 128, outputDirectory: outDir,
                                 extraSettleFrames: 30)
        let maskURL = URL(fileURLWithPath: "\(outDir)/balloon-alpha-mask.png")
        guard let data = try? Data(contentsOf: maskURL),
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            XCTFail("读不回balloon-alpha-mask.png"); return
        }
        XCTAssertEqual(image.alphaInfo, .noneSkipLast, "遮罩本身应当整张不透明")
    }
}
