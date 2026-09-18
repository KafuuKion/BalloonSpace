# 节能热压力：判据从「档位」改成「用户输入的温度数值」

需求方 2026-09-18 的需求变更：节能设置里「设备发热时降低速率」的「从哪一档开始」改成
**让用户输入明确的温度数值**。方案背景见 `docs/power-saving-design.md` §4「新增待办二」，
那里原本的结论是「配不了温度」——本次把这条结论推翻，代价是引入一个**私有接口**。

机器锁屏，全程不开窗口、不截屏。设置界面（SwiftUI）只验证了编译与模型层逻辑（单测），
**排版与手感没有也不可能做到肉眼核对**，这一点对本轨新增的 `ValidatedDoubleField`
（温度阈值输入框）与 `CurrentTemperatureRow`（当前温度一行）同样成立。

## 文件

- `sensor-readings-2026-09-18.txt`：本机全部温度传感器的名字与读数，以及 die 筛选口径选中了哪些。
- `temp_probe.swift`：产出上面那份读数的只读探针，取数路径与 `HIDTemperatureSource` 逐行一致。
  它**不是产品代码**，放在这里只为让「实测数字怎么来的」可复现（`swiftc -O -o temp_probe
  temp_probe.swift && ./temp_probe`）。

## 一、为什么非得动私有接口

`ProcessInfo.thermalState` 只有 `nominal`／`fair`／`serious`／`critical` 四档，**没有温度数值**。
公开 API 里没有第二个给得出摄氏度的地方（`IOPSCopyPowerSourcesInfo` 只有电源，
`NSProcessInfo` 只有上面那四档）。需求方明确要数值，就只剩私有接口。

选 **IOKit HID** 而不是 SMC：SMC（`AppleSMC` 的 `kSMCReadKey`）在 Apple Silicon 上多数温度键
要 root 才读得到；IOKit HID 这条路不需要 root，也是同类工具在 Apple Silicon 上的通行做法。

取数路径（`Sources/BalloonSpace/TemperatureSource.swift`）：

1. `IOHIDEventSystemClientCreate` 建客户端；
2. `IOHIDEventSystemClientSetMatching` 按 `PrimaryUsagePage = 0xff00`、`PrimaryUsage = 5`
   匹配温度传感器服务；
3. `IOHIDEventSystemClientCopyServices` 枚举服务，`IOHIDServiceClientCopyProperty("Product")`
   取名字；
4. `IOHIDServiceClientCopyEvent(kIOHIDEventTypeTemperature)` 加
   `IOHIDEventGetFloatValue(IOHIDEventFieldBase(kIOHIDEventTypeTemperature))` 取摄氏度。

## 二、私有接口的风险，与「读不到就降级」这条唯一承诺

风险是实打实的，逐条列在 `TemperatureSource.swift` 顶注里，这里摘要：

1. **符号随时可能消失或改签名**。这些函数不在任何公开头文件里。所以全部用 `dlopen` 加 `dlsym`
   **动态**取，不做链接期依赖——符号没了只是 `dlsym` 返回 nil，而**不会变成启动时的动态链接失败**
   （那会让整个应用起不来，是这条风险里唯一真正致命的后果）。
2. **沙箱、App Store 审核、未来的 TCC 收紧**都可能让 `IOHIDEventSystemClientCreate` 返回 nil，
   或让 `CopyServices` 返回空。这同样只表现为「读不到」。
3. **不同机型的传感器命名不一样**，本机有的名字别的机器上未必有。名字表覆盖了两代命名
   （`PMU tdie*`／`PMU2 tdie*`，以及较早的 `SOC MTR Temp Sensor*`／`eACC`／`pACC`／
   `PMGR SOC Die Temp Sensor*`），但**不保证覆盖全部机型**。
4. 读数本身可能是脏的：本机 `PMU tdev1` 常年报 -22 °C，也可能出现 NaN。落在 1 到 150 °C 之外的
   读数一律丢掉——宁可少一个读数，也不能让脏值触发降速。

**回退**：`HIDTemperatureSource.currentTemperatureCelsius()` 对外只承诺一条——**读不到返回 nil，
绝不崩、绝不抛、绝不卡住**。`ThermalPressureMonitor.observe` 拿到 nil 时改用
`ProcessInfo.thermalState` 档位判据（`PowerPolicy.thermalStartLevel`，默认 `.serious`），
也就是 2026-09-18 变更**之前**那套行为。设置界面里「从哪一档开始」这个选择器因此没有删掉，
只是改名成「读不到温度时的起始档」。**私有接口哪天失效，功能降级而不是失灵。**

