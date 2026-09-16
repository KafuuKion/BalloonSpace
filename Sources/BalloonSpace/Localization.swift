import Foundation

/// 多语言（需求4.1.4.1「应用语言：跟随系统、中英日」）。
///
/// 键就是中文原文：界面代码里写`L("通用")`，中文直接命中、英日查表。查不到时回退中文原文，
/// 因此新增字串不会出现空白，只是暂时不翻译。语言在设置里改后立刻生效（界面重建）。
enum Localization {
    /// 当前语言。`AppSettings.language`为`.system`时按系统首选语言判定。
    static var current: AppLanguage = .system {
        didSet { resolved = Localization.resolve(current) }
    }
    private static var resolved: AppLanguage = Localization.resolve(.system)

    static func resolve(_ language: AppLanguage) -> AppLanguage {
        guard language == .system else { return language }
        for code in Locale.preferredLanguages {
            let lower = code.lowercased()
            if lower.hasPrefix("zh") { return .zh }
            if lower.hasPrefix("ja") { return .ja }
            if lower.hasPrefix("en") { return .en }
        }
        return .zh
    }

    static func string(_ zh: String) -> String {
        switch resolved {
        case .en: return english[zh] ?? zh
        case .ja: return japanese[zh] ?? zh
        default: return zh
        }
    }

