# SVG预览原生拖拽只读复核与隔离诊断

2026-10-01实际执行覆盖：Root已编译baseline并用真实Cua输入完成run-real-input-v1/v2，Canvas本体回调和保存、拒绝误选、窗口缩放及颈长调整均通过；4份草稿和child exit0已核对，40项成功功能回归的源输入无漂移，见[native-review.json](native-review.json)与[复算脚本](review_native_runs.py)。第一轮末段app_active/window_key=false时没有SwiftUI回调，不作为Canvas失败；旧v4缺少入口记录不能证明根因。保留原手势，另两候选无需运行，防止重复试验。编译产物已移到忽略的.build-svg-preview-gesture-diagnostic，原记录及路径映射保留。下面是执行前的诊断设计。

日期：2026-10-01。所有权已归还Root。这里只准备隔离候选，未编译、未启动窗口、未使用computer use、未改Sources/Tests/Package或全局状态文档。没有产生任何新的原生通过证据。Root正在验证的方向端点修正完整保留。

## 现有证据与未知项

已阅读CLAUDE.md、PROJECT_STATUS.md顶部、docs/handoff/task-queue-2026-10-01.md及docs/svg-import-preview-2026-10-01/README.md。当前正式交付终点为02e4f209f3375ad50918e42b2364acb6ec4ec112。生产视图的Canvas已经带背景、contentShape(Rectangle())和DragGesture(minimumDistance:0)，没有整体disabled；GeometryReader内未见覆盖Canvas的其他交互视图。AppKit宿主使用NSHostingView并运行NSApplication事件循环，代码未提供缺少Scene会禁止DragGesture的证据。

native-ui/run-donut-v4/events.ndjson只证明真实Cua输入到达AppKit local monitor：mouseDown host[377.5,455.5]，mouseDragged和mouseUp host[377.5,483]。点击segment产生nil options，说明模式切换及State回调路径工作。记录没有component_changed/component_ended入口日志；「没有options、箭头、错误变化」仍只能描述观测，不能严格证明SwiftUI回调未执行。已有NSApp.sendEvent注入不能代替真实Cua鼠标证据。

当前finishGesture在进入时清空拖拽状态，随后可能因模式为automatic直接返回，或因基点超出绘图区域只更新message而不publish。onChanged只在nozzle模式设置箭头，因此应记录入口和mode，而不是仅观测最终保存。Root的normalizedPosition方向端点修正影响数据判定，不能单独修复真正没有手势入口的故障。

