# 打包App释放与唤醒验收草案

状态：只读源码方案，未执行IPC、启动App或修改设置。适用已打包2.1默认cap4且正常published的App。使用现有control.sock协议及balloonctl --json，不需要锁屏、睡眠或其他App权限。

## 触发口径纠正

quietMotionPersistenceSeconds夹在0.1到3600秒，持续allQuiet只请求idle。PowerGovernor没有「静止一段时间后自动升级released」的阈值，因此缩短静止阈值无法覆盖teardownWorldForRelease。现有可靠路径是手动节能设置energySavingModeManualEnabled=true，配合energySavingBehavior="release"，无持续时间门。allQuiet不必成立；无活动拖拽、充气及外部交互是保存内容易于核对的验收前置，不能把它冒充触发条件。

IPC resume仅入队WorldCommand.resume并请求唤醒，不撤energySavingModeManualEnabled，也不撤菜单manualReleaseRequested。因此必须先通过settings.set撤销手动节能原因，再发resume；设置变更自身就可能完成恢复，resume只保证新世界未暂停。源码依据：PowerGovernor.Reason.level、AppDelegate.reevaluatePower、teardownWorldForRelease/reconfigureWorldAfterRelease、IPCCommands pause/resume/settings.set。

## 前置与备份

读取ping、metrics、list、settings.get全量、retreat(write=false)，原始应答按顺序留在本目录后续runtime子目录。要求authority="published"、failure=null、cap=4、list.count>0且paused=false。settings中的energySavingModeManualEnabled、energySavingModeOnBatteryEnabled、energySavingModeLowPowerEnabled均必须false；否则本草案拒绝执行，不擅自解除现有节能偏好。powerLevel必须full或idle，且不是菜单manualRelease引起的released。验收期间不要操作菜单释放、窗口、气球或另一IPC客户端。

精确备份全部settings.get应答，并另外保存本次3个目标字段原JSON类型和值：resetCountOnLaunch、energySavingBehavior、energySavingModeManualEnabled。备份~/Library/Application Support/BalloonSpace/world.json的原始字节及SHA256；如不存在记录absent，不制造空存档。全量设置备份供审计，不可整份写回覆盖期间无关设置。所有输出只能写项目data目录，不记录令牌。

## 精确请求及顺序

每条请求使用{"command":"settings.set","args":{"key":KEY,"value":VALUE}}。IPC返回set仅说明异步主线程更新已排队，不说明设置已经生效。每次必须单独轮询settings.get(key=KEY)，返回该键精确等于目标值后才发下一条，最长10秒、每0.25秒一次。不能批量并发settings.set：每次处理读整个旧设置，异步写回可能覆盖另一条尚未生效的修改。

1. 设置resetCountOnLaunch=false并读回，保证本轮释放构造的新Candidate与再次出生都使用保存的内容，而不是启动默认数量。
2. 设置energySavingBehavior="release"并读回。manualEnabled尚为false，不应在此步释放。
3. 捕获list和retreat(write=false)作为释放前最后观察。设置energySavingModeManualEnabled=true并读回；开始最长20秒的释放观察。
4. 每0.25秒读取ping、metrics、list；要求powerLevel="released"、cap=4、list.count=0、authority="not-published"、failure=null。连续两次满足才确认稳定释放。源码先powerRuntime同步停止、更新powerLevel，再执行teardown，故一次看见released可能仍处于teardown中，不能只用该一条状态证明完成。
5. 在释放状态等待world.json存在且可完整解析，最多10秒，每0.25秒。保存释放存档字节、SHA256及解析内容，核实balloons数量和有序shape/color/gas/层级等内容、connections。持久化写入是独立串行队列异步任务，不能假定released应答时磁盘已经更新。若原文件存在，应看到savedAt或字节更新；没有更新不能宣称这次已落盘。
6. 设置energySavingModeManualEnabled=false并读回，然后发{"command":"resume","args":{}}。该设置变化可能已先恢复世界，此事实应记录而不隐瞒。
7. 最长30秒、每0.25秒观察ping/metrics/list/retreat(write=false)，要求authority="published"、failure=null、cap=4、powerLevel为full或idle、数量与释放存档一致、paused=false。再在最长10秒内取得至少两条simTime严格增加且tick增加的retreat应答，确认恢复后确实推进。运动较慢不提高精度阈值或修改overload参数。

任何阶段超时、failure非null或IPC错误均停止下一阶段，记录真实失败并进入设置回滚，不忙等，不将stalled当成功。不以增加自动恢复调用掩盖一次失败。

