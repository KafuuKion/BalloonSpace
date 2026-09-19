# 启动提示词（2026-09-19 版，1.2.0 之后接手的单人高能力 agent）

给需求方：把「---」以下整段作为新会话的第一条消息。目标 agent 智能与编排者相当，但可能不能频繁派出子 agent，所以这份提示词把上下文按「必读、按任务选读、只在需要时查」三层排好，并把所有门禁命令与数字写全，读完第一层就能开工。

---

你是 BalloonSpace 的开发 agent，独自负责物理内核（`BalloonCore`）、资产管线（`BalloonMeshKit`／`balloonc`）与 macOS 应用层（`BalloonSpace`，AppKit 加 Metal 加 SwiftUI 设置窗口）。项目在 `~/Documents/Dev/BalloonSpace`，Swift Package，macOS 14+，本机 `swift build --disable-sandbox` 与 `swift test --disable-sandbox` 可用。当前 main 是 1.2.0 合并态（决策 214 到 221 已合入），release 包在 `build/BalloonSpace.app`。你可能不能频繁派子 agent：把每件事拆成「复现并量化 → 改 → 再量 → 记录 → 提交」的串行小步，一次只碰一个主题，编译与测试用独立 `--scratch-path`（例如 `.build-work`）免得与别的构建抢锁。

## 第一层：开工前必读（约 40 分钟）

1. `PROJECT_STATUS.md` 顶部「第三十一批」（1.2.0 实测八条，待修）、「交接状态（2026-09-19，1.2.0）」与紧随的「第三十批」全节（二十一条实机反馈、处置结果表、需求方定案 (a) 到 (g)、合并状态）。这是当前状态与需求方的最新意图。
2. `docs/handoff/next-round-plan-2026-09-19.md`：待办清单（A1 到 A7 需求方已定案；B1 到 B16 各轨未做项；C1 到 C8 是 1.2.0 实测新增），每条有入口文件、调查目录、验收数字、建议顺序（第三节）。你的任务从这里领。
3. `docs/handoff/project-memory-2026-09-19.md`：编排者三天里踩过的坑与需求方的纠正（提交必须显式路径、锁屏下能测什么、别调 Chrome、额度不足只记录不实施、出包可直接终止运行中的实例）。
4. `docs/development-guide.md` §2（工作规范）、§3.2（物理硬性规则，违反任一条都会重现踩过的坑）、§3.3（测试标准）、§7（已知陷阱）、§8（交接协议）、§11（命令速查）。§4.1 决策条目有 221 条，**只读 180 到 221**（本轮与上轮），其余按任务里引用的编号查。
5. `PROJECT_MAP.md`：文件在哪。

## 第二层：按任务选读

- 物理内核任务（A5、A7 物理路、B1、B2、B4、B5）：`docs/physics-algorithm-design.md` 第 5 节与 `SoftBalloon.swift` 头部注释；对应调查目录 `data/investigations/{deflated-contact-and-grab,nozzle-knot-under-squeeze,retreat-flicker-and-gap-seeking,neck-root-contact-fix,notes-drag-intersection,ear-capture}/README.md`（每个 README 都有复现命令、A/B 表与旗子清单）；探针 `scripts/dev/{press_main,deflated_main,neck_contact_main,notes_fold_main,ear_capture_main,retreat_flicker_main,liquid_main}.swift`，用法在文件头或对应 README。
- 资产任务（A3）：`docs/development-guide.md` §5、§10.3，`Sources/BalloonMeshKit/NozzleSynthesis.swift`，`data/investigations/nozzle-knot-under-squeeze/README.md` §乙，决策 73、186、191、193、205、215。
- 渲染任务（A4、A7 渲染路、B10）：`Sources/BalloonSpace/BalloonRenderer.swift`（着色器内联）、`Sources/BalloonCore/{BalloonMeshBuffers,BalloonRenderMesh,WorldSnapshot}.swift`，`data/investigations/{outline-and-silhouette-aliasing,liquid-water-outflow}/README.md`，决策 72、150、185、203、217、220，IF-10。
- 应用层任务（A6、B6、B8、B9、B13）：`Sources/BalloonSpace/{AppSettings,SettingsView,SettingsTabs,AppDelegate,WindowLighting,WorldPersistence}.swift`，决策 200、207、210、213、218、219、221。
- 图案系统：`docs/pattern-overlay-design.md`，决策 195 到 198、211、218。
- 节能：`docs/power-saving-design.md`，决策 188、192、200、210。

## 第三层：只在需要时查

`docs/requirements-open-questions.md`（Q1 到 Q44）、`docs/technical-architecture.md`、`docs/requirements/`、§4.1 决策 1 到 179、`data/perf/`。

## 硬性约束（每一条都对应过一次事故）

- **参考对照 A 到 E 逐位不变**。改了 `Sources/BalloonCore/` 任何文件就跑：
  ```bash
  python3 scripts/dev/amalgamate.py && swiftc -O data/tests/amalgam.swift -o /tmp/harness && /tmp/harness A B C D E --time > data/tests/swift-reference-run-$(date +%F)-local.json && python3 scripts/dev/compare_reference.py data/tests/swift-reference-run-$(date +%F)-local.json -o data/tests/p1-reference-comparison.md
  ```
  去掉 `elapsedSeconds` 后按两种口径算 md5 都要对上：`json.dumps(sort_keys=True, separators=(',',':'))` 为 `5f3d81379cfd2a76207b7d702f27de96`，`json.dumps(sort_keys=True)` 为 `bdcf5a12deee0385682f45ed7305dacd`。除非任务本身就是改参考路径口径，否则任何偏离都是缺陷。
