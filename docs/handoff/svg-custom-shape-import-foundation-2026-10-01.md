# 自定义SVG形状导入的现有基础与缺口

日期：2026-10-01。本文盘点现有代码和已确认需求，为后续独立实现提供接手入口。SVG导入已排在后续版本，本文不把它加入2.1范围。需求方已明确导入时可以自行选择气嘴位置或指定颈部区域、调整颈长；识别或认证失败时必须清楚提示，并退回标准气嘴。依据是[requirements-open-questions.md第348至361行](../requirements-open-questions.md#L348)。

## 已有基础

| 能力 | 当前状态 | 证据 |
|---|---|---|
| 解析SVG轮廓 | `balloonc`离线工具有最小解析器，可取主体外环、孔环与小装饰路径；源码说明支持有限的路径命令与组变换，渐变、高光和剪切路径不参与轮廓解析。 | [SVGOutline.swift第4至7、56至77行](../../Sources/balloonc/SVGOutline.swift#L4) |
| 推测气嘴位置 | 有自动推测：主体以最大填充路径为准，小填充路径可作为结口装饰；基点取主体上距装饰中心最近的点，方向按主体轮廓法线估计。没有用户点选基点或指定颈区的导入界面。 | [SVGOutline.swift第174至225行](../../Sources/balloonc/SVGOutline.swift#L174) |
| 没有结口装饰时生成气嘴 | 已能在主体最低点合成标准气嘴。默认根宽21.5mm，长度为根宽的1.5倍；覆盖文件可改宽度、长度、方向等。该选择适合作为失败回退基础，但当前生成器只在批处理构建时这样处理。 | [balloonc/main.swift第169至199行](../../Sources/balloonc/main.swift#L169) |
| 形状划分与资产生成 | `MeshPipeline`已串起区域划分、放气态/标准态/极限态、面积表、内部网格和`BalloonMeshAsset`。`balloonc`从给定目录按`<shape>-<color>-front.svg`读取，支持覆盖JSON和预览报告。CLI参数可指定形状名，但输入文件命名与落盘目录仍是开发资产流程。 | [MeshPipeline.swift第4至25行](../../Sources/BalloonMeshKit/MeshPipeline.swift#L4)、[balloonc/main.swift第6至10、67至89、148至169行](../../Sources/balloonc/main.swift#L6) |
| 气嘴合成与颈长参数 | 生成器已有`neckLength`覆盖和`NozzleSynthesis.insertNeck`。这是以米计的构建覆盖，不是用户所需的颈长倍率滑块，也没有资产内保存用户选定的颈长来源信息。 | [balloonc/main.swift第39至41、180至199行](../../Sources/balloonc/main.swift#L39) |
| 基础资产检查 | 面积表生成会拒绝非单调区域并报告出错区域；内部网格三角化或JSON写出失败会使该形状构建失败。批处理会把失败写入报告并继续处理其它形状。 | [balloonc/main.swift第240至269行](../../Sources/balloonc/main.swift#L240) |
| 资产运行时连续性测试 | 现有资产测试逐帧核对非有限值、位移、拉伸和形态连续性，但样本列表固定为七个内置形状。 | [AssetRuntimeTests.swift第5至18、55至65行](../../Tests/BalloonMeshKitTests/AssetRuntimeTests.swift#L5) |
| 尺寸参数持久化 | 设置文件已保存各内置形状尺寸倍率；`SettingsStore`对设置变更写盘。它以`BalloonShape`为键，不能直接表示导入资产的颈长偏好。 | [AppSettings.swift第563至568行](../../Sources/BalloonSpace/AppSettings.swift#L563)、[SettingsStore.swift第5至20行](../../Sources/BalloonSpace/SettingsStore.swift#L5) |

## 当前还缺什么

现有形状类型是固定的七项枚举。启动时虽然扫描`.balloonmesh`文件，但只有能转成`BalloonShape`的资产进入可用形状列表；2.x后端构建目录时也跳过未知shape字符串。因此把一个自定义`.balloonmesh`放进资源目录，并不能让App按自定义形状出生。[WorldCommand.swift第3至12行](../../Sources/BalloonCore/WorldCommand.swift#L3)、[AppDelegate.swift第804至829行](../../Sources/BalloonSpace/AppDelegate.swift#L804)、[World2BackendCandidate.swift第102至107行](../../Sources/BalloonSpace/World2BackendCandidate.swift#L102)。菜单也以固定枚举生成，没有导入形状的菜单或列表入口。[SettingsTabs.swift第387至415行](../../Sources/BalloonSpace/SettingsTabs.swift#L387)、[ContextMenuController.swift第464至510行](../../Sources/BalloonSpace/ContextMenuController.swift#L464)。

保存的气球虽把shape写成字符串，但恢复时会先解析成固定枚举；未知字符串会被替换成当前可用的第一个形状，World2存档恢复则因找不到对应枚举或资产而拒绝该记录。自定义形状需要稳定的资产ID、动态目录、保存/恢复兼容策略，以及删除或缺失源文件时明确处理规则。[WorldPersistence.swift第11至25行](../../Sources/BalloonSpace/WorldPersistence.swift#L11)、[第265至285行](../../Sources/BalloonSpace/WorldPersistence.swift#L265)、[第354至375行](../../Sources/BalloonSpace/WorldPersistence.swift#L354)。

当前SVG工具按几何规则推测气嘴；覆盖文件只有`nozzleDirection`，没有可设置的基点或颈部区域字段。因此两个需求选择都需要新增交互和数据：允许用户点选气嘴基点/方向，或标注颈部区域。颈长可借用现有生成参数，但需求要求以定稿气嘴长度为1.0、0.6至1.5连续可调，默认1.0，并将值保存在资产中，随球体尺寸一同缩放；当前覆盖参数不实现这套产品语义。[requirements-open-questions.md第350至355行](../requirements-open-questions.md#L350)。

生成失败目前是报告失败，不会把用户选定颈区认证失败转换成「使用标准气嘴继续生成」并提示原因。`balloonc`的静态面积表/三角化拒绝不等同于完整认证。单SVG三态研究建立了几何、三态和颈部认证门，并检查颈部框架识别；研究报告记载细环、短颈、贴颈U形、多孔等样例可能失败，且两孔样例曾在面积表路径拒绝。它们是实现产品认证及回退流程的已有测试资料，不是已接入App的导入校验器。[development-guide.md第972行](../development-guide.md#L972)、[颈部三态批README第55、98、115行](../../data/investigations/rehaul-2026-09/behavior-prototype/ssf-q67-2026-09-25/README.md#L55)、[单SVG研究README第86至90、120至126行](../../data/investigations/rehaul-2026-09/behavior-prototype/candidate-tri-state-reference-ssf-2026-09-23/README.md#L86)。

当前`BalloonMeshAsset`保存来源文件名和`sourceSHA256`字段，但`balloonc`写入的值实际是`bytes=<文件长度>`，不是SHA-256；也没有用户导入参数、认证报告或来源资产版本的专用目录记录。产品持久化需要保留原始SVG、归一后的自定义ID、选择模式、选中的气嘴/颈部区域、颈长倍率、认证结论和生成资产，保证重启后可重建或识别缺失来源。[MeshAsset.swift第208至253行](../../Sources/BalloonCore/MeshAsset.swift#L208)、[balloonc/main.swift第200至203、256至259行](../../Sources/balloonc/main.swift#L200)。

## 与局部充盈资产的依赖边界

任意轮廓生成三态与让该轮廓在产品中按气嘴或光标位置呈现局部鼓起，是两项相连但不同的交付。现有划分器能从轮廓推导区域和喉道，但既有导入决策明确要求任意形状还需局部充盈区域自动划分与认证。局部充盈适配器还依赖颈部边界、腰部和顶点索引一致的资产及旁车数据；缺失这些数据会明确拒绝接入。[Partitioner.swift第4至5、84至107行](../../Sources/BalloonMeshKit/Partitioner.swift#L4)、[局部充盈资产适配器第4至42行](../../Sources/BalloonWorld2/P3LFAssetAdapter.swift#L4)。

因此，最小导入流程可以先完成SVG解析、用户选气嘴/颈区、颈长倍率、三态生成、认证、标准气嘴回退、保存与菜单显示；但若把「按用户注入位置改变自定义形状的鼓起顺序」作为可交付行为，还必须与Notes局部充盈完整实现使用同一套资产映射和认证门。Notes既有未完成的验收包含完整物理充气、静置、放气、能量账本、可见顺序与产品画面，不能用导入静态三态或只跑成功的生成器替代。[requirements-open-questions.md第406至420行](../requirements-open-questions.md#L406)、[expanded-backlog-decisions-2026-10-01.md第9至10行](expanded-backlog-decisions-2026-10-01.md#L9)。

## 最小可用产品流程

1. 用户选择SVG文件后先显示轮廓预览；解析出主体、孔和候选气嘴，支持用户点选气嘴位置与方向，或标注颈部范围。自动识别只作为初始建议，不静默覆盖用户选择。
2. 选择颈部处理方式。默认使用统一标准气嘴，可把SVG现有颈部替换掉；如果用户选择保留原颈部，按其区域生成颈部前沿。颈长倍率默认1.0，范围0.6至1.5，存入自定义形状资料。
3. 生成放气态、标准态、极限态和区域网格，运行静态资产认证及颈部区域检查，再用匹配的局部充盈认证验证产品所需的资产映射。
4. 若保留SVG颈部的区域无法识别或认证失败，自动改用标准气嘴并在界面说明「原颈部未通过，已改用标准气嘴」，保留用户指定的颈长；如果标准气嘴版本也未通过通用认证，则不注册该形状，显示可定位的失败原因。
5. 验证预览通过后保存原SVG、用户选择、生成资产和认证元数据到用户数据目录，以稳定自定义ID注册到形状目录；新增菜单入口和配置行。存档按ID恢复原资产，不把自定义形状静默换成内置形状。若源SVG或资产已缺失，应明确报出并允许用户重新定位文件或移除该气球。

## 推荐的下一步拆分

先定义自定义资产ID与保存目录、导入数据模型、菜单/设置显示方式和缺失资产恢复合同；接着单独实现带预览的SVG导入与气嘴/颈部标注；再把颈长和标准气嘴替换、失败回退接入生成流程；最后将C1至C12静态认证和局部充盈完整门接入并验证多个成功/失败轮廓。每一步都保留不加入2.1的边界。旧估算的25至40agent小时是2026-09-25的历史估计，不应视作当前准确工时。[requirements-open-questions.md第358至361行](../requirements-open-questions.md#L358)。