参考入口：[Apple Canvas](https://developer.apple.com/documentation/swiftui/canvas)、[Apple contentShape](https://developer.apple.com/documentation/swiftui/view/contentshape(_:eofill:))、[Apple hitTest](https://developer.apple.com/documentation/appkit/nsview/hittest(_:))。网页正文在本轮浏览工具中因JavaScript页面及Markdown内容类型未能读取，不据此声称已查证Canvas存在缺陷。本机SDK的AppKit/NSView.h可核对hitTest及gestureRecognizers公开声明。所有根因判断仍需下述实测。

## 已准备的三个独立对照

| 变体 | 改动 | 用途 |
| --- | --- | --- |
| baseline | 原真实Canvas、原手势及坐标算法，只加回调入口日志 | 建立现有故障是否位于手势入口的证据 |
| interaction-layer | 真Canvas绘制不变，但allowsHitTesting(false)；同尺寸透明Rectangle加contentShape承接原DragGesture | 对比独立交互层是否修复Canvas区域命中 |
| rectangle | Canvas整块换成蓝色Rectangle，原GeometryReader、背景、contentShape和DragGesture保留 | 排除绘制内容，保留组件布局与状态 |

每个变体同窗顶部新增48点普通Rectangle拖拽对照，control_changed和control_ended会进入events.ndjson。真实组件入口记录component_changed和component_ended，包含mode(0自动、1气嘴、2区域)、本地起止坐标；callbacks写在guard之前，不被模式提前返回隐藏。frames记录组件和对照的host逻辑坐标，canvas_layout记录实际drawingRect。mouseDown另记hit_test：从公开hitTest获得命中NSView并向上记录class/frame/bounds/recognizer状态、窗口key和App active。SwiftUI可能在内部而非NSView公开recognizers数组中处理手势，空数组不能判定手势不存在。hitTest仅观察，不强制返回host、不重发事件、不修改事件分发。

prepare_probe.py默认只准备文件，已分别运行三个变体；Python脚本仅通过ast.parse语法检查。Swift候选未经编译。Root执行--compile才直接swiftc编译隔离候选，复用既有Core/MeshKit对象和native-ui/ExtractedDeclarations.swift，不调用Swift Package构建、不包含AppDelegate或生产main、不读settings/world。二进制、module-cache、对象SHA和编译日志全部留在本目录。脚本每次准备读取当前生产源码，因此Root修正不会被旧副本覆盖。

## Root串行执行

先完成当前统一回归及Notes缺件交付，再串行编译、启动baseline。不同时启动其他屏幕测试窗口。命令均从项目根运行。

```bash
python3 data/svg-import-preview-2026-10-01/gesture-review-2026-10-01/prepare_probe.py --variant baseline --compile
```

```bash
python3 data/svg-import-preview-2026-10-01/gesture-review-2026-10-01/run_probe.py --variant baseline --name run-real-input-v1
```

启动有300秒自动退出和315秒child生命周期限时，必须让该工具调用返回session后再进行真实Cua交互，不能同步阻塞至退出。只拥有该测试child；用户主BalloonSpace进程保留。bundle identity沿用原独立测试标识dev.kion.balloonspace.svg-preview-ui-test，直接启动helper executable，不调用open注册LaunchServices。

1. 从当前截图和frames读取顶部普通矩形及Canvas位置；因增加48点对照条，旧v4截图坐标不能照抄。真实Cua在顶部普通矩形中心横向拖至少30逻辑点，起止均留在矩形内。
2. 用真实segment点击切到手选气嘴，核对当前提示和options nil。Canvas内先做中部横向拖，起止均在drawingRect内；然后做从身体底部向外下拉的真实操作，基点在drawingRect内且实际身体轮廓附近，端点允许超出drawingRect，但首轮保持在Canvas可见范围内。
3. 当前版手势成功时应观测mode=1的changed/ended入口、拖动中箭头以及手选options合法值；实际Save按钮应启用。用capture命令保存AX/bitmap，必要时通过真实Save按钮存测试草稿并核对坐标。保存只写helper evidence/draft-library。
4. 切保留原颈部模式，三个真实单击均在drawingRect内且不共线，核对mode=2的ended和选点增加；真实「完成区域」按钮闭合后options合法。再拖动超过5逻辑点，应出现逐点点击错误，不应新增区域点。
5. 对留白、零长度拖、窗口缩放后的同位置选择做真实界面检查。模型40项回归和此处原生交互属于不同证据。
6. super+q退出helper，等待execution.json的child_exited和exit_code，然后总结实际日志。需重启时另用run名称，脚本拒绝覆盖现有记录。

```bash
python3 data/svg-import-preview-2026-10-01/gesture-review-2026-10-01/summarize_trace.py data/svg-import-preview-2026-10-01/gesture-review-2026-10-01/baseline/run-real-input-v1
```

如需截图，可向该run/command.json写{"serial":1,"action":"capture","name":"after-real-drag"}；serial每次递增。原harness的mouse命令保留但不得用于通过判据。

baseline结束后，只有诊断需要时才用相同两条命令将variant换为rectangle或interaction-layer，每次新的run名，编译及屏幕始终串行。候选编译失败须检查build.log，不把准备成功或源码存在当编译成功。

## 根据结果决定最小修正

| 实际结果 | 下一步 |
| --- | --- |
| baseline普通矩形和组件都收到回调 | 回调链已工作；核对原失败输入mode、drawingRect及options错误。不要为了Canvas假设改生产。入口正常但options仍nil时只修具体坐标或session判定，并复核真实拖拽。 |
| 普通矩形收到回调，baseline组件没有；rectangle组件收到 | 故障与Canvas或其交互层有关。继续interaction-layer真实SVG对照。若气嘴、颈区、留白、缩放全部通过，最小候选是保留Canvas绘图，新增同尺寸透明矩形承担现有手势并关闭Canvas命中，不改算法。 |
| 普通矩形收到回调，但rectangle组件也没有 | 优先检查组件GeometryReader frame及命中链、State身份与布局；Canvas不是被该对照单独支持的根因。可另做去除GeometryReader的固定尺寸原手势对照，仍先data。 |
| 普通矩形与组件都没有，但local monitor完整收到真实输入 | 先诊断宿主或事件生命周期。另做独立NSHostingController/标准AppKit launch生命周期对照，再视需要做SwiftUI WindowGroup Scene对照；不要先改生产SVG组件。无Scene只是候选解释。 |
| component_changed有，component_ended没有 | 检查mouseUp到达、drag期间视图身份/布局变化及recognizer状态；不能用高优先级手势掩盖取消原因。 |
| interaction-layer也失败，普通矩形成功 | 透明目标的命中/布局仍未隔离成功；先用同位置显式有色Rectangle确认透明因素，再考虑AppKit NSViewRepresentable交互层。禁止直接加入生产。 |

生产最小修正的通过标准是Root实际验证后决定；未推荐先将gesture改为highPriorityGesture或simultaneousGesture。当前没有其他竞争手势证据。hitTest class名属于诊断值，不可依赖SwiftUI私有类写产品逻辑。
