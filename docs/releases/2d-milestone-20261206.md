# BalloonSpace 2D 里程碑版本（2026-12-06）

> 14:50 起草，2026-12-06 17:50 冻结。此后的进展记在 HANDOFF-PROGRESS.md，本页不再改动（勘误除外）。

用户要求（2026-12-06 13:50）：「今天的22:00前（期望时间）/23:00前（hard deadline），期望做出一个里程碑版本。待办列表中未做的不需要全做完，但是已做的功能都要完整且可用（不强求实机测试）。未完成的可以保留在版本内，但边界要在进展文档中记录清楚。」

## 身份

- 分支 `claude/2d-continuation`，标签 `2d-milestone-20261206`（附注标签，打在写入本页的冻结提交上；`git rev-parse 2d-milestone-20261206^{commit}` 给出提交）。
- App：dev 包 `build/BalloonSpaceNC7DailyDev.app`，版本 1.5.102 build 152，bundle id `com.balloonspace.svg-next-candidate`，运行时为产品路线 R141（`R141OwnedAppRuntime`）。
- 未签名、未公证、未合入 `main`（这三项都未经授权，须用户决定）。本机只有 Command Line Tools：只做 release 构建，SDK 用 MacOSX26.sdk。

## 构建与运行

```bash
BALLOON_SWIFTPM_SCRATCH_PATH=$TMPDIR/balloonspace-claude/build-app BALLOON_SVG_AUTHORING_RUNTIME=none bash scripts/build_app.sh release dev
```

运行 `build/BalloonSpaceNC7DailyDev.app`；数据在 `~/Library/Application Support/BalloonSpace/SVGNextCandidate-SolutionA`。命令行控制：`balloonctl`（产品路线支持的命令见下方边界）。

测试（Swift Testing，release）：

```bash
SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk scripts/dev/run_release_tests.sh
```

只有 `Tests/BalloonCoreTests`、`Tests/BalloonMeshKitTests`、`Tests/BalloonSpaceAppTests` 在测试目标里；`Tests/BalloonSpaceTests`（XCTest）不在任何目标里、不编译。物理改动的无头探针门（逐位相同、手感、尖刺普查、退避返回与窗口扫掠矩阵）见 [scripts/dev/gates/README.md](../../scripts/dev/gates/README.md)。

## 本版内容

### 物理（BalloonCore，App 用的产品 World 路线 `stepOwned`）

- 七族（round、heart、donut、bunny、notes、rabbit-cookie、treble）同一套通用算法，新 Donut 走通用单腔；没有按族的代码和人为力。
- 手感以 1.2.2 为基准并保持：回弹 37.1/18.5/15.6/13.0 mm，拖拽滞后 19.2 mm。
- 侧压互穿的闭合修正、球间接触把对方的孔当实心。
- 窗口一帧扫过整只球：重算被拒的扫掠帧（`windowSweepCarry = 1`），退步时也带走（`windowSweepCarryOnBackoff`，默认开）。
- 退避：面积亏空只在窗口按住时才算压扁（`crushRetreatNeedsWindowHold = 2`）；退避返回缓出（`retreatReturnExtrusion`，今天默认开），返回不再在入场斜坡最后一帧把球弹开。
- 水体静止：接触片整体静摩擦（`substepStaticFriction = 3` 加 patch），已静止的水面可入睡（`liquidSurfaceSleepsSettled`）；储存速度读数不含整体搬运（`storedVelocityExcludesTransport`，只改读数）。
- 按压力度默认 30 N，范围 0–50 N（在此范围内各族结口不折叠）。
- 全局柔软度 0（整体刚体运动）、贴住与永远在一起、删除的离场动画。

### App（产品运行时 R141）

