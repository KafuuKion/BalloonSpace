# round静态参考受控移植与验证交接

日期：2026-10-01。执行基线f25ba659c0a4e0cf6376684e04e6355ddb62880b。当前分支codex/v2-c2-g-integration-2026-09-27，提交由Root核对显式路径后执行，具体最新提交以Git为准。优先级继续遵守expanded-backlog-decisions-2026-10-01.md，不恢复本地性能、Notes、EDR或菜单栏。

## 当前完成

新增scripts/ssf_reference/，受控移植真实round生成7模块和静态认证2模块，另有bytesAPI、安全CLI和README。原代码和7份参考/历史文件完整冻结在data/svg-import-preview-2026-10-01/static-reference-port-v1/frozen/，原路径和复制bytes/SHA匹配，原文件保留。它们现在可随本里程碑Git提交复现，不依赖忽略的旧worktree。冻结历史cert仍只是历史材料，不能作为本轮执行结果。

Root在现有系统Python3.14.6上实际导入numpy2.5.1、scipy1.18.1、shapely2.1.2，无安装/联网。正例生成与冻结round-final完整bytes相等，SHA719c32043bfbc8c777c28e6caf27145a50c3c11e05dc4f760e5e48ed895c9eb3、差异0。SSF sidecar显式从caller冻结参考复制，不声称重生成。完整原v3 C1至C12结果保留，C8/C11/C12仍失败；v3.2适用门及C2全过。10项原round故障样例逐个达到原目标门，9项API输入拒绝和已有输出覆盖保护通过。

12个实际进程案例全部通过，总墙钟约2.880064秒；正例先串行，随后最多9路独立进程，每进程BLAS/OpenMP1线程。覆盖拒绝是另一次预期非0退出，文件SHA无变化。这些是静态验证，不是物理benchmark或原生FPS。完整证据见data/svg-import-preview-2026-10-01/static-reference-port-v1/results.md、root-readback.json、run_validation.py和validation-run-v1/。17项冻结清单、9个移植模块和3个API文件SHA独立回读无误，运行前后生产源码/测试/资源及研究原件无漂移，所有子进程结束，未启动App。

9模块去掉历史main、sys.path和固定资产路径，显式dict/bytes输入；CLI须显式6输入及全新输出目录，逐份独占写入/回读，既有文件不覆写。保留定稿颈参数80°、q=1.2、k_e=17、W_rule=top、sm_pow=6、MAX_SCALE=0.99及原门；较大bbox分支仍临时改全局参数，必须独立进程隔离。原错误/失败不转换为passed。

## 仍未完成

只覆盖冻结166点无孔round，不是任意SVG生成器。没有通用颈识别/切口/侧链/孔保护、只修改颈管的长度倍率、完整SSF sidecar重生成、颈运动学、局部充盈物理认证、动态目录或世界存档。未接CustomShapeCandidateBundle/Store、菜单或注册；候选组件仍pending/unvalidated。不是2.1发布卡点。

下一项可独立做任意SVG轮廓上的颈框架和切口几何，使用既有米制坐标输入及固定尺寸口径：颈替换前主体外环减孔净面积归一到π×0.1524²m²，原点主体外环bounds中心，非方形方向还原后翻y。手选位置在孔、留白或主体内部必须拒绝，不能改为round或静默自动改位；自动建议不能当作合法切口。原颈保留失败应保留报告，再真正生成标准回退。17cm为旧生成阶段声明，不能直接当当前mesh纯管长或按倍率整体伸长。后续只读审计测得当前max唇/结扎到row48约171.269/171.243mm，与sidecar169.994mm声明不同，具体原点及旧阶段待追溯；见svg-neck-cut-geometry-2026-10-01.md。

现有86项Release组件检查的输入与当前生产文件未变，不重跑。正式2.0/2.1仍等待外部性能候选、本机体验和最终数学/红控适用性核验；外部随后处理Notes。完整局部认证及动态注册等其最终接口，不自行改Physics或Notes。

最新App仍build/BalloonSpace-2.1.0.app，2.1.0build22，来源7ed2f5e，16项包装检查已通过。本轮不重包、不启动App或申请权限。deflated/材质/图案/指定App节能/单条绳断开及窗口端重连的真实用户体验仍待；EDR超paper white和菜单栏按用户要求暂停。公开背景模糊目前没有满足去tint/可调量目标的配置，不盲目穷举，不考虑捕获或私有API。水的条件未满足。28分钟保活继续，不重复自动化、不启用goal mode。
