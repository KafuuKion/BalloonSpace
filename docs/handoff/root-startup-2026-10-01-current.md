# BalloonSpace主执行者接续入口

2026-10-01最新用户决定：EDR启用后不再变暗，但高光似乎未超过paper white，进一步EDR工作暂停。用户已将Notes交接发给外部agent排队，外部先性能、后Notes；本地不重复这两组算法。SVG模型与保存基础已完成4路Release构建及9路独立测试，13/13通过，306份输入不变。GPT-6.1 Sol接第二阶段共享解析器，独占MeshKit/SVGOutline、旧CLI解析器移动及两行调用、对应测试/夹具，不改CustomShape、Kernel/World/资产/休眠或App集成；Root统一构建，不在代理写Source时编译。真实生成/认证/产品导入未完成。新候选和实际验证不得从下面历史状态推断为已经完成。

日期：2026-10-01。本页与task-queue-2026-10-01.md是当前状态；较早过程已保留在__deprecated/handoff-checkpoints-2026-10-01/root-startup-before-build18.md，不从旧进行中段落恢复已暂停任务。接续先读取CLAUDE.md、PROJECT_STATUS.md顶部和实际git状态。

本轮功能基线为5621d86，最新源码及App revision为568d85b，已构建包2.1.0build19，16项包装检查通过；旧build17/18保留。build18源码已完成4路Release编译及功能回归，466通过、1单屏跳过、0失败，164个必需方法全部通过，302份输入无漂移；build18包装成功；最后仅补齐重连英日文并递增build19，中英日生产查询实际运行通过，精确差异及功能证明桥接见packaging-build19/functional-evidence-bridge.json。build19包装已完成，未启动App；用户实际重连/EDR邀请待回。包装结果见data/nonperformance-product-regression-2026-10-01/packaging-build19/execution.json为准，存在脚本不代表执行成功。正式2.0与2.1均未发布。

窗口端右键「重新连接到最上层窗口」已接入原子后端及真实场景身份队列，保留同ID/源/材料，只清该绳缓存并记录势能差。未知ID、无效新目标、旧窗口同帧关闭和场景改变不会删掉原绳。16项新增后端/界面方法及重连队列方法均通过。InputRouter中段拖动接口只有准备，未注入生产，没有实体珠链牵引、两端运动、张力或窗口绕角承诺。外部性能源码接回须按data/rope-nonperformance-followup-2026-10-01/backend-only-independent.diff合并，不能整文件覆盖World.swift。

EDR候选只移除编码extendedSRGB色彩链中不符合输入合同的HDR10元数据，保留rgba16Float、基色、shader、alpha、增益及默认关闭状态。Apple的非空edrMetadata要求线性输入；新层合同与既有像素/MSAA门通过，不能据此声称屏幕高光已超过paper white。MacBook Air与XDR机型均需真实观感验收，不能按机型排除亮度能力。资料见data/edr-compatibility-fix-2026-10-01/。

指定App节能已完成12项原生生命周期检查和真实设置界面按钮、行为菜单、自动停用、拒绝自身、添加/移除检查。App在测试结束后退出，settings.json/world.json逐字节恢复。真实用户体验仍待用户回报。单条绳断开已有集成回归，窗口端重连尚待用户实际鼠标操作。图案批次1至6实现已有回归，剩余真实布局、菜单发现性与保存重开体验待目检。原用户只要求移除十字手柄，取消画布拖动是后续决策218的实现取舍；本轮恢复拖动候选已撤回，不把它作为当前未实现要求。

菜单栏缺失按用户要求挂起，不继续调查、不使用Sol额度。Luna自行排查指南见menu-bar-user-troubleshooting-guide-2026-10-01.md；原标识/签名/路径对照仍未知系统根因，1.2.1亦不可见，不能把首次签名不一致的结果认定为纯identifier因果。

性能算法已交外部高智能、无限额度、仅有Linux的agent，外部已有包含2.1第一版的完整git。本地性能算法探索、benchmark和原生帧率采样继续暂停。候选返回后核对其basecommit、源码差异及实际Linux证据，合并后再做Mac编译、持续运动性能、交互和最终数学复核。先前持续约30次/秒的呈现数据不能当成用户允许的少数偶发掉帧；正式发布仍阻塞。旧337项数学故障注入不覆盖后来Kernel改动，最终适用性复核仍待完成。

Notes外部交接已完成，见notes-linux-external-agent-handoff-2026-10-01.md。按用户最新要求无需压缩或单独传文件；已生成未过成员审计的归档移至__deprecated，不再修复压缩。外部可现在准备Linux真实World入口、慢移最小复现和局部充盈候选，产品集成仍先等2.1完成，再先慢移、后局部充盈和颈部映射。约8.567模拟秒后sleep的旧合成轨迹未复现真实交错，静态尾部不能证明长期平衡。不得用全局死区/锁点/阻尼掩盖力学问题，详细合同及2359段失败等边界见交接。

实时背景模糊调研已完成。用户最新排除屏幕捕获后自行模糊，系统NSVisualEffectView背窗遮罩与CALayer.backgroundFilters两条路线低优先级排原型，尚未开始。系统背窗有跨窗口效果及mask但无公开数值半径；滤镜路线的跨窗口来源、可调强度与成本仍待验证。不请求屏幕录制或其他App权限。先完成不依赖物理/算法优化的部分，等待外部候选后合并，报告见pattern-and-background-blur-followup-2026-10-01.md。

剩余队列按task-queue-2026-10-01.md：发布收尾、完整绳力学、Notes、SVG自定义形状、局部唤醒、窗口自动让位与冻结后重建、拉伸透明度/材质体验、可选迭代削减长期验证、绳珠碰撞与质量反作用、EDR屏幕验收。旧模型探索等接近发布再核实；液体水原条件尚未满足，用户已返回，不启动水实现。

测试全局规则：本机10核，独立运行优先8至9路；高RAM编译最多4路并错峰，先构建后skip-build；真实窗口及Metal串行，性能测量独占。旧测试需检查其历史假设仍适用，不能为过时夹具修改生产合同。测试后退出拥有的App并恢复用户原文件，不操作用户启动的进程。不新增屏幕共享或其他权限。简单子任务Luna，复杂任务显式GPT-6.1 Sol，不用GPT-6 Sol。

首阶段文件所有权归还Root，第二阶段共享解析器由上述子任务独占；另一个GPT-6.1 Sol独占新增CustomShapeImportPreview组件、对应测试与自己的data/docs，双方协调接口。预览组件不接菜单或物理世界，不冒充真实生成/认证。两方源码未交回前不并行重编。Git显式路径提交，不加未核对的全部工作树。项目含大量旧未跟踪数据，用户私有runtime不进Git。达到可验证里程碑后可自主private push，但先确认远程PRIVATE且用户首次推送已经完成，不做首次push或改可见性。已有28分钟保活自动化，不另建重复项；全面任务仍未完成。
