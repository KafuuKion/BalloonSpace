import XCTest
import Foundation
@testable import BalloonSpace

/// `ThermalPressureMonitor`/`PowerPolicy`的单测（§4「热压力」，默认关，新增待办二，决策184排期批二；
/// 需求方2026-09-18变更：判据从`ProcessInfo.thermalState`档位改成用户输入的温度数值）。
///
/// 全部用注入的`FixedTemperatureSource`与构造出来的单调时钟，**不读这台机器的真实传感器**——
/// 真实温度不可复现，CI／没有温度传感器的机器上根本读不到，拿它当判据的测试必然是薛定谔的。
/// 同理也不读`ProcessInfo.processInfo.thermalState`，档位一律是构造的假值。
final class ThermalPressureMonitorTests: XCTestCase {

    /// 打开热压力、阈值`celsius`、持续`seconds`秒。回退档固定`serious`（默认值）。
    private func enabledPolicy(threshold celsius: Double = 85, persistence seconds: Double = 30) -> PowerPolicy {
        var policy = PowerPolicy()
        policy.thermalMitigationEnabled = true
        policy.thermalThresholdCelsius = celsius
        policy.thermalPersistenceSeconds = seconds
        return policy
    }

    // MARK: - 默认值（需求方定案）

    /// 默认关、阈值85 °C、回退档serious、持续30秒。
    /// 85的依据见`PowerPolicy.thermalThresholdCelsius`：常见SoC的降频区间在90到100 °C附近，
    /// 留5到15 °C余量让应用**先于**系统降频把自己的负载降下来。
    func testDefaultPolicyMatchesOrchestratorDecision() {
        let policy = PowerPolicy()
        XCTAssertFalse(policy.thermalMitigationEnabled)
        XCTAssertEqual(policy.thermalThresholdCelsius, 85, accuracy: 1e-9)
        XCTAssertEqual(policy.thermalStartLevel, .serious)
        XCTAssertEqual(policy.thermalPersistenceSeconds, 30)
        XCTAssertEqual(policy.thermalReleaseHysteresisCelsius, 2, accuracy: 1e-9)
    }

    // MARK: - 默认关：策略关闭时恒为false，而且**不去碰传感器**

    func testDisabledByDefaultNeverSustains() {
        var monitor = ThermalPressureMonitor() // 默认PowerPolicy()：thermalMitigationEnabled = false
        XCTAssertFalse(monitor.policy.thermalMitigationEnabled, "编排者定案：热压力默认关")
        XCTAssertFalse(monitor.observe(state: .critical, now: 0))
        XCTAssertFalse(monitor.observe(state: .critical, now: 1000))
        XCTAssertFalse(monitor.observe(state: .critical, now: 2000))
    }

    /// 策略关着时一次传感器都不该读：读温度走的是IOKit HID **私有接口**（见`TemperatureSource.swift`
    /// 顶注），每次要跨进程把几十个传感器事件各拷一遍，为一个不生效的判据付这个成本说不过去。
    func testDisabledPolicyDoesNotTouchTheSensor() {
        let source = FixedTemperatureSource(celsius: 99)
        var monitor = ThermalPressureMonitor(policy: PowerPolicy(), temperatureSource: source)
        _ = monitor.observe(state: .critical, now: 0)
        _ = monitor.observe(state: .critical, now: 100)
        XCTAssertEqual(source.readCount, 0, "策略关着时不该去读私有接口")
        XCTAssertNil(monitor.lastTemperatureCelsius)
    }

    // MARK: - 温度口径（2026-09-18变更后的主判据）

    /// 阈值以下：不管攒多久都不成立。
    func testBelowThresholdNeverSustains() {
        let source = FixedTemperatureSource(celsius: 70)
        var monitor = ThermalPressureMonitor(policy: enabledPolicy(threshold: 85), temperatureSource: source)
        XCTAssertFalse(monitor.observe(state: .nominal, now: 0))
        XCTAssertFalse(monitor.observe(state: .nominal, now: 100))
        XCTAssertFalse(monitor.observe(state: .nominal, now: 1000))
        XCTAssertEqual(monitor.lastTemperatureCelsius, 70, "走的是温度口径，读数要记下来")
    }

