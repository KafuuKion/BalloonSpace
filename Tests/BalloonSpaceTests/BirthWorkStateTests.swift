import XCTest
import BalloonCore
@testable import BalloonSpace

final class BirthWorkStateTests: XCTestCase {
    func testBirthOwnershipPersistsFromDeferredThroughDrainUntilPublication() {
        for command in [WorldCommand.addBalloon(shape: .round, color: .ice, count: 1),
                        .restoreBalloon(shape: .round, color: .ice, position: .zero,
                            fill: 1, species: .air, tied: true, autoInflating: false, layer: .normal)] {
            var state = BirthWorkState()
            XCTAssertFalse(state.isEmptyWorld(hasBalloons: false, pendingCommands: [], hasDeferredStartup: true))
            XCTAssertFalse(state.isEmptyWorld(hasBalloons: false, pendingCommands: [command], hasDeferredStartup: false))
            state.begin(commands: [command])
            // The command queue is empty and the old published snapshot is empty while solving.
            XCTAssertFalse(state.isEmptyWorld(hasBalloons: false, pendingCommands: [], hasDeferredStartup: false))
            state.complete(backendPending: false)
            XCTAssertFalse(state.isEmptyWorld(hasBalloons: true, pendingCommands: [], hasDeferredStartup: false))
            XCTAssertTrue(state.isEmptyWorld(hasBalloons: false, pendingCommands: [], hasDeferredStartup: false))
        }
    }

    func testBackendQueuePersistsAcrossEmptyPublicationAndRejectedNewBirthClearsInFlight() {
        var state = BirthWorkState()
        state.complete(backendPending: true)
        XCTAssertFalse(state.isEmptyWorld(hasBalloons: false, pendingCommands: [], hasDeferredStartup: false))
        state.begin(commands: [])
        XCTAssertTrue(state.inFlight)
        state.complete(backendPending: true)
        XCTAssertFalse(state.isEmptyWorld(hasBalloons: false, pendingCommands: [], hasDeferredStartup: false))
        state.complete(backendPending: false)
        state.begin(commands: [.addBalloon(shape: .round, color: .ice, count: 1)])
        state.complete(backendPending: false) // Transaction rejected, no retained births.
        XCTAssertTrue(state.isEmptyWorld(hasBalloons: false, pendingCommands: [.pause], hasDeferredStartup: false))
        state = BirthWorkState() // Released world resets cached work.
        XCTAssertTrue(state.isEmptyWorld(hasBalloons: false, pendingCommands: [], hasDeferredStartup: false))
    }
}
