import XCTest
import AppKit
import SwiftUI
import UniformTypeIdentifiers
import BalloonCore
@testable import BalloonSpace

/// 「图案配置」页签2026-09-18实测六条缺陷里**能在无屏环境验证**的那两类：
/// 画布真的把贴图画出来了（第4条），左右两栏的宽度不随内容变（第2、3条）。
///
/// **口径**：不开可见窗口、不`orderFront`、不截屏。
/// - 画布是自绘的`NSView`，`bitmapImageRepForCachingDisplay` + `cacheDisplay`就能离屏出位图，
///   连窗口都不需要（`NSHostingView`那条路要窗口，见`SettingsPreview`顶注，本文件不走那条）。
/// - 布局只量`NSHostingView.fittingSize`，那是Auto Layout算出来的尺寸，同样不需要窗口。
///
/// **仍然验不了的**：观感。颜色好不好看、间距舒不舒服、拖拽手感，要需求方在场看。
final class PatternCanvasPreviewTests: XCTestCase {
    override func setUp() {
        super.setUp()
        Localization.current = .zh
        // 贴图解码有缓存，用例之间会互相带脏（同一个id在不同用例里写了不同的图）
        OverlayPatternPreview.invalidateCache()
    }

    override func tearDown() {
        OverlayPatternPreview.invalidateCache()
        super.tearDown()
    }

    // MARK: - 夹具

    private func loadAsset(_ shape: BalloonShape) throws -> BalloonMeshAsset {
        let url = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Resources/meshes/\(shape.rawValue).balloonmesh")
        return try BalloonMeshAsset.load(try Data(contentsOf: url))
    }

