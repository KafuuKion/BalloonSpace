# SVG草稿产品界面候选

日期：2026-10-01。本目录是可审阅准备材料，不在SwiftPM目标内。没有编译、运行、权限请求或真实业务写入。没有修改Sources、Tests、Resources、packaging或全局状态文件。预览组件已有的Root验证应以既有记录为准，本候选没有继承其通过状态。

## 已核对的真实接点

- `Sources/BalloonSpace/SettingsView.swift`：SettingsTabID当前为general、colors、balloons、patterns、physics、hotkeys，SettingsModel有selectedTab和世界命令闭包，但没有草稿管理接口。SettingsView六页签已占用当前设置窗口宽度。
- `Sources/BalloonSpace/SettingsTabs.swift`：BalloonSettingsTab可以放一个打开草稿窗口的按钮；既有图案导入用NSOpenPanel与allowedContentTypes，证明项目已有原生选择框使用方式。新按钮需要独立回调，不调用model.send，不将草稿加入availableShapes。
- `Sources/BalloonSpace/SettingsWindowController.swift`：普通NSWindow托管SwiftUI，显示时暂切regular激活策略，关闭时调用restoreActivationPolicy。草稿独立窗口可复用这种生命周期，但多窗口关闭时必须判断其他普通窗口是否仍打开，不能因关闭设置窗口使仍在编辑的草稿窗口失去正确激活策略。
- `Sources/BalloonSpace/AppDelegate.swift`：openSettings在建立SettingsWindowController时注入闭包，registeredShapes和meshAssets只来自已注册资产。候选接线只注入打开草稿窗口的闭包与独立controller所有权，不改形状菜单、registeredShapes、World命令或存档。
- `Sources/BalloonSpace/CustomShapeImportPreviewModel.swift`：文件输入有界循环读取后调用共享Reader；Document保留原字节与文件名；Session恢复范围不一致明确拒绝；saveDraft只传source/options。当前Root已修正气嘴拖拽终点可在坐标范围外以表达向外方向，基点仍必须在范围内；候选直接复用组件，不重写手势。
- `Sources/BalloonSpace/CustomShapeStore.swift`：root公开且要求显式提供，save支持草稿，冲突检查用expectedRevision。inspectAll/inspect要求认证策略，loadEligible只接受合格生成资产，尚无只读草稿恢复API。不能把loadEligible失败当成「没有草稿」，不能向inspect传伪造策略来掩盖这项接口缺口。

## 建议实施范围

气球配置新增「自定义形状草稿…」按钮，打开独立的草稿列表普通窗口。列表提供「导入SVG…」、选中项「编辑草稿」及「刷新」。不增加设置页签或气球菜单项，不提供「生成」「认证」「添加气球」按钮。列表提示「这里保存SVG轮廓和选择，尚不能添加为气球」。库目录由产品controller显式提供，候选建议按现有pattern目录惯例使用`Library/Application Support/BalloonSpace/custom-shapes`，这是待Root确认的新增资料位置，不声称已创建。

新导入使用单文件NSOpenPanel，类型.svg，不允许目录。取消后没有ID目录或资料写入；读取失败保留错误及可重选按钮。解析完成才显示真实轮廓预览和文件名，默认名称为去扩展名文件名，可编辑。复用已有三种气嘴/颈部选择和连续颈长控件，底部只提供「保存草稿」与「关闭」。选项未完成、名称空白或没有变更时禁用保存。新文件成功读取不等于生成或认证成功。

保存直接调用Store.save，无generatedAsset/generation/certification参数。成功后刷新列表，保存新revision为后续expectedRevision，保留原SVG库内副本。保留选项后可以继续编辑；关闭/再次选文件时若存在未保存修改，明确提供「继续编辑」与「舍弃修改」。保存失败不关闭向导，也不清空修改。revision冲突显示「草稿已在另一处更新。请关闭此编辑并重新打开最新版本」，不自动重试覆盖。