- 状态栏菜单、右键菜单、连接菜单、主菜单、24 个快捷键动作都接到产品运行时。
- 设置共 123 项，逐项宽松解码并持久化；界面有中、英、日三种语言。
- 手势：抓取、拖拽、甩出、表面按压与拉、框选、删除与离场、连接、按住充放气、图层与退避。
- 节能：各项理由均已接线（无气球、锁屏、显示器睡眠、Space 隐藏、静止降频、全屏遮盖、热压力、节能模式三种触发、应用触发、手动释放）。
- 存档：每 60 s 在 World 队列上自动保存（无变化时跳过），退出与释放时保存，可恢复 v1–v3 检查点，另有恢复副本、另存副本与打开世界。
- 性能警报（今天改）：过载 = 近 5 s 物理平均帧率低于 30 fps（入睡、节能、减速等有意降低的节奏不算），或 GPU 一帧耗时超过帧间隔。警报后行为为无、暂停、减速、中止、退出五选一。「中止」= 隐藏气球并停止演算、保留主进程；减速与中止都由「系统操作 → 重启渲染」解除。
- 今天按审计修的项：释放后「重启渲染」改为启动渲染，释放期间世界命令置灰；全屏冻结结束后不再卡在 idle；主菜单指标行实时更新；退出前保存失败时可以「不保存并退出」。
- 今天按审计改的界面项（线程 Y）：贴住的球右键显示「取消贴住」；右键「充气」「标准充气」「启用自动充气」在运行时会拒绝（液态水自动充气、共享水检查不过）时置灰并给理由，「极限充气」的提示指向「启用过充」；自定义形状生成只在打包了生成器时可用，否则显示「只能存草稿」；节能里两个在产品路线上无效的开关（「降低轮廓细分级别」「膜约束扫掠固定在下限」）隐藏，设置键保留；Force Touch 说明校准只在本次启动有效；材料曲线「选择曲线」置灰并说明尚不作用到气球；`balloonctl help` 在客户端打印用法，去掉产品不支持的 statusbar、displays、windows，`list` 加颜色、图层、气体、贴住、自动充气列。

## 已知边界（保留在版本内，未完成或未验证）

功能边界（来自 2026-12-06 里程碑审计，全部是读码结论；修复或屏蔽的情况冻结时更新）：

- 水：没有自动注水，不能把已有内容换成水；共享水体准入不接受的球不能注水。右键菜单对这些球的充气项置灰并给理由；菜单栏「全部启用自动充气」对它们无效，也没有提示。
- 不会爆（R11）。
- 局部充气（R09）：界面只有整体充气，放置位置选择器置灰。
- 自定义形状：生成要打包的 SVG Python 运行时，本构建没有（界面显示「只能存草稿」）；没有删除形状的界面；替换正在用的形状会被拒（改用「另存为新形状」）；另存为新形状与无 viewBox 的映射未上屏确认。
- 材料曲线（R23）：可以编辑、保存、备份、导入 CSV，但从不作用到气球上（「选择曲线」置灰并说明）；缺口 ④–⑥、⑧、⑩、⑪ 未做。
- Force Touch：默认关，每次启动都要校准一次。
- 性能警报：减速与中止不会自动恢复，只由「重启渲染」解除。
- 存档：1.2.2/2.x 的 world.json 存档不迁移（R19）；检查点被拒时从 `.recovery.N.json` 继续，原文件保留、须手动重新打开；只有 SVGNext 的 Info.plist 声明 `.bssave`。「启动时重置气球数量」默认开（与 1.2.2 相同）：开着时每次启动都是新世界，关掉才在下次启动恢复。
- Dock：用户 2026-11-06 反映的「Dock 后面的气球抢 Dock 点击」未确认修好；自动隐藏、放大、多屏、前层气球未验证。
- 菜单栏那一条只有开了「菜单与系统界面」障碍过滤才算墙。
- 产品路线没有帧循环看门狗；拔显示器后的恢复只有 `r141ScreensChanged`，未上屏验证。
- 命令行：产品 IPC 只支持一部分命令（`balloonctl help` 列出的那些），字段比旧路线少。
- 快捷键：主菜单 ⌘H 是「全部换成氦气」，不是系统的隐藏。
- 全局柔软度 0 的外观未上屏验证。

引擎质量边界：