用户怎么知道自己这台机器读不读得到：设置里节能一节新增的「当前温度」一行会直接显示读数，
读不到则显示「本机无法读取温度，按系统档位判断」。这一行**刻意不跟着「设备发热时降低速率」
开关走**——开关关着的时候用户也需要这条信息才判断得了「打开它对我有没有用」。

`powerSavingThermalStartLevel` 这个字段**不改名**，旧配置文件里存的值继续有效，
`schemaVersion` 因此不升。

## 三、本机实测（2026-09-18，锁屏，这台机器上跑构建与测试的同时读的）

完整读数见 `sensor-readings-2026-09-18.txt`。要点：

- 匹配到 **47** 个温度传感器服务，其中 **46** 个给得出读数。
- die 口径选中 **24** 个（`PMU tdie1..14` 与 `PMU2 tdie1..10`），最高一个是 **`PMU tdie8`**。
- 本轨三次读数：**68.99 °C**（前一位 agent，空闲态）、**72.51 °C** 与 **72.83 °C**（本次，
  刚跑完 `swift build --build-tests`）。同一台机器负载不同差 4 °C 左右，**这正是释放迟滞存在的理由**。
- 按口径排除的：`gas gauge battery`（6 个，31 到 32.6 °C）、`NAND CH0 temp`（53 °C）、
  `PMU tcal`／`PMU2 tcal`（校准值）、`PMU tdev*`／`PMU2 tdev*`（外围，其中 `tdev1` 报 -22 °C）。

**为什么口径是「只取 CPU／SoC 的 die，取最大值」**：降不降速率要看算力单元烫不烫。
电池 32.6 °C 与 die 72.8 °C 混在一起取最大值没有意义（最大值永远来自 die，但别的机器上
未必如此），取平均值更会把真正的热点抹平——本机 24 个 die 传感器从 53 °C 到 72.8 °C，
平均值 60 出头，比最热的那个低 12 °C，拿平均值当判据等于把阈值悄悄抬高一截。

## 四、策略与默认值

| 参数 | 默认值 | 依据 |
|---|---|---|
| 「设备发热时降低速率」 | **关** | 沿用决策 188／192／200 的定案，本次变更不动 |
| 温度阈值 | **85 °C** | 常见桌面／笔记本 SoC 的降频区间大致落在 90 到 100 °C，超过就由系统自己压频率。85 留出 5 到 15 °C 余量，让应用**先于**系统降频把自己的负载降下来——等系统降频了再降，画面已经先卡过一轮了。机型差异很大，所以做成可改（界面 40 到 110），不写死 |
| 界面范围与 `clamped()` | **40 到 110** | 低于 40 在室温下就长期成立，等于把降速变成常开；高于 110 已越过常见硬件保护温度，设了也不会先于系统降频生效。`clamped()` 也夹一遍：`AppSettings` 可以从磁盘上的 JSON 来（用户手改、旧版本写的、文件损坏），界面的 `range:` 拦不住这条路 |
| 持续多久才生效 | **30 秒** | 沿用原定案，避免一次短暂的编译把它触发 |
| 读不到温度时的起始档 | **`.serious`** | 与 2026-09-18 变更之前一致 |
| 采样间隔 | **5 秒** | 复用既有的 `AppDelegate.thermalPollIntervalSeconds`。一次采样要跨进程把几十个传感器事件各拷一遍，而这是个**省电**功能；机身温度也不是几秒内跳几十度的量，配合 30 秒的持续时间阈值，5 秒的分辨率足够（阈值判定最多晚 5 秒生效） |
| 释放迟滞 | **2 °C**（写死） | 见下 |

### 释放迟滞：本轨**新增**的一条，不在需求原文里

判据从四档的 `thermalState` 换成连续的温度数值之后，多出一个原来不存在的问题：
`thermalState` 是系统已经吸收过抖动的量，跨档是稀有事件；而机身温度在负载下本来就在**几度**
的范围里上下跳（本机同一天三次读数 68.99／72.51／72.83 就是证据），采样又是 5 秒一次。
没有迟滞的话，温度贴着阈值来回过线会让 `reduced` 与 `full` **每 5 秒切一次**——帧率来回跳比
一直降速更难看，而且每次切档都要重设 `CADisplayLink` 速率与物理步长，本身还有成本。

做法：已经在降速时，要掉到 `阈值 - 2 °C` 以下才恢复。**只做在释放侧，不做在进入侧**——
进入侧也放宽的话，温度贴着阈值时会提前触发降速；贴着阈值却攒不满持续时间阈值因而干脆不触发，
是更保守、也更符合「用户填的就是这个数」的结果。2 °C 没做成可配项：多一个用户看不懂也调不动的
数字，不如写死并在 `ThermalPressureMonitor.releaseHysteresisCelsius` 处讲清楚。