    /// 阈值以上但还没持续够久：不成立。持续时间阈值的存在理由是"别让一次短暂的编译把它触发"。
    func testAboveThresholdButNotYetPersistedIsNotSustained() {
        let source = FixedTemperatureSource(celsius: 90)
        var monitor = ThermalPressureMonitor(policy: enabledPolicy(threshold: 85, persistence: 30),
                                             temperatureSource: source)
        XCTAssertFalse(monitor.observe(state: .nominal, now: 0))
        XCTAssertFalse(monitor.observe(state: .nominal, now: 10))
        XCTAssertFalse(monitor.observe(state: .nominal, now: 29.9))
    }

    /// 阈值以上持续满N秒：降到`reduced`（`observe`返回true，由`AppDelegate`写进
    /// `powerState.thermalSustained`，再由`PowerGovernor.evaluate`折算成`reduced`）。
    func testAboveThresholdSustainedPastPersistenceBecomesTrue() {
        let source = FixedTemperatureSource(celsius: 90)
        var monitor = ThermalPressureMonitor(policy: enabledPolicy(threshold: 85, persistence: 30),
                                             temperatureSource: source)
        XCTAssertFalse(monitor.observe(state: .nominal, now: 0))
        XCTAssertTrue(monitor.observe(state: .nominal, now: 30))
        source.celsius = 95
        XCTAssertTrue(monitor.observe(state: .nominal, now: 40), "更烫了当然继续成立")
        XCTAssertEqual(monitor.lastTemperatureCelsius, 95)
    }

    /// 边界：**等于**阈值算烫（用`>=`，不是`>`）。用户填85就是"到85度开始"，
    /// 卡在85.0不动却永远不触发会是个说不清的行为。
    func testExactlyAtThresholdCountsAsElevated() {
        let source = FixedTemperatureSource(celsius: 85)
        var monitor = ThermalPressureMonitor(policy: enabledPolicy(threshold: 85, persistence: 10),
                                             temperatureSource: source)
        XCTAssertFalse(monitor.observe(state: .nominal, now: 0))
        XCTAssertTrue(monitor.observe(state: .nominal, now: 10))
    }

    /// 回落恢复：凉下来（掉到迟滞带以下）就不再要求降速。
    func testCoolingDownReleasesTheReduction() {
        let source = FixedTemperatureSource(celsius: 90)
        var monitor = ThermalPressureMonitor(policy: enabledPolicy(threshold: 85, persistence: 30),
                                             temperatureSource: source)
        XCTAssertFalse(monitor.observe(state: .nominal, now: 0))
        XCTAssertTrue(monitor.observe(state: .nominal, now: 30))
        // 掉到阈值减迟滞（85 - 2 = 83）以下：恢复。
        source.celsius = 80
        XCTAssertFalse(monitor.observe(state: .nominal, now: 35))
        // 恢复之后要重新攒满30秒才会再次降速，而不是沿用之前攒的时间。
        source.celsius = 90
        XCTAssertFalse(monitor.observe(state: .nominal, now: 40))
        XCTAssertFalse(monitor.observe(state: .nominal, now: 60))
        XCTAssertTrue(monitor.observe(state: .nominal, now: 70))
    }

    /// 还没攒满就凉下来：计时清零，不能把几段不连续的高温"累计"成一次持续。
    func testDroppingBelowThresholdResetsTheTimer() {
        let source = FixedTemperatureSource(celsius: 90)
        var monitor = ThermalPressureMonitor(policy: enabledPolicy(threshold: 85, persistence: 30),
                                             temperatureSource: source)
        XCTAssertFalse(monitor.observe(state: .nominal, now: 0))
        XCTAssertFalse(monitor.observe(state: .nominal, now: 20))
        source.celsius = 60
        XCTAssertFalse(monitor.observe(state: .nominal, now: 25))
        source.celsius = 90
        XCTAssertFalse(monitor.observe(state: .nominal, now: 50), "必须从now=50重新起算")
        XCTAssertFalse(monitor.observe(state: .nominal, now: 55))
        XCTAssertTrue(monitor.observe(state: .nominal, now: 80))
    }

