import Testing
import Foundation
@testable import BalloonSpace

/// UI translation coverage: both tables carry the same keys, and every key that was
/// found untranslated in the 2026-12 audit resolves to non-Chinese text in English and Japanese.
/// Mutates the global `Localization.current`, so the suite stays on the main actor
/// with synchronous bodies (no other main-actor test can interleave) and restores it.
@MainActor
@Suite struct LocalizationCoverageTests {
    /// Keys added by the audit (message keys that reached `L()` without a table entry).
    static let auditedKeys: [String] = [
        "CSV 第 %d 行无效：须为有限数字，λ ≥ 1 且递增，张力不得下降。原文件未改变。",
        "CSV 第 %d 行的 ΔP 与 2T × 倍率 / (λr₀) 相差 %.3g（允许 %.0e）。未导入。",
        "CSV 首行须含 lambda 与 dP_Pa 列（可选 T_N_per_m）。原文件未改变。",
        "CSV：逐行保留 %d 个节点，未重采样或平滑。",
        "SVG为空或超过8 MiB。原文件和草稿已保留。",
        "T 取自文件。由各行得出 r₀/倍率 = %.9g m；采用 r₀ = %.9g m、倍率 %.9g。ΔP 与 2T × 倍率 / (λr₀) 最大相对偏差 %.3g。",
        "保存SVG草稿后，可生成、预览并显式添加候选气球。",
        "保留原颈部时请将颈长保持为1.00倍，或选择标准气嘴。",
        "候选包超出文件大小限制。",
        "候选发布的磁盘空间不足，原草稿和当前候选已保留。",
        "候选状态见生成结果",
        "关闭将取消正在进行的生成；已经发布的结果保留。",
        "取消生成",
        "受信任生成器未配置或已改变。请联系构建提供者，原草稿保留。",
        "另存为新曲线",
        "另补固定首点 λ = 1, T = 0。",
        "只能添加为副本。",
        "启用草稿生成",
        "图案配置…",
        "导入曲线库或 CSV…",
        "工具文件不是普通文件或超出读取限制。",
        "工具路径必须为真实目录，不能是符号链接。",
        "工具输出超出限制。",
        "已保存的草稿已改变，请关闭并重新打开最新版本。",
        "已保留候选选择，但当前运行世界拒绝创建；没有替换原有气球。",
        "已有检查记录，候选可用性见生成结果",
        "已添加候选气球，可从现有新增气球菜单再次选择。",
        "已生成候选；未作完整动态认证。",
        "开机启动尚未生效。请在系统设置的登录项里批准；若没有此项，先关闭再重新开启。",
        "当前生成配方不支持孔洞。原草稿保留。",
        "当前运行路径暂不支持此操作；设置与入口保留",
        "形状空间不足以满足生成带区约束。请调整形状或连接高度。",
        "必须提供实测原生实现与标准气嘴依赖SHA-256。",
        "放弃修改",
        "放弃未保存的修改？",
        "文件无 T 列：按 T = ΔP × λ × r₀ / (2 × 倍率) 换算，r₀ = %.9g m、倍率 %.9g。",
        "无图案",
        "无法识别此 BalloonSpace 文件。",
        "既有检查未通过，候选可用性见生成结果",
        "未认证候选的标准轮廓预览",
        "未认证候选的隔离物理体轮廓预览",
        "材料候选支持的颈部柔软度：50",
        "标准种子输入绑定不匹配。",
        "检查未完成，候选可用性见生成结果",
        "正在取消生成，等待任务结束…",
        "正在检查受信任生成器及已有结果…",
        "正在生成并检查候选…",
        "此候选不提供轮廓预览。",
        "此候选当前使用既有 World1 后端；请在 SVG 开发构建中使用 --legacy-world1-backend。",
        "此形状已有不同内容正在使用，不能静默替换。请用「另存为新形状」保存后重新生成，再添加。",
        "此构建不提供草稿生成。",
        "此结果属于先前保存的草稿。保存修改后可重新生成。",
        "此草稿已有生成任务，请等待其结束。",
        "气嘴连接处的几何顺序不符合生成条件。请调整形状或连接高度。",
        "添加此候选气球",
        "物理模拟已停止，无法从存档恢复",
        "现有存档未被改动。请退出后重新打开 BalloonSpace。",
        "现有生成工具无法处理此输入。原草稿已保留；诊断细节已记录在工具回执中。",
        "生成/查看结果",
        "生成仅在明确启用后运行。",
        "生成器就绪。请先保存所有修改。",
        "生成工具回执格式无效。",
        "生成工具异常退出；原草稿已保留。",
        "生成工具输出SHA-256不匹配。",
        "生成工具输出超出限制。",
        "生成已取消。原草稿和已有结果保留。",
        "生成未认证候选",
        "生成资产必须是完整JSON对象。",
        "生成资产来源绑定不匹配。",
        "生成超时。原草稿和已有结果保留。",
        "生成输出未匹配实测标准种子、来源或静态材料；原草稿已保留。",
        "磁盘空间不足，未启动生成；原草稿已保留。",
        "自定义形状",
        "运行时绑定回执超出限制。",
        "还原到已保存",
        "这个文件不是世界存档。",
        "这里保存SVG轮廓和选择；在生成结果中可显式添加可用候选。",
        "选区未明确包含可用气嘴，请调整原颈部选区或选择标准气嘴。",
        "随机换一组",
        "静态生成配方无效。",
        "%@ 已在曲线库中（内容相同），未重复添加。",
        "曲线库无法读取，此版本无法显示其中的曲线。文件保持原样，未被改动；为避免覆盖，已禁止修改曲线库。",
        "曲线库无法读取，文件保持原样、未被改动；为避免覆盖，此版本不会修改曲线库。"
    ]