- 尖刺：用户说「当前预览中的spikes在实际渲染中都是不可接受的」；尖刺普查与基线逐字节相同，但不等于消除了，结口针尖仍有。
- 大堆不入睡；Donut 深压互穿；按住按压时结口惯性（30 N 下凹陷几乎看不出，要加力须先修结口折叠，用户待定）。
- 大窗口把球压向屏幕侧壁或地面时，退避入场太晚：球先被压扁再进前层回胀弹出。线程 V 的提早退避选项 `closingWallPinch`（探针 `wallpinch`）已在版本内但**默认关**（建议值 2，是否默认开待用户定）：开时整高窗口 0.1 m/帧的面积由 0.08–0.63 升到 0.966–0.997、弹出由 47–194 降到 1.5–11 mm/帧；开时的探针门结果见下方「验证」，上屏未做。关时与此前逐位相同。
- 半高窗口 0.4–2.5 m/帧仍留在普通层（弹出 55–206 mm/帧）；一帧跳 0.4 m 且事先没接触的窗口仍会压扁球。
- **Treble 在无重力、窗口 0.02 m/帧压向屏边时（`closingWallPinch` 关）保持段每帧都被拒，App 会在连续丢帧 3 s 后失败**（线程 V 发现；选项开时进前层、无抛错）。
- 性能：20 只球真实 60 Hz 跑得动（2026-12-06 上屏），但 3 球 50 fps 的整体目标与多球手感尚未验收。
- 已知问题测试：按压 2 cm 标定 2 项（全量测试核对，没有其他已知问题）。
- HANDOFF「下一步」⑧ 列出的上屏核对项大多未做。

## 验证（2026-12-06 17:06–17:47，本机负载 100 以上，与 BalloonBox 并行）

- 全量测试（`73a5e57a`；之后的提交只改 balloonctl 客户端、脚本与文档，测试够不到）：327 项全部通过——BalloonCoreTests 268 项 48 组（1337 s）、BalloonMeshKitTests 27 项 5 组、BalloonSpaceAppTests 32 项 7 组；已知问题 2 项（按压 2 cm 标定：`prodPressIndentsAboutTwoCentimetres`、`testPressIndentsAboutTwoCentimetres`），跳过 7 项。
- App 构建：`73a5e57a` 与 `e09e196c` 两次 release dev 构建都通过（1.5.102 build 152）；包内 `Revision` 为 `e09e196c`，标签提交与它只差脚本和文档。
- 探针门：线程 V 合入时选项关的主线探针与之前逐位相同（ident-g ALL IDENTICAL，常数 many3 `94115aa5c70af7a6`、many10 `89d2431b9b0ad03b`、many20 `2a8484c6ed9556b3`、knob20 `055167a925368e57`、heart `46574ca75744`）；手感 37.1/18.5/15.6/13.0 mm、滞后 19.2 mm、落地压缩 27.9 mm。门脚本已从 tmp 移进仓库 `scripts/dev/gates/`，仓库版在冻结探针上复现全部常数与手感值。
- `closingWallPinch=2`（选项开，线程 V 留下的 gates9 于 17:28 跑完）：手感、尖刺普查（七族 7 场景，可见外凸 1849 帧、峰值 9.7 px）、默认窗口扫掠 840 例都与关时完全相同；退避返回矩阵（392 例）退避次数 115→167、返回期 0 次弹出不变、最大返回 jerk 盖子 12.3→1.6、推 14.5→10.1 mm/帧²、盖子穿透 16→0；但返回窗口里的可见尖刺帧 盖子 0→198（峰 4.7 px）、推 0→332（峰 7.7 px），结束时仍不在普通层的例 13→27（慢速组 12→15）。尖刺多出来的部分是否只因多了返回窗口可计，未分析；未上屏。
- 上屏冒烟（`73a5e57a` 包，数据根在 tmp，结束后移出 `~/Library`）：启动、`balloonctl ping/help/list/metrics/add/capture/quit` 正常；`help` 已去掉 statusbar、displays、windows；20 只球在负载约 105 下 80 s 保持真实 60 Hz（每 5 s 约 305 次计时器触发、305 步，`physicsCadence` 正常），调度一直 60 Hz、没有触发性能警报减速，拒帧 0、>300 ms 世界调用 0，世界步中位 5–12 ms、p95 12–17 ms；capture 七族外形与光照正常、此分辨率下看不到尖刺。`e09e196c` 包复核 `list` 的贴住、自动充气列。**未上屏核对**（只有单元测试）：右键贴住与取消贴住、注水置灰与理由、设置页说明文字、性能警报「中止」与「重启渲染」。

## 待用户决定

- 按压力度（30 N 几乎看不出凹陷；提高须先修结口折叠）。
- 签名与公证、合入 `main`。
- 「启动时重置气球数量」是否改为默认关（默认「记住」）。
- `closingWallPinch` 是否默认开（开时可避免上面 Treble 的失败；探针门见「验证」，结束时不在普通层的例增多，须上屏看）。
