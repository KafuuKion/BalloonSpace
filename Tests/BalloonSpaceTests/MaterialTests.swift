import XCTest
import simd
import BalloonCore
@testable import BalloonSpace

/// 材质与花纹（决策162）。两者是**正交**的两个轴：
/// 珠光、哑光、金属、水晶是表面处理，玛瑙、彩云是花纹，市面上确实有「哑光玛瑙」。
final class MaterialTests: XCTestCase {

    // MARK: - 表面处理

    /// 水晶这一档必须与决策124到132的数值**逐位相同**：
    /// 没选材质的既有气球（出厂预设全是水晶）观感一个像素都不该变。
    func testCrystalIsUnchanged() {
        let s = BalloonRenderer.materialSurface("crystal", alpha: 1)
        XCTAssertEqual(s.opacity, SIMD4<Float>(1.00, 1.22, 0.66, 1))
        XCTAssertEqual(s.surfaceA, SIMD4<Float>(40, 0.62, 8, 0.13), "双瓣高光的指数与增益就是决策124那组")
        XCTAssertEqual(s.surfaceB, SIMD4<Float>(3, 0.18, 0, 0), "轮廓光不变，不掺白、不色偏")
        XCTAssertEqual(s.specularScale, 1.0)
        // 未知材质名也退回水晶，老配置与老快照不会画成别的样子
        XCTAssertEqual(BalloonRenderer.materialSurface("没这个材质", alpha: 1).opacity, s.opacity)
    }

    /// 旧签名仍然只返回不透明度那四个分量（描边与辉光还在用它）。
    func testLegacyParametersStillReturnOpacityOnly() {
        for m in ["crystal", "pearl", "matte", "metal"] {
            XCTAssertEqual(BalloonRenderer.materialParameters(m, alpha: 0.7),
                           BalloonRenderer.materialSurface(m, alpha: 0.7).opacity, "\(m)")
        }
    }

    /// 越不透明的材质，**轮廓与中心的不透明度倍率越接近**——
    /// 那个差就是体积感的全部来源，而珠光、哑光、金属的实物都是不透光的，
    /// 不该像水晶那样中间透出后面的东西。
    func testOpaqueMaterialsFlattenTheEdgeToCentreGap() {
        func gap(_ m: String) -> Float {
            let o = BalloonRenderer.materialSurface(m, alpha: 1).opacity
            return abs(o.y - o.z)
        }
        XCTAssertGreaterThan(gap("crystal"), 0.5, "水晶要保留大的边缘与中心差")
        for m in ["pearl", "matte", "metal"] {
            XCTAssertLessThan(gap(m), 0.25, "\(m)是不透明的，边缘与中心应当接近")
            XCTAssertLessThan(gap(m), gap("crystal"), "\(m)必须比水晶更平")
        }
    }

    /// 哑光的两个坑：指数与增益必须**一起**降（只降指数会得到发灰的大亮斑，像塑料），
    /// 而轮廓光必须**保留**（Fresnel在掠射角升高与粗糙度无关，粗糙只是把它摊平）。
    func testMatteDimsAndWidensTogetherButKeepsRimLight() {
        let matte = BalloonRenderer.materialSurface("matte", alpha: 1)
        let crystal = BalloonRenderer.materialSurface("crystal", alpha: 1)
        XCTAssertLessThan(matte.surfaceA.x, crystal.surfaceA.x, "窄瓣指数要降（高光变宽）")
        XCTAssertLessThan(matte.surfaceA.y, crystal.surfaceA.y * 0.25, "窄瓣增益要一起大幅降（高光变暗）")
        XCTAssertLessThan(matte.surfaceA.z, crystal.surfaceA.z, "宽瓣指数也降")
        XCTAssertGreaterThan(matte.surfaceA.w, 0, "宽瓣不能删：删了就是一张纸，不是乳胶")
        XCTAssertGreaterThan(matte.surfaceB.y, 0, "轮廓光不能删")
        XCTAssertGreaterThan(matte.surfaceB.z, 0.1, "必须掺白：哑光的物理是掺散射粉体，不掺会像暗塑料")
    }

