import Testing
import Foundation
@testable import BalloonCore

/// Rigid mode (softness 0) freezes each chamber's area at the frame start (`SoftBalloon.updateWorldFreeze`). The next
/// frame's gas update prepares the provisional rigid trial of the pose (`BodyGasReference.prepareRigidTrial`) and
/// evaluates the frozen area there (`BodyGasReference.rigidState`). A pose can have a positive numerical area and still
/// be refused there, so the frame-end check (`PhysicsWorld.refuseCollapsedFrameEnd`) accepted it and every later frame
/// was refused from it. `selectedDryAreaCollapsed(rigid:environment:tensionScale:)` now runs the same evaluation in
/// rigid mode.
///
/// Until 2026-12-07 a frozen area above the pose's strict upper area was such a refusal, and these tests injected it.
/// It is now evaluated on the pose's bulk demand (the frozen area is held; `WetRigidTests`), so the tests inject a
/// frozen area the gas update still refuses: one that is not positive.
@Suite(.serialized) struct RigidFrameEndTests {
    private static let display = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.4, height: 1.6))

    /// The predicate reports in rigid mode only what the next rigid frame's gas update refuses. Softness above 0 keeps
    /// the numerical check (positive area: not collapsed).
    @Test func rigidFrameEndPredicateRunsTheFrozenAreaEvaluation() throws {
        var s = PhysicsSettings()
        s.gravity = 0
        let p = try ProductionWorld(s, seed: 1, display: Self.display)
        let id = try p.spawn(.round, at: Vector2(x: 1.2, y: 0.8))
        for _ in 0..<60 { try p.step() }
        let body = try #require(p.world.body(of: id))
        let region = try #require(try body.legacyRegionReferences().first(where: { $0.selectedDryBinding != nil }))
        let reference = try #require(region.selectedDryBinding).evaluator
        let points = body.solverPositions.map { BodyGasReference.Point(x: $0.x, y: $0.y) }
        let trial = try reference.prepareProvisionalTrial(points: points)
        let env = GasEnvironment(pressure: s.ambientPressure, density: 1.2)
        let gas = try BodyGasReference.Environment(pressure: env.pressure, rt: env.rt)
        let savedFrozen = region.frozenArea, savedArea = region.area
        defer { region.frozenArea = savedFrozen; region.area = savedArea }

        #expect(reference.numericalArea(points: points) > 0)
        #expect(!body.selectedDryAreaCollapsed(rigid: false, environment: env, tensionScale: 1))

        // A frozen area this pose admits (inside [deflated, strict upper]).
        let admitted = min(max(trial.area.midpoint, reference.deflatedArea.hi), trial.strictUpperArea)
        region.frozenArea = admitted
        #expect(!body.selectedDryAreaCollapsed(rigid: true, environment: env, tensionScale: 1))

        // Above the pose's strict upper area: outside the trial domain, held on the bulk demand (not collapsed).
        let above = trial.strictUpperArea * 2
        #expect(throws: (any Error).self) {
            _ = try reference.evaluateTrial(trial, area: above, environment: gas, tensionScale: 1)
        }
        #expect(try reference.rigidState(frozen: above, trial: trial, points: points, environment: gas, tensionScale: 1).area == above)
        region.frozenArea = above
        #expect(!body.selectedDryAreaCollapsed(rigid: true, environment: env, tensionScale: 1))

        // A frozen area the gas update refuses (not positive): collapsed in rigid mode only.
        region.frozenArea = 0
        #expect(throws: (any Error).self) {
            _ = try reference.rigidState(frozen: 0, trial: trial, points: points, environment: gas, tensionScale: 1)
        }
        #expect(body.selectedDryAreaCollapsed(rigid: true, environment: env, tensionScale: 1))
        // Leaving rigid mode next frame clears the frozen area: the numerical check applies.
        #expect(!body.selectedDryAreaCollapsed(rigid: false, environment: env, tensionScale: 1))

        // Rigid mode that began during this frame: `updateWorldFreeze` freezes the region's area at the next frame start.
        region.frozenArea = nil
        region.area = admitted
        #expect(!body.selectedDryAreaCollapsed(rigid: true, environment: env, tensionScale: 1))
        region.area = 0
        #expect(body.selectedDryAreaCollapsed(rigid: true, environment: env, tensionScale: 1))
    }

    /// A refusal in a balloon's gas update names that balloon (phase "gas_update"), so the refused-frame recovery acts on
    /// it, not on the balloon an earlier phase named last. The first of two balloons gets a frozen area the gas update
    /// refuses (not positive).
    @Test func gasUpdateRefusalNamesItsBalloon() throws {
        var s = PhysicsSettings()
        s.gravity = 0
        let p = try ProductionWorld(s, seed: 1, display: Self.display)
        let first = try p.spawn(.round, at: Vector2(x: 0.6, y: 0.8))
        let second = try p.spawn(.round, at: Vector2(x: 1.8, y: 0.8))
        for _ in 0..<30 { try p.step() }
        var rigid = s
        rigid.softness = 0
        try p.step([.applySettings(rigid)])
        // The 0.5 s softness transition, then frames that start rigid and freeze the areas.
        for _ in 0..<45 { try p.step() }
        let body = try #require(p.world.body(of: first))
        let region = try #require(try body.legacyRegionReferences().first(where: { $0.selectedDryBinding != nil }))
        #expect(region.frozenArea != nil)
        region.frozenArea = 0
        #expect(throws: (any Error).self) { _ = try p.step() }
        let refusal = try #require(p.world.lastRefusal)
        #expect(refusal.bodyID == first)
        #expect(refusal.bodyID != second)
        #expect(refusal.phase == "gas_update")
    }
}