## ID、时间及存档比较边界

SavedBalloon不持久化BalloonID；WorldPersistence.restoredWorld2Scene将id设为ordinal+1。若释放前有删除造成的ID空洞，释放后ID会重编。因此检查释放后ID为1...N且数量、有序内容及连接关系保持；只有释放前已是1...N时才可报告ID数值保持。不能把旧ID丢失标记为新并行cap缺陷，亦不能假称所有旧ID保持。

新scene的世界时间从0开始，存档不含原物理tick/time。验收只要求恢复后simTime持续增加，不能要求大于释放前simTime。档案保存的是产品内容，恢复会重建物理网格、速度及当前窗口几何，不要求逐顶点原姿态或速度恒等。列出的fill在持续物理过程中可能变化，存档字段真值以稳定released时捕获的文件为准；如需严格比较完整气体组成、decor、connection、size及neck字段，读取该JSON，list不是完整存档。

## 回滚与异常清理

正常与失败都先将energySavingModeManualEnabled=false并读回，避免恢复energySavingBehavior时又触发其他行为；随后恢复原energySavingBehavior、原resetCountOnLaunch，每个键单独读回。原manualEnabled前置为false，最后再次读回false。对比这3个键与原备份逐JSON值一致；全量settings.get差异必须审计，不能静默覆盖其他字段。resume改变暂停状态，前置要求原paused=false，所以清理后仍应false。设置回滚最长每键10秒，失败写明未恢复字段及可复制原值请求。

world.json备份保护的是原始落盘输入，不宜在App运行时直接写回：60秒定时保存及退出保存可能覆盖，且当前内存已经经历释放重建。仅通过现有IPC不能原子恢复任意原始物理状态。正常验收保留恢复后的同一内容存档，不把新的savedAt视作破坏。若要求字节级恢复原world.json，必须另行安排停止App、等待退出保存完成，再原子恢复备份，并按原重启合同验证；本草案不执行这一步，也不承诺物理状态完全可回滚。原存档absent时不能用删除工具清理新文件，应依项目约定移到备份目录且同样只在App停止后做。

## 执行草案结构

可由一个Python控制脚本以try/finally实现上述阶段，使用socket.AF_UNIX、一行JSON请求并核对ok/result；每个请求记录单调时间、完整请求及完整应答，连接设置5秒超时。finally只按备份逐键回写并轮询验证，收集所有清理错误后输出。控制脚本应设整体180秒上限并用阶段deadline，禁止启动App、改变物理精度/overload参数、发送add/remove。执行前仍需主agent授权和核对已打包版本，当前文件是方案而非执行结果。

## 独立控制脚本已准备

released_wake_acceptance.py已实现，仍未执行。必需参数为--app-path、--revision、--expected-cap和--output；可显式指定--socket、--world。output必须是项目data下不存在的新目录。脚本核对包内BuildInfo.txt与IPC ping.build同时等于指定revision，并留包内版本信息；同revision的另一个进程无法只靠现有IPC区分，root启动wrapper还须负责实际运行进程路径核验及finally quit，脚本本身不启动或退出App。

脚本原始请求/应答逐条增量写requests.ndjson，异常也记录；总结写summary.json。world-before.bin保存原字节，world-released.json与world-after-wake.json保存本次两个档案。每条Unix socket操作的connect/send/read共用5秒总期限；settings.set加读回共用10秒，所有工作共享145秒截止线，并从180秒总限中预留35秒清理。恢复3键及全设置差异审计都计入总限，未恢复字段及原值写cleanup_errors，失败不冒充通过。

retreat时write=false；时间只从真实report中的「世界：tick=...　simTime=... s　暂停=...」解析，不假设不存在的顶层simTime字段。稳定released后验证两个观察、count0、not-published、failure空及cap；唤醒后核对ordinal IDs、数量与有序shape。现有IPC无完整archive getter/save命令，连接内容验证等待60秒周期保存，阶段上限65秒；要求savedAt大于释放档案，随后完整比较connections内容(不依赖连接数组排序)。非空连接是否实际覆盖单列nonempty_connection_coverage，空连接不能称为非空连接重建已验证。原存档与释放档案SHA及savedAt必须证明更新，未能证明时失败。

静态验证仅用ast.parse读取脚本和git diff --check，均通过，未执行脚本main、连接IPC、运行App、改真实设置或编译生产。源码及草案冻结，交主agent审核后统一执行。
