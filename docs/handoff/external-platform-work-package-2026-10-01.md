# 外部平台显示与体验工作包

日期：2026-10-01。此文提供可复制到其他平台agent的独立任务。每个任务都从BalloonSpace当前HEAD`372efc0111ea73e6f90eb63f1a8595b0048c2fa7`建立自己的独立checkout或worktree，只在该隔离目录工作。不得直接编辑主checkout，不得提交或推送到主分支。完成后交回完整patch、实际测试命令与原始结果、对应Markdown说明和基线/改后源码SHA，由主执行者审阅并决定是否集成。可将任务分给互不重叠的子agent，但每个子任务都必须遵守同一隔离边界。

## 所有任务的共同边界

本工作包引用的研究与交接资料有一部分尚未进入基线提交，独立checkout内可能没有对应文件。请从主项目`~/Documents/Dev/BalloonSpace`只读取得这些资料，代码实施和产物仍只放在自己的隔离目录。不要复制整个data目录、编译缓存或原始长轨迹。

不得修改`Sources/BalloonWorld2/Kernel.swift`、`World.swift`、`BoundedIslandExecutor.swift`或网格资产。不得修改`AppDelegate.swift`等应用集成入口；确需这些文件接线时，将建议单独输出为未应用patch，由主执行者审查。不得申请新的App权限，不得将外部任务结果写进主checkout。不得把代码存在、单元测试或离屏画面写成真实App产品验收。任何构建或测试应在各自隔离checkout进行；本机测试仍按4路编译、9路测试错峰，屏幕/Metal冲突测试串行。所有同机性能测量必须先与主执行者约定独占时段，不得自行开跑。任何App测试结束后立即关闭测试App。

不要修改或复制生产资料中的内部代号清单；对外文档使用可理解的功能名称。数据和结论须带源路径、输入SHA、命令和可回溯结果。删除文件时只能移到该独立checkout内的`__deprecated/`。

## 可直接复制给外部agent的任务一：扩展动态范围高光与基色修正

从`372efc0111ea73e6f90eb63f1a8595b0048c2fa7`建立独立worktree，只处理Metal渲染中的扩展动态范围(EDR)颜色链与必要的隔离测试。用户已经在MacBook Air和XDR MacBook Pro都观察到：启用EDR后气球基色变暗，高光仍未超过paper white。不得用单台机器校准、声称MacBook Air不支持EDR或显示头空间数值排除这条用户观测。现有EDR开关保持默认关闭。

先读`data/investigations/edr-highlights-2026-10-01/apple-color-pipeline-review.md`及其`README.md`，再核实当前HEAD源码。Apple资料提示当前`extendedSRGB`、shader直接使用sRGB编码分量、HDR10 metadata和预乘混合之间可能有色彩空间契约不匹配，但这只是优先验证的假设，不是已证实根因。不要先随意调高光、metadata亮度或固定色彩参数来追求数值。

目标是提出并实现隔离候选：EDR关闭时保持当前SDR输出逐像素一致；EDR开启时基色不再整体变暗，镜面高光在兼容HDR显示器上高于明确定义的SDR参考白；透明边缘、图案、球体重叠、辅助描边和多显示器切换不出现黑边、halo或颜色跳变。先用同一材质、颜色、位置、亮度和构建做逐项对照，记录显示器当前及潜在headroom作为诊断数据，不以之跳过任一设备。优先验证线性扩展色彩空间和正确的输入解码、alpha处理顺序。当前代码中的`opticalOutputScale=100`来源、含义及限制见`data/investigations/edr-highlights-2026-10-01/apple-color-pipeline-review.md`，其中列有Apple文档和SDK头文件URL。不要把100改成指定试验值，也不要将修改它作为任务要求；只有在候选分析证明值得控制该变量时，才比较当前设置与有依据的替代方案，并记录理由，不预设改动方向。

允许修改渲染层配置、着色器、渲染器及其隔离测试。不得改`AppDelegate.swift`；任何App生命周期或每屏策略接线另给独立未应用patch。提交前提供patch、测试命令/结果、每台实机尚未覆盖的限制、Apple来源URL和Markdown审查记录。不得把离屏结果说成用户实机验收。

## 可直接复制给外部agent的任务二：实时气球背景模糊可行性调研