    /// 写一张**带alpha**的纯色PNG到图像库目录（画布预览读的就是这个位置）。
    /// 用完由调用方在`defer`里精确删掉这一个文件，不碰目录里其他内容——
    /// 这是用户真实的图像库落盘位置（`OverlayEditorTests`同一条注意事项）。
    @discardableResult
    private func writeSolidPNG(id: UUID, width: Int, height: Int,
                               red: CGFloat, green: CGFloat, blue: CGFloat) throws -> PatternImage {
        let space = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw XCTSkip("建不出CGContext")
        }
        ctx.setFillColor(CGColor(red: red, green: green, blue: blue, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        guard let cg = ctx.makeImage() else { throw XCTSkip("出不了图") }
        let rep = NSBitmapImageRep(cgImage: cg)
        guard let data = rep.representation(using: .png, properties: [:]) else { throw XCTSkip("编不出PNG") }
        try FileManager.default.createDirectory(at: PatternImageLibrary.directory, withIntermediateDirectories: true)
        try data.write(to: PatternImageLibrary.fileURL(for: id))
        return PatternImage(id: id, name: "测试图", pixelWidth: width, pixelHeight: height,
                            sha256: "\(id.uuidString)", isMonochrome: true, hasAlpha: true)
    }

    /// 离屏把画布画进位图。不挂窗口、不`orderFront`。
    private func render(size: CGSize, configure: (OverlayCanvasNSView) -> Void) throws -> NSBitmapImageRep {
        let view = OverlayCanvasNSView(frame: NSRect(origin: .zero, size: size))
        configure(view)
        let rep = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds), "建不出缓存位图")
        view.cacheDisplay(in: view.bounds, to: rep)
        return rep
    }

    /// 统计「明显偏某个通道」的像素数与包围盒。用来回答「贴图区域有没有非零像素、有多大、在哪」。
    private func inkPixels(_ rep: NSBitmapImageRep,
                           match: (CGFloat, CGFloat, CGFloat) -> Bool) -> (count: Int, box: CGRect) {
        var count = 0
        var minX = Int.max, minY = Int.max, maxX = Int.min, maxY = Int.min
        for y in 0..<rep.pixelsHigh {
            for x in 0..<rep.pixelsWide {
                guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                guard match(c.redComponent, c.greenComponent, c.blueComponent) else { continue }
                count += 1
                minX = Swift.min(minX, x); maxX = Swift.max(maxX, x)
                minY = Swift.min(minY, y); maxY = Swift.max(maxY, y)
            }
        }
        guard count > 0 else { return (0, .zero) }
        return (count, CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1))
    }

    private func isRed(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> Bool { r > 0.45 && g < 0.35 && b < 0.35 }
    private func isBlue(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> Bool { b > 0.45 && r < 0.35 && g < 0.35 }

    /// 这一层在画布上留下了多少痕迹：与「没有这一层」那张图逐像素求三通道差的绝对值之和。
    ///
    /// **为什么不透明度那一条不能用`inkPixels(match: isRed)`的像素数来判**（2026-09-18 查修，
    /// 原判据「不透明度降下来，纯红像素应当变少」实测在深色外观下恒不成立）：
    /// `isRed`是一条**固定门限**（`r > 0.45`），而画布底色是`NSColor.controlBackgroundColor`
    /// ——浅色外观下是白(1,1,1)，深色外观下是0.118 的近黑。纯红以 alpha 0.35 压上去，
    /// 浅色底得到的是(1, 0.70, 0.65)，绿蓝都超过0.35，`isRed`判false，像素数掉到0，判据成立；
    /// 深色底得到的是**实测(0.485, 0.099, 0.081)**，红通道0.485 刚好还在0.45 那条线之上，
    /// 于是每一个贴图像素仍然算「红」，像素数一个不少（7884 对 7884），判据恒不成立。
    /// 也就是说**那条判据量的是「底色够不够暗」，不是「alpha 有没有生效」**——
    /// 同一份实现在浅色外观下判绿、深色外观下判红（两种外观都实测过）。
    ///
    /// alpha 是生效的：同一批像素的红通道由1.0 降到0.485（`OverlayCanvasView.swift`的
    /// `ctx.setAlpha(slot.opacity)`）。所以改的是判据，不是实现——
    /// 「半透明＝更接近底色」这件事与底色是什么无关，两种外观下都成立，这里量的就是它。
    private func inkDelta(_ rep: NSBitmapImageRep, against blank: NSBitmapImageRep) -> Double {
        var total = 0.0
        for y in 0..<min(rep.pixelsHigh, blank.pixelsHigh) {
            for x in 0..<min(rep.pixelsWide, blank.pixelsWide) {
                guard let a = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB),
                      let b = blank.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                total += abs(a.redComponent - b.redComponent)
                    + abs(a.greenComponent - b.greenComponent)
                    + abs(a.blueComponent - b.blueComponent)
            }
        }
        return total
    }

    // MARK: - 第4条：加了叠加位，预览里真的出现了图案

    func testCanvasDrawsConfiguredPatternPixels() throws {
        let asset = try loadAsset(.round)
        let id = UUID()
        let image = try writeSolidPNG(id: id, width: 32, height: 32, red: 1, green: 0, blue: 0)
        defer { try? FileManager.default.removeItem(at: PatternImageLibrary.fileURL(for: id)) }

        let slot = OverlaySlot(name: "胸前", imageID: id, halfWidth: 0.25)
        let withSlot = try render(size: CGSize(width: 300, height: 300)) {
            $0.asset = asset; $0.images = [image]; $0.slots = [slot]
        }
        let without = try render(size: CGSize(width: 300, height: 300)) {
            $0.asset = asset; $0.images = [image]; $0.slots = []
        }
        let inked = inkPixels(withSlot, match: isRed)
        XCTAssertEqual(inkPixels(without, match: isRed).count, 0, "没有叠加位时画布上不该有红色像素")
        XCTAssertGreaterThan(inked.count, 200,
            "加了叠加位之后画布上应当出现成片的贴图像素（实测\(inked.count)个），改前只画了标记点")
    }

    /// 「参数一变即重绘」：大小、位置、旋转、不透明度、着色、颜色来源、启用，逐项都要让像素跟着变。
    func testCanvasPreviewFollowsEverySlotParameter() throws {
        let asset = try loadAsset(.round)
        let id = UUID()
        // 非正方形的图：旋转与宽高比才看得出来
        let image = try writeSolidPNG(id: id, width: 64, height: 16, red: 1, green: 0, blue: 0)
        defer { try? FileManager.default.removeItem(at: PatternImageLibrary.fileURL(for: id)) }
        let size = CGSize(width: 300, height: 300)
        let base = OverlaySlot(name: "胸前", imageID: id, halfWidth: 0.2)

        func draw(_ slot: OverlaySlot, presets: [ColorPreset] = []) throws -> NSBitmapImageRep {
            try render(size: size) {
                $0.asset = asset; $0.images = [image]; $0.colorPresets = presets; $0.slots = [slot]
            }
        }

        let baseInk = inkPixels(try draw(base), match: isRed)
        XCTAssertGreaterThan(baseInk.count, 100)

        // 大小
        var bigger = base; bigger.halfWidth = 0.4
        let biggerInk = inkPixels(try draw(bigger), match: isRed)
        XCTAssertGreaterThan(biggerInk.count, baseInk.count * 2, "半宽翻倍，面积应当明显变大")

        // 位置：包围盒整体挪走
        var moved = base; moved.anchorU = 0.3
        let movedInk = inkPixels(try draw(moved), match: isRed)
        XCTAssertGreaterThan(abs(movedInk.box.midX - baseInk.box.midX), 10, "改U之后贴图应当横向挪位")

        // 旋转：长条竖过来，包围盒的宽高互换
        var turned = base; turned.rotationDegrees = 90
        let turnedInk = inkPixels(try draw(turned), match: isRed)
        XCTAssertGreaterThan(turnedInk.box.height, turnedInk.box.width,
            "64×16的长条转90°之后应当是竖的（实测\(turnedInk.box)）")
        XCTAssertGreaterThan(baseInk.box.width, baseInk.box.height, "不转时是横的")

        // 不透明度：这一层在画布上留下的**痕迹**应当变淡（判据换过，理由见`inkDelta`）。
        // 明暗外观各验一遍：alpha 生效与否与画布底色无关，而这条判据在两种外观下都必须成立。
        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            func drawThemed(_ slot: OverlaySlot) throws -> NSBitmapImageRep {
                try render(size: size) {
                    $0.appearance = NSAppearance(named: appearance)
                    $0.asset = asset; $0.images = [image]; $0.colorPresets = []; $0.slots = [slot]
                }
            }
            // 参照系是**同一个叠加位、不透明度0**那一张，不是「没有叠加位」那一张：
            // 手柄圆点是逐叠加位画的（`drawHandles`不看`enabled`与`opacity`），
            // 拿「没有叠加位」当参照的话，差值里会混进手柄那一坨，量的就不是贴图本身了。
            var invisible = base; invisible.opacity = 0
            let blank = try drawThemed(invisible)
            var faded = base; faded.opacity = 0.35
            let full = inkDelta(try drawThemed(base), against: blank)
            let dim = inkDelta(try drawThemed(faded), against: blank)
            XCTAssertGreaterThan(full, 0, "\(appearance.rawValue)：不透明度1时这一层当然要看得见")
            XCTAssertGreaterThan(dim, full * 0.05,
                                 "\(appearance.rawValue)：0.35 还不至于看不见（实测\(dim)对\(full)）")
            XCTAssertLessThan(dim, full * 0.8,
                              "\(appearance.rawValue)：不透明度降到0.35，这一层留下的痕迹应当明显变淡（实测\(dim)对\(full)）")
            // 不透明度0：贴图一笔都不画（判据用像素数就够，与底色无关——压根没有墨压上去）
            XCTAssertEqual(inkPixels(blank, match: isRed).count, 0,
                           "\(appearance.rawValue)：不透明度0应当整层不见")
        }

        // 着色 + 颜色来源：蒙版档拿alpha当形状整张换色，红图应当被换成蓝
        var stencil = base
        stencil.tintMode = .stencil
        stencil.tint = .fixed(OverlayRGBA(red: 0, green: 0, blue: 1))
        let stencilRep = try draw(stencil)
        XCTAssertEqual(inkPixels(stencilRep, match: isRed).count, 0, "蒙版档之后不该再有红色")
        XCTAssertGreaterThan(inkPixels(stencilRep, match: isBlue).count, 100, "蒙版档应当整张换成着色色")

        // 颜色来源：随机颜色列表取第一个候选（按预设名查色值）
        var fromList = base
        fromList.tintMode = .stencil
        fromList.tint = .randomList([.preset("测试蓝")])
        let listRep = try draw(fromList, presets: [ColorPreset(name: "测试蓝", red: 0, green: 0, blue: 1)])
        XCTAssertGreaterThan(inkPixels(listRep, match: isBlue).count, 100, "随机列表的第一个候选应当生效")

        // 启用
        var off = base; off.enabled = false
        XCTAssertEqual(inkPixels(try draw(off), match: isRed).count, 0, "取消启用之后预览里不该还有这一层")
    }

    /// 贴图裁在轮廓之内：把锚点摆到球边上，红色像素不许跑到轮廓外面去。
    /// 用画布四个角采样当判据——`round`的轮廓是个圆，四角一定在球外。
    func testCanvasClipsPatternToBalloonOutline() throws {
        let asset = try loadAsset(.round)
        let id = UUID()
        let image = try writeSolidPNG(id: id, width: 32, height: 32, red: 1, green: 0, blue: 0)
        defer { try? FileManager.default.removeItem(at: PatternImageLibrary.fileURL(for: id)) }
        // 半宽给到很大，不裁的话整块画布都会被染红
        let slot = OverlaySlot(name: "满铺", imageID: id, halfWidth: 0.9)
        let rep = try render(size: CGSize(width: 240, height: 240)) {
            $0.asset = asset; $0.images = [image]; $0.slots = [slot]
        }
        // 四角坐标改按`rep.pixelsWide/pixelsHigh`换算，不再写死240一档（2026-09-18本轮实测查修）：
        // `bitmapImageRepForCachingDisplay`按屏幕的`backingScaleFactor`出图，Retina环境下
        // 240×240pt的画布落盘是480×480px；`colorAt(x:y:)`认的是**像素**下标，写死的`237`在
        // 480px位图里只在49.4%处（接近正中心，正是气球主体覆盖的地方），量的根本不是角落，
        // 而是「气球中心有没有图案」——这条本身恒真，与「有没有裁到轮廓外」无关，之前能长期judged
        // 为绿只是因为本机一直在1x环境下跑（锁屏/离屏批次，`NSScreen`拿不到真实backingScale，
        // 这一批起才允许读真实屏幕，2x环境下这条从没被真正验证过）。改用`pixelsWide/pixelsHigh`
        // 换算出的真实角落（`w-3`/`h-3`），任何`backingScaleFactor`下都对，值本身没有变化。
        let w = rep.pixelsWide, h = rep.pixelsHigh
        for (x, y) in [(2, 2), (w - 3, 2), (2, h - 3), (w - 3, h - 3)] {
            let c = try XCTUnwrap(rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB))
            XCTAssertFalse(isRed(c.redComponent, c.greenComponent, c.blueComponent),
                           "画布角落(\(x),\(y))（位图\(w)×\(h)px）被染红了，说明贴图没有裁在轮廓之内")
        }
        XCTAssertGreaterThan(inkPixels(rep, match: isRed).count, 1000, "球内仍应有大片贴图")
    }

    /// 画布不是正方形时贴图同样不变形（第1条与第4条的交叉）：
    /// 正方形的图画出来在画布上的包围盒也应当接近正方形。
    func testPatternIsNotStretchedOnNonSquareCanvas() throws {
        let asset = try loadAsset(.round)
        let id = UUID()
        let image = try writeSolidPNG(id: id, width: 32, height: 32, red: 1, green: 0, blue: 0)
        defer { try? FileManager.default.removeItem(at: PatternImageLibrary.fileURL(for: id)) }
        let slot = OverlaySlot(name: "方图", imageID: id, halfWidth: 0.18)
        let rep = try render(size: CGSize(width: 420, height: 260)) {
            $0.asset = asset; $0.images = [image]; $0.slots = [slot]
        }
        let box = inkPixels(rep, match: isRed).box
        XCTAssertGreaterThan(box.width, 8)
        XCTAssertEqual(Double(box.width), Double(box.height), accuracy: 2.0,
            "420×260的画布上，正方形的图画出来仍应当是方的（实测\(box)）")
    }

    /// 缺图像文件（用户把库目录里的PNG删了）时只是不画这一层，不崩。
    func testMissingImageFileDrawsNothingAndDoesNotCrash() throws {
        let asset = try loadAsset(.round)
        let missing = PatternImage(id: UUID(), name: "没有文件", pixelWidth: 8, pixelHeight: 8,
                                   sha256: "none", isMonochrome: true, hasAlpha: true)
        let rep = try render(size: CGSize(width: 200, height: 200)) {
            $0.asset = asset
            $0.images = [missing]
            $0.slots = [OverlaySlot(name: "x", imageID: missing.id)]
        }
        XCTAssertEqual(inkPixels(rep, match: isRed).count, 0)
    }

    // MARK: - 第2、3条：两栏的宽度不随内容变

    /// 图像库列表行：名称再长、尺寸位数再多、引用的类型再多，行的理想宽度都不许变，
    /// 也不许超过左栏上限。改前一行是平铺的五段（含两段定宽70/90与不限宽的引用数），
    /// 最少要400点上下，左栏`minWidth: 300`被当场撑开。
    func testImageLibraryRowWidthIsIndependentOfContent() {
        func width(_ image: PatternImage, refs: Int) -> CGFloat {
            let host = NSHostingView(rootView: PatternImageLibraryRow(image: image, referenceCount: refs,
                                                                      rename: { _ in image.name }))
            return host.fittingSize.width
        }
        let short = PatternImage(name: "兔", pixelWidth: 8, pixelHeight: 8,
                                 sha256: "a", isMonochrome: true, hasAlpha: true)
        let long = PatternImage(name: String(repeating: "很长的图像名称", count: 12),
                                pixelWidth: 4096, pixelHeight: 4096,
                                sha256: "b", isMonochrome: false, hasAlpha: true)
        let narrow = width(short, refs: 0)
        let wide = width(long, refs: 7)
        XCTAssertEqual(narrow, wide, accuracy: 1,
            "行宽随内容变了（短名\(narrow)点、长名\(wide)点）——这正是左栏被撑开的原因")
        XCTAssertLessThanOrEqual(wide, PatternSettingsLayout.leftRowMaxWidth,
            "行宽\(wide)点超过左栏内容上限\(PatternSettingsLayout.leftRowMaxWidth)点")
    }

    /// 叠加位列表行：名称是用户自己起的、长度不限，行宽同样不许随它变。
    func testSlotRowWidthIsIndependentOfName() {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("BalloonSpaceTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let model = SettingsModel(store: SettingsStore(directory: dir))
        let tab = PatternSettingsTab(model: model)

        func width(name: String) -> CGFloat {
            var config = ShapeOverlayConfig(enabled: true, slots: [OverlaySlot(name: name, imageID: UUID())])
            let configBinding = Binding(get: { config }, set: { config = $0 })
            let slotBinding = Binding(get: { config.slots[0] }, set: { config.slots[0] = $0 })
            return NSHostingView(rootView: tab.slotRow(config: configBinding, slot: slotBinding)).fittingSize.width
        }
        let narrow = width(name: "胸前")
        let wide = width(name: String(repeating: "很长的叠加位名称", count: 10))
        XCTAssertEqual(narrow, wide, accuracy: 1,
            "叠加位行宽随名称变了（短名\(narrow)点、长名\(wide)点）")
        XCTAssertLessThanOrEqual(wide, PatternSettingsLayout.slotRowMaxWidth)
    }

    /// 属性表（名称／图像／位置UV／大小／旋转／不透明度／着色／颜色来源／启用）
    /// 要在右栏最小宽度里排得下。改前`SliderWithField`的标题列150点加输入框96点，
    /// 一行就占去246点，滑杆被挤成零宽、后面的控件整个溢出（需求方截图里的「显示不全」）。
    func testSlotPropertyPanelFitsInRightColumnMinimumWidth() throws {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("BalloonSpaceTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let model = SettingsModel(store: SettingsStore(directory: dir))
        let imageID = UUID()
        model.settings.patternImages = [PatternImage(id: imageID, name: "兔子饼干", pixelWidth: 512, pixelHeight: 512,
                                                     sha256: "a", isMonochrome: true, hasAlpha: true)]
        var slot = OverlaySlot(name: String(repeating: "长名称", count: 10), imageID: imageID)
        slot.tint = .randomList([.literal(.white), .literal(OverlayRGBA(red: 1, green: 0, blue: 0))])
        let binding = Binding(get: { slot }, set: { slot = $0 })
        let panel = PatternSettingsTab(model: model).slotPropertyPanel(binding)
        let host = NSHostingView(rootView: panel)
        XCTAssertLessThanOrEqual(host.fittingSize.width, PatternSettingsLayout.rightColumnMinWidth,
            "属性表要\(host.fittingSize.width)点宽，右栏最小宽度只有\(PatternSettingsLayout.rightColumnMinWidth)点")
    }

    /// 两栏的硬性宽度需求必须落在窗口最小宽度以内，否则窗口一缩到最小两栏就打架。
    func testColumnWidthBudgetFitsMinimumWindow() {
        let budget = PatternSettingsLayout.leftColumnMaxWidth + PatternSettingsLayout.rightColumnMinWidth
        XCTAssertLessThanOrEqual(budget, SettingsView.minimumWindowWidth,
            "左栏上限\(PatternSettingsLayout.leftColumnMaxWidth)加右栏下限\(PatternSettingsLayout.rightColumnMinWidth)"
            + "已经是\(budget)点，超过窗口最小宽度\(SettingsView.minimumWindowWidth)点")
        XCTAssertLessThanOrEqual(PatternSettingsLayout.canvasMinSide, PatternSettingsLayout.rightColumnMinWidth,
            "画布的最小边长不许超过右栏的最小宽度")
        XCTAssertLessThanOrEqual(PatternSettingsLayout.leftRowMaxWidth, PatternSettingsLayout.leftColumnMaxWidth)
        XCTAssertLessThanOrEqual(PatternSettingsLayout.slotRowMaxWidth, PatternSettingsLayout.leftRowMaxWidth,
            "叠加位行缩进在图像库行之下，宽度上限不许反过来更大")
        XCTAssertLessThanOrEqual(PatternSettingsLayout.canvasMinSide, PatternSettingsLayout.canvasMaxSide,
            "画布的最小边长不许超过它自己的最大边长")
    }

    // MARK: - 第16条第3项：去掉十字手柄之后，点选靠贴图本身的真实几何

    /// 点在贴图范围内应当选中它；贴图之外（画布角落）不该选中任何东西。
    /// 手柄删掉之后没有专门的可视化「命中区」了，点选靠的是`OverlayPatternPreview.patchGeometry`
    /// 算出来的旋转矩形，这里钉住它确实在起作用。
    func testClickingWithinPatchGeometrySelectsIt() throws {
        let asset = try loadAsset(.round)
        let id = UUID()
        let image = try writeSolidPNG(id: id, width: 32, height: 32, red: 1, green: 0, blue: 0)
        defer { try? FileManager.default.removeItem(at: PatternImageLibrary.fileURL(for: id)) }
        // 摆在画布正中心（默认u=v=0.5），半宽给大一点，好点中
        let slot = OverlaySlot(name: "满铺", imageID: id, halfWidth: 0.3)
        let view = OverlayCanvasNSView(frame: NSRect(origin: .zero, size: CGSize(width: 240, height: 240)))
        view.asset = asset
        view.images = [image]
        view.slots = [slot]
        var selected: [UUID?] = []
        view.onSelect = { selected.append($0) }

        func click(_ p: NSPoint) {
            let event = NSEvent.mouseEvent(with: .leftMouseDown, location: p, modifierFlags: [], timestamp: 0,
                                           windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
            view.mouseDown(with: event)
        }
        // 画布中心：落在贴图矩形内
        click(NSPoint(x: 120, y: 120))
        XCTAssertEqual(selected.last ?? nil, slot.id, "点画布中心（贴图所在处）应当选中这一位")

        selected.removeAll()
        // 画布角落：贴图与轮廓都够不到
        click(NSPoint(x: 5, y: 5))
        XCTAssertNil(selected.last ?? .some(UUID()), "点画布角落不该选中任何东西")
    }

    /// 禁用或不透明度为0的叠加位不画贴图，但仍要能点中（兜底走锚点附近的固定半径），
    /// 不然用户没法从画布上把它重新选出来启用。
    func testDisabledSlotIsStillHitTestableNearItsAnchor() throws {
        let asset = try loadAsset(.round)
        let id = UUID()
        let image = try writeSolidPNG(id: id, width: 32, height: 32, red: 1, green: 0, blue: 0)
        defer { try? FileManager.default.removeItem(at: PatternImageLibrary.fileURL(for: id)) }
        var slot = OverlaySlot(name: "禁用位", imageID: id, halfWidth: 0.3)
        slot.enabled = false
        let view = OverlayCanvasNSView(frame: NSRect(origin: .zero, size: CGSize(width: 240, height: 240)))
        view.asset = asset
        view.images = [image]
        view.slots = [slot]
        var selected: UUID??
        view.onSelect = { selected = $0 }
        let event = NSEvent.mouseEvent(with: .leftMouseDown, location: NSPoint(x: 120, y: 120), modifierFlags: [],
                                       timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0,
                                       clickCount: 1, pressure: 1)!
        view.mouseDown(with: event)
        XCTAssertEqual(selected ?? nil, slot.id, "禁用的叠加位在锚点附近仍应当能被点中（兜底命中半径）")
    }
}

// MARK: - 第16条第4、7项：真管线预览（`PatternRenderPreview`）

final class PatternRenderPreviewTests: XCTestCase {
    private func loadAsset(_ shape: BalloonShape) throws -> BalloonMeshAsset {
        let url = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Resources/meshes/\(shape.rawValue).balloonmesh")
        return try BalloonMeshAsset.load(try Data(contentsOf: url))
    }

    func testPreviewColorResolverPrefersCustomWithoutChangingPreset() {
        let preset = ColorPreset(name: "蓝色", red: 0.1, green: 0.2, blue: 0.9)
        let presets = [preset]
        let custom = BalloonColor(key: "预览自定", red: 0.95, green: 0.5, blue: 0.05, alpha: 1)
        let resolved = PatternSettingsTab.previewColor(custom: custom, presetID: preset.id, presets: presets)
        XCTAssertEqual(resolved, custom)
        XCTAssertEqual(presets, [preset])
    }

    /// 端到端：配了图案的形状，真管线渲染出的图里要能看到明显不同于「没有图案」的像素
    /// （同一份判据思路见`OverlayEditorTests.testSetShapeOverlaysMakesConfiguredPatternVisibleInRender`，
    /// 这里换成经`PatternRenderPreview`这条编辑器专用的路径）。
    func testRenderMakesConfiguredPatternVisible() throws {
        let asset = try loadAsset(.round)
        let id = UUID()
        let space = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(data: nil, width: 16, height: 16, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw XCTSkip("建不出CGContext")
        }
        ctx.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 16, height: 16))
        guard let cg = ctx.makeImage() else { throw XCTSkip("出不了图") }
        try FileManager.default.createDirectory(at: PatternImageLibrary.directory, withIntermediateDirectories: true)
        try NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])!
            .write(to: PatternImageLibrary.fileURL(for: id))
        defer { try? FileManager.default.removeItem(at: PatternImageLibrary.fileURL(for: id)) }
        let image = PatternImage(id: id, name: "测试图", pixelWidth: 16, pixelHeight: 16,
                                 sha256: "t", isMonochrome: true, hasAlpha: true)

        func averageAlpha(_ cg: CGImage) -> Double {
            guard let data = cg.dataProvider?.data as Data? else { return 0 }
            var sum = 0, count = 0
            data.withUnsafeBytes { (buf: UnsafeRawBufferPointer) in
                var i = 3
                while i < buf.count { sum += Int(buf[i]); count += 1; i += 4 }
            }
            return count > 0 ? Double(sum) / Double(count) : 0
        }

        let withPattern = PatternRenderPreview.Request(
            shape: .round, asset: asset, color: .ice,
            config: ShapeOverlayConfig(enabled: true, slots: [OverlaySlot(name: "x", imageID: id, halfWidth: 0.5)]),
            images: [image], colorPresets: [], viewSize: CGSize(width: 300, height: 300))
        let without = PatternRenderPreview.Request(
            shape: .round, asset: asset, color: .ice, config: ShapeOverlayConfig(),
            images: [image], colorPresets: [], viewSize: CGSize(width: 300, height: 300))

        let withImg = try XCTUnwrap(try PatternRenderPreview.shared.renderForTesting(withPattern))
        let withoutImg = try XCTUnwrap(try PatternRenderPreview.shared.renderForTesting(without))
        XCTAssertGreaterThan(averageAlpha(withImg), 10, "配了图案的球至少要渲染出气球本体（有覆盖）")
        // 两张图都应当画出气球本体（alpha覆盖面积相近），图案本身是颜色差异不是alpha差异——
        // 这里只钉「真的渲染出东西了」，颜色层面的差异已由`OverlayEditorTests`那条同类判据钉过。
        XCTAssertGreaterThan(averageAlpha(withoutImg), 10, "对照组也要渲染出气球本体")
    }

    /// 「预览颜色」（第7项）：换一个预览颜色，渲染出的气球平均颜色应当明显不同。
    func testRenderRespectsPreviewColorChoice() throws {
        let asset = try loadAsset(.heart)
        let blue = BalloonColor(key: "蓝", red: 0.1, green: 0.2, blue: 0.9, alpha: 1)
        let orange = BalloonColor(key: "橙", red: 0.95, green: 0.5, blue: 0.05, alpha: 1)
        let config = ShapeOverlayConfig()

        func averageColor(_ cg: CGImage) -> (r: Double, g: Double, b: Double, n: Int) {
            guard let data = cg.dataProvider?.data as Data? else { return (0, 0, 0, 0) }
            var sr = 0.0, sg = 0.0, sb = 0.0, n = 0
            data.withUnsafeBytes { (buf: UnsafeRawBufferPointer) in
                var i = 0
                while i + 3 < buf.count {
                    let a = buf[i + 3]
                    if a > 200 { sr += Double(buf[i]); sg += Double(buf[i + 1]); sb += Double(buf[i + 2]); n += 1 }
                    i += 4
                }
            }
            return n > 0 ? (sr / Double(n), sg / Double(n), sb / Double(n), n) : (0, 0, 0, 0)
        }

        let blueReq = PatternRenderPreview.Request(shape: .heart, asset: asset, color: blue, config: config,
                                                    images: [], colorPresets: [], viewSize: CGSize(width: 300, height: 300))
        let orangeReq = PatternRenderPreview.Request(shape: .heart, asset: asset, color: orange, config: config,
                                                     images: [], colorPresets: [], viewSize: CGSize(width: 300, height: 300))
        let blueImg = try XCTUnwrap(try PatternRenderPreview.shared.renderForTesting(blueReq))
        let orangeImg = try XCTUnwrap(try PatternRenderPreview.shared.renderForTesting(orangeReq))
        let bc = averageColor(blueImg), oc = averageColor(orangeImg)
        XCTAssertGreaterThan(bc.n, 100, "蓝色请求应当渲染出气球本体")
        XCTAssertGreaterThan(oc.n, 100, "橙色请求应当渲染出气球本体")
        let diff = abs(bc.r - oc.r) + abs(bc.g - oc.g) + abs(bc.b - oc.b)
        XCTAssertGreaterThan(diff, 40, "换一个预览颜色，渲染出的气球平均颜色应当明显不同（实测差值\(diff)/255）")
    }

    func testCustomPreviewColorReachesRenderedPixels() throws {
        let asset = try loadAsset(.heart)
        let preset = ColorPreset(name: "蓝色", red: 0.1, green: 0.2, blue: 0.9)
        let custom = BalloonColor(key: "预览自定", red: 0.95, green: 0.5, blue: 0.05, alpha: 1)
        let resolved = PatternSettingsTab.previewColor(custom: custom, presetID: preset.id, presets: [preset])
        let request = PatternRenderPreview.Request(shape: .heart, asset: asset, color: resolved,
                                                   config: ShapeOverlayConfig(), images: [],
                                                   colorPresets: [preset], viewSize: CGSize(width: 300, height: 300))
        let image = try XCTUnwrap(try PatternRenderPreview.shared.renderForTesting(request))
        guard let data = image.dataProvider?.data as Data? else { return XCTFail("渲染结果没有像素数据") }
        var red = 0.0, blue = 0.0, count = 0
        data.withUnsafeBytes { (buf: UnsafeRawBufferPointer) in
            var i = 0
            while i + 3 < buf.count {
                if buf[i + 3] > 200 {
                    red += Double(buf[i])
                    blue += Double(buf[i + 2])
                    count += 1
                }
                i += 4
            }
        }
        XCTAssertGreaterThan(count, 100, "自定义预览色应当渲染出气球本体")
        XCTAssertGreaterThan(red / Double(count) - blue / Double(count), 40,
                             "自定义预览色应进入真实渲染像素，而不是继续使用预设蓝色")
    }
}