同一SVG可以建立多个草稿，沿用已定案ID合同，不按名称或hash合并。编辑既有草稿使用同一ID及revision，不替换原文件来源；更换源SVG作为独立后续流程，本阶段只提供新建导入。界面内部保存后刷新，不依赖用户原SVG文件继续存在。

## 草稿列表和恢复需要的最小Store补充

建议在Store新增`inspectDrafts() throws -> [CustomShapeDraftInspection]`、`loadDraft(id:expectedRevision:) throws -> CustomShapeDraftFiles`。检查应复用原有指针、manifest SHA、schema、ID/revision、选项、源SVG SHA核对，包含读取锁；来源字节在锁内读取并核对，返回record和sourceSVG值，而不是仅返回路径。完整性检查与认证资格检查拆开复用，避免复制一份解析/校验实现。这里列出的是待Root实施的真实接口需求，不是当前已有API。

CustomShapeDraftInspection包含id、可读record和来源/资料问题。没有资产和没有认证是正常草稿状态，不列为来源损坏。CustomShapeDraftFiles只含record与sourceSVG，没有「合格」或注册许可字段。loadDraft拒绝记录无法读取、schema不支持、ID/revision错误、非法选项、原SVG缺失或hash不符，并可按expectedRevision核对用户选择的版本以拒绝列表打开后被更新的资料。不得修复或覆盖坏记录。草稿列表保留坏项，名称无法读取时使用「无法读取的草稿」，不向产品界面展示custom:UUID内部ID；本地诊断详情可以带定位信息。

恢复成功后调用`CustomShapeImportPreviewDocument.read(data:files.sourceSVG,originalFilename:files.record.originalFilename)`及`CustomShapeImportPreviewSession(document:restoredOptions:)`。Reader拒绝当前SVG或frame不符时显示错误并停止编辑，不清空选区，不用自动建议替代手选。后续重认证工作未完成期间，即便存在历史报告也不在此列表显示「可以使用」：至多展示「已有检查记录，当前尚不支持使用」。

## 状态呈现

| 资料实际状态 | 列表显示 | 允许动作 |
| --- | --- | --- |
| 原SVG/选项有效，无资产/报告 | 草稿，未认证 | 编辑、保存、刷新 |
| 报告pending | 检查未完成，当前尚不支持使用 | 查看已有详情；源SVG有效时可编辑为新草稿修订 |
| 报告failed | 既有检查未通过，当前尚不支持使用 | 展示记录中的失败信息；源SVG有效时可编辑为新草稿修订 |
| 报告passed | 已有检查记录，当前尚不支持使用 | 展示已有信息；不推导当前有效，不提供使用入口 |
| 来源缺失、hash改变或资料错误 | 无法读取，或原SVG缺失/已改变 | 展示具体原因、刷新，禁止编辑覆盖 |
| 仅生成资产缺失/错误，来源与选项完整 | 草稿来源可读，已有生成结果不可用 | 若编辑并保存为草稿，明确说明本次只保存来源与选择、不会沿用已有检查 |

候选不主动删除资料，符合项目移动归档约定。缺失或损坏项不替换为内置形状，也不从列表静默消失。已有源文件是否需要恢复、历史生成资料如何归档由后续真实流程处理，本阶段没有隐藏的修复动作。

## 源码候选及尚待验证事项

`CustomShapeDraftWizard.candidate.swift`提供实际文件选择、预览复用、命名、显式草稿保存、版本冲突错误和未保存退出确认，接受显式Store。既有草稿构造需要调用方传入已验证document/record，该文件不伪造缺失的草稿读取API。窗口控制器不调用AppDelegate或World，不注册资产。源码候选尚未语法parse、类型检查或运行，不能直接称为可交付功能。

候选解析目前同步调用有界Reader。上限8MiB/20万点只能限制工作量，不能证明大文件下主线程交互顺畅。晋升Sources前需决定使用隔离后台解析且将文档作为可发送值回主线程，或根据真实测量确认同步路径可接受；这里不做性能工作或自行宣称已解决。库读取及保存的UI等待状态同理需要真实验证，当前候选不掩盖这一点。

