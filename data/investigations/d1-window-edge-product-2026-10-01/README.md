# 窗口固定边与比例锚点产品实现

2026-10-01：生产代码及15项专属测试已写入；未编译、未运行Swift测试、未启动App、未提交Git。Root统一安排构建与适用测试9路运行。本目录不构成已通过验收的证明。

## 已实现的接口与贯通

`BalloonCore.WindowEdge`有left/right/bottom/top四边；`WindowEdgeAnchor(edge:t:)`保存固定边与0至1比例。左右边比例从下向上，底顶边比例从左向右。`nearest(to:in:)`与`point(in:)`返回optional，拒绝非有限点、非有限矩形、非正宽高和非法t。最近边等距与角点优先级固定为left、right、bottom、top。建立后不重新选边或选窗。

新增`WorldCommand.connectToWindowEdge(id:windowID:anchor:)`，新入口直接使用anchor端点，不经过旧窗口拾取交点函数。旧`connectToWindow(id:windowID:localPoint:)`行为保留。

World2内部使用无Core依赖的对应值类型，把可选anchor保存在`WorldRubberBand`上，保留原`window(index:localOffset:)`端点case。端点读数、连接势能、求解用固定端点、窗口缩放作功和lastVisibleEndpoint都读取同一edge/t。窗口数组压缩、稳定ID失活与重现、连接状态值复制及气球删除后的连接重建均保留anchor。关闭/最小化仍执行已有解除规则。

`ConnectionSnapshot.windowEdgeAnchor`保留原始Double比例，不从Float端点反算。`SavedConnection.windowEdge/windowEdgeT`均为optional。新格式优先恢复为明确edge命令；缺失或非法的一半字段不会退回旧偏移。新格式临时离屏时仍可保存稳定ID与anchor，恢复时仍缺窗口则按既有规则跳过。legacy1最小兼容新命令、端点与快照，不改绳求解器。

## 旧档案兼容决策

没有edge/t的旧档案继续通过原`connectToWindow`偏移入口恢复，不进行比例迁移。预备草案中的「按恢复时当前窗口投影成新anchor」建议未采用：旧档没有历史窗口尺寸与边，当前尺寸不能证明历史比例；自动投影也可能改变用户原来的窗口内部端点。这一选择与Root本次委派的旧档安全要求一致。旧无anchor连接的窗口作功继续使用原`new.left-old.left`和`new.bottom-old.bottom`算序，避免因新接口改变旧路径浮点结果。

## 文件所有权与来源

本项修改9个生产文件及3个新测试文件，列表和SHA256见`source-hashes.json`，完整代码差异见`source-change.patch`。编辑脚本在`scripts/`，记录此项从原始源码生成补丁的转换，当前源码已应用，不应直接重跑。菜单、InputRouter、AppDelegate由Root负责；指定应用节能由另一agent负责；Kernel、碰撞、装配与性能算法未修改。

## 待Root运行的验证

| 测试suite | 项数 | 验证目的 | 状态 |
|---|---:|---|---|
| BalloonCoreTests.WindowEdgeAnchorTests | 5 | 内外投影、角点与等距、四边平移及独立缩放、非法值、命令编码 | 未运行 |
| BalloonWorld2Tests.WindowEdgeConnectionTests | 5 | 真实公开命令、结口在窗内、缺窗与压缩恢复、batch原子拒绝、body删除及值复制、缩放求解固定端点与作功 | 未运行 |
| BalloonSpaceTests.WindowEdgePersistenceTests | 5 | 真实World2新档改尺寸恢复、临时离屏保存、旧JSON偏移、非法新字段、legacy1保存与resize | 未运行 |

同时保留并运行既有`WindowLifecycleSceneTests`、`ConnectionRestorationTests`、`PersistenceAndIPCTests`和相关连接行为套件。Root需构建整个产品以检查新增WorldCommand穷尽switch。已运行的静态检查只有指定文件`git diff --check`，返回0；它不证明Swift编译或行为正确。

## 尚缺的行为与边界

本项没有完成D1绳中段拖拽或其他窗口把绳推弯，均按既有决定单列。真正菜单选区、WindowTracker候选顺序与App接线属于Root集成验收。窗口快拖/慢拖的实际手感仍需产品行为验收，新测试只证明端点和受力读取链的一致性。正式构建、测试结果和界面验收尚未产生，不宣称整体D1完成或性能门已通过。
