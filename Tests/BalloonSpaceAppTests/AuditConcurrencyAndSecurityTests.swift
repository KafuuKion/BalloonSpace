import Foundation
import Testing
@testable import BalloonCore
@testable import BalloonMeshKit
@testable import BalloonSpace

@Suite("Neon Audit Concurrency, Persistence & Security Regressions")
struct AuditConcurrencyAndSecurityTests {
    @Test("P0-4: QuietWakeLatch while frozen does not suppress wake on subsequent spawn command")
    func testFrozenLatchDoesNotBlockSpawnWake() {
        let coord = BalloonSimulationCoordinator(settings: AppSettings())
        var wakeCount = 0
        coord.wakeSignalCallback = { wakeCount += 1 }
        coord.applyPower(level: .frozen)
        // Synchronize simQueue so applyPower(.frozen) has taken effect
        coord.simQueue.sync {}

        // Enqueue a non-spawn command while frozen, then a spawn command: spawn MUST trigger wake!
        _ = coord.enqueue([.setNextGas(species: .helium)])
        let countAfterNonSpawn = wakeCount
        _ = coord.enqueue([.addBalloon(shape: .round, color: .ice, decor: .none, count: 1)])
        #expect(wakeCount > countAfterNonSpawn, "Spawn command while frozen must unconditionally wake simulation")
    }

    @Test("P1-9: Duplicate custom gas names in settings edits do not crash applyingPreferenceEdits")
    func testDuplicateCustomGasNamesDoNotCrash() {
        var prior = AppSettings()
        prior.customGases = [
            CustomGas(name: "SameName", molarMassGramsPerMole: 20, hasColorTag: false, red: 0, green: 0, blue: 0),
            CustomGas(name: "SameName", molarMassGramsPerMole: 30, hasColorTag: false, red: 0, green: 0, blue: 0),
        ]
        var updated = prior
        updated.customGases[1].molarMassGramsPerMole = 40
        let result = BalloonPersistenceCoordinator.applyingPreferenceEdits(
            updated, replacing: prior, to: NC7AppliedSettings.physics(prior)
        )
        #expect(!result.customGases.isEmpty)
    }

    @Test("P1-10: UpdateChecker rejects non-HTTPS and non-GitHub release URLs")
    func testUpdateCheckerRejectsUntrustedURLs() {
        let fileURLJSON = """
        {"tag_name":"v2.1.0","html_url":"file:///Applications/Calculator.app","body":""}
        """.data(using: .utf8)!
        #expect(UpdateChecker.parseLatestReleaseJSON(fileURLJSON) == nil)

        let evilHostJSON = """
        {"tag_name":"v2.1.0","html_url":"https://evil.example.com/release","body":""}
        """.data(using: .utf8)!
        #expect(UpdateChecker.parseLatestReleaseJSON(evilHostJSON) == nil)

        let httpGitHubJSON = """
        {"tag_name":"v2.1.0","html_url":"http://github.com/KafuuKion/BalloonSpace/releases/tag/v2.1.0","body":""}
        """.data(using: .utf8)!
        #expect(UpdateChecker.parseLatestReleaseJSON(httpGitHubJSON) == nil)

        let validJSON = """
        {"tag_name":"v2.1.0","html_url":"https://github.com/KafuuKion/BalloonSpace/releases/tag/v2.1.0","body":"ok"}
        """.data(using: .utf8)!
        #expect(UpdateChecker.parseLatestReleaseJSON(validJSON)?.version == "2.1.0")
    }

    @Test("P1-10: SVGOutlineReader rejects XML DOCTYPE / ENTITY expansion bombs")
    func testSVGRejectsDTDAndEntityDeclarations() {
        let bomb = """
        <?xml version="1.0"?>
        <!DOCTYPE svg [<!ENTITY lol "lol"><!ENTITY lol2 "&lol;&lol;">]>
        <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100">
          <path d="M 10 10 L 90 10 L 90 90 L 10 90 Z"/>
        </svg>
        """.data(using: .utf8)!
        #expect(throws: Error.self) {
            _ = try SVGOutlineReader.read(data: bomb)
        }
    }
}