    private static let cjk = try! NSRegularExpression(pattern: "[\\u3400-\\u9fff]")
    private static let kana = try! NSRegularExpression(pattern: "[\\u3040-\\u30ff]")
    private static let specifier = try! NSRegularExpression(pattern: "%[0-9$]*[.0-9]*[@dfegsx]")

    private static func specifiers(_ s: String) -> [String] {
        specifier.matches(in: s, range: NSRange(s.startIndex..., in: s)).map { String(s[Range($0.range, in: s)!]) }
    }
    private static func has(_ regex: NSRegularExpression, _ s: String) -> Bool {
        regex.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil
    }

    @Test func tablesCoverTheSameKeys() {
        let en = Set(Localization.english.keys), ja = Set(Localization.japanese.keys)
        #expect(en.subtracting(ja).sorted() == [])
        #expect(ja.subtracting(en).sorted() == [])
        #expect(Localization.english.keys.allSatisfy { Localization.japanese[$0] != nil })
    }

    @Test func auditedKeysAreInBothTablesWithTheSameFormatSpecifiers() {
        #expect(Set(Self.auditedKeys).count == Self.auditedKeys.count)
        for key in Self.auditedKeys {
            guard let en = Localization.english[key], let ja = Localization.japanese[key] else {
                Issue.record("missing table entry: \(key)"); continue
            }
            #expect(Self.specifiers(en) == Self.specifiers(key), "English specifiers: \(key)")
            #expect(Self.specifiers(ja) == Self.specifiers(key), "Japanese specifiers: \(key)")
        }
    }

    @Test func auditedKeysResolveToNonChineseText() {
        let previous = Localization.current
        defer { Localization.current = previous }
        Localization.current = .en
        for key in Self.auditedKeys {
            let text = L(key)
            #expect(text != key && !Self.has(Self.cjk, text), "English: \(key)")
        }
        Localization.current = .ja
        for key in Self.auditedKeys {
            let text = L(key)
            #expect(text != key && Self.has(Self.kana, text), "Japanese: \(key)")
        }
        Localization.current = .zh
        #expect(Self.auditedKeys.allSatisfy { L($0) == $0 })
    }
}
