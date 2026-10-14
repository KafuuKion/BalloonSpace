# 绳折线命中与单条断开候选

主线更新：Root已应用scoped AppDelegate接线，并通过本轮Release验证全部20项新测试；统一终点394通过、1单屏跳过、0失败，145个必需方法均通过。新增临时缓存生命周期测试误判已按真实prepareConnectionPiece语义更正，生产实现未改以迁就错误断言。旧候选未应用/未运行段落保留为历史状态；正式App右键操作、Dock原生点击及左键窄命中带体验仍待验证。证据：data/rope-and-settings-entry-regression-2026-10-01/。

日期：2026-10-01。性能暂停期间，在build6源码`859bb58`上准备D1的最小后续候选。新增可选真实连接ID、按ID单条普通绳解除、可见折线命中和独立右键菜单，保留旧批量解除及气球连接数量菜单。源码与20项新功能测试已准备，AppDelegate接线是未应用patch，尚未编译、运行或界面验收。没有修改Kernel物理公式，也没有实施重连、中段牵引或窗口绳接触。

接口新增：`ConnectionSnapshot.id: Int?`和`WorldCommand.disconnectConnection(id: Int)`。ID是当前世界的真实band.id，允许World2的0；未知ID为无操作；缺ID的旧快照只绘制。保存格式不变，恢复后的当前连接读出当前真实ID。运行期场景引用用于命中、菜单有效性判断和物理执行前过滤，不进入物理快照或存档。

完整实现范围、Dock/遮挡和左键体验边界、场景引用刷新点及验证状态见[当前状态记录](../../data/investigations/d1-rope-interaction-audit-2026-10-01/CURRENT.md)。当前接线增加同锁快照与身份发布、原子UI读取和独立的带身份队列，执行前按实际scene过滤，release单独清空队列，见[AppDelegate未应用补丁](../../data/investigations/d1-rope-interaction-audit-2026-10-01/implementation/appdelegate-scoped-unapplied.patch)。历史9行补丁存在跨线程竞态，仅保留证据，禁止应用。补丁以导出时的AppDelegate为基线，不应覆盖Root后来加入的图标诊断。后续集成并验证后再登记正式接口合同与项目最新状态，当前不作为已发布功能。