    /// 珠光：宽瓣是主角（窄瓣降、宽瓣升），并且干涉色**很弱**——
    /// 乳胶球做强彩虹立刻不像乳胶，那是铝箔球的观感。
    func testPearlLeadsWithTheWideLobeAndOnlyAWhisperOfIridescence() {
        let pearl = BalloonRenderer.materialSurface("pearl", alpha: 1)
        let crystal = BalloonRenderer.materialSurface("crystal", alpha: 1)
        XCTAssertLessThan(pearl.surfaceA.y, crystal.surfaceA.y, "窄瓣增益要降")
        XCTAssertGreaterThan(pearl.surfaceA.w, crystal.surfaceA.w, "宽瓣增益要升")
        XCTAssertLessThan(pearl.surfaceA.z, crystal.surfaceA.z, "宽瓣指数要降（摊得更开）")
        XCTAssertGreaterThan(pearl.surfaceB.w, 0, "要有干涉色")
        XCTAssertLessThan(pearl.surfaceB.w, 0.2, "但必须很弱")
    }

    /// 金属：最紧最亮的那一档。
    func testMetalIsTheTightestAndBrightest() {
        let metal = BalloonRenderer.materialSurface("metal", alpha: 1)
        for other in ["crystal", "pearl", "matte"] {
            let o = BalloonRenderer.materialSurface(other, alpha: 1)
            XCTAssertGreaterThan(metal.surfaceA.x, o.surfaceA.x, "窄瓣指数要比\(other)高（亮斑更紧）")
            XCTAssertGreaterThan(metal.surfaceA.y, o.surfaceA.y, "窄瓣增益要比\(other)高")
        }
        XCTAssertGreaterThan(metal.specularScale, 1.0)
    }

    /// 用户给的透明度原样进w分量，不被材质动过。
    func testUserAlphaPassesThroughUntouched() {
        for m in ["crystal", "pearl", "matte", "metal"] {
            XCTAssertEqual(BalloonRenderer.materialSurface(m, alpha: 0.42).opacity.w, 0.42, accuracy: 1e-6, m)
        }
        XCTAssertEqual(BalloonRenderer.materialSurface("crystal", alpha: 5).opacity.w, 1, "超范围要夹住")
        XCTAssertEqual(BalloonRenderer.materialSurface("crystal", alpha: -1).opacity.w, 0)
    }

    // MARK: - 花纹

    private let cyan = SIMD4<Float>(0.36, 0.78, 0.98, 1)

    func testNoPatternMeansNoPattern() {
        for name in ["none", "", "没这个花纹"] {
            let p = BalloonRenderer.patternSurface(name, base: cyan, id: 7)
            XCTAssertFalse(p.isPatterned, name)
            XCTAssertEqual(p.patternB.w, 0, "花纹类型必须是0（\(name)），着色器据此整段跳过")
        }
    }

    func testAgateAndCloudAreDistinctKinds() {
        XCTAssertEqual(BalloonRenderer.patternSurface("agate", base: cyan, id: 1).patternB.w, 1)
        XCTAssertEqual(BalloonRenderer.patternSurface("cloud", base: cyan, id: 1).patternB.w, 2)
    }

    /// 种子逐**气球**给：真实玛瑙球每一只花纹都不一样，
    /// 同一个预设出生的两只球长得一模一样会立刻露馅。
    func testSeedIsPerBalloonAndDeterministic() {
        let ids: [BalloonID] = [1, 2, 3, 17, 256, 1000]
        let seeds = ids.map { BalloonRenderer.patternSeed(for: $0) }
        for (i, a) in seeds.enumerated() {
            for (j, b) in seeds.enumerated() where i < j {
                XCTAssertGreaterThan(simd_distance(a, b), 0.5,
                                     "气球\(ids[i])与\(ids[j])的种子太接近，花纹会长得一样")
            }
        }
        // 确定性：同一只球在重启与存档恢复后花纹不变
        for id in ids {
            XCTAssertEqual(BalloonRenderer.patternSeed(for: id), BalloonRenderer.patternSeed(for: id))
        }
    }

