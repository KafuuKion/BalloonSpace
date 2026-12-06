import Testing
import Foundation
@testable import BalloonCore

/// Rigid mode (softness 0, Q4) with a water-filled balloon (takeover guide 11.2, wetrigid 2026-12-07).
///
/// `SoftBalloon.updateWorldFreeze` froze the area of every non-throat region at each rigid frame's start, wet regions
/// included. The wet cavity's target (`Region.resolveSharedWetTarget`) admits no frozen area and throws `invalidStock`,
/// so every frame from the first rigid one on was refused; the App drops refused frames and fails after ~3 s of them.
/// The fix: a region whose target is the shared wet target (`Region.sharedWetTargetCavity`, the same condition
/// `resolveSelectedDryTarget` uses to pick it) is not frozen. The wet cavity holds its own volume and pressure; rigid
/// mode still sets the shape-matching stiffness to 1, so the outline does not deform further. Dry regions freeze and
/// release exactly as before (`dryBalloonFreezesAndReleasesAsBefore` prints a bit fingerprint for comparison).
@Suite(.serialized) struct WetRigidTests {
    static let families = ["round", "heart", "donut", "bunny", "notes", "rabbit-cookie", "treble"]

    struct FrameRefused: Error, CustomStringConvertible {
        let description: String
    }

    /// `.applySettings` with `softness` and `frames` more frames (the 0.5 s softness transition, then frames that start
    /// in the new mode). A refused frame names the frame and the World's refusal (phase, reason).
    static func setSoftness(_ p: ProductionWorld, _ softness: Double, label: String, frames: Int = 60) throws {
        var settings = p.settings
        settings.softness = softness
        var commands: [WorldCommand] = [.applySettings(settings)]
        for j in 0...frames {
            do { try p.step(commands); commands = [] }
            catch {
                let r = p.world.lastRefusal
                throw FrameRefused(description: "\(label) softness \(softness) frame +\(j): \(error); refusal phase \(r?.phase ?? "-") reason \(r?.reason ?? "-")")
            }
        }
    }

    static func chambers(_ p: ProductionWorld, _ id: BalloonID) throws -> [Region] {
        try p.body(id).legacyRegionReferences().filter { !$0.isThroat }
    }

    /// FNV-1a over the bit patterns of the positions and of each chamber's area and frozen area.
    static func fingerprint(_ p: ProductionWorld, _ id: BalloonID) throws -> String {
        var h: UInt64 = 0xcbf29ce484222325
        func mix(_ v: Double) { h = (h ^ v.bitPattern) &* 0x100000001b3 }
        for q in try p.body(id).positions { mix(q.x); mix(q.y) }
        for r in try chambers(p, id) { mix(r.area); mix(r.frozenArea ?? -1) }
        return String(h, radix: 16)
    }