    static let english: [String: String] = [
        "跟随系统": "Follow System", "中文": "中文", "日本語": "日本語",
        "自动": "Automatic", "辅助功能事件": "Accessibility Events", "轮询": "Polling",
        "硬边界": "Hard Edges", "软边界": "Soft Edges", "连接": "Connected",
        "广域": "Wide Area", "选定显示器": "Selected Displays",
        "暂停": "Pause", "解除暂停": "Resume", "减速": "Slow Down", "中止": "Suspend", "退出": "Quit",
        "通用": "General", "颜色配置": "Colors", "气球配置": "Balloons",
        "物理配置": "Physics", "快捷键": "Shortcuts",
        "开机启动": "Launch at Login", "显示Dock栏图标": "Show Dock Icon",
        "显示菜单栏图标": "Show Menu Bar Icon",
        "普通应用窗口": "Normal Windows", "浮动窗口与面板": "Floating Windows and Panels",
        "桌面部件": "Desktop Widgets", "全屏窗口": "Full Screen Windows",
        "菜单、Dock与系统界面": "Menus, Dock and System UI",
        "性能警报通知": "Performance Alert Notification",
        "性能警报后行为通知": "Notify Before Alert Action",
        "应用语言": "Language", "窗口追踪模式": "Window Tracking Mode",
        "性能警报后行为": "Action After Alert", "多显示器行为": "Multiple Displays",
        "窗口障碍物过滤": "Window Obstacle Filter", "性能警报": "Performance Alert",
        "重启渲染": "Restart Rendering",
        "最大渲染帧率": "Max Render Frame Rate", "窗口捕获频率": "Window Capture Rate",
        "物理演算频率": "Physics Rate", "性能警报缓冲时间": "Alert Buffer Time",
        "应用按这里配置的颜色给气球着色。指定透明度时只调整气球中间部分，轮廓边缘保持不透明。":
            "Balloons are tinted with the colors configured here. Alpha affects only the middle of a balloon; the outline stays opaque.",
        "水晶": "Crystal", "珠光": "Pearl", "金属": "Metal", "哑光": "Matte",
        "占屏幕宽度的百分比": "Percent of Screen Width",
        "球皮（均匀漏气）": "Skin (uniform leak)", "气嘴（有气体矢量）": "Nozzle (with gas vector)",
        "气嘴": "Nozzle", "鼠标位置": "Cursor", "均匀": "Uniform",
        "气嘴（凭空移除气体）": "Nozzle (remove gas)", "气嘴（向外放气）": "Nozzle (vent outward)",
        "缺少资产": "asset missing",
        "当前版本提供下列内置气体与液体，参数由物理常数表给出；自定义气体待后续迭代（见口径清单Q46）。":
            "This version ships the built-in gases and liquids below, with parameters from the physical constants table. Custom gases are planned for a later iteration (see Q46).",
        "使用标定后的默认值（2.8 g的12英寸加厚气球）；自定义曲线待后续迭代加入绘图工具。":
            "Uses the calibrated defaults (a 2.8 g 12-inch thickened balloon). Custom curves await a later iteration with a drawing tool.",
        "勾选后快捷键在任何应用中都响应。开启时会做一次冲突检查，冲突项在下方高亮，本次只注册未冲突的快捷键。":
            "When enabled, shortcuts respond in any application. Turning it on runs a one-time conflict check; conflicting entries are highlighted below and only the others are registered.",
        "冲突": "conflict",
        "启动时重置气球数量": "Reset Balloon Count on Launch",
        "启动时随机气球颜色": "Randomize Colors on Launch",
        "启动时随机气球类型": "Randomize Types on Launch",
        "启用过充": "Allow Over-inflation", "充气时自动打结": "Tie Nozzle When Inflating",
        "球皮自然漏气": "Skin Leak", "气嘴自然漏气": "Nozzle Leak",
        "允许向窗口后方退避": "Allow Retreat Behind Windows",
        "允许向窗口前方退避": "Allow Retreat In Front of Windows",
        "全局快捷键": "Global Shortcuts", "气球大小单位": "Balloon Size Unit",
        "过充恢复位置": "Over-inflation Recovery Location",
        "充气位置": "Inflate Location", "放气位置": "Deflate Location",
        "自动充气位置": "Auto-inflate Location", "环境气体类型": "Ambient Medium",
        "气量": "Gas", "漏气与自动充气": "Leaking and Auto-inflation",
        "退避与柔软程度": "Retreat and Softness", "按压与拉扯": "Press and Pull",
        "气球类型配置": "Balloon Types", "过渡": "Transitions",
        "气体类型配置": "Gas Types", "球皮拉伸性质": "Latex Stretch Properties",
        "添加颜色": "Add Color", "移除": "Remove", "增加1只气球": "Add One Balloon",
        "移除所有气球": "Remove All Balloons", "回到地球": "Back to Earth",
        "颜色名称": "Name", "预览": "Preview", "色值": "Value", "材质": "Material",
        "默认气球数量": "Default Balloon Count", "最大气球数量": "Max Balloon Count",
        "默认气球大小": "Default Balloon Size", "过充恢复时间": "Over-inflation Recovery Time",
        "单次充气量": "Single Inflate Volume", "单次放气量": "Single Deflate Volume",
        "球皮漏气速率": "Skin Leak Rate", "气嘴漏气速率": "Nozzle Leak Rate",
        "自动充气速率": "Auto-inflate Rate", "最大挤压量": "Max Squeeze",
        "窗口边界内缩（点）": "Window Bounds Inset (pt)", "最大挤压量（窗口）": "Max Squeeze (Windows)", "最大挤压量（气球之间）": "Max Squeeze (Between Balloons)",
        "窗口后方退避概率": "Retreat Behind Probability",
        "窗口前方退避概率": "Retreat In Front Probability",
        "全局气球柔软程度": "Global Softness", "按压力度": "Press Force",
        "加力键倍率": "Boost Multiplier", "受力面宽度": "Contact Patch Width",
        "力度斜坡时长": "Force Ramp Duration", "最大内陷比例": "Max Indentation Fraction",
        "　尺寸倍率": "　Size Scale",
        "环境重力": "Gravity", "环境气压": "Ambient Pressure", "时间速度": "Time Speed",
        "气球间摩擦力": "Balloon Friction", "窗口摩擦力": "Window Friction",
        "大幅变更过渡时长": "Major Change Transition", "单次充气平滑时长": "Single Puff Smoothing",
        "圆形": "Round", "心形": "Heart", "兔子": "Bunny", "甜甜圈": "Donut",
        "高音谱号": "Treble Clef", "音符": "Notes", "兔子饼干": "Rabbit Cookie",
        "添加1只随机气球": "Add one random balloon",
        "添加所选数量的气球": "Add the configured number of balloons",
        "移除1只随机气球": "Remove one random balloon",
        "移除所选气球": "Remove selected balloons",
        "随机给1只气球充气1次": "Inflate one random balloon once",
        "给所选气球充气1次": "Inflate selected balloons once",
        "给所选气球充气到标准状态": "Inflate selected balloons to standard",
        "给所有气球充气到标准状态": "Inflate all balloons to standard",
        "随机给1只气球充气到极限状态": "Inflate one random balloon to maximum",
        "给所选气球充气到极限状态": "Inflate selected balloons to maximum",
        "给所有气球充气到极限状态": "Inflate all balloons to maximum",
        "随机给1只气球放气1次": "Deflate one random balloon once",
        "给所选气球放气1次": "Deflate selected balloons once",
        "连接所选气球": "Connect selected balloons",
        "让所选气球永远在一起": "Bind selected balloons forever",
        "解除所有连接": "Disconnect everything",
        "解除所有气球与气球的连接": "Disconnect all balloon-to-balloon links",
        "解除所有气球与窗口的连接": "Disconnect all balloon-to-window links",
        "随机解开1只气球的气嘴": "Untie one random balloon",
        "解开所选气球的气嘴": "Untie selected balloons",
        "解开所有气球的气嘴": "Untie all balloons",
        "随机给1只气球启用自动充气": "Enable auto-inflate on one random balloon",
        "给所选气球启用自动充气": "Enable auto-inflate on selected balloons",
        "给所有气球启用自动充气": "Enable auto-inflate on all balloons",
        "无选择时，对象为最后选择的气球": "With no selection, applies to the last selected balloon",
        "大于标准状态的气球不受影响": "Balloons already above standard are unaffected",
        "更换气体": "Change Gas", "更换充气气体": "Change Gas for Inflation",
        "更换颜色": "Change Color", "新增气球": "Add Balloon", "数量": "Count", "颜色": "Color",
        "贴住": "Pin", "你们永远在一起吧": "Stay Together Forever",
        "球皮手势": "Skin Gesture",
        "拉扯光标处的球皮": "Drag the skin under the cursor",
        "沿法向按压或拉扯": "Press or pull along the surface normal",
        "抓住按下时压住的那片球皮，之后鼠标移动就是把它拉向光标；往球里推是按压、往外拉是拉扯，不用再按shift。":
            "Grabs the patch of skin under the cursor when you press; moving the mouse drags that patch toward the cursor. Push inward to press, pull outward to stretch. No shift needed.",
        "力沿受力面法向，按住shift在向内按压与向外拉扯之间切换；受力面随光标移动重新选取。":
            "The force follows the surface normal; hold shift to switch between pressing inward and pulling outward. The patch is re-picked as the cursor moves.",
        "解除全部连接": "Disconnect All", "充气": "Inflate", "极限充气": "Inflate Fully",
        "标准充气": "Inflate to Standard", "放气": "Deflate", "完全放气": "Deflate Fully",
        "移除气球": "Remove Balloon", "自定颜色…": "Custom Color…", "随机气球": "Random Balloon",
        "气嘴打结": "Tie Nozzle", "解开气嘴": "Untie Nozzle",
        "启用自动充气": "Enable Auto-inflate", "禁用自动充气": "Disable Auto-inflate",
        "正在读取性能数据…": "Reading performance data…",
        "全部充气一次": "Inflate All Once", "全部换成氦气": "Fill All with Helium",
        "重置气球": "Reset Balloons", "设置…": "Settings…",
        "请求辅助功能权限（事件模式追踪）": "Request Accessibility Permission (event tracking)",
        "退出 BalloonSpace": "Quit BalloonSpace",
        "BalloonSpace 设置": "BalloonSpace Settings",
        "只": "", "秒": "s", "秒（0表示不恢复）": "s (0 = no recovery)",
        "倍": "×", "显示器": "Display", "未设置": "Not set", "按下快捷键…": "Press shortcut…",
        "退避遮盖阈值": "Retreat Coverage Threshold",
        "窗口盖住气球的这个比例时它就退避。另有一条无条件规则：窗口层可用面积装不下这些气球时全部退避。":
            "A balloon retreats once a window covers this share of it. There is also an unconditional rule: when the window layer has no room left for the balloons, they all retreat.",
        "仅在主显示器上运行": "Main Display Only",
        "关掉后其他显示器才加入渲染范围，下面的模式也才真正起作用。":
            "Turn this off to let other displays join; the modes below take effect only then.",
        "鼠标修饰键": "Mouse Modifiers", "左键一律是抓住；下面的修饰键决定按住左键时做什么。":
            "The left button always grabs. The modifiers below decide what holding it does.",
        "按压": "Press", "拉扯": "Pull", "加力": "Boost", "充气一次": "Inflate Once",
        "放气一次": "Deflate Once", "右键菜单附加键": "Context Menu Modifier",
        "修饰键冲突：": "Modifier conflict: ",
        "光照": "Lighting", "气球之间的反射与透射光": "Reflected and Transmitted Light Between Balloons",
        "光照强度": "Lighting Intensity", "散射光强度": "Diffuse Intensity", "高光强度": "Specular Intensity", "每只气球最大光照演算数量": "Max Light Sources per Balloon",
        "窗口参与光照计算": "Windows as Light Sources", "窗口光照": "Window Lighting",
        "需要屏幕录制权限：低分辨率捕捉屏幕，取各窗口的平均颜色作为光源。":
            "Requires Screen Recording permission: captures the screen at low resolution and uses each window's average color as a light source.",
        "把气球的颜色透射到窗口边缘，画在点击穿透的前方叠层上。":
            "Transmits balloon colors onto window edges, drawn on the click-through front overlay.",
        "红色": "Red", "橙色": "Orange", "黄色": "Yellow", "绿色": "Green", "青色": "Cyan",
        "蓝色": "Blue", "紫色": "Purple", "品红色": "Magenta", "灰色": "Gray",
        "深": "Dark ", "浅": "Light ",
        "地球大气（空气）": "Earth Air", "氦气": "Helium", "氢气": "Hydrogen",
        "二氧化碳": "Carbon Dioxide", "液体水": "Liquid Water", "气体": "Gas", "液体": "Liquid",
        "摩尔质量": "Molar mass"
    ]

