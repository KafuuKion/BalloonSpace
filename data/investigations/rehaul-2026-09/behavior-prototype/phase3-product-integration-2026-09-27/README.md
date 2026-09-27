# 2.x产品桥与C2/G、Q80集成检查点（2026-09-27）

来源：当前C2/G分支`dad0dc9`、逐物种混气内核`b3b30d9`和产品桥`377dc35`。本工作树`codex/v2-product-merge-2026-09-27`只做本地集成，不触碰主工作树，不push。

## 合并口径

产品桥此前从较早的原型快照生成七份`Sources/BalloonWorld2`源码。合并时保留当前C2/G共享气嘴、帽区与连接求解语义，同时加入产品桥的N3显示器墙、N1/N2出生与窗口流、Q73物理尺寸及Q80逐物种气体状态。`World.swift`的两处真实冲突分别是输入错误枚举和`World`初始化；前者同时保留`invalidSizeReplacement`与共享气嘴错误，后者保留共享气嘴初始化并传入N3的`wallCount`。七份源码从合并后的data原型重新逐字同步，`scripts/dev/check-world2-snapshot.sh`核对7/7一致。

产品桥曾重锚的多数旧红控补丁针对较早的`World.swift`行号，与C2/G已重锚的补丁冲突。本检查点保留C2/G当前补丁，接入N3的RZ1至RZ4与Q80的RE16；全部红控的再重锚和全量运行留给红控集成轨，不能据此宣称完整红控通过。

## 已验证与边界

合并态Swift Package编译完成，Q80混气与Q73尺寸替换定向产品测试2/2通过；产品相邻短门`FixedSceneFrameTests`、`World2BackendCandidateTests`、`ProductAssetBridgeTests`、`World2ProductSmokeTests`、`WorldProductWallReadingsTests`合计41/41通过。原型Q80为1/1，C2G1/C2G2与N3a至N3f为8/8。原始输出依次见`math/package-q80-q73-short.log`、`math/package-adjacent-short.log`、`math/prototype-q80-short.log`、`math/prototype-c2g-n3-short.log`。`RE16`补丁静态可应用，源码差异的`git diff --check`通过。C2G3的长动态、真实桌面显示器和产品手感尚未在本检查点运行。

App正常循环仍由1.x`PhysicsWorld`生成唯一的`WorldSnapshot`。2.x当前仅显式参数候选；已有球与安全出生可以在真实显示器区域推进，无留白出生仍因自交转后层路径缺失而停用。未映射的还有连接及球皮手势、恢复存档、完整渲染快照和N4自动让位。F2/F3的账本边界正由独立高难轨裁决与实现。本检查点不代表产品循环或2.0.0发版验收。

## 真实显示器候选的有限开放

先前显式候选遇到任何显示器区域就停用。现在安全出生和已有球进入N3显示器墙可以继续推进；Q22的找位若报告无留白，候选在该帧明确停用，因为1.x的出生后10帧真自交监测、后层转移和形状复位尚未接入。离屏场景仍能记录无留白出生供诊断，该标记只在整个帧提交后改变，求解失败不提交。更新`World2BackendCandidateTests`三门：安全显示器继续、拥挤出生停用、未知连接命令停用，3/3通过，原始输出`math/display-candidate-short.log`。真实桌面与无留白后层恢复仍未验证或完成。

## 气球渲染快照适配检查点

`World2FixedScene.renderSnapshotBalloons()`从已提交的2.x世界构造单球`BalloonSnapshot`。顶点与拉伸比来自内核当前边长，区域形态来自当前面积与该资产面积表，气嘴位置、方向、唇宽来自当前顶点，接触法线、抓取及贴住来自2.x接触与手部状态，压力、总摩尔数、标准气量比例和主要气体来自逐物种气体单元。尺寸倍率、颜色、图案、选中和显式层级由场景记录的2.x命令元数据提供；退避禁用读取2.x退避状态。显式层级命令与物理层变更在同一求解提交后更新，零子步帧不提前声称已变更。液体体积非零、资产缺面积表或无法在产品气体注册表识别物种时明确拒绝读数。`math/render-adjacent-short.log`记录`FixedSceneFrameTests`与`World2BackendCandidateTests`31/31通过。

该读数只覆盖单球渲染字段，不能组成可发布的完整`WorldSnapshot`。尚无2.x真实来源或产品映射的字段与链路为：连接和共享气嘴节点的渲染快照，逐球退避诊断，全局位移夹限累计与完整性能读数，Q71逐球颈部柔软度覆盖值及出生默认值的物理作用，球皮外力、抓取时跨层前移、贴住、连接、解绑、存档恢复的命令覆盖。普通层抓取也尚未接入此产品桥。F4自动让位入口仍关闭，待F3裁决及逐岛账通过再接线。App正常循环仍使用1.x快照；此适配是离屏可审查读数，不构成App切换验收。
