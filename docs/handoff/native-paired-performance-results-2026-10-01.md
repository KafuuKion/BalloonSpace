# 原生启动性能配对测量结果

日期：2026-10-01。以下是当日2.1.0build2的历史短启动诊断读数；本次文档审阅没有重新运行测量或更新结果。

两轮2.1.0build2原生ABBA短启动测量都使用四只气球：bunny、donut、heart、bunny；World2为published，cap=4，slowDownFactor=1，没有world failure。启用诊断时，每个enabled arm的normal层presented drawable速率均值约29至31次/秒，World2成功发布均值约27.5至29.7次/秒，模拟时钟约0.46至0.52模拟秒/墙钟秒。这是稳定出现的约30次/秒量级，不是零星低于60，因此呈现性能验收仍阻塞，需后续profile定位。现有数据没有独立因果证据，不推断根因。

指标边界：presented drawable次数不是运动或光学FPS；World2发布次数不是显示帧率；禁用诊断arm没有呈现计数，不能估算其FPS。snapshot step取样可能重复旧published快照，metrics与retreat顺序读取，也不能当实际累计执行时间。每arm约11秒，不能代表长期稳态或真实鼠标拖动体验。

两轮都逐字节恢复同一world/settings输入，最终均恢复原始hash。第一轮执行时runner文件正在由v1改为v2，但已启动完整exe的hash记录为`f5873adc8a817def262009d99fa46ea31a1a35ac5fb64ad61c292c1b23a69f66`，按实际exe识别为v1执行结果。第二轮使用冻结v2 runner `103b8ae1f3ddc7fbbb9cd80f033c63b7a0b4a14f1c1e959f5bc7c455230f423c`，并额外对四个arm统一请求`VECLIB_MAXIMUM_THREADS=1`。轮间同时变了runner与环境请求，不能因果归因VECLIB。

第一轮ABBA第3个arm的第11个测量时隙为idle，其余arm该时隙为full，功耗状态未匹配。第二轮四个arm第11个时隙都为idle、其他时隙为full，时隙功耗匹配。分析器ABBA差值只用于描述短期观测，不作为诊断开销或性能改善的证明。详细逐arm数值、样本时隙、hash和恢复记录见[native-results-review.md](../../data/investigations/presentation-cadence-2026-10-01/native-results-review.md)；原始数据在两个`native-paired*run-522c725`目录。
