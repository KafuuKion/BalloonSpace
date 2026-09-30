# 2.0.0 build4原生运行态与栈采样

## 构建与输入

本轮应用包为2.0.0 build4，BuildInfo revision`de011ac`。Release构建4路、93.49秒；包校验16项全部通过，原始构建与核验文件分别为`../build4-build.log`和`../build4-verification.json`。只读IPC记录在`records.ndjson`，采集元数据为`metadata.json`；UTC 14:38:02.303至14:38:14.599共48条，名义间隔0.25秒，覆盖首末采样约12.04秒。用户反馈原件为`user-feedback.json`。3秒系统sample原件为`../build4-native-sample.txt`，命令记录为`../build4-native-sample-command.log`。

汇总由`../build4-native-review.py`从这些原始文件生成`../build4-native-review.json`，可用`python3 data/investigations/startup-2026-09-30/build4-native-review.py`重放。脚本保留样本指标、PID、时间和top-of-stack原始符号，只对检索名去除一层前导`static`/`specialized`标记；不合并重复符号，也不从包含式调用树计数推导函数百分比。

## 实际读取到的运行态

48条ping和metrics均exit0，全部对应revision`de011ac`；World2 authority为`published` 48/48，failure为空48/48，气球数4只且ID`[1,2,3,4]`全程稳定。physicsStepMilliseconds中位37.443ms，范围31.647至61.050ms；它是物理步耗时，不是FPS。slowDownFactor全程1。frameStatistics报告渲染回调55至60fps、中位58fps，但采样明确未验证气球运动FPS或GPU实际呈现FPS，不能据此宣称运动达到60fps。

用户对build4的反馈是窗口挤压几何符合预期、不再出现单点变形；性能有一定改善但仍卡顿，剩余较大延迟，性能未验收。该记录属于用户反馈，非定量性能测量。此次48条只读数据未包含用户输入/碰撞事件标记，不能证明已重现多球碰撞或其延迟，也不能用failure为空推断卡顿已解决。

## 原生栈样本边界

`sample`报告目标PID97387，采集约3秒、1ms间隔，Physics线程报告样本2177；工具明确给出的top-of-stack表有70行。样本表中原始符号`static Kernel.solveSparsePositiveDefinite(...)`计数125，去前缀后的检索名保留为`Kernel.solveSparsePositiveDefinite(...)`。另有`Kernel.makeGlobalEnergySystem(...)`72、`World.solveIsland(...)`37等原始top-of-stack计数。完整表在JSON中。调用树包含内联及父层累计，不能将计数解释成CPU占比、耗时占比或独占函数成本；本摘要不作这样的推断。

## 发布状态

build4的Release包校验和用户对窗口受力几何的验收已有证据。用户仍报告较大交互延迟，性能明确未验收，当前不能称2.0已可发布。后续原生性能结论须基于明确的用户动作和可量化观察；此轮只读状态和3秒栈表不能替代该验证。

## 测试App进程状态

完成build4原生采样后曾尝试通过`balloonctl quit`关闭测试App，但IPC返回exit2、无法连接控制套接字。随后精确进程名检查`pgrep -x BalloonSpace`返回exit1且无PID；因此只记录为「检查时已无测试App进程」，不归因于quit命令成功。完整命令、时间及检查结果在`../build4-native-shutdown.json`。该记录只表明检查时App进程不在运行。