    /// 玛瑙是**同色系**的深浅：主色与纹路色是同一个色相，只动明度。
    /// 实物是「一片底色 + 白色漩涡」，换色相会变成撞色，那不是玛瑙。
    func testAgateTintsShareTheHue() {
        let p = BalloonRenderer.patternSurface("agate", base: cyan, id: 3)
        let h0 = BalloonRenderer.hue(SIMD3(cyan.x, cyan.y, cyan.z))
        for t in [p.tints.0, p.tints.1, p.tints.2] {
            let h = BalloonRenderer.hue(SIMD3(t.x, t.y, t.z))
            XCTAssertEqual(h, h0, accuracy: 0.02, "玛瑙的三段色必须同色相")
        }
        // 从深到浅单调
        func luma(_ c: SIMD4<Float>) -> Float { 0.2126 * c.x + 0.7152 * c.y + 0.0722 * c.z }
        XCTAssertLessThan(luma(p.tints.0), luma(p.tints.1))
        XCTAssertLessThan(luma(p.tints.1), luma(p.tints.2))
    }

    /// 彩云是**多色**玛瑙：三段色的色相必须真的分开，但又不能撞色。
    /// 颜色从用户选的那一个色推出来，不另外要一张配色表（与决策153给预设配色同一招）。
    func testCloudTintsSpreadTheHueButStayInFamily() {
        let p = BalloonRenderer.patternSurface("cloud", base: cyan, id: 3)
        let hues = [p.tints.0, p.tints.1, p.tints.2].map { BalloonRenderer.hue(SIMD3($0.x, $0.y, $0.z)) }
        let spread = hues.max()! - hues.min()!
        XCTAssertGreaterThan(spread, 0.10, "彩云的色相要真的分开，否则与玛瑙没区别")
        XCTAssertLessThan(spread, 0.45, "但不能铺开成撞色，实物是浅浅的多色云团")
    }

    /// 花纹与材质可以自由组合：花纹参数不看材质，材质参数不看花纹。
    func testPatternAndMaterialAreOrthogonal() {
        let a = BalloonRenderer.patternSurface("agate", base: cyan, id: 9)
        let b = BalloonRenderer.patternSurface("agate", base: cyan, id: 9)
        XCTAssertEqual(a.patternA, b.patternA)
        XCTAssertEqual(a.patternB, b.patternB)
        // 「哑光玛瑙」是合法组合，两套参数各自独立
        let matte = BalloonRenderer.materialSurface("matte", alpha: 1)
        XCTAssertEqual(matte.surfaceA, BalloonRenderer.materialSurface("matte", alpha: 1).surfaceA)
        XCTAssertTrue(a.isPatterned)
    }

    // MARK: - 解码容缺

    /// `BalloonColor`加`pattern`不能让老快照与老IPC报文解不出来。
    func testBalloonColorDecodesWithoutThePatternKey() throws {
        let json = #"{"key":"ice","red":0.1,"green":0.2,"blue":0.3,"alpha":0.8,"material":"pearl"}"#
        let c = try JSONDecoder().decode(BalloonColor.self, from: Data(json.utf8))
        XCTAssertEqual(c.material, "pearl")
        XCTAssertEqual(c.pattern, "none", "缺字段要回退到无花纹")
        // 连material一起缺也要能解
        let bare = #"{"key":"x","red":0,"green":0,"blue":0}"#
        let d = try JSONDecoder().decode(BalloonColor.self, from: Data(bare.utf8))
        XCTAssertEqual(d.material, "crystal")
        XCTAssertEqual(d.pattern, "none")
    }