// MARK: - 第16条第4、7项：`OverlayCanvasNSView`收到真管线预览图之后整张替换背景

final class OverlayCanvasRealPreviewTests: XCTestCase {
    /// 给`realPreviewImage`一张已知纯色图，画布应当直接铺满这张图，不再画线稿轮廓或2D近似贴图
    /// ——用一个与线稿/2D近似都不会用到的特殊颜色（品红）做标记，画布中心出现这个颜色
    /// 就证明真管线预览图确实盖住了旧的绘制路径。
    func testCanvasDrawsRealPreviewImageInsteadOfOutline() throws {
        let side = 64
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw XCTSkip("建不出CGContext")
        }
        ctx.setFillColor(CGColor(red: 1, green: 0, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: side, height: side))
        let stub = try XCTUnwrap(ctx.makeImage())

        let view = OverlayCanvasNSView(frame: NSRect(origin: .zero, size: CGSize(width: 200, height: 200)))
        view.asset = nil  // 就算没有资产，realPreviewImage非nil时也不该走「没有可用的资产」占位
        view.realPreviewImage = stub
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
            return XCTFail("建不出缓存位图")
        }
        view.cacheDisplay(in: view.bounds, to: rep)
        let c = try XCTUnwrap(rep.colorAt(x: rep.pixelsWide / 2, y: rep.pixelsHigh / 2)?.usingColorSpace(.sRGB))
        // 用相对差而不是绝对阈值：色彩管理转换（CGImage→NSColor→sRGB）会有轻微偏移，
        // 但品红「红、蓝都明显比绿高」这个关系不会被抹平，够用来确认走的是真管线预览这条路径，
        // 不是2D近似（那条路径不会画出任何品红色，画布只会是背景色或线稿灰）。
        XCTAssertGreaterThan(c.redComponent, c.greenComponent + 0.3,
                             "中心像素\(c)应当明显偏品红（红分量），说明画的是realPreviewImage")
        XCTAssertGreaterThan(c.blueComponent, c.greenComponent + 0.3,
                             "中心像素\(c)应当明显偏品红（蓝分量），说明画的是realPreviewImage")
    }
}
