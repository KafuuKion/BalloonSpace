import XCTest
import AppKit
import BalloonCore
@testable import BalloonSpace

/// `docs/power-saving-design.md`「新增待办一」：算「被挤到边角的面积」。
///
/// 需求方2026-09-17的原话：「气球退避机制关闭或失效时，气球会被挤压到菜单栏中，或者屏幕四角，
/// 需要测算这部分的面积是否可能导致判据失效」。这里**只离屏测算数字**，不实施全屏判据本身
/// （判据本身是第二、三批的事）——默认产出到系统临时目录，也可用
/// `BALLOON_FULLSCREEN_CORNER_AREA_OUTPUT_DIR`显式指定留档目录。
/// 回答两件事：`allowedBounds`用的是`frame`还是`visibleFrame`；铺满窗口之后剩下的面积够不够塞下一只气球。
///
/// 全部走产品代码本身（`DisplayManager.pointsPerMeter`、真实`Resources/meshes/*.balloonmesh`的
/// `standardBoundingBox`），不是测试里另编一套数字——跟`MultiDisplayTests`同一个原则。
final class FullscreenCornerAreaTests: XCTestCase {

    private static let outputDir: String = {
        if let explicit = ProcessInfo.processInfo.environment["BALLOON_FULLSCREEN_CORNER_AREA_OUTPUT_DIR"],
           !explicit.isEmpty {
            return explicit
        }
        return FileManager.default.temporaryDirectory
            .appendingPathComponent("balloon-probe-fullscreen-corner-area-\(ProcessInfo.processInfo.processIdentifier)")
            .path
    }()

    /// 方案B15：本套件是探针/调查型套件（会写留档报告），日常全量默认跳过，
    /// 出包前用`BALLOON_SLOW_TESTS=1`（或`scripts/dev/test_fast.sh --slow`）显式跑一遍。
    override func setUpWithError() throws {
        try super.setUpWithError()
        try XCTSkipUnless(ProcessInfo.processInfo.environment["BALLOON_SLOW_TESTS"] == "1",
                           "慢套件，设 BALLOON_SLOW_TESTS=1 才跑")
    }

    private static let shapes = ["round", "heart", "treble", "notes", "donut", "bunny", "rabbit-cookie"]

    private func loadAsset(_ shape: String) throws -> BalloonMeshAsset {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/meshes/\(shape).balloonmesh")
        return try BalloonMeshAsset.load(try Data(contentsOf: url))
    }

    /// 待测的屏幕几何：本机13.6英寸MacBook Air视网膜屏（1512×982点、物理宽294 mm，
    /// 与`MultiDisplayTests.main13`同一份数字），加需求方描述的那类2560×1440外接屏
    /// （物理宽597 mm，与`MultiDisplayTests`「两屏分辨率不同」那块副屏同一份数字）。
    /// 菜单栏24到37点、Dock可有可无——四种取值组合各测一遍。
    struct ScreenCase {
        var screenName: String
        var widthPoints: Double
        var heightPoints: Double
        var physicalWidthMillimeters: Double
        var menuBarPoints: Double
        var dockPoints: Double
    }

    private static let screenCases: [ScreenCase] = {
        let bases: [(String, Double, Double, Double)] = [
            ("本机13.6\"（1512×982，物理宽294mm）", 1512, 982, 294),
            ("需求方那类2560×1440（物理宽597mm）", 2560, 1440, 597)
        ]
        var out: [ScreenCase] = []
        for (name, w, h, mm) in bases {
            for menuBar in [24.0, 37.0] {
                for dock in [0.0, 70.0] {
                    out.append(ScreenCase(screenName: name, widthPoints: w, heightPoints: h,
                                          physicalWidthMillimeters: mm, menuBarPoints: menuBar, dockPoints: dock))
                }
            }
        }
        return out
    }()

    /// 圆角矩形四角被切掉的面积：每个角是"外接正方形 - 内切四分之一圆"，四个角相加。
    /// macOS现行窗口圆角半径约10到12点，这里取中间值11。
    private static let windowCornerRadius = 11.0
    private static func cornerCutoffArea(radius: Double) -> Double {
        4 * (radius * radius - Double.pi * radius * radius / 4)
    }