    // MARK: - 释放迟滞（`thermalReleaseHysteresisCelsius`）

    /// 已经降速之后，温度掉到阈值以下但还在迟滞带里（85到83之间）：**继续**降速。
    /// 没有这条的话，温度贴着阈值上下跳会让`reduced`与`full`每5秒切一次（采样间隔），
    /// 帧率来回跳比一直降速更难看。
    func testStaysReducedWhileInsideTheHysteresisBand() {
        let source = FixedTemperatureSource(celsius: 90)
        var monitor = ThermalPressureMonitor(policy: enabledPolicy(threshold: 85, persistence: 10),
                                             temperatureSource: source)
        XCTAssertFalse(monitor.observe(state: .nominal, now: 0))
        XCTAssertTrue(monitor.observe(state: .nominal, now: 10))
        source.celsius = 84   // 阈值以下，但在 85 - 2 = 83 以上
        XCTAssertTrue(monitor.observe(state: .nominal, now: 15), "迟滞带里不该松手")
        source.celsius = 83   // 正好等于放宽后的门限，仍然算烫
        XCTAssertTrue(monitor.observe(state: .nominal, now: 20))
        source.celsius = 82.9 // 越过迟滞带：恢复
        XCTAssertFalse(monitor.observe(state: .nominal, now: 25))
    }

    /// 迟滞**只做在释放侧**：还没降速时，迟滞带里的温度不该提前触发。
    /// 84 °C 在阈值85之下，无论攒多久都不成立。
    func testHysteresisDoesNotLowerTheEntryThreshold() {
        let source = FixedTemperatureSource(celsius: 84)
        var monitor = ThermalPressureMonitor(policy: enabledPolicy(threshold: 85, persistence: 10),
                                             temperatureSource: source)
        XCTAssertFalse(monitor.observe(state: .nominal, now: 0))
        XCTAssertFalse(monitor.observe(state: .nominal, now: 100))
        XCTAssertFalse(monitor.observe(state: .nominal, now: 1000), "84在阈值85之下，不该因为迟滞而触发")
    }

    /// 失败表示策略里的0°C仍未进入产品判定；修复动作是让释放门限读取`PowerPolicy`。
    func testZeroHysteresisReleasesImmediatelyBelowThreshold() {
        let source = FixedTemperatureSource(celsius: 90)
        var policy = enabledPolicy(threshold: 85, persistence: 0)
        policy.thermalReleaseHysteresisCelsius = 0
        var monitor = ThermalPressureMonitor(policy: policy, temperatureSource: source)
        XCTAssertTrue(monitor.observe(state: .nominal, now: 0))
        source.celsius = 84.9
        XCTAssertFalse(monitor.observe(state: .nominal, now: 5))
    }

    /// 失败表示策略里的10°C仍未进入产品判定；修复动作与0°C用例相同。
    func testTenDegreeHysteresisKeepsReductionUntilBelow75Celsius() {
        let source = FixedTemperatureSource(celsius: 90)
        var policy = enabledPolicy(threshold: 85, persistence: 0)
        policy.thermalReleaseHysteresisCelsius = 10
        var monitor = ThermalPressureMonitor(policy: policy, temperatureSource: source)
        XCTAssertTrue(monitor.observe(state: .nominal, now: 0))
        source.celsius = 80
        XCTAssertTrue(monitor.observe(state: .nominal, now: 5))
        source.celsius = 74.9
        XCTAssertFalse(monitor.observe(state: .nominal, now: 10))
    }

    // MARK: - 温度优先于档位