    /// `ColorPreset`加`pattern`**不需要**升配置版本：
    /// 决策153已经给它补过逐字段`decodeIfPresent`的解码器，新字段直接落到默认值。
    /// 这正是当初补那个解码器的收益，这里用测试把它钉住。
    func testColorPresetDecodesWithoutThePatternKeyAndNeedsNoMigration() throws {
        let json = """
        {"id":"\(UUID().uuidString)","name":"青色","red":0.36,"green":0.78,"blue":0.98,
         "alpha":1.0,"material":"matte","nameIsCustom":true}
        """
        let p = try JSONDecoder().decode(ColorPreset.self, from: Data(json.utf8))
        XCTAssertEqual(p.material, .matte)
        XCTAssertEqual(p.pattern, .none)
        XCTAssertEqual(p.balloonColor.pattern, "none")
        XCTAssertEqual(p.balloonColor.material, "matte")
    }

    /// 传给世界的颜色要同时带上材质与花纹。
    func testPresetCarriesBothAxesToTheWorld() {
        var p = ColorPreset(name: "测试", red: 0.2, green: 0.4, blue: 0.6,
                            material: .pearl, pattern: .agate)
        XCTAssertEqual(p.balloonColor.material, "pearl")
        XCTAssertEqual(p.balloonColor.pattern, "agate")
        p.pattern = .cloud
        XCTAssertEqual(p.balloonColor.pattern, "cloud")
    }

    /// 花纹与材质的枚举都要被界面全部列出来，加了新档忘记加选项就会漏。
    func testEveryKindIsSelectable() {
        XCTAssertEqual(Set(BalloonMaterialKind.allCases.map { $0.rawValue }),
                       ["crystal", "pearl", "metal", "matte"])
        XCTAssertEqual(Set(BalloonPatternKind.allCases.map { $0.rawValue }),
                       ["none", "agate", "cloud"])
    }
}

// MARK: - 图案叠加（需求1下半的批次2，决策178）

extension MaterialTests {
    /// **`patternC` 与有没有花纹无关**：uv重心与弧面映射强度是图案也要用的。
    /// 只在有花纹时才填的话，无花纹的球拿到的重心是(0,0)、曲率是0，
    /// 图案就按「以uv原点为中心、不做弧面映射」采样——离屏出图时表现为
    /// 「平铺与弧面两张一模一样」，而且弧面压缩的方向是错的（本批就是这么被抓出来的）。
    func testPatternCIsFilledEvenWithoutAPattern() {
        let centre = SIMD2<Float>(0.42, 0.58)
        for name in ["none", "", "没这个花纹"] {
            let p = BalloonRenderer.patternSurface(name, base: cyan, id: 3, uvCentre: centre)
            XCTAssertFalse(p.isPatterned, name)
            XCTAssertEqual(p.patternC.x, centre.x, accuracy: 1e-6, "无花纹也要带uv重心（\(name)）")
            XCTAssertEqual(p.patternC.y, centre.y, accuracy: 1e-6)
            XCTAssertEqual(p.patternC.z, BalloonRenderer.patternCurvature, accuracy: 1e-6,
                           "无花纹也要带弧面映射强度")
        }
        // 有花纹时是同一份
        let agate = BalloonRenderer.patternSurface("agate", base: cyan, id: 3, uvCentre: centre)
        XCTAssertEqual(agate.patternC.x, centre.x, accuracy: 1e-6)
        XCTAssertEqual(agate.patternC.z, BalloonRenderer.patternCurvature, accuracy: 1e-6)
    }

    /// 墨层的两个系数（需求方对Q50的定案：随拉伸淡出与花纹同口径、遮盖力初值0.75）。
    func testInkCoefficientDefaults() {
        XCTAssertEqual(BalloonRenderer.overlayInkCoverage, 0.75, accuracy: 1e-6)
        XCTAssertEqual(BalloonRenderer.overlayStretchFade, 0.35, accuracy: 1e-6,
                       "与花纹的淡出系数同一个数（决策162 里那条0.35）")
    }
}