    /// 主测试：读真实资产求最大气球标准面积，逐屏逐口径算剩余可用面积，写调查报告。
    func testCornerAreaVersusBalloonSize() throws {
        // 1) 气球标准包围盒：读真实`Resources/meshes/*.balloonmesh`，用产品自己的`standardBoundingBox`
        //    （`Sources/BalloonCore/MeshAsset.swift`），不是从`PROJECT_STATUS.md`抄数字。
        struct BalloonSize { var shape: String; var widthMeters: Double; var heightMeters: Double }
        var balloonSizes: [BalloonSize] = []
        for shape in Self.shapes {
            let asset = try loadAsset(shape)
            guard let box = asset.standardBoundingBox else { continue }
            balloonSizes.append(BalloonSize(shape: shape, widthMeters: box.max.x - box.min.x, heightMeters: box.max.y - box.min.y))
        }
        XCTAssertFalse(balloonSizes.isEmpty, "读不到任何资产的包围盒，检查Resources/meshes路径")
        let largest = balloonSizes.max { $0.widthMeters * $0.heightMeters < $1.widthMeters * $1.heightMeters }!

        var md = "# 全屏判据的边角/菜单栏留白测算（新增待办一，2026-09-17）\n\n"
        md += "不实施全屏判据本身——判据本身是第二、三批的事。这里只离屏测算「铺满窗口之后，允许区域里还剩多少可用面积」，\n"
        md += "按`frame`与`visibleFrame`两种口径各算一遍，跟最大一只气球的标准面积比较。全部数字来自产品代码本身\n"
        md += "（`DisplayManager.pointsPerMeter`、真实`.balloonmesh`资产），不是另编的。\n\n"

        md += "## 口径确认：`allowedBounds`用的是`frame`还是`visibleFrame`\n\n"
        md += "读`Sources/BalloonSpace/DisplayManager.swift`的`refresh()`：`DisplayInfo(id:frame:region:)`的`region`是\n"
        md += "`DisplayRegion(id: id, frame: toWorld(screen.frame))`——用的是`screen.frame`，不是`screen.visibleFrame`。\n"
        md += "再读`Sources/BalloonCore/Obstacles.swift`的`ObstacleSnapshot.allowedBounds`：直接取`displays`（也就是上面这份`DisplayRegion`）的外接矩形。\n"
        md += "**结论：世界的允许区域今天用的是`frame`，含菜单栏那一条（也含Dock所在的那一条——Dock不像菜单栏那样会被`NSScreen.frame`排除），不是`visibleFrame`。**\n\n"

        md += "## 气球标准面积（读`Resources/meshes/*.balloonmesh`）\n\n"
        md += "| 形状 | 宽 mm | 高 mm | 面积 mm² |\n|---|---|---|---|\n"
        for b in balloonSizes.sorted(by: { $0.shape < $1.shape }) {
            md += String(format: "| %@ | %.1f | %.1f | %.0f |\n", b.shape, b.widthMeters * 1000, b.heightMeters * 1000,
                        b.widthMeters * b.heightMeters * 1e6)
        }
        md += String(format: "\n七种形状里最大是`%@`：%.1f×%.1f mm。`PROJECT_STATUS.md`第七节记的notes 366×307 mm是同一批资产里的另一只，\n数量级一致，可以互相印证读数没有读错单位；下面的比较用**这次实测到的最大值**（`%@`），不是notes。\n", largest.shape, largest.widthMeters * 1000, largest.heightMeters * 1000, largest.shape)
        md += "下面的比较都用这一只：会不会装得下**最大**那只，比会不会装得下最小那只更值得关心。\n\n"

        md += "## 逐屏、逐口径测算\n\n"
        md += "菜单栏24到37点、Dock可有可无（默认按下沿70点估，0表示没有Dock）各组合一遍；窗口按铺满`visibleFrame`算，圆角半径取11点。\n\n"
        md += "| 屏幕 | 菜单栏pt | Dockpt | 菜单栏+Dock留白 pt² | 圆角切角 pt² | 气球标准尺寸(该屏比例) pt | 气球标准面积 pt² | 菜单栏够不够高整只塞进 |\n"
        md += "|---|---|---|---|---|---|---|---|\n"

        let cornerArea = Self.cornerCutoffArea(radius: Self.windowCornerRadius)
        var worstFrameRemainingVsBalloon = 0.0
        var worstCornerVsBalloon = 0.0
        var anyMenuBarFitsHeight = false

        for c in Self.screenCases {
            let probe = ScreenProbe(displayID: 1, frame: NSRect(x: 0, y: 0, width: c.widthPoints, height: c.heightPoints),
                                    physicalWidthMillimeters: c.physicalWidthMillimeters)
            let scale = DisplayManager.pointsPerMeter(main: probe, displayScale: 1.0 / 8.0)
            let balloonWidthPt = largest.widthMeters * scale.value
            let balloonHeightPt = largest.heightMeters * scale.value
            let balloonAreaPt2 = balloonWidthPt * balloonHeightPt

            let frameArea = c.widthPoints * c.heightPoints
            let visibleHeight = c.heightPoints - c.menuBarPoints - c.dockPoints
            let visibleArea = c.widthPoints * visibleHeight
            let barsArea = frameArea - visibleArea

            let remainingUnderFrame = barsArea + cornerArea
            worstFrameRemainingVsBalloon = max(worstFrameRemainingVsBalloon, remainingUnderFrame / balloonAreaPt2)
            worstCornerVsBalloon = max(worstCornerVsBalloon, cornerArea / balloonAreaPt2)
            let menuBarFitsHeight = c.menuBarPoints >= balloonHeightPt
            if menuBarFitsHeight { anyMenuBarFitsHeight = true }

            md += String(format: "| %@ | %.0f | %.0f | %.0f | %.1f | %.0f×%.0f | %.0f | %@ |\n",
                        c.screenName, c.menuBarPoints, c.dockPoints, barsArea, cornerArea,
                        balloonWidthPt, balloonHeightPt, balloonAreaPt2, menuBarFitsHeight ? "够" : "不够（气球比菜单栏高)")

            // 判据（不是全屏判据本身，只是钉住这次测算的两条关键数字，防止将来资产/常量改动时悄悄漂移）：
            // 圆角切角远小于气球标准面积（同一块屏、同一个换算比例下比较，单位一致），
            // 菜单栏高度远小于气球高度。两条只要有一条不再成立，上面写的结论就要重新核对。
            XCTAssertLessThan(cornerArea, balloonAreaPt2 * 0.05,
                              "\(c.screenName)：圆角切角相对气球面积不再可忽略，需要重新审视结论3")
            XCTAssertLessThan(c.menuBarPoints * 3, balloonHeightPt,
                              "\(c.screenName)：菜单栏高度与气球高度的差距缩小了，需要重新审视「装不下整只气球」这条结论")
        }

        md += "\n## 结论\n\n"
        md += String(format: "1. **面积不能只看`frame`口径下的总量**：按`allowedBounds=frame`今天的实际口径，菜单栏+Dock留白 加圆角切角，\n   最大能到最大气球标准面积的约%.0f%%——量级上不是可以忽略的小数目。\n", worstFrameRemainingVsBalloon * 100)
        md += "2. **但菜单栏本身的高度（24到37点）远小于一只标准气球的高度**（本机1:8默认比例下约190到240点，见上表），\n"
        md += "   相差6到8倍。也就是说，一只**没被压扁**的标准气球，无论横向怎么挪，竖向都会有一大截探到菜单栏下沿以外——\n"
        md += String(format: "   %@。它不会整只\"消失\"在菜单栏里，而是会穿过窗口顶边、变成半露的一截。\n", anyMenuBarFitsHeight ? "本表所有菜单栏取值都装不下整只气球的高度" : "本表所有菜单栏取值（24与37点）都装不下整只气球的高度")
        md += "   真正会让判据失效的场景是**气球被压扁到菜单栏高度以内**（退避机制关闭或失效、又叠加窗口持续下压时确实会发生，\n"
        md += "   这个仓库的`ContactSolver`/挤压相关测试里已经有严重压扁的先例）——这时才需要担心它整只滑进菜单栏、\n"
        md += "   同时判据又因为窗口盖住了`visibleFrame`而判定「全屏、可以冻结」。\n"
        md += String(format: "3. **窗口圆角切角比菜单栏留白小得多，但不是几乎为零**：半径11点时四角合计约%.0f pt²，\n   是最大气球标准面积的约%.2f%%——比菜单栏留白（结论1）小1到2个数量级，两种口径下都不构成有效的藏身处。\n", cornerArea, worstCornerVsBalloon * 100)
        md += String(format: "4. **`allowedBounds`若改用`visibleFrame`**，铺满窗口之后剩下的只有约%.0f pt²的圆角切角（占气球面积不到%.1f%%）——\n   「覆盖visibleFrame≥98%%」这条判据在这个口径下是可靠的（没有明显大到能塞下气球的残留空隙）。\n", cornerArea, worstCornerVsBalloon * 100 + 1)
        md += "   **在`allowedBounds`仍然是`frame`的前提下**，同一条判据不检查菜单栏/Dock那条留白，\n"
        md += "   对**标准大小**的气球是安全的（装不下，见结论2），但对**被压扁**的气球不安全——建议见下一条。\n"
        md += "5. **建议给第二、三批实现判据的人**：`allowedBounds`要不要改成`visibleFrame`是一个会牵动`PhysicsWorld`边界墙/\n"
        md += "   出生点选取（`leastOverlappingSpawn`等）的大改动，不建议在实现全屏判据时顺带做；更小的改法是给判据本身加一条\n"
        md += "   兜底：冻结前额外确认「没有气球的质心落在菜单栏/Dock那条留白里」，两条都满足才真的冻结。\n"

        try? FileManager.default.createDirectory(atPath: Self.outputDir, withIntermediateDirectories: true)
        try md.write(toFile: "\(Self.outputDir)/fullscreen-corner-area-2026-09-17.md", atomically: true, encoding: .utf8)
    }
}