    /// 温度读得到时，档位**不参与**判定：机器报`critical`但die只有60 °C（例如热压力来自别的部件），
    /// 按用户填的温度口径就不该降速。这是2026-09-18变更的核心语义。
    func testTemperatureTakesPriorityOverThermalState() {
        let source = FixedTemperatureSource(celsius: 60)
        var monitor = ThermalPressureMonitor(policy: enabledPolicy(threshold: 85, persistence: 5),
                                             temperatureSource: source)
        XCTAssertFalse(monitor.observe(state: .critical, now: 0))
        XCTAssertFalse(monitor.observe(state: .critical, now: 100), "温度读得到时档位不该越过温度口径")
    }

    /// 反过来：档位是`nominal`但温度已经95 °C，照样降速。
    func testTemperatureTriggersEvenWhileThermalStateIsNominal() {
        let source = FixedTemperatureSource(celsius: 95)
        var monitor = ThermalPressureMonitor(policy: enabledPolicy(threshold: 85, persistence: 5),
                                             temperatureSource: source)
        XCTAssertFalse(monitor.observe(state: .nominal, now: 0))
        XCTAssertTrue(monitor.observe(state: .nominal, now: 5))
    }

    // MARK: - 读不到温度：回退到档位口径（变更之前那套行为）

    /// 没有注入温度源（`temperatureSource`为nil）：整条走档位回退。
    /// 产品代码里对应"`HIDTemperatureSource`都没接上"这种情况。
    func testNilTemperatureSourceFallsBackToThermalState() {
        var policy = enabledPolicy(threshold: 85, persistence: 30)
        policy.thermalStartLevel = .serious
        var monitor = ThermalPressureMonitor(policy: policy) // temperatureSource 默认 nil
        XCTAssertFalse(monitor.observe(state: .fair, now: 0))
        XCTAssertFalse(monitor.observe(state: .fair, now: 100), "fair低于起始档serious")
        XCTAssertFalse(monitor.observe(state: .serious, now: 200))
        XCTAssertTrue(monitor.observe(state: .serious, now: 230))
        XCTAssertNil(monitor.lastTemperatureCelsius, "走回退时没有温度读数")
    }

    /// 温度源在但读不到（本机没有温度传感器、私有符号被Apple删掉、被沙箱挡住——
    /// 三种情况`currentTemperatureCelsius()`都返回nil，见`TemperatureSource.swift`顶注）：
    /// 同样回退到档位口径，也就是2026-09-18变更之前那套行为。**功能降级，不是失灵。**
    func testUnavailableTemperatureFallsBackToThermalState() {
        let source = FixedTemperatureSource(celsius: nil)
        var policy = enabledPolicy(threshold: 85, persistence: 30)
        policy.thermalStartLevel = .serious
        var monitor = ThermalPressureMonitor(policy: policy, temperatureSource: source)
        XCTAssertFalse(monitor.observe(state: .nominal, now: 0))
        XCTAssertFalse(monitor.observe(state: .serious, now: 10))
        XCTAssertTrue(monitor.observe(state: .serious, now: 40))
        XCTAssertNil(monitor.lastTemperatureCelsius)
        XCTAssertGreaterThan(source.readCount, 0, "策略开着就该试着读，读不到才回退")
    }

    /// 回退档设成`critical`时，`serious`不触发（变更之前的老行为原样保留）。
    func testFallbackStartLevelCriticalRequiresCriticalNotSerious() {
        let source = FixedTemperatureSource(celsius: nil)
        var policy = enabledPolicy(persistence: 5)
        policy.thermalStartLevel = .critical
        var monitor = ThermalPressureMonitor(policy: policy, temperatureSource: source)
        XCTAssertFalse(monitor.observe(state: .serious, now: 0))
        XCTAssertFalse(monitor.observe(state: .serious, now: 20), "回退档设为critical时serious不该触发")
        XCTAssertFalse(monitor.observe(state: .critical, now: 21))
        XCTAssertTrue(monitor.observe(state: .critical, now: 26))
    }

