# BalloonSpace 2D 里程碑版本（2026-12-06）

> 草稿（14:50 起草）。标有「冻结时填」的部分在冻结时补齐；冻结前的修改以 HANDOFF-PROGRESS.md 为准。

用户要求（2026-12-06 13:50）：「今天的22:00前（期望时间）/23:00前（hard deadline），期望做出一个里程碑版本。待办列表中未做的不需要全做完，但是已做的功能都要完整且可用（不强求实机测试）。未完成的可以保留在版本内，但边界要在进展文档中记录清楚。」

## 身份

- 分支 `claude/2d-continuation`，提交：冻结时填；标签 `2d-milestone-20261206`（打在该分支上）。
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

只有 `Tests/BalloonCoreTests`、`Tests/BalloonMeshKitTests`、`Tests/BalloonSpaceAppTests` 在测试目标里；`Tests/BalloonSpaceTests`（XCTest）不在任何目标里、不编译。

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
- 今天按审计修的项：释放后「重启渲染」改为启动渲染，释放期间世界命令置灰；全屏冻结结束后不再卡在 idle；主菜单指标行实时更新；退出前保存失败时可以「不保存并退出」；其余界面项见下方「冻结时填」。

## 已知边界（保留在版本内，未完成或未验证）

功能边界（来自 2026-12-06 里程碑审计，全部是读码结论；修复或屏蔽的情况冻结时更新）：

- 水：没有自动注水，不能把已有内容换成水；共享水体准入不接受的球不能注水。「全部启用自动充气」对这些球无效，也没有提示（右键菜单一侧的置灰见冻结时填）。
- 不会爆（R11）。
- 局部充气（R09）：界面只有整体充气，放置位置选择器置灰。
- 自定义形状：生成要打包的 SVG Python 运行时，本构建没有；没有删除形状的界面；替换正在用的形状会被拒（改用「另存为新形状」）；另存为新形状与无 viewBox 的映射未上屏确认。
- 材料曲线（R23）：可以编辑、保存、备份、导入 CSV，但从不作用到气球上；缺口 ④–⑥、⑧、⑩、⑪ 未做。
- Force Touch：默认关，每次启动都要校准一次。
- 性能警报：减速与中止不会自动恢复，只由「重启渲染」解除。
- 存档：1.2.2/2.x 的 world.json 存档不迁移（R19）；检查点被拒时从 `.recovery.N.json` 继续，原文件保留、须手动重新打开；只有 SVGNext 的 Info.plist 声明 `.bssave`。「启动时重置气球数量」默认开（与 1.2.2 相同）：开着时每次启动都是新世界，关掉才在下次启动恢复。
- Dock：用户 2026-11-06 反映的「Dock 后面的气球抢 Dock 点击」未确认修好；自动隐藏、放大、多屏、前层气球未验证。
- 菜单栏那一条只有开了「菜单与系统界面」障碍过滤才算墙。
- 产品路线没有帧循环看门狗；拔显示器后的恢复只有 `r141ScreensChanged`，未上屏验证。
- 命令行：产品 IPC 只支持一部分命令，字段比旧路线少（冻结时按 Y 的修改更新）。
- 快捷键：主菜单 ⌘H 是「全部换成氦气」，不是系统的隐藏。
- 全局柔软度 0 的外观未上屏验证。

引擎质量边界：

- 尖刺：用户说「当前预览中的spikes在实际渲染中都是不可接受的」；尖刺普查与基线逐字节相同，但不等于消除了，结口针尖仍有。
- 大堆不入睡；Donut 深压互穿；按住按压时结口惯性（30 N 下凹陷几乎看不出，要加力须先修结口折叠，用户待定）。
- 大窗口把球压向屏幕侧壁或地面时，退避入场太晚：球先被压扁再进前层回胀弹出（线程 V，冻结时填结果）。慢窗下 Treble 在屏边保持段全帧被拒、面积塌到约 0（线程 V 发现）。
- 性能：20 只球真实 60 Hz 跑得动（2026-12-06 上屏），但 3 球 50 fps 的整体目标与多球手感尚未验收。
- 已知问题测试：按压 2 cm 标定 2 项（冻结时核对总数）。
- HANDOFF「下一步」⑧ 列出的上屏核对项大多未做。

## 验证（冻结时填）

- 全量测试：
- App 构建：
- 探针门（ident-g、手感、尖刺普查）：
- 上屏冒烟：

## 待用户决定

- 按压力度（30 N 几乎看不出凹陷；提高须先修结口折叠）。
- 签名与公证、合入 `main`。
- 「启动时重置气球数量」是否改为默认关（默认「记住」）。
