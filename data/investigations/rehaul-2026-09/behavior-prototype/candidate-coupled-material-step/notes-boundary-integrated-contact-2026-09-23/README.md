# notes边界积分接触动态门

日期：2026-09-23。任务标识：`notes-boundary-integrated-contact-2026-09-23`。状态：12帧前门、一次从初态开始的完整384帧及既定四条后置回归均完成；数值和拓扑门通过，观感与产品手感尚未验收。Kernel来源提交`e47f4354baefc6ebaefa3d531100c38eedb473b3`，本独立分支仅显式引入其`Kernel.swift`，Git blob`866e7e159b627e2d26e878d3fb2f35b0e10cd9bd`一致，接入提交`7055ca698ed3c9284a07c8f7924919a3d91e0088`。旧曲率Kernel及全手势证据仍在之前的Git提交和`notes-contact-geometric-curvature/`，没有覆盖。

驱动从原384帧notes真实协议复制，仅把`selfContact`切到`.boundaryIntegratedBarrier`并更新本任务名称；材料、质量、阻尼、固定点、抓点、方向、速度、fill、dt、substep、outer、gravity、ground及停止判据不变。源数学说明见来源提交的`kernel/contact-boundary-integration/README.md`。本候选同时改了接触能量定义（参考边界长度积分，不再取内部三角面积权重）和求解时的PSD近似（局部组Hessian特征投影），动态差异不能只归因于「节点权重」。manifest记录来源和协议。

按门序执行：`bash data/investigations/rehaul-2026-09/behavior-prototype/candidate-coupled-material-step/run-notes-boundary-integrated-contact.sh prefix`；仅当前门无stop、严格交叉或材料反向时，才从初态执行相同runner的`full`。完整384帧成功后才运行同runner的`round-radial`、`treble-radial`、`first3`，最后一个覆盖两形状首3帧。遇到首次数值或拓扑失败，保存首次失败帧入口、上一接受状态和失败返回状态，停止后续门，不调参或补修。记录原始逐帧JSON、日志、关键轮廓与机器`swiftc -O`成本；这些仅是data原型结果，不是App成本或产品验收。

12帧前门结果：`prefix-results.json`有f0至f12共13条逐帧记录，`sourceCommit=4574a378e35deee241128255ea85ccf18c735d99`；固定点[84,83]、抓点41、实际方向[-0.9533999322530077,0.301709411818658]均与协议一致。执行状态`ran-to-requested-end`，0严格交叉、0材料反向、无stop，最小gap1.212113548e-6m、最小材料Jacobian0.739844；峰值抓力1.342784N、峰值跟随误差0.026856mm、峰值去刚体形变32.891061mm。最大单帧粒子位移8.760781mm发生在f1。`prefix-run.log`与`prefix-time.txt`保存控制台及含编译的机器耗时，前门real16.10s，物理步累计0.105s。`environment.txt`记录Apple Swift6.3.3、arm64、10逻辑CPU、开始时load average及编译器`-O`；沙盒禁止`ps`，不能证明其他进程无并行负载，本任务自身未并行运行多个实验。

384帧完整手势结果：`full-results.json`有f0至f384共385条逐帧记录，`sourceCommit=63cf421fa19cedd8c040dcd7d65d5ddf8faf06c0`，不是前门续跑。状态`ran-to-requested-end`，0严格交叉、0主体交叉、0材料三角反向、无stop；最小非相邻边界gap3.227257642e-9m在f267，极近但仍为正；最小材料Jacobian0.391442在f24。峰值抓点反力7.673693N、峰值跟随误差0.153474mm，均在f26；反力字段沿用原驱动的「目标到抓点误差/抓取柔度」口径。f24目标移动200mm，抓点实际移动199.851864mm；当帧去刚体形变59.529696mm。hold末f264抓点反力7.552535N、跟随误差0.151051mm，去刚体形变61.988016mm，边界残余速度2.912015e-7m/s。

release首帧f265最大粒子位移80.085840mm（抓点41），f266为73.734044mm（顶点44），全程峰值在f265；释放早30帧边界残余速度均值0.506070m/s、晚30帧0.005603m/s。去刚体形变从f264的61.988016mm降至f384的0.576836mm，下降99.06944%；对应早晚30帧形变峰值43.332022mm和0.781918mm。释放末抓点仍距初态21.686372mm，因此「去刚体形状恢复」不等于所有顶点回到初始坐标。`full-contours.svg`和`full-contours.png`在同一物理尺度展示f0、f24、f264、f265、f384真实轮廓，已实际查看PNG；拉动与hold持续折弯，释放首帧轮廓变化大，末帧整体形态接近初态，但手感未作产品验收。`make-contours-svg.py`和`make-contours-png.py`可从原始JSON复画。没有首次失败，所以不产生失败入口文件。

`full-time.txt`记录本机`swiftc -O`编译加运行real17.77s、user14.03s、sys1.78s；逐帧物理步报告累计2.187s。该机器当时load average为11.57/9.67/8.42，沙盒未允许枚举其它Swift进程；这只是本机原型成本，不能冒称App每帧成本。旧曲率版同样协议曾有更大的峰值抓力与释放位移，但本候选同时改了接触能量定义与PSD近似，不把差异只归节点权重。

既定后置回归也显式使用`.boundaryIntegratedBarrier`，未调用原驱动默认`.barrier`。round径向f0至f165共166条：0 stop/cross/invert，最小J0.882995，最小gap0.002575006m，峰值去刚体形变4.210896mm，release早晚30帧边界速度均值0.0336635→2.775408e-5m/s、形变峰值1.743653→0.016230mm。treble径向同为166条：0 stop/cross/invert，最小J0.886255，最小gap0.001080404m，峰值形变9.312478mm，早晚边界速度均值0.138148→0.000533792m/s、形变峰值6.419996→0.089168mm。round/treble充气首3帧各3条均0 stop/cross/invert，f3实际面积较初态增长0.001426902/0.001418304m²；全程最小J分别为0.998544和0.990971（treble在f1，不是f3的0.996705）。这些只验证既定原型行为保留，不是产品回归或真实空气手感结论。

原始回归文件为`round-radial-results.json`、`treble-radial-results.json`、`first3-results.json`与各自`*-run.log`、`*-time.txt`。每个runner子命令单独`swiftc -O`编译并顺序执行，本机real分别14.78s、14.80s、12.40s；物理步累计分别1.075s、1.230s和round0.0365s/treble0.0293s。`environment.txt`记录运行前机器负载，后续同机观察load average6.15/6.51/7.14；无法枚举其它Swift进程，因此不能精确归因CPU并行负载。回归原始JSON的`sourceCommit=ae0b291e4d4c47844f82b2efe171a74fbec78d19`是运行时HEAD，运行时的两份回归驱动还含未提交的「首次失败入口记录」增量；该增量随后原样提交为`aad62b39c05e748ebfe19b04093377699cec9fab`，没有改变模型、接触模式或参数。若回归出现失败，驱动会保存入口状态、上一接受状态及失败返回状态；本次四条均无失败入口。`sourceCommit`单独不能代表完整回归驱动修订，需结合该提交判读。

与旧曲率版同一notes协议相比，峰值抓点反力从18.943386N变为7.673693N，最大单帧位移从135.806890mm变为80.085840mm；材料、质量、阻尼和预算未变，但接触标量能量定义及PSD近似同时改变，不能只把差异归因于边界权重。当前全程仍有接近零的f267最小gap和快速release，数学通过及末态去刚体恢复不等于产品触感已达标。本阶段停止于已授权的四条回归，没有运行270帧充放气周期、全七形状、产品Sources回归或出包。