    /// 传感器中途失效（私有接口最现实的坏法：跑着跑着读不到了）：
    /// 不能崩、不能卡在降速上，要当场改用档位口径。此处档位是`nominal`，所以应当恢复。
    func testSensorFailingMidwaySwitchesToFallbackAndReleases() {
        let source = FixedTemperatureSource(celsius: 95)
        var policy = enabledPolicy(threshold: 85, persistence: 10)
        policy.thermalStartLevel = .serious
        var monitor = ThermalPressureMonitor(policy: policy, temperatureSource: source)
        XCTAssertFalse(monitor.observe(state: .nominal, now: 0))
        XCTAssertTrue(monitor.observe(state: .nominal, now: 10))
        source.celsius = nil // 私有接口失效
        XCTAssertFalse(monitor.observe(state: .nominal, now: 15), "回退到档位口径，nominal不该降速")
        XCTAssertNil(monitor.lastTemperatureCelsius)
        // 档位真的升上去时，回退口径照常工作。
        XCTAssertFalse(monitor.observe(state: .serious, now: 20))
        XCTAssertTrue(monitor.observe(state: .serious, now: 30))
    }

    /// 反向：一开始读不到（走档位），后来读得到了（例如首次`dlsym`失败后服务列表重建成功）。
    /// 切回温度口径时要重新起算，不该把档位口径攒的时间算进温度口径。
    func testSensorComingBackSwitchesToTemperatureCriterion() {
        let source = FixedTemperatureSource(celsius: nil)
        var policy = enabledPolicy(threshold: 85, persistence: 10)
        policy.thermalStartLevel = .serious
        var monitor = ThermalPressureMonitor(policy: policy, temperatureSource: source)
        XCTAssertFalse(monitor.observe(state: .serious, now: 0))
        XCTAssertFalse(monitor.observe(state: .serious, now: 5))
        // 温度回来了，而且是凉的：档位虽然还是serious，温度口径优先，计时清零。
        source.celsius = 50
        XCTAssertFalse(monitor.observe(state: .serious, now: 8))
        XCTAssertFalse(monitor.observe(state: .serious, now: 100), "温度凉着就不该降速")
        // 温度烫起来：从这一刻重新攒。
        source.celsius = 95
        XCTAssertFalse(monitor.observe(state: .serious, now: 101))
        XCTAssertTrue(monitor.observe(state: .serious, now: 111))
    }

    // MARK: - 中途改策略

    /// 关掉策略会清掉正在累积的计时（不是"记住上次"）。
    func testDisablingMidwayClearsAccumulatedTimer() {
        let source = FixedTemperatureSource(celsius: 95)
        var monitor = ThermalPressureMonitor(policy: enabledPolicy(threshold: 85, persistence: 10),
                                             temperatureSource: source)
        XCTAssertFalse(monitor.observe(state: .nominal, now: 0))
        XCTAssertFalse(monitor.observe(state: .nominal, now: 5))
        monitor.policy.thermalMitigationEnabled = false
        XCTAssertFalse(monitor.observe(state: .nominal, now: 8))
        monitor.policy.thermalMitigationEnabled = true
        // 重新打开之后要重新攒够10秒，不能沿用关闭前攒的5秒。
        XCTAssertFalse(monitor.observe(state: .nominal, now: 10))
        XCTAssertFalse(monitor.observe(state: .nominal, now: 18))
        XCTAssertTrue(monitor.observe(state: .nominal, now: 20))
    }

    /// 用户在设置里调高阈值（`AppDelegate.settingsChanged`把新`policy`赋进来）：
    /// 已经不烫了就该恢复，正在累积的计时按新阈值重新判。
    func testRaisingThresholdMidwayReleases() {
        let source = FixedTemperatureSource(celsius: 90)
        var monitor = ThermalPressureMonitor(policy: enabledPolicy(threshold: 85, persistence: 10),
                                             temperatureSource: source)
        XCTAssertFalse(monitor.observe(state: .nominal, now: 0))
        XCTAssertTrue(monitor.observe(state: .nominal, now: 10))
        monitor.policy.thermalThresholdCelsius = 100 // 90 连放宽后的 98 都够不着
        XCTAssertFalse(monitor.observe(state: .nominal, now: 15))
    }

