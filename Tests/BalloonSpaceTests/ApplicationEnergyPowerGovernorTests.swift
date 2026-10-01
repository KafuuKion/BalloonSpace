import XCTest
@testable import BalloonSpace

final class ApplicationEnergyPowerGovernorTests: XCTestCase {
    func testApplicationReasonUsesAllFourIndependentBehaviors() {
        for level in [PowerLevel.reduced, .frozen, .frozenHidden, .released] {
            let decision = PowerGovernor.evaluate(.init(energySavingBehaviorLevel: .released,
                energySavingApplications: true, applicationEnergySavingBehaviorLevel: level))
            XCTAssertEqual(decision.level, level)
            XCTAssertEqual(decision.reasons, [.energySavingApplications])
            XCTAssertEqual(decision.allActive, [.init(reason: .energySavingApplications, level: level)])
        }
    }

    func testAllSharedAndApplicationBehaviorPairsArbitrateByMaximum() {
        let levels: [PowerLevel] = [.reduced, .frozen, .frozenHidden, .released]
        for shared in levels {
            for application in levels {
                let decision = PowerGovernor.evaluate(.init(energySavingBattery: true, energySavingBehaviorLevel: shared,
                    energySavingApplications: true, applicationEnergySavingBehaviorLevel: application))
                XCTAssertEqual(decision.level, max(shared, application))
                XCTAssertEqual(decision.allActive.count, 2)
                XCTAssertEqual(Set(decision.reasons), Set(shared == application ? [.energySavingBattery, .energySavingApplications] : shared > application ? [.energySavingBattery] : [.energySavingApplications]))
            }
        }
    }

    func testClearingApplicationSourceKeepsEveryOtherActiveReason() {
        var state = PowerGovernor.State(screenLocked: true, thermalSustained: true,
            energySavingManual: true, energySavingBattery: true, energySavingLowPower: true,
            energySavingBehaviorLevel: .frozen, manualRelease: true,
            energySavingApplications: true, applicationEnergySavingBehaviorLevel: .released)
        let before = PowerGovernor.evaluate(state)
        state.energySavingApplications = false
        let after = PowerGovernor.evaluate(state)
        XCTAssertEqual(after.level, .released)
        XCTAssertEqual(after.reasons, [.manualRelease])
        XCTAssertEqual(after.allActive, before.allActive.filter { $0.reason != .energySavingApplications })
    }

    func testDefaultApplicationStatePreservesOriginalGovernorResult() {
        let state = PowerGovernor.State(energySavingLowPower: true, energySavingBehaviorLevel: .frozenHidden)
        XCTAssertFalse(state.energySavingApplications)
        XCTAssertEqual(PowerGovernor.evaluate(state).reasons, [.energySavingLowPower])
    }
}