    /// One water puff on the grab route, then softness 0: no frame may be refused. The wet chamber keeps no frozen
    /// area and its area stays within 5 % over the rigid frames; the water is held. Back to the default softness: no
    /// refusal either. A dry Round on the other side of the board is the witness that rigid mode was reached (its
    /// chambers are frozen) and left (released).
    @Test(arguments: families)
    func waterBalloonGoesRigidWithoutRefusal(family: String) throws {
        let (p, id) = try WaterPuffReproTests.grabRouteWorld(family)
        let witness = try p.spawn(.round, at: Vector2(x: 1.8, y: 0.4))
        try WaterPuffReproTests.waterPuff(p, id, label: "\(family) puff")
        let water = try p.gas(id).totalLiquidVolume
        #expect(water > 0, "\(family) holds no water")
        try Self.setSoftness(p, 0, label: family, frames: 30)
        #expect(try Self.chambers(p, witness).allSatisfy { $0.frozenArea != nil }, "rigid mode not reached")
        let wet = try Self.chambers(p, id).filter { $0.selectedWetCavity != nil }
        #expect(!wet.isEmpty)
        let start = wet.map(\.area)
        for j in 0..<30 {
            do { try p.step() }
            catch {
                let r = p.world.lastRefusal
                throw FrameRefused(description: "\(family) rigid frame +\(31 + j): \(error); refusal phase \(r?.phase ?? "-") reason \(r?.reason ?? "-")")
            }
        }
        #expect(try Self.chambers(p, witness).allSatisfy { $0.frozenArea != nil }, "rigid mode left")
        let end = try Self.chambers(p, id).filter { $0.selectedWetCavity != nil }
        for r in end { #expect(r.frozenArea == nil, "\(family): wet chamber frozen at \(r.frozenArea ?? 0)") }
        let drift = zip(start, end.map(\.area)).map { abs($1 - $0) / $0 }.max() ?? 0
        let held = try p.gas(id).totalLiquidVolume
        print("[wetrigid] \(family): water \(water) -> \(held) m^3, wet area \(start) -> \(end.map(\.area)), drift \(drift)")
        #expect(drift < 0.05, "\(family): wet area drift \(drift) over 30 rigid frames")
        #expect(abs(held - water) <= water * 1e-6, "\(family): water \(water) -> \(held)")
        try Self.setSoftness(p, p.settings.softness, label: "\(family) release")
        #expect(try Self.chambers(p, witness).allSatisfy { $0.frozenArea == nil }, "rigid mode not left")
    }

    /// Water puffed into a balloon that is already rigid: the frame-start freeze of the dry chamber is lifted once it
    /// holds water; no frame may be refused.
    /// Treble only, before any water: a dry Treble on this route is refused at its first rigid frame (phase gas_update,
    /// `refused("outside actual-edge trial domain/foreign snapshot")`). A separate, pre-existing rigid-mode defect of
    /// the dry path (already at a3bfac88), not changed here; see docs/handoff/threads/wetrigid.md.
    static let dryTrebleRigidIssue: Comment = "dry Treble refused at its first rigid frame (outside actual-edge trial domain)"

    @Test(arguments: families)
    func waterPuffIntoARigidBalloonWithoutRefusal(family: String) throws {
        try withKnownIssue(Self.dryTrebleRigidIssue) {
            let (p, id) = try WaterPuffReproTests.grabRouteWorld(family)
            try Self.setSoftness(p, 0, label: family)
            // Rigid mode reached: the dry chambers are frozen.
            #expect(try Self.chambers(p, id).allSatisfy { $0.frozenArea != nil })
            try WaterPuffReproTests.waterPuff(p, id, label: "\(family) rigid puff")
            let water = try p.gas(id).totalLiquidVolume
            #expect(water > 0, "\(family) holds no water")
            for r in try Self.chambers(p, id) where r.selectedWetCavity != nil { #expect(r.frozenArea == nil) }
            print("[wetrigid] rigid puff \(family): water \(water) m^3")
        } when: { family == "treble" }
    }

    /// Dry control: the same route without water. Every chamber is frozen in rigid mode and released after it. The
    /// printed fingerprints (positions, areas, frozen areas) are compared bit for bit before and after the fix.
    @Test(arguments: families)
    func dryBalloonFreezesAndReleasesAsBefore(family: String) throws {
        try withKnownIssue(Self.dryTrebleRigidIssue) {
            let (p, id) = try WaterPuffReproTests.grabRouteWorld(family)
            try Self.setSoftness(p, 0, label: family)
            let chambers = try Self.chambers(p, id)
            #expect(!chambers.isEmpty)
            #expect(chambers.allSatisfy { $0.selectedWetCavity == nil && $0.frozenArea != nil })
            let rigid = try Self.fingerprint(p, id)
            try Self.setSoftness(p, p.settings.softness, label: "\(family) release")
            #expect(try Self.chambers(p, id).allSatisfy { $0.frozenArea == nil })
            let released = try Self.fingerprint(p, id)
            print("[wetrigid] dry \(family): rigid \(rigid) released \(released)")
        } when: { family == "treble" }
    }

    /// All families, before any water: an emptied body (full deflate: no gas, no water) is refused at its first rigid
    /// frame (phase gas_update, `shapeOutsideDomain`; Donut and Treble `refused("no admissible trial domain")`). The
    /// freeze takes the emptied area to the dry target; a wet cavity holding neither gas nor water is on the dry
    /// zero-stock target (`Region.sharedWetTargetCavity`), so the wet-emptied body is refused the same way. A separate,
    /// pre-existing rigid-mode defect of the dry path (already at a3bfac88), not changed here; see wetrigid.md.
    static let emptiedRigidIssue: Comment = "emptied body refused at its first rigid frame (dry zero-stock target with a frozen area)"

    /// An emptied body in rigid mode, then a water puff and an air puff; no frame may be refused. With `wetFirst` the
    /// body held water before the deflate (its wet cavity is kept, empty); without, it never held water (the puff
    /// installs the cavity). Known issue for every family (`emptiedRigidIssue`).
    static func emptiedBodyTakesWaterWhileRigid(family: String, wetFirst: Bool) throws {
        let (p, id) = try WaterPuffReproTests.grabRouteWorld(family)
        let label = "\(family) \(wetFirst ? "wet" : "dry")-emptied"
        if wetFirst { try WaterPuffReproTests.waterPuff(p, id, label: "\(label) fill") }
        try Self.frames(p, 240, [.inflate(id: id, mode: .toEmpty, cursor: nil)], "\(label) deflate")
        try Self.setSoftness(p, 0, label: label)
        try p.world.validateSharedWaterInput(balloonID: id)
        try Self.frames(p, 60, [.setNextGas(species: .liquidWater), .inflate(id: id, mode: .once, cursor: nil)], "\(label) water puff")
        let water = try p.gas(id).totalLiquidVolume
        try Self.frames(p, 120, [.setNextGas(species: .air), .inflate(id: id, mode: .once, cursor: nil)], "\(label) air puff")
        let moles = try p.gas(id).totalMoles
        print("[wetrigid] \(label) rigid puffs: water \(water) m^3, then gas \(moles) mol")
        #expect(water > 0, "\(label): the water puff took no water")
        #expect(moles > 0, "\(label): the air puff took no gas")
    }
    @Test(arguments: families)
    func wetEmptiedBodyTakesWaterWhileRigid(family: String) throws {
        try withKnownIssue(Self.emptiedRigidIssue) { try Self.emptiedBodyTakesWaterWhileRigid(family: family, wetFirst: true) }
    }
    @Test(arguments: families)
    func dryEmptiedBodyTakesWaterWhileRigid(family: String) throws {
        try withKnownIssue(Self.emptiedRigidIssue) { try Self.emptiedBodyTakesWaterWhileRigid(family: family, wetFirst: false) }
    }

    /// `n` frames, `first` commands in the first; a refused frame names the label, the frame and the refusal.
    static func frames(_ p: ProductionWorld, _ n: Int, _ first: [WorldCommand], _ label: String) throws {
        var commands = first
        for j in 0..<n {
            do { try p.step(commands); commands = [] }
            catch {
                let r = p.world.lastRefusal
                throw FrameRefused(description: "\(label) frame +\(j): \(error); refusal phase \(r?.phase ?? "-") reason \(r?.reason ?? "-")")
            }
        }
    }

    /// The App's frame loop with its refused-frame recovery (`recoverRefusedFrame`, as
    /// `WaterPuffReproTests.appRunsTheHeartWaterPuffWithoutDroppedFrames`) for 4 s after softness 0: the recovery
    /// outcomes, the refusals and the longest run of dropped frames. The App fails after ~3 s of consecutive drops.
    /// Also prints, per selected dry chamber before the switch, the area `updateWorldFreeze` freezes (`Region.area`)
    /// next to the reference's trial domain of the same pose ([deflated, strict upper]).
    static func rigidOnTheAppRecoveryRoute(_ p: ProductionWorld, _ id: BalloonID, label: String)
        throws -> (outcomes: [String: Int], longest: Int) {
        let body = try p.body(id)
        let points = body.solverPositions.map { BodyGasReference.Point(x: $0.x, y: $0.y) }
        for (k, r) in try body.legacyRegionReferences().enumerated() {
            guard let reference = r.selectedDryBinding?.evaluator else { continue }
            let trial = try? reference.prepareProvisionalTrial(points: points)
            print("[wetrigid] \(label) chamber \(k): region area \(r.area), trial area \(trial.map { "\($0.area.lo)...\($0.area.hi)" } ?? "-"), deflated \(reference.deflatedArea.hi), strict upper \(trial?.strictUpperArea ?? .nan), numerical \(reference.numericalArea(points: points)), moles \(r.moles)")
        }
        var settings = p.settings
        settings.softness = 0
        var pending: [WorldCommand] = [.applySettings(settings)]
        var consecutive = 0, longest = 0, outcomes: [String: Int] = [:], refusals: [String: Int] = [:]
        for _ in 0..<240 {
            let commands = pending; pending = []
            do { try p.step(commands); consecutive = 0 }
            catch {
                refusals["\(p.world.lastRefusal?.phase ?? "-") \(p.world.lastRefusal?.reason ?? "-")", default: 0] += 1
                let r = p.world.recoverRefusedFrame(realElapsed: p.dt, obstacles: p.obstacles(), commands: commands,
                                                    substepsPerFrame: p.substeps)
                outcomes[r.event.outcome, default: 0] += 1
                if r.frame != nil { consecutive = 0 }
                else if r.event.rolledBack {
                    consecutive += 1; longest = max(longest, consecutive)
                    pending = commands.filter(\.survivesDroppedFrame)
                } else { Issue.record("not recoverable: \(error)"); break }
            }
        }
        print("[wetrigid] \(label) app route: outcomes \(outcomes), refusals \(refusals), longest run of dropped frames \(longest)")
        return (outcomes, longest)
    }
    @Test func dryTrebleGoesRigidOnTheAppRecoveryRoute() throws {
        let (p, id) = try WaterPuffReproTests.grabRouteWorld("treble")
        let run = try Self.rigidOnTheAppRecoveryRoute(p, id, label: "dry treble")
        withKnownIssue(Self.dryTrebleRigidIssue, isIntermittent: true) {
            #expect(run.outcomes.isEmpty, "refused frames: \(run.outcomes), longest run of dropped frames \(run.longest)")
        }
    }
    @Test func emptiedRoundGoesRigidOnTheAppRecoveryRoute() throws {
        let (p, id) = try WaterPuffReproTests.grabRouteWorld("round")
        try Self.frames(p, 240, [.inflate(id: id, mode: .toEmpty, cursor: nil)], "round deflate")
        let run = try Self.rigidOnTheAppRecoveryRoute(p, id, label: "emptied round")
        withKnownIssue(Self.emptiedRigidIssue, isIntermittent: true) {
            #expect(run.outcomes.isEmpty, "refused frames: \(run.outcomes), longest run of dropped frames \(run.longest)")
        }
    }
}