    /// 反过来调低阈值：**不重置**已经攒的时间（`AppDelegate`那边也只换`policy`、不动计时）。
    /// 理由：用户微调阈值不该让已经烫了两分钟的机器从零重新计时。
    func testLoweringThresholdMidwayKeepsAccumulatedTime() {
        let source = FixedTemperatureSource(celsius: 80)
        var monitor = ThermalPressureMonitor(policy: enabledPolicy(threshold: 75, persistence: 30),
                                             temperatureSource: source)
        XCTAssertFalse(monitor.observe(state: .nominal, now: 0))
        XCTAssertFalse(monitor.observe(state: .nominal, now: 20))
        monitor.policy.thermalThresholdCelsius = 70 // 更低，80依然在阈值以上
        XCTAssertTrue(monitor.observe(state: .nominal, now: 30), "阈值调低不该把攒够的20秒作废")
    }
}

/// `HIDTemperatureSource`里**不碰硬件**的那部分：传感器名的筛选口径。
/// 真正的读数没法在单测里断言（结果取决于跑测试的这台机器），能测的只有纯函数。
final class DieSensorNameFilterTests: XCTestCase {

    /// 取的是CPU／SoC的die温度。口径见`HIDTemperatureSource.dieSensorNeedles`：
    /// 降不降速率要看算力单元烫不烫，电池33 °C与die 69 °C混在一起取最大值没有意义。
    func testAcceptsDieSensorNames() {
        // 本机（2026-09-18实测）实际存在的名字，两代命名各覆盖一部分。
        XCTAssertTrue(HIDTemperatureSource.isDieSensor("PMU tdie8"))
        XCTAssertTrue(HIDTemperatureSource.isDieSensor("PMU tdie1"))
        XCTAssertTrue(HIDTemperatureSource.isDieSensor("PMU2 tdie10"))
        // 较早机型的命名。
        XCTAssertTrue(HIDTemperatureSource.isDieSensor("SOC MTR Temp Sensor0"))
        XCTAssertTrue(HIDTemperatureSource.isDieSensor("eACC MTR Temp Sensor1"))
        XCTAssertTrue(HIDTemperatureSource.isDieSensor("pACC MTR Temp Sensor3"))
        XCTAssertTrue(HIDTemperatureSource.isDieSensor("PMGR SOC Die Temp Sensor2"))
    }

    /// 按口径排除的：电池、闪存、校准值、外围。`PMU tdev1`本机常年报 -21.9 °C，
    /// 混进来会把最大值判据搅乱（而且它根本不是算力单元的温度）。
    func testRejectsNonDieSensorNames() {
        XCTAssertFalse(HIDTemperatureSource.isDieSensor("gas gauge battery"))
        XCTAssertFalse(HIDTemperatureSource.isDieSensor("NAND CH0 temp"))
        XCTAssertFalse(HIDTemperatureSource.isDieSensor("PMU tcal"))
        XCTAssertFalse(HIDTemperatureSource.isDieSensor("PMU tdev1"))
        XCTAssertFalse(HIDTemperatureSource.isDieSensor("ambient"))
        XCTAssertFalse(HIDTemperatureSource.isDieSensor(""))
    }

    /// 大小写不敏感：不同机型／不同系统版本的大小写写法并不统一，
    /// 靠大小写去认传感器等于给自己埋一个"换台机器就读不到"的坑。
    func testMatchingIsCaseInsensitive() {
        XCTAssertTrue(HIDTemperatureSource.isDieSensor("PMU TDIE5"))
        XCTAssertTrue(HIDTemperatureSource.isDieSensor("soc mtr temp sensor0"))
    }
}
