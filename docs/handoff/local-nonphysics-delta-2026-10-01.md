# 外部性能工作期间的本地功能增量

日期：2026-10-01。外部已知主线基线为`859bb58f965f0530d722a805c1bdc365942a095f`。本页记录其后的功能改动与合并边界；增量git包的精确截止提交由包内manifest和`git bundle list-heads`给出，不能从正在变化的工作树推断。

基线之后包括单条绳断开、独立设置入口、窗口端原子重连、相关三语言文案及功能回归、EDR元数据修正、SVG导入数据/保存基础与共享解析器/独立预览选择组件。最新App仍为2.1.0build19，SVG组件没有接用户菜单或物理世界，不声称完整导入可用，没有新发正式版本。

统一求解器`Sources/BalloonWorld2/Kernel.swift`在该区间没有本地算法优化。`World.swift`、`World2FixedScene.swift`及旧`BalloonCore/PhysicsWorld.swift`存在连接命令相关功能增量，合并性能候选时保留原子重连、缓存清理范围、势能变化记账、连接ID和场景身份检查，不能整文件覆盖。相关最小后端patch及合同见[绳功能跟进](rope-nonperformance-followup-2026-10-01.md)，以最新生产源码为准，data旧快照不参与构建。

共享解析器迁入BalloonMeshKit，旧CLI解析器移入__deprecated，CLI只替换解析入口两行，生成器及米制缩放流程未改。新增测试资源声明和条件FoundationXML导入；Mac的Release构建与38项独立检查通过，Linux未在本机运行。Reader保留旧主体及clipPath处理，支持的SVG子集和明确拒绝路径见[共享解析说明](../svg-parser-sharing-2026-10-01/README.md)。数据与预览保存草稿，不伪造认证，也没有生成或改写内置资产。

本地性能算法、benchmark和原生FPS测量仍暂停。外部先性能后Notes，用户已发送Notes交接。EDR启用后不再变暗，但超过paper white目标未验收，按用户要求挂起；菜单栏排查也挂起。背景模糊排除所有屏幕捕获自行模糊，只将两条系统路线低优先级排原型，尚未启动。

导入增量包时先fetch到独立分支，保留外部当前算法工作分支和未提交修改；确认本地主线功能与算法分支差异后，由外部agent按其实际分支合并。包只含真实提交对象，未提交工作树、Git配置、凭据和编译产物不由打包程序加入；逐提交新增blob审计与恢复核验由data/source-handoff-2026-10-01/incremental-preparation记录。正式2.0/2.1仍等待Mac性能与交互验证、最终数学复核和出包。