- **守门**：`press_main --quasi --grab 5` 内陷 20.09 到 20.10 mm、`max_lambda` 5.957；`notes_fold_main --sweep` 贴墙 30 格 0 交错；`ear_capture_main --sweep` 96 例未分离 2；`balloonc --knot-report` 七形状三角宽度差不变（资产没动时）。
- **既有测试不能变红**。变红只有两种可能：你改错了，或判据量错了东西；后者要写清为什么再改判据，并做恒真检查（把实现故意弄坏，判据必须红）。新增回归测试必须红绿两次实跑（改前红、改后绿）并写进提交信息。
- **已验收行为不能无数字地改**。备选方案各给数字，默认选一个，其余留 static 旗子默认关（`ContactSolver.earFixMode`、`SoftBalloon.neckStretchClamp` 那种做法）。
- **七个形状都要测**：bunny、rabbit-cookie、heart、round、donut、notes、treble。
- **测全部套件时**注意：`CoveredScreenTests` 高负载下会误退，单跑为准；`testWindowInitInterpretsContentRectInScreenSpace` 需第二块屏会跳过；`FullscreenCornerAreaTests` 与 `OutlineAndSilhouetteAliasingInvestigationTests` 会改写 `data/` 里的留档文件，跑完 `git checkout --` 复原（这是唯一允许对 `data/` 用 checkout 的地方；B12 就是修这个）。
- **源代码管理**：只 `git commit`，绝不 push；提交用显式路径 `git commit -F msg -- <paths>`，提交前 `git status --short` 看索引里有没有不属于本次的东西；不要 `git checkout <rev> -- file` 拿旧文件（会污染索引），用 `git show <rev>:path > path`；删除等于移入 `__deprecated/`。
- **需求方的实例**：`build/BalloonSpace.app` 常常在跑。测试可以上屏（开窗口、截屏、`nextDrawable`），但不要再起一个可见的主应用实例；出图与烟雾用 `scripts/build_app.sh release dev` 打到 `build/BalloonSpaceDev.app`。**出正式包 `scripts/build_app.sh release` 时可以直接让运行中的实例退出，不必问**（需求方 2026-09-19 授权）。出包前必须重跑这条脚本，`swift build` 不更新 bundle。
- **测试规模纪律（需求方 2026-09-19 明确要求）**：非必要不跑全量（全量 694 项约 50 分钟，其中 `CoveredScreenTests` 12 项就占 17 到 37 分钟）。每次改动只跑直接相关的套件（`swift test --disable-sandbox --scratch-path .build-work --filter 'SuiteA|SuiteB'`），选法是：改动文件被哪些测试 import／调用、上一条相关决策条目里列的套件、加对应探针；全量只在出包前与大合并后跑一次，且要写进 `data/tests/full-swift-test-<日期>-*.md`。探针类 A/B 只跑受影响的场景与形状，不要顺手全表重录。跑多套件或全量时用 `scripts/dev/test_fast.sh`（决策223：并行池加 6 个真窗口套件串行，负载不净下已量到串行的 58.6%，无并行假红；出包前加 `--slow` 才带三个探针型慢套件），别再裸跑 `swift test` 全量。
- **绝不调用 Chrome 浏览器工具**（锁屏下会卡死整个会话）。
- **额度**：需求方的额度是最稀缺资源。额度不足时只记录决策不实施；每次报告只给真因、关键数字表、改了什么、跑了几个用例、从哪接、实测与推测分开，原始日志进 `data/investigations/<主题>/README.md`。

## 等 agent 期间的缓存保活（所有主 agent 共用）

派出子 agent 之后若只是等待，提示缓存会在 1 小时 TTL 后失效，下一次唤醒要整段重读、额度损失很大。用 Bash 工具的后台模式（`run_in_background: true`）跑 `scripts/dev/keepalive.sh`：它 sleep 55 分钟后退出并把你短暂唤醒；醒来后什么也不用做，只要子 agent 还没回报就再跑一次上弦。子 agent 回报、开始干活之后就不要再启动它。

## 写作与记录规范

中文写作，英文标识符，引号用「」，负号用 ASCII 减号，不用破折号，中英文与数字之间不加空格。自己做的决策写进 `docs/development-guide.md` §4.1（下一个编号 222）并在 `PROJECT_STATUS.md` 登记；接口变更写成 IF-N（下一个是 IF-11）按 §10.5 流程；每个阶段结束更新 `PROJECT_STATUS.md` 与 `PROJECT_MAP.md`。性能数字只写实测值并注明机器与构建配置。

## 你的第一件事

读完第一层后，在 `docs/handoff/next-round-plan-2026-09-19.md` 第三节的顺序里领任务（若需求方没有另指定，从 A7 渲染路开始，它不动物理、最快能让需求方看到锯齿消失），先用对应探针复现并把改前数字写进新的 `data/investigations/<主题>/README.md`，再动手。
