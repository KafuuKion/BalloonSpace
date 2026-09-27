# Cursor接手2.x实机故障定位

你负责BalloonSpace 2.x隔离release开发包的实机故障定位与必要修复，不负责Q82局部充盈、N4自动让位的模型重设计，也不改变正式门禁。项目根目录`~/Documents/Dev/BalloonSpace`。先读`CLAUDE.md`、`PROJECT_STATUS.md`顶部、`docs/handoff/claude-v2-progress-2026-09-23.md`顶部、`docs/development-guide.md`§2和§3、`docs/requirements-open-questions.md`的Q78至Q83，以及`data/investigations/rehaul-2026-09/behavior-prototype/phase3-product-integration-2026-09-27/APP-REAL-2X-USER-2026-09-27.md`、`APP-BUNNY-STARTUP.md`与对应README。需求方在2026-09-27的最新反馈高于历史待办。

从`codex/v2-c2-g-integration-2026-09-27`的最新本地提交创建自己的独立工作树与`codex/`分支，先核对HEAD、工作树及本文件是否仍为最新。不要直接编辑主工作树；不要覆盖`docs/handoff/cursor-contingency-2026-09-27.md`的未提交改动。只在本地提交，暂存用显式路径，禁止push。不要检查其他进程；长套件与全量红控暂不启动，短的必要测试可以跑。原始日志、脚本和截图放进项目`data`，阶段结论同步到`PROJECT_STATUS.md`和进展记录；原始记录与反例不得删，删除文件须移到项目内`__deprecated`。

实机事实：在构建`3a4fa67`、`--world2-authoritative-backend --world2-experimental-connections --world2-isolated-preview`下，需求方见到round单次掉屏、bunny出生气嘴可能越过窗口边、拖到左下角后耳部锯齿、两只气球的气嘴相碰后异常吸附并飞动，以及两球三窗时约4至8fps。第6次`balloonctl metrics`给出CPU126.216%、GPU5.476%、物理步124.436ms；`displays`只证当时两球质心在区域内。1.2.2同样有bunny角落锯齿和气嘴碰撞/纠缠，但气嘴接触后的运动有限且能自行平息；请以同条件下的运动幅度、持续时间和能量变化对照，不把所有接触视为新bug。两张需求方截图在上述证据目录`screenshots/`。

按以下顺序交付可复现证据与修复。第一，构造未执行`connect`/`bindForever`命令的round与bunny气嘴接触短夹具，核对共享节点和橡皮筋数量确实为零，逐段记录结口距离、线动量、动能、储能、接触功与耗散，以及分离后的峰值速度和衰减；与1.2.2可比条件或2.x无接触对照并列。只凭截图不能推定自动连接或注能。第二，在同一构建与两球三窗条件下，把124.436ms拆为求解、CCD、线性回代、快照/存档和渲染提交；给出基线帧数、p50/p95与物理状态，不依赖一次计时或CPU总量猜瓶颈。第三，用完整轮廓而非质心复核round掉屏、bunny气嘴跨窗口边及角落挤压，区分接触/材料三角翻转、网格折叠和渲染插值。1.2.2也有角落锯齿，不得声称1.x曾修复。第四，启动看似暂停时记录`PowerGovernor.evaluate()`的触发理由、CADisplayLink状态、2.x发布状态和窗口/会话输入；已有Luna只读检查未找到可归因的启动路径，不要直接绕过节能策略。可为诊断增加只读字段与短门。

修复遵守原2.x物理和产品合同，不用全局阻尼、速度硬限或忽略碰撞来掩盖持续飞动，不把数学门通过写成产品画面通过。若某项需改变数值合同、正式门限或产品默认参数，先保留实验开关与原始对照，给需求方具体读数和两种候选再裁决。每个有意义的检查点本地提交，报告分支、commit、改动路径、复现命令、短门及原始日志、已证明和仍未证明的范围。不要重复请求需求方运行已有包；只有离屏夹具无法判断的实机状态才给出最短的新操作与读数命令。
