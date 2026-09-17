import XCTest
import Foundation
@testable import BalloonSpace

/// `ThermalPressureMonitor`/`PowerPolicy`的单测（§4「热压力」，默认关，新增待办二，决策184排期批二）。
/// 全部用构造出来的假`ProcessInfo.ThermalState`与单调时钟，不读真实`ProcessInfo.processInfo.thermalState`。
final class ThermalPressureMonitorTests: XCTestCase {

    // MARK: - 默认关：策略关闭时恒为false，不管状态与时间怎么变

    func testDisabledByDefaultNeverSustains() {
        var monitor = ThermalPressureMonitor() // 默认PowerPolicy()：thermalMitigationEnabled = false
        XCTAssertFalse(monitor.policy.thermalMitigationEnabled, "编排者定案：热压力默认关")
        XCTAssertFalse(monitor.observe(state: .critical, now: 0))
        XCTAssertFalse(monitor.observe(state: .critical, now: 1000))
        XCTAssertFalse(monitor.observe(state: .critical, now: 2000))
    }

    // MARK: - 起始档：低于「从哪一档开始」不成立

    func testBelowStartLevelNeverSustains() {
        var policy = PowerPolicy()
        policy.thermalMitigationEnabled = true
        policy.thermalStartLevel = .serious
        var monitor = ThermalPressureMonitor(policy: policy)
        XCTAssertFalse(monitor.observe(state: .nominal, now: 0))
        XCTAssertFalse(monitor.observe(state: .fair, now: 100))
        XCTAssertFalse(monitor.observe(state: .fair, now: 200))
    }

    // MARK: - 达到起始档但还没持续够久

    func testAtStartLevelButNotYetPersistedIsNotSustained() {
        var policy = PowerPolicy()
        policy.thermalMitigationEnabled = true
        policy.thermalStartLevel = .serious
        policy.thermalPersistenceSeconds = 30
        var monitor = ThermalPressureMonitor(policy: policy)
        XCTAssertFalse(monitor.observe(state: .serious, now: 0))
        XCTAssertFalse(monitor.observe(state: .serious, now: 10))
        XCTAssertFalse(monitor.observe(state: .serious, now: 29.9))
    }

    // MARK: - 持续够久了：成立

    func testSustainedPastPersistenceSecondsBecomesTrue() {
        var policy = PowerPolicy()
        policy.thermalMitigationEnabled = true
        policy.thermalStartLevel = .serious
        policy.thermalPersistenceSeconds = 30
        var monitor = ThermalPressureMonitor(policy: policy)
        XCTAssertFalse(monitor.observe(state: .serious, now: 0))
        XCTAssertTrue(monitor.observe(state: .serious, now: 30))
        XCTAssertTrue(monitor.observe(state: .critical, now: 40), "critical比serious更热，同样满足「起始档以上」")
    }

    /// 编排者定案默认值：默认关、起始档serious、持续30秒。
    func testDefaultPolicyMatchesOrchestratorDecision() {
        let policy = PowerPolicy()
        XCTAssertFalse(policy.thermalMitigationEnabled)
        XCTAssertEqual(policy.thermalStartLevel, .serious)
        XCTAssertEqual(policy.thermalPersistenceSeconds, 30)
    }

    // MARK: - 降回起始档以下：计时清零，避免「累计」出跨越冷却期的假阳性

    func testDroppingBelowStartLevelResetsTimer() {
        var policy = PowerPolicy()
        policy.thermalMitigationEnabled = true
        policy.thermalStartLevel = .serious
        policy.thermalPersistenceSeconds = 30
        var monitor = ThermalPressureMonitor(policy: policy)
        XCTAssertFalse(monitor.observe(state: .serious, now: 0))
        XCTAssertFalse(monitor.observe(state: .serious, now: 20))
        // 20秒后降回fair：还没攒够30秒，此时冷却下来，计时应当清零。
        XCTAssertFalse(monitor.observe(state: .fair, now: 25))
        // 再次升到serious：必须重新攒满30秒（从now=50重新起算），而不是沿用之前的20秒。
        XCTAssertFalse(monitor.observe(state: .serious, now: 50))
        XCTAssertFalse(monitor.observe(state: .serious, now: 55))
        XCTAssertTrue(monitor.observe(state: .serious, now: 80))
    }

    // MARK: - 起始档选critical：serious不再触发

    func testStartLevelCriticalRequiresCriticalNotSerious() {
        var policy = PowerPolicy()
        policy.thermalMitigationEnabled = true
        policy.thermalStartLevel = .critical
        policy.thermalPersistenceSeconds = 5
        var monitor = ThermalPressureMonitor(policy: policy)
        XCTAssertFalse(monitor.observe(state: .serious, now: 0))
        XCTAssertFalse(monitor.observe(state: .serious, now: 10))
        XCTAssertFalse(monitor.observe(state: .serious, now: 20), "起始档设为critical时serious不该触发")
        XCTAssertFalse(monitor.observe(state: .critical, now: 21))
        XCTAssertTrue(monitor.observe(state: .critical, now: 26))
    }

    // MARK: - 关闭策略会清掉正在累积的计时（不是"记住上次"）

    func testDisablingMidwayClearsAccumulatedTimer() {
        var policy = PowerPolicy()
        policy.thermalMitigationEnabled = true
        policy.thermalStartLevel = .serious
        policy.thermalPersistenceSeconds = 10
        var monitor = ThermalPressureMonitor(policy: policy)
        XCTAssertFalse(monitor.observe(state: .serious, now: 0))
        XCTAssertFalse(monitor.observe(state: .serious, now: 5))
        monitor.policy.thermalMitigationEnabled = false
        XCTAssertFalse(monitor.observe(state: .serious, now: 8))
        monitor.policy.thermalMitigationEnabled = true
        // 重新打开之后要重新攒够10秒，不能沿用关闭前攒的5秒。
        XCTAssertFalse(monitor.observe(state: .serious, now: 10))
        XCTAssertFalse(monitor.observe(state: .serious, now: 18))
        XCTAssertTrue(monitor.observe(state: .serious, now: 20))
    }
}
