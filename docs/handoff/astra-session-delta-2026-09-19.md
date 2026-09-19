# Astra编排会话事实索引

## 范围与归属

这是截至`f507d827f972c24f614a48140cd663a359402e9e`的历史切片，只记录1.2.0交接后的增量，不代表永久当前main。1.2.1正式包的产品实现是`8b362b0`，BuildInfo revision是`81525ad`；其后到本切片新增的是重构文档、调查与离线原型，没有把新solver接入产品。

Astra负责拆题、范围、判据、候选取舍、代码复核、main整合与发布验收；GPT子agent承担多项调查、实现和集成；Claude Opus完成B17性能与水充放气命令；Claude Fable完成C2放气态颤动发布修复。Git author统一为本地用户身份，不能据此判断模型归属。

## 已合入产品

|主题|行为变化|关键提交|证据入口|实现归属|
|---|---|---|---|---|
|A7放气态轮廓与EDR抗锯齿|渲染副本按放气强度平滑并逐环保面积，内部点、法线和最终描边跟随；另纠正EDR/MSAA量具，确认产品4x覆盖有效。|`95d170e`、`edd1e91`|`data/investigations/deflated-render-smoothing/README.md`|GPT子agent实现；Astra复核整合|
|A6温度释放迟滞|新增默认2°C、范围0到10°C的设置，接通温控策略、设置页、持久化、IPC和英日文。|`4df93db`|`data/investigations/thermal-release-hysteresis/README.md`|GPT子agent实现；Astra编排验收|
|B6连接恢复|世界重建后按实际新ID恢复气球橡皮筋、共享气嘴和仍存在窗口的连接，冷启动、节能恢复和显示重配共用入口。|`59a64cd`|`data/investigations/connection-restoration/README.md`|GPT子agent实现；Astra编排验收|
|窗口光照|换边改为连续距离并裁剪前窗遮挡与光斑进深，维持每窗独立亮度。整体1.2.1release已接受；没有单独逐项实机证据不构成重开发布门禁。|`701b9a5`|`data/investigations/window-lighting-continuity/README.md`|GPT子agent实现；Astra判断整合|
|图案预览|自定义颜色只进入当前预览，切回预设会清除临时色，并监听预设RGB变化。|`a11593e`|`data/investigations/pattern-preview-integration/README.md`|GPT子agent实现；Astra验收|
|A1水球抓取|抓取上限加入一倍自重下限，水球可跟随拖动，低于原2N门槛的干气路径保持。|`2b424d7`|`data/investigations/water-grab-weight/README.md`|GPT子agent实现；Astra编排验收|
|A4逐腔水位|Renderer按材料UV生成离散腔掩码，支持donut六腔并保持孔洞和喉道不着水，设置可即时隐藏旧湿帧。|`14fb8fd`|`data/investigations/liquid-surface-rendering/README.md`|GPT子agent实现；Astra复核整合|
|B17选中描边与性能|修复孔环、凹角和重叠辉光接缝；Opus把mask包围框改为单次分量遍历。相同release构建、12只冻结选中球、1800×1800、4xMSAA下，CPU中位`14.103→3.411ms`、GPU中位`2.386→0.602ms`。|`7395107`、`2e6b4ae`、`33da3e3`、`0fa1f03`|`data/investigations/selection-glow-seams/claude-performance/README.md`|Claude Opus完成性能收口；早期视觉修复归本会话整合；Astra复核合入|
|水充放气命令|修复选水时同时加空气、位置分配、平滑与过充、气液扣减、绝对容量和待生效充水后的完全放空；真实气嘴解开流量模型未改。|`ed0c06a`|`data/investigations/liquid-command-and-throat-accounting/merge-validation/README.md`|Claude Opus实现；GPT子agent复现阻塞并集成；Astra审查取舍|
|C2放气态颤动|分离自碰撞的防跨越/解缠半径与平衡间距，修复treble静置和再充气恢复；保留notes低优先级交错与一格放气球pair退化。|`8b362b0`|`data/investigations/deflated-idle-vibration/fable-release/README.md`|Claude Fable实现；Astra作发布取舍；GPT子agent集成验证|

## 1.2.1发布证据

正式包为1.2.1build15，`scripts/build_app.sh release`成功，7个mesh、图标、BuildInfo和签名核对通过；归档见`7dd6d0c`与`data/tests/release-1.2.1-2026-09-19/README.md`。静态目检覆盖七形状三状态、3张selected代表图和设置页代表图，没有发现空白、严重破形、选中带断裂或文字重叠；静态图没有验收C2动态或真实水位。

发布前全量第一层进度718/718且进程退出码0；第二层35项通过、2项因本机显示条件跳过、0失败，退出码0。运行到约92/718时另一个任务误恢复历史日志，导致第一层1至92项逐项输出丢失；runner汇总里的2个失败来自旧前缀，不是本轮产品失败，也没有因此重跑全量。准确边界见`81525ad`与`data/tests/full-swift-test-2026-09-19-release-1.2.1.md`。

正式包20球、2560×1600、10秒GPU抽测中位`1.576ms`、p99`6.581ms`。这是20球GPU口径，不能与上表B17的12球CPU/GPU数据混同。

## 未进产品或已否决的实验

1. Claude液体输送提交`7e4f4dc`的调查已随`517e00f`归档main，但候选没有产品合入：真实共享边能实现开放有流、夹窄减流、闭合停流，却使完整donut排水明显退化；总驱动力又停在压力与当前液面几何口径不一致。见`data/investigations/liquid-transport-interface-and-drive/README.md`。
2. A2排水统一时间尺度、压力驱动力和共享界面均只做过隔离单候选，没有产品变更，也没有完成约10秒目标；水球重量基线已证明round、donut、bunny存在实际落地扁化，donut面积差异仍无单因果结论。
3. C2候选Y保留3mm近端下限时没有修掉treble，Z只按目标间距封顶也未过既定稳定门，因此按停止规则未继续pair或扫参数；不要重复这两档。见`data/investigations/deflated-idle-vibration/fable-release/integration-review/README.md`。
4. 重构评估已纠正「隐式膜/面积KKT尚未尝试」的旧归因，决策97和`implicitArea`应复用。冻结线性原型仅3个解析例，非线性原型仅8个数学例；两者都未进入`Sources`、真实七形状、World步序或产品性能。见`ea4ebf7`、`3c2d13b`、`58aa20b`与`data/investigations/rehaul-2026-09/nonlinear-energy/README.md`。

后续任务、阅读顺序和升级节奏统一服从主Fable交接提示词；本文不重复定义待办或阶段门。