**这一条需求方没要求过，请确认是否接受。** 不要的话删掉 `releaseHysteresisCelsius` 与
`isSustaining` 两处、`observe` 里恢复成直接用 `policy.thermalThresholdCelsius` 比较即可，
对应的三条单测（`testStaysReducedWhileInsideTheHysteresisBand`、
`testHysteresisDoesNotLowerTheEntryThreshold`、`testHysteresisMarginIsTwoDegrees`）一并删。

## 五、改了哪些文件

- `Sources/BalloonSpace/TemperatureSource.swift`（**新**）：`TemperatureSource` 协议、
  `HIDTemperatureSource`（私有接口实现，dlopen／dlsym 取不到返 nil）、`FixedTemperatureSource`（测试用）。
- `Sources/BalloonSpace/PowerGovernor.swift`：`PowerPolicy.thermalThresholdCelsius`（默认 85）；
  `ThermalPressureMonitor` 改成温度优先、读不到回退档位，加释放迟滞。
  `ThermalPressureMonitor` **不再是 `Equatable`**（持有协议存在值，合成不了 `==`；全仓没有人比较过它）。
- `Sources/BalloonSpace/AppDelegate.swift`：把 `HIDTemperatureSource.shared` 注入 `thermalMonitor`；
  `checkThermalPressure` 的那条 5 秒定时器从「兜底复查」变成主要推动力（温度天天在变，
  `thermalStateDidChangeNotification` 这类边沿事件不再够用）。
- `Sources/BalloonSpace/AppSettings.swift`：`powerSavingThermalThresholdCelsius` 字段、容缺、夹 40 到 110。
- `Sources/BalloonSpace/SettingsStore.swift`：`powerPolicy` 多带一个 `thermalThresholdCelsius`。
- `Sources/BalloonSpace/SettingsView.swift`：温度阈值输入框（一位小数）、`CurrentTemperatureRow`、
  「读不到温度时的起始档」选择器、「恢复默认值」登记新字段。
- `Sources/BalloonSpace/Localization.swift`：五条新文案的英日两语。
- `Tests/BalloonSpaceTests/ThermalPressureMonitorTests.swift`：改写，全部注入 `FixedTemperatureSource`。
- `Tests/BalloonSpaceTests/SettingsTests.swift`：往返、容缺、夹范围、`powerPolicy` 换算、落盘重读。

## 六、测试

`swift test --filter "ThermalPressureMonitorTests|DieSensorNameFilterTests|PowerGovernorTests|SettingsTests"`，
0 失败：

| 套件 | 执行数 | 失败数 |
|---|---|---|
| `ThermalPressureMonitorTests` | 22 | 0 |
| `DieSensorNameFilterTests`（新，同文件） | 3 | 0 |
| `PowerGovernorTests` | 32 | 0 |
| `SettingsTests` | 43 | 0 |
| 合计 | 100 | 0 |

`ThermalPressureMonitorTests` **全部用注入的 `FixedTemperatureSource` 与构造的单调时钟**，
不读这台机器的真实传感器——真实温度不可复现，CI 或没有温度传感器的机器上根本读不到，
拿它当判据的测试必然是薛定谔的。`DieSensorNameFilterTests` 测的是
`HIDTemperatureSource.isDieSensor`，那是纯函数、不碰硬件。

## 七、没做完、明说的

- **`HIDTemperatureSource` 的真实读取路径没有单测**，只有上面那次手工探针实测。这条路要真机、
  要私有接口、结果取决于跑测试的机器，做不成可复现的单测。
- **设置界面没有目检**（锁屏拿不到窗口服务器）：温度阈值输入框的排版、「当前温度」那一行的
  文案换行、日文与英文下的宽度，全部只验证了编译。
- **没有在真的很烫的机器上端到端验过**「烫到 85 °C 以上持续 30 秒 → 真的降到 `reduced`」。
  判据侧、换算侧、接线侧分别验过，串起来的那一跳只有代码审查。
- **只在这一台机器上试过私有接口**。别的机型（尤其 Intel Mac 与更早的 Apple Silicon）
  传感器命名可能不在名字表里，表现是「读不到」并回退到档位口径——不会坏，但功能等于没有。
- 释放迟滞 2 °C 这个数字是按本机温度抖动幅度（同日三次读数差约 4 °C）估的，没有扫描验证。
- `CurrentTemperatureRow` 的 5 秒定时器在设置窗口开着时一直跑。窗口关掉之后 SwiftUI 会连同
  视图一起释放订阅，但这一点**没有实测**（同样因为开不了窗口）。