    static let japanese: [String: String] = [
        "跟随系统": "システムに従う", "中文": "中国語", "日本語": "日本語",
        "自动": "自動", "辅助功能事件": "アクセシビリティイベント", "轮询": "ポーリング",
        "硬边界": "ハード境界", "软边界": "ソフト境界", "连接": "連結",
        "广域": "広域", "选定显示器": "指定ディスプレイ",
        "暂停": "一時停止", "解除暂停": "再開", "减速": "減速", "中止": "描画停止", "退出": "終了",
        "通用": "一般", "颜色配置": "カラー", "气球配置": "風船",
        "物理配置": "物理", "快捷键": "ショートカット",
        "开机启动": "ログイン時に起動", "显示Dock栏图标": "Dockアイコンを表示",
        "显示菜单栏图标": "メニューバーアイコンを表示",
        "普通应用窗口": "通常のウインドウ", "浮动窗口与面板": "フローティングウインドウとパネル",
        "桌面部件": "デスクトップウィジェット", "全屏窗口": "フルスクリーンウインドウ",
        "菜单、Dock与系统界面": "メニュー、Dock、システムUI",
        "性能警报通知": "パフォーマンス警告を通知",
        "性能警报后行为通知": "警告後の動作を事前に通知",
        "应用语言": "アプリの言語", "窗口追踪模式": "ウインドウ追跡モード",
        "性能警报后行为": "警告後の動作", "多显示器行为": "マルチディスプレイの挙動",
        "窗口障碍物过滤": "ウインドウ障害物のフィルタ", "性能警报": "パフォーマンス警告",
        "重启渲染": "描画を再開",
        "最大渲染帧率": "最大フレームレート", "窗口捕获频率": "ウインドウ取得頻度",
        "物理演算频率": "物理演算頻度", "性能警报缓冲时间": "警告の待機時間",
        "应用按这里配置的颜色给气球着色。指定透明度时只调整气球中间部分，轮廓边缘保持不透明。":
            "ここで設定した色で風船を着色します。不透明度は風船の中央部分にのみ適用され、輪郭は不透明のままです。",
        "水晶": "クリスタル", "珠光": "パール", "金属": "メタル", "哑光": "マット",
        "占屏幕宽度的百分比": "画面幅に対する百分率",
        "球皮（均匀漏气）": "ゴム（均一に漏れる）", "气嘴（有气体矢量）": "口金（気体ベクトルあり）",
        "气嘴": "口金", "鼠标位置": "カーソル位置", "均匀": "均一",
        "气嘴（凭空移除气体）": "口金（気体を消去）", "气嘴（向外放气）": "口金（外へ放出）",
        "缺少资产": "アセットなし",
        "当前版本提供下列内置气体与液体，参数由物理常数表给出；自定义气体待后续迭代（见口径清单Q46）。":
            "このバージョンでは以下の内蔵気体と液体を提供します。パラメータは物理定数表によります。カスタム気体は今後の反復で対応します（Q46）。",
        "使用标定后的默认值（2.8 g的12英寸加厚气球）；自定义曲线待后续迭代加入绘图工具。":
            "較正済みの既定値（2.8 gの12インチ厚手風船）を使用します。カスタム曲線は今後の反復で作図ツールとともに追加します。",
        "勾选后快捷键在任何应用中都响应。开启时会做一次冲突检查，冲突项在下方高亮，本次只注册未冲突的快捷键。":
            "有効にするとどのアプリでもショートカットが反応します。有効化時に一度だけ競合を検査し、競合する項目を下に強調表示して、競合しないものだけを登録します。",
        "冲突": "競合",
        "启动时重置气球数量": "起動時に個数をリセット",
        "启动时随机气球颜色": "起動時に色をランダム化",
        "启动时随机气球类型": "起動時に種類をランダム化",
        "启用过充": "過充填を許可", "充气时自动打结": "膨らませる時に口を結ぶ",
        "球皮自然漏气": "ゴムからの自然漏れ", "气嘴自然漏气": "口金からの自然漏れ",
        "允许向窗口后方退避": "ウインドウの後ろへの退避を許可",
        "允许向窗口前方退避": "ウインドウの前への退避を許可",
        "全局快捷键": "グローバルショートカット", "气球大小单位": "風船サイズの単位",
        "过充恢复位置": "過充填の回復位置",
        "充气位置": "充填位置", "放气位置": "排気位置",
        "自动充气位置": "自動充填の位置", "环境气体类型": "環境の媒質",
        "气量": "気体量", "漏气与自动充气": "漏れと自動充填",
        "退避与柔软程度": "退避と柔らかさ", "按压与拉扯": "押すと引く",
        "气球类型配置": "風船の種類", "过渡": "遷移",
        "气体类型配置": "気体の種類", "球皮拉伸性质": "ゴムの伸張特性",
        "添加颜色": "色を追加", "移除": "削除", "增加1只气球": "風船を1つ追加",
        "移除所有气球": "すべての風船を削除", "回到地球": "地球に戻す",
        "颜色名称": "名前", "预览": "プレビュー", "色值": "色値", "材质": "素材",
        "默认气球数量": "既定の風船数", "最大气球数量": "最大の風船数",
        "默认气球大小": "既定の風船サイズ", "过充恢复时间": "過充填の回復時間",
        "单次充气量": "1回の充填量", "单次放气量": "1回の排気量",
        "球皮漏气速率": "ゴムの漏れ速度", "气嘴漏气速率": "口金の漏れ速度",
        "自动充气速率": "自動充填の速度", "最大挤压量": "最大の潰れ量",
        "窗口边界内缩（点）": "ウインドウ境界の内側寄せ（pt）", "最大挤压量（窗口）": "最大の潰れ量（ウインドウ）", "最大挤压量（气球之间）": "最大の潰れ量（風船同士）",
        "窗口后方退避概率": "後ろへ退避する確率",
        "窗口前方退避概率": "前へ退避する確率",
        "全局气球柔软程度": "全体の柔らかさ", "按压力度": "押す力",
        "加力键倍率": "強化キーの倍率", "受力面宽度": "接触面の幅",
        "力度斜坡时长": "力の立ち上がり時間", "最大内陷比例": "最大のへこみ比率",
        "　尺寸倍率": "　サイズ倍率",
        "环境重力": "重力", "环境气压": "気圧", "时间速度": "時間の速さ",
        "气球间摩擦力": "風船どうしの摩擦", "窗口摩擦力": "ウインドウとの摩擦",
        "大幅变更过渡时长": "大幅変更の遷移時間", "单次充气平滑时长": "1回充填の平滑化時間",
        "圆形": "まる", "心形": "ハート", "兔子": "うさぎ", "甜甜圈": "ドーナツ",
        "高音谱号": "ト音記号", "音符": "音符", "兔子饼干": "うさぎクッキー",
        "添加1只随机气球": "ランダムな風船を1つ追加",
        "添加所选数量的气球": "設定した数の風船を追加",
        "移除1只随机气球": "ランダムな風船を1つ削除",
        "移除所选气球": "選択した風船を削除",
        "随机给1只气球充气1次": "ランダムな風船を1回膨らませる",
        "给所选气球充气1次": "選択した風船を1回膨らませる",
        "给所选气球充气到标准状态": "選択した風船を標準状態まで膨らませる",
        "给所有气球充气到标准状态": "すべての風船を標準状態まで膨らませる",
        "随机给1只气球充气到极限状态": "ランダムな風船を限界まで膨らませる",
        "给所选气球充气到极限状态": "選択した風船を限界まで膨らませる",
        "给所有气球充气到极限状态": "すべての風船を限界まで膨らませる",
        "随机给1只气球放气1次": "ランダムな風船を1回しぼませる",
        "给所选气球放气1次": "選択した風船を1回しぼませる",
        "连接所选气球": "選択した風船をつなぐ",
        "让所选气球永远在一起": "選択した風船をずっと一緒にする",
        "解除所有连接": "すべての接続を解除",
        "解除所有气球与气球的连接": "風船どうしの接続をすべて解除",
        "解除所有气球与窗口的连接": "風船とウインドウの接続をすべて解除",
        "随机解开1只气球的气嘴": "ランダムな風船の口金をほどく",
        "解开所选气球的气嘴": "選択した風船の口金をほどく",
        "解开所有气球的气嘴": "すべての風船の口金をほどく",
        "随机给1只气球启用自动充气": "ランダムな風船の自動充填を有効化",
        "给所选气球启用自动充气": "選択した風船の自動充填を有効化",
        "给所有气球启用自动充气": "すべての風船の自動充填を有効化",
        "无选择时，对象为最后选择的气球": "選択がない場合は最後に選んだ風船が対象",
        "大于标准状态的气球不受影响": "標準状態を超えた風船は影響を受けません",
        "更换气体": "気体を変更", "更换充气气体": "充填する気体を変更",
        "更换颜色": "色を変更", "新增气球": "風船を追加", "数量": "個数", "颜色": "色",
        "贴住": "固定", "你们永远在一起吧": "ずっと一緒に",
        "球皮手势": "表面のジェスチャ",
        "拉扯光标处的球皮": "カーソル位置の表面を引っぱる",
        "沿法向按压或拉扯": "法線方向に押す・引く",
        "抓住按下时压住的那片球皮，之后鼠标移动就是把它拉向光标；往球里推是按压、往外拉是拉扯，不用再按shift。":
            "押した瞬間にカーソル下の表面をつかみ、以降はマウスの動きでその点をカーソルへ引き寄せます。内側へ押せば圧迫、外側へ引けば伸長で、shiftは不要です。",
        "力沿受力面法向，按住shift在向内按压与向外拉扯之间切换；受力面随光标移动重新选取。":
            "力は法線方向にかかり、shiftで内側への圧迫と外側への伸長を切り替えます。作用面はカーソルの移動に合わせて選び直されます。",
        "解除全部连接": "接続をすべて解除", "充气": "膨らませる", "极限充气": "限界まで膨らませる",
        "标准充气": "標準まで膨らませる", "放气": "しぼませる", "完全放气": "完全にしぼませる",
        "移除气球": "風船を削除", "自定颜色…": "カスタムカラー…", "随机气球": "ランダムな風船",
        "气嘴打结": "口金を結ぶ", "解开气嘴": "口金をほどく",
        "启用自动充气": "自動充填を有効化", "禁用自动充气": "自動充填を無効化",
        "正在读取性能数据…": "パフォーマンス情報を取得中…",
        "全部充气一次": "すべて1回膨らませる", "全部换成氦气": "すべてヘリウムにする",
        "重置气球": "風船をリセット", "设置…": "設定…",
        "请求辅助功能权限（事件模式追踪）": "アクセシビリティ権限を要求（イベント追跡）",
        "退出 BalloonSpace": "BalloonSpaceを終了",
        "BalloonSpace 设置": "BalloonSpace 設定",
        "只": "個", "秒": "秒", "秒（0表示不恢复）": "秒（0は回復しない）",
        "倍": "倍", "显示器": "ディスプレイ", "未设置": "未設定", "按下快捷键…": "ショートカットを入力…",
        "退避遮盖阈值": "退避する被覆率",
        "窗口盖住气球的这个比例时它就退避。另有一条无条件规则：窗口层可用面积装不下这些气球时全部退避。":
            "ウインドウが風船をこの割合だけ覆うと退避します。もう一つ無条件の規則として、ウインドウ層に空きがなくなるとすべて退避します。",
        "仅在主显示器上运行": "メインディスプレイのみ",
        "关掉后其他显示器才加入渲染范围，下面的模式也才真正起作用。":
            "オフにすると他のディスプレイも対象になり、下のモードが有効になります。",
        "鼠标修饰键": "マウスの修飾キー", "左键一律是抓住；下面的修饰键决定按住左键时做什么。":
            "左ボタンは常に掴む操作です。押している間の動作は下の修飾キーで決まります。",
        "按压": "押す", "拉扯": "引く", "加力": "強化", "充气一次": "1回膨らませる",
        "放气一次": "1回しぼませる", "右键菜单附加键": "コンテキストメニューの修飾キー",
        "修饰键冲突：": "修飾キーの競合：",
        "光照": "照明", "气球之间的反射与透射光": "風船どうしの反射光と透過光",
        "光照强度": "照明の強さ", "散射光强度": "拡散光の強さ", "高光强度": "ハイライトの強さ", "每只气球最大光照演算数量": "風船1つあたりの光源数の上限",
        "窗口参与光照计算": "ウインドウを光源にする", "窗口光照": "ウインドウへの照明",
        "需要屏幕录制权限：低分辨率捕捉屏幕，取各窗口的平均颜色作为光源。":
            "画面収録の権限が必要です。低解像度で画面を取得し、各ウインドウの平均色を光源にします。",
        "把气球的颜色透射到窗口边缘，画在点击穿透的前方叠层上。":
            "風船の色をウインドウの縁に透過させ、クリックが素通りする前面レイヤーに描画します。",
        "红色": "赤", "橙色": "オレンジ", "黄色": "黄", "绿色": "緑", "青色": "シアン",
        "蓝色": "青", "紫色": "紫", "品红色": "マゼンタ", "灰色": "グレー",
        "深": "濃い", "浅": "薄い",
        "地球大气（空气）": "地球の大気（空気）", "氦气": "ヘリウム", "氢气": "水素",
        "二氧化碳": "二酸化炭素", "液体水": "水", "气体": "気体", "液体": "液体",
        "摩尔质量": "モル質量"
    ]
}

/// 界面里取本地化字串的简写。
func L(_ zh: String) -> String { Localization.string(zh) }