文件选择面板关闭后、解析错误、恢复frame冲突、选区未完成、名称空白、保存冲突、关闭取消、窗口激活恢复是实施后的必要检查。不能只凭候选源码存在或先前预览测试通过认定这些路径可用。新增文案候选在localization-drafts.json，未写现有L10n。Root可审阅后统一选择实施范围和构建时段。

## Root批准后的生产实施与交接

Root已批准独立SVG草稿窗口并分配本执行者新增Sources/BalloonSpace/CustomShapeDraftWizard.swift、CustomShapeDraftLibrary.swift与Tests/BalloonSpaceTests/CustomShapeDraftUIModelTests.swift。Root负责设置入口、AppDelegate持有、默认目录、激活策略与三语言安装；Luna负责Store.inspectDrafts/loadDraft及资料类型。本轮没有修改其他生产文件或全局MD。

Root更正保存范围为「尚未生成/认证的有效选择草稿」：默认automaticStandard可直接保存来源；完整有效气嘴或区域可保存恢复。1至2点未闭合区域、零方向等未完成状态不符合现options.validate，不保存到Store，窗口中保留编辑且关闭需确认。没有新增draftEditingState或schema，不能宣称任意中途点集可恢复。

生产LibraryController提供init(store:)、show()、hasVisibleWindows(包含已打开向导)、onClosed与refreshLocalizedInterface()。语言刷新更新窗口标题、列表/向导内容及已有错误/保存提示，不重建HostingController或改变editorIdentity，因此未完成选区保留。普通窗口显示暂切regular，所有关闭后是否恢复accessory由Root在下一主线程tick按Settings窗口和hasVisibleWindows统一决定。本执行者没有自行切回accessory。

生产读取/解析、Store草稿恢复、枚举和保存全部在简单Task.detached内执行。后台任务只接收URL、Data、Record和纯值选项，返回Sendable的源字节、Double坐标数组与资料；没有unsafe或unchecked Sendable，没有传NSWindow或跨线程使用一个Store实例。每次后台任务用同一root构造Store，继续共享原Store静态锁。Document不新增Sendable声明，MainActor接收纯值后重建Document。readToken/refreshToken拒绝旧操作返回覆盖新操作；失败保留原文档、名称和选择。关闭向导取消挂起读取的结果接收，不假装能中断已经开始的同步磁盘读取。

向导保存只传source/options，无生成或认证字段。恢复已有带结果记录时明确提示本次不会沿用生成结果/报告。保存冲突不重试、不关闭、不丢输入。保存期间禁止编辑及关闭；同一库草稿编辑复用已有打开窗口，异步恢复前保留请求ID。新导入取消选择不建目录，枚举空库不创建库。坏资料保留列表行，产品错误显示与内部ID/目录路径分开。

Library关闭时先逐一确认全部向导，期间冻结各向导和库的编辑操作。任何一次选择继续编辑就恢复所有窗口；全部同意后才关闭向导和库，不在未保存确认前通知Root恢复激活策略。controller、模型、window回调使用弱引用避免相互持有，关闭后从editors字典移出；Root缓存LibraryController可再次show刷新列表。

新增5个UI model测试方法覆盖取消及空枚举不建库、原来源移动后的草稿保存恢复、完整手选保存与未完成状态不覆盖、revision冲突保留输入、解析与恢复失败保留已有内容。测试只用独立temporary库，结束移至项目__deprecated，无真实主App状态读写。

本轮最终语法检查：`swiftc -frontend -parse Sources/BalloonSpace/CustomShapeDraftWizard.swift Sources/BalloonSpace/CustomShapeDraftLibrary.swift Tests/BalloonSpaceTests/CustomShapeDraftUIModelTests.swift`，exit_code=0，输出production-syntax-parse.log。没有SwiftPM构建、运行测试、启动App或权限请求。类型检查、实际三语言界面、原生关闭流程与测试由Root统一执行。44条文案草案在localization-drafts.json，未安装L10n。文件所有权在本轮交付后归还Root，旧candidate.swift保留历史，不加入Sources。草稿界面仍不等于完整SVG导入，2.1正式发布继续依赖外部性能，不新增认证或资产注册假象。
