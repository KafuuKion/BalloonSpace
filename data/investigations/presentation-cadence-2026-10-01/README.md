# 实际呈现与物理发布节奏诊断候选

最新执行：root已将候选应用于App，版本配置2.1.0build2，完整Release回归通过；过程和边界见[integration-regression/README.md](integration-regression/README.md)。下方「未应用、未运行」描述的是候选生成时的状态，保留作为设计记录。实际原生呈现率、启用开销和用户交互尚未测量。

2026-10-01。仅data候选，未应用、未编译、未运行。文件为[presentation-cadence-candidate.diff](presentation-cadence-candidate.diff)，完整拟应用Swift文件在candidate/。不改变渲染参数、提交顺序、画面、物理、降频或电源调度。现有frameStatistics改名为「渲染回调」，消除其代表GPU呈现的误解。

## API与适用范围

Apple公开[addPresentedHandler文档](https://developer.apple.com/documentation/metal/mtldrawable/addpresentedhandler(_:))明确可以在drawable呈现后回调中读presentedTime并计算帧间隔。[presentedTime文档](https://developer.apple.com/documentation/metal/mtldrawable/presentedtime)将其定义为屏幕呈现的主机时间，0表示尚未呈现或帧被跳过。本机Apple SDK的MTLDrawable.h标注两者macOS10.15.4可用，覆盖项目macOS14目标；头文件原文在sdk-availability-evidence.txt。较旧网上SDK存在macOS unavailable标注，不能据其否定当前macOS14接口。

指标为「Metal drawable被系统报告已呈现的节奏」，不是GPU计算吞吐、独立光学测量或所有像素对用户实际可见的证明。透明清屏也可能呈现；后层可能被普通窗口遮住。API不能证明气球动画每次都更新，不能将其当用户看见运动的帧率。CPU commandBuffer completed及gpuEndTime均不替代presentedTime。候选保持原commands.present，没有增加atTime或minimumDuration。

## 分桶与生命周期

每张Surface持有独立PresentationCadenceMeter，标识displayID、layer(保留实际枚举rawValue，normal/front/behind，behind对应后表面)、generation。不同显示器或图层的rate不能相加，60Hz三表面可能各60，不能报告180fps。候选不发明跨surface「总GPU帧率」，表面换层的提交先后保持原顺序。不存在内容的表面保持现有跳过，不为了测量强制画。

在唯一commands.present前记录实际提交并注册handler，offscreen路径不注册。`render()`返回值drew表示是否绘制内容，不一定等于是否present，因此不在LayerManager以drew推断提交数。编码早退没有到present就不计提交，不把nextDrawable成功计成呈现。

teardown和rebuild先逐meter.invalidate，再orderOut/removeAll，递增generation。旧drawable仅捕获旧meter，不捕获Surface、window、renderer、layer或App；旧handler到达时因active=false忽略，不能注入新表面。新实例窗口从0累计，不跨释放间隔构造一个巨大帧间隔。现有物理停止/重建序列中configureWorld2Backend重置PhysicsPublicationMeter，计时epoch不跨存档恢复。该reset依赖当前App已将旧物理线程停止再重配的既有合同，不新增等待线程。

## 读数定义

读取固定宽度1s窗口。窗口刚创建时用实际可观察duration，必须同时输出observedSeconds；未满1s时rate为null，避免首个事件外推。counter从未见有效事件则rate为null，不以回调数伪造呈现率；曾有事件但最近1s无新事件则rate为0并输出lastEventAgeSeconds。intervalMean/Maximum只描述窗口中相邻实际presentedTime，不包含窗口前最后一帧到当前的空档，必须结合lastEventAgeSeconds解释停顿。若正时间重复造成0间隔，nonIncreasingTimeCallbacks明确提示异常；读取端不得从0间隔求瞬时fps。异步回调的到达顺序不能直接作帧顺序，采样端按actual presentedTime排序。

| 字段 | 含义 |
|---|---|
| surface.submitted | 此surface实际进入commands.present的CPU主机时刻节奏。不是CADisplayLink调用率。 |
| surface.presented | 正且有限的drawable.presentedTime节奏、最近间隔均值/最大值及最后有效呈现年龄。 |
| submittedTotal/callbacksTotal/validPresentedTotal | 本generation累计计数，异步在途使三者可暂时不同。不能用submitted减callbacks宣称掉帧数。 |
| zeroTimeCallbacks/invalidTimeCallbacks | 0、不合法时间的明确读数。0不参与fps/interval；未收到回调也不能自行计drop。 |
| nonIncreasingTimeCallbacks | 回调到达顺序非单调或同时间，保留事件并在读取时排序；出现相同正时间则间隔均值/最大值置null，不将乱序误当负间隔。 |
| physics.acceptedPublications | 只有World2返回.frame、archive成功并写latestSnapshot的实际发布时刻。零时间命令和暂停仍可能属于合法发布。 |
| physics.advancingPublications | 上述发布中Frame.advancedTime>0者。summedValue为窗口内真实已提交模拟秒数，除observedSeconds可得模拟秒/墙钟秒。不是外层循环次数，也不是Newton/子步频率。 |
| recoveredTerminationTotal | ends-only恢复快照真正发布的次数，独立于正常成功发布，不装成模拟推进。 |
| rejectedAttemptTotal | 实际World2 .fellBack尝试，不包含因wasStalled根本未尝试的轮次。 |
| generation/lastTick/lastWorldTime | 追溯重建边界及最后正常成功发布状态。不假设tick等于物理子步或持久化ID。 |

原frameStatistics物理中位来自外循环重复保留snapshot.stepDuration，可能重复计旧耗时。本候选不将其用作成功物理频率；新的成功发布计数只在明确成功分支产生。物理部分仅记录正常.frame的真实推进，拒帧内部已经成功提交的部分piece不会被此App发布指标完整覆盖。若未来需「每个实际Core子段提交频率」，应另观测World提交事件，不能把本指标改称该频率。

## 开销与线程边界

handler只有独立NSLock、有限性检查、标量计数和预分配2048槽ring写入，不dispatch到主线程、不输出日志、不创建每帧字符串。读取端在同一lock内复制有界槽值，释放lock后过滤/排序/格式化；避免持有原数组快照使后续Metal回调触发Swift写时复制分配。每个surface有2个time/value ring，共约64KiB，加物理2个ring约64KiB，按显示器实际surface数增长；诊断读取建议1Hz。ring覆盖不足时truncated=true，rate=null，不能把有限容量溢出算成低FPS。复制期间callback可能短暂等锁，需原生A/B证明开销足够小，没有当前成本实测。

LayerManager surfaces仅主线程读。currentFrameCadenceDiagnostics须由现有IPC主线程分发调用，返回纯Codable值给JSON编码。后续候选已接IPCCommands.metrics新字段「frameCadence」，保留已有frameStatistics。不要高频轮询getter。每次读返回有界事件汇总，不持有Metal drawable。

## 必须执行的纯数据门与原生门

纯数据counter测试不需要GPU：两个display×三个surface各60个时刻，逐桶rate60但不输出总180；首次/0/NaN/负数不生成有效率；乱序时间排序后间隔正确；相同正时间不除0；静止1s后rate0、年龄递增、interval为空；有界ring超过2048且窗口内覆盖不足rate=null；teardown后旧callback不改变新generation；失败编码未schedule不算提交；独立增量模拟时间与零时间正常发布、失败和ends-only计数互不混淆。候选init/reset/recordSubmission/recordPresented/recordAccepted/snapshot可传时间以消除墙钟依赖；init/reset已补可注入起点，尚未执行测试。

App级门要确保candidate成功但archive失败不会增加成功数；stalled保留旧snapshot不增加成功/推进；暂停.frame只增加成功；已成功的ends-only只增加恢复；released重建epoch变化且存档simTime延续不当新推进。生产源码构造路径本轮仅静态检查，候选需统一编译和这些门后才能用于测量。

原生验收由父执行者统一进行，不抓屏、不申请权限：运动单球、多球接触和实际窗口强压分别记录每surface提交/呈现间隔、presented年龄、物理成功发布/推进率与模拟秒/墙钟秒；同步记录当前power/factor和渲染回调率。保留静态跳帧、空surface和后层遮挡语义，不因其低率误报性能失败。至少比较诊断启用前后相同输入耗时，确认新计数不会显著增加延迟。尚未运行，不能给任何实际GPU呈现fps数字。

本轮后续已补默认关闭的环境变量开关、9方法纯数据XCTest及metrics接线，详见[后续审查](followup-counter-ipc-review.md)。本README前段接口以最新candidate与后续审查为准，所有Swift仍未编译运行。