从同一HEAD建立独立worktree，只研究是否能为每只气球提供可开关、可调模糊量的桌面实时背景模糊。此任务阶段只调研，不实现、不构建、不启动App、不申请屏幕录制或其它新权限。先读`data/investigations/live-balloon-background-blur-2026-10-01/README.md`和`sources.md`，然后只使用Apple官方文档补充可核实证据。

逐项评估`NSVisualEffectView`的`.behindWindow`及mask、`CALayer.backgroundFilters`、`CIGaussianBlur`和`layerUsesCoreImageFilters`是否能在BalloonSpace独立透明窗口上处理其它窗口/桌面内容、是否跨窗口实时更新、能否逐球mask、是否可公开控制模糊半径、对保色和性能的限制、是否需要屏幕录制授权。也评估Liquid Glass公开配置是否有可查的模糊半径；没有官方数值时明确写「公开文档未提供」，不得猜值。若系统背板不满足需求，再估算ScreenCaptureKit捕获及Metal逐球合成的成本与授权要求，但不请求权限或采集屏幕。

交付一份带官方URL、已验证事实与未知项分栏的Markdown调研，给出可低成本验证的最小原生试验方案和性能测量因素。需依据公开能力、预估实现成本、用户控制模糊量和保色能力，自主建议是否值得尝试实现；难以低成本满足可调模糊和保色时，只交报告，不实现。不得把研究中的方案说成已具备能力。

## 可直接复制给外部agent的任务三：图案编辑器与菜单体验审阅及独立候选

从同一HEAD建立独立worktree，先读`docs/handoff/stretch-opacity-pattern-ux-current-readiness-2026-10-01.md`和`data/investigations/stretch-opacity-pattern-ux-2026-10-01/source-evidence.md`。图案编辑数据、渲染、预览、持久化及既有球右键菜单批次1至6已实现。当前未完成的是编辑页排版、画布操作手感、菜单可发现性、预览与保存后重开的一致观感；不要重做已完成的数据模型或把旧记录中的已修问题重新登记为现行缺陷。

先做当前代码与已有截图/数据的只读审阅，列出明确的用户流程、可复现问题和每项证据。再只为有证据的问题准备最小UX候选patch和针对性测试。关注图案编辑器的图像选择、层数、画布编辑与预览，属性面板和保存后重开，以及已有气球右键的图案开关、随机换一组和无图案操作。不要扩大为重做菜单体系或图案渲染。需要改`AppDelegate.swift`或其它集成入口时只交建议patch，不在候选中应用。需要真实App现场目检的部分标为待用户验证，不能伪造截图或验收结果。

交付UX审阅Markdown、最小patch、定向测试命令与结果、当前源码SHA以及尚待真实App验证的流程。不得改物理源文件、网格或应用集成入口。

## 主执行者接回检查

三个任务的checkout必须都从同一HEAD独立建立，不能共用一个工作树。接回时先核对基线HEAD、patch触及文件、任何集成patch是否未应用、测试是否只在隔离checkout运行。EDR修正和图案候选可分别审查；实时模糊在完成官方API调研后再决定是否开独立实现任务。此项工作分配允许提前准备候选，不改变`expanded-backlog-decisions-2026-10-01.md`中的后续正式集成顺序。未获用户产品目检前，不关闭视觉验收项。

## 可选备选任务：SVG自定义形状导入

该任务优先级高于1.x后期核实组，但排在2.1发布收尾、Notes交错慢移及其前置工作之后。若主执行者另行分配，从同一HEAD的独立worktree开始，先读`docs/handoff/svg-custom-shape-import-foundation-2026-10-01.md`。准备用户导入SVG的独立候选，支持用户选择气嘴或颈部区域、调整颈长、保存设置；认证失败时清楚回退标准气嘴。不得改变当前物理资产与形状模型合同，不得改中央enum、Settings、Scene、`AppDelegate.swift`等集成入口；这些接线只交独立未应用patch。交付应用patch、针对性测试方案和结果、Markdown说明及基线/改后SHA。该备选不与主推荐三项重复，也不改变正式集成顺序。

## 可选备选任务：只读性能诊断

若需要并行准备性能问题定位，可从同一HEAD的独立checkout只读现有profile、报告和数据，指出可验证的下一步；不得重复`SparseRefactor`复用候选，也不得重跑同机性能测量。任何新测量必须先与主执行者约定独占时段。交付证据路径和建议即可，不得修改物理源、测试、网格或已有冻结结果。
