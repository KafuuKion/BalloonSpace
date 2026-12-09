import Testing
import Foundation
@testable import BalloonCore

/// The reference-backend known issues replayed on the World the App actually runs:
/// R141OwnedAppRuntime.makeRuntimeWorld (makeSharedWetReferenceFuture with the daily NC7
/// material selection, `.ownedProduction`), with the general single-cavity Donut and the
/// approved Treble registered as the App registers them, transactional frames, the display
/// pixel size, four substeps and the material tail-row candidate on (as the side-press probe).
///
/// Each test keeps its reference twin's scenario and expectations. Differences forced by the
/// construction: births are `positionedBirth` (the App normalizes every birth to one) at the
/// spot the reference test then moves the body to; the mesh catalog is the App's (NC7 assets,
/// approved Donut/Treble), not Resources/meshes; bodies and gas networks are read again after a
/// command that may replace them (first water rebuilds the body in this construction).
/// A variant wrapped in withKnownIssue("production: ...") fails on this construction; the reason
/// names how (the reference failure itself, or a different one).
///
/// 2026-12-05 (known-issue review, docs/reviews/known-issues-20261205.md): where the reference twin
/// only failed for reasons of the reference backend (certificate budgets, the moving-window hard gate,
/// fixtures translated into the floor, setGas(.liquidWater)), the reference twin was removed and the
/// variant here is the guard for that scenario.
final class ProductionWorld {
    static let resources = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources")

    let world: PhysicsWorld
    let settings: PhysicsSettings
    let display: DisplayRegion
    let assets: [BalloonMeshAsset]
    let substeps = 4
    let dt = 1.0 / 60.0

    /// NC7 daily selection (NC7OrdinaryWorldConstruction.prepareDaily) plus Donut (general
    /// single-cavity route) and Treble from R141Owned, as R141OwnedAppRuntime registers them.
    static func catalog() throws -> (policies: [BalloonShape: OrdinaryBirthMaterialPolicy], assets: [BalloonMeshAsset]) {
        let index = try Data(contentsOf: resources.appendingPathComponent("NC7/accepted-index.json"))
        var policies: [BalloonShape: OrdinaryBirthMaterialPolicy] = [:]
        var assets: [BalloonMeshAsset] = []
        for policy in [NC7LegacyGeometryAdapter.CompatibilityPolicy.current1xSingleBodyV1] + NC7OrdinaryFamilyGeometry.addedPolicies {
            let family = policy.descriptor.family
            let recipe = try LocalNeckMaterialRecipe.prepare(indexData: index,
                resourceData: Data(contentsOf: resources.appendingPathComponent("NC7/assets/\(family).nc7geometry.json")),
                family: family, policy: policy)
            policies[BalloonShape(rawValue: family)!] = .authenticatedLocalNeck(recipe)
            assets.append(recipe.sourceBoundAsset)
        }
        let r141 = resources.appendingPathComponent("R141Owned")
        let r141Index = try Data(contentsOf: r141.appendingPathComponent("accepted-index.json"))
        func payload(_ prepared: PreparedApprovedHoleGeometry) throws -> BalloonMeshAsset {
            let raw = try JSONSerialization.jsonObject(with: prepared.content.rawResource) as! [String: Any]
            return try BalloonMeshAsset.load(JSONSerialization.data(withJSONObject: raw["geometry_payload"]!))
        }
        let donut = try payload(PreparedApprovedHoleGeometry.prepare(indexData: r141Index,
            resourceData: Data(contentsOf: r141.appendingPathComponent("donut.nc7geometry.json")), family: .donut))
        assets.append(donut.singleCavity() ?? donut)
        assets.append(try payload(PreparedApprovedHoleGeometry.prepare(indexData: r141Index,
            resourceData: Data(contentsOf: r141.appendingPathComponent("treble.nc7geometry.json")), family: .treble)))
        return (policies, assets)
    }

    init(_ settings: PhysicsSettings, seed: UInt64, display: DisplayRegion, windows: [WindowObstacle] = []) throws {
        let catalog = try Self.catalog()
        self.settings = settings
        self.display = display
        self.assets = catalog.assets
        world = PhysicsWorld.makeSharedWetReferenceFuture(settings: settings, rng: RandomSource(seed: seed),
            birthMaterialPolicies: catalog.policies, selectedEmptyExperimentPolicy: .completionInstantaneous,
            selectedPresetInflationExperimentPolicy: .quinticCompensatedFromEmpty)
        world.transactionalFrames = true
        // Typical 1512 pt wide display mapped to the board width, backing scale 2.
        world.numericalContactMetersPerPixel = 1 / (1512.0 / display.frame.width * 2)
        _ = try world.stepOwned(realElapsed: 0, obstacles: obstacles(windows),
            commands: assets.map { .registerMesh($0) }, substepsPerFrame: substeps)
        world.setMaterialTailRowCandidateEnabled(true)
    }

    func obstacles(_ windows: [WindowObstacle] = [], timestamp: Double = 0) -> ObstacleSnapshot {
        ObstacleSnapshot(timestamp: timestamp, displays: [display], windows: windows)
    }

    @discardableResult
    func step(_ commands: [WorldCommand] = [], _ obstacles: ObstacleSnapshot? = nil) throws -> WorldSnapshot {
        try world.stepOwned(realElapsed: dt, obstacles: obstacles ?? self.obstacles(), commands: commands,
                            substepsPerFrame: substeps).metadata
    }

    func asset(_ shape: BalloonShape) -> BalloonMeshAsset? { assets.first { $0.shape == shape.rawValue } }

    func birth(_ shape: BalloonShape, at position: Vector2, layer: BalloonLayer = .normal) -> WorldCommand {
        .positionedBirth(shape: shape, color: .ice, decor: .none, placement: .init(position: position, layer: layer,
            neckSoftnessDefault: settings.neckSoftnessDefault(for: shape.rawValue),
            sizeScale: settings.sizeScale(for: shape.rawValue)))
    }

    /// The App's own normalization of `.addBalloon` (NC7BirthCommandNormalizer): placement
    /// from BalloonStartupPlacement over displays, windows and occupied balloon bounds.
    func appBirths(_ shape: BalloonShape, count: Int, obstacles: ObstacleSnapshot) -> [WorldCommand] {
        guard let asset = asset(shape) else { return [] }
        let scale = settings.sizeScale(for: shape.rawValue)
        let bounds = BalloonStartupPlacement.assetBounds(asset: asset, sizeScale: scale)
        var occupied: [BoardRect] = []
        var out: [WorldCommand] = []
        for _ in 0..<count {
            let chosen = BalloonStartupPlacement.choose(bounds: bounds, preferred: nil, layer: .normal,
                layerIsExplicit: false, retreatDisabled: false, displays: obstacles.displays,
                windows: obstacles.windows, occupied: occupied, index: occupied.count)
            occupied.append(BoardRect(x: chosen.position.x + bounds.x, y: chosen.position.y + bounds.y,
                                      width: bounds.width, height: bounds.height))
            out.append(.positionedBirth(shape: shape, color: .ice, decor: .none,
                placement: .init(position: chosen.position, layer: chosen.layer,
                    neckSoftnessDefault: settings.neckSoftnessDefault(for: shape.rawValue), sizeScale: scale)))
        }
        return out
    }

    /// Births one balloon and waits until it exists; returns the newest id.
    func spawn(_ shape: BalloonShape, at position: Vector2, obstacles: ObstacleSnapshot? = nil) throws -> BalloonID {
        let before = Set(world.allIDs)
        var snap = try step([birth(shape, at: position)], obstacles)
        var guardCount = 0
        while !snap.balloons.contains(where: { !before.contains($0.id) }) && guardCount < 30 {
            snap = try step([], obstacles)
            guardCount += 1
        }
        return try #require(snap.balloons.last(where: { !before.contains($0.id) })?.id, "\(shape.rawValue) was not born")
    }

    func body(_ id: BalloonID) throws -> SoftBalloon { try #require(world.body(of: id)) }
    func gas(_ id: BalloonID) throws -> GasNetwork { try #require(world.gasNetwork(of: id)) }
}

private let board13 = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.317, height: 1.506))
private let board24 = DisplayRegion(id: 1, frame: BoardRect(x: 0, y: 0, width: 2.4, height: 1.6))

@Suite(.serialized) final class ProductionReproTests {

    // MARK: - 1. budget exhaustion cases

    /// AssetRuntimeTests.testInflateDeflateSnapshotsAreContinuous on the App's World.
    @Test func prodInflateDeflateSnapshotsAreContinuous() throws {
        for shape in [BalloonShape.round, .heart, .bunny, .donut, .treble, .notes, .rabbitCookie] {
            var settings = PhysicsSettings()
            settings.skinLeakEnabled = false
            settings.nozzleLeakEnabled = false
            settings.overInflationRecoverySlider = 0
            let p = try ProductionWorld(settings, seed: 7, display: board24)
            let asset = try #require(p.asset(shape))
            let id = try p.spawn(shape, at: board24.frame.center)
            var snapshot = try p.step()
            for _ in 0..<120 { snapshot = try p.step() }
            var previous = try #require(snapshot.balloons.first { $0.id == id })
            let stages: [(String, InflateMode, Int)] = [
                ("toMax", .toMax, 300), ("toStandard", .toStandard, 240),
                ("toEmpty", .toEmpty, 300), ("retie toStandard", .toStandard, 300),
            ]
            func centroid(_ v: [SIMD2<Float>]) -> SIMD2<Float> {
                var c = SIMD2<Float>(0, 0)
                for p in v { c += p }
                return c / Float(max(v.count, 1))
            }
            for (label, mode, frames) in stages {
                var commands: [WorldCommand] = [.tieNozzle(id: id), .inflate(id: id, mode: mode, cursor: nil)]
                var worstStep = 0.0, worstChamberShape = 0.0, worstLambda = 0.0
                let chamberCount = asset.chambers.count
                for _ in 0..<frames {
                    snapshot = try p.step(commands)
                    commands = []
                    guard let b = snapshot.balloons.first(where: { $0.id == id }) else { Issue.record("\(shape) vanished"); break }
                    for (i, v) in b.vertices.enumerated() {
                        #expect(v.x.isFinite && v.y.isFinite, "\(shape) \(label) vertex \(i) not finite")
                    }
                    worstLambda = max(worstLambda, Double(b.lambdaPerVertex.max() ?? 0))
                    if previous.vertices.count == b.vertices.count {
                        let ca = centroid(previous.vertices), cb = centroid(b.vertices)
                        for (a, c) in zip(previous.vertices, b.vertices) {
                            let d = (a - ca) - (c - cb)
                            worstStep = max(worstStep, Double((d.x * d.x + d.y * d.y).squareRoot()))
                        }
                        for (ri, pair) in zip(previous.regionShape, b.regionShape).enumerated() where ri < chamberCount {
                            worstChamberShape = max(worstChamberShape, abs(Double(pair.0 - pair.1)))
                        }
                    }
                    previous = b
                }
                print(String(format: "[prod] %@ %@: step %.1f mm/frame chamber shape jump %.3f lambda max %.2f",
                             shape.rawValue, label, worstStep * 1000, worstChamberShape, worstLambda))
                #expect(worstStep < (label == "retie toStandard" ? 0.15 : 0.06), "\(shape) \(label) per-frame deformation too large")
                #expect(worstChamberShape < 0.35, "\(shape) \(label) chamber shape jump")
                #expect(worstLambda <= LatexLaw.calibrated.lambdaMax, "\(shape) \(label) stretch over lambdaMax")
            }
            if let b = snapshot.balloons.first(where: { $0.id == id }) {
                for (ri, s) in b.regionShape.enumerated() where ri < asset.chambers.count {
                    #expect(abs(Double(s)) <= 0.4, "\(shape) chamber \(ri) did not return to standard")
                }
            }
        }
    }

    /// CollapseResistanceTests.testDensePackOfComplexShapesDoesNotCollapse on the App's World.
    @Test func prodDensePackOfComplexShapesDoesNotCollapse() throws {
        var s = PhysicsSettings()
        s.skinLeakEnabled = false
        s.nozzleLeakEnabled = false
        s.maxBalloonCount = 50
        let p = try ProductionWorld(s, seed: 11, display: board24)
        let shapes: [BalloonShape] = [.round, .heart, .bunny, .notes, .round, .heart, .bunny, .notes]
        for (k, shape) in shapes.enumerated() {
            let center = Vector2(x: 0.7 + Double(k % 4) * 0.35, y: 0.6 + Double(k / 4) * 0.35)
            let id = try p.spawn(shape, at: center)
            try p.world.translate(id: id, by: center - p.body(id).centroid)
            p.world.setVelocity(of: id, .zero)
        }
        for f in 0..<300 {
            let snap = try p.step()
            for b in snap.balloons {
                for (i, v) in b.vertices.enumerated() { #expect(v.x.isFinite && v.y.isFinite, "dense frame \(f) vertex \(i) not finite") }
                #expect(Double(b.lambdaPerVertex.max() ?? 0) <= LatexLaw.calibrated.lambdaMax, "dense frame \(f) stretch over lambdaMax")
                guard let body = p.world.body(of: b.id) else { continue }
                for region in body.regions where !region.isThroat {
                    let target = max(region.targetArea ?? region.standardArea, region.deflatedArea)
                    let ratio = region.area / max(target, 1e-9)
                    #expect(ratio > 0.5, "dense frame \(f) region \(region.name) collapsed to \(ratio) of target")
                }
            }
        }
    }

    /// DeflatedGrabTests: spawn, place, deflate, settle (pinned to the spot each frame).
    /// `pinned: false` is the floor variant: the App's World refuses the reference test's
    /// translation of a standard-size body to centroid height 0.14 m (world_hard_wall_penetration
    /// at external_transport, before any grab), so the body is born above `position` and lands on
    /// the floor under gravity while it deflates.
    private func deflatedSpawn(_ p: ProductionWorld, shape: BalloonShape, at position: Vector2,
                               deflate: Bool, settle: Int = 420, pinned: Bool = true) throws -> BalloonID {
        let id = try p.spawn(shape, at: Vector2(x: position.x, y: max(position.y, pinned ? 0.6 : 0.4)))
        if pinned { try p.world.translate(id: id, by: position - p.body(id).centroid) }
        p.world.setVelocity(of: id, .zero)
        var cmds: [WorldCommand] = [.tieNozzle(id: id)]
        if deflate { cmds.append(.inflate(id: id, mode: .toEmpty, cursor: nil)) }
        for _ in 0..<settle {
            try p.step(cmds)
            cmds = []
            guard pinned else { continue }
            p.world.setVelocity(of: id, .zero)
            try p.world.translate(id: id, by: position - p.body(id).centroid)
        }
        return id
    }

    private func deflatedGrabWorld(gravity: Double) throws -> ProductionWorld {
        var s = PhysicsSettings()
        s.gravity = gravity
        s.skinLeakEnabled = false
        s.nozzleLeakEnabled = false
        return try ProductionWorld(s, seed: 20260918, display: board13)
    }

    /// Two deflated balloons that collide must not be classified as a wrapped pair and pushed apart to one side
    /// (decision 209's fix applies only to an inflated balloon wrapping another with a thin appendage). Formerly the
    /// App-World twin of DeflatedGrabTests.testTwoDeflatedBalloonsAreNotClassifiedAsWrapped, now the only guard (the
    /// reference test was retired on 2026-12-06; its note in DeflatedGrabTests says why). Measured on the reference
    /// construction before the fix (deflated rabbit-cookie onto deflated bunny, 600 frames): 88 wrap hits, centroid
    /// paths 3908.5 / 3396.6 mm, peak centroid speed 5606 mm/s; after it 0 hits.
    @Test func prodTwoDeflatedBalloonsAreNotClassifiedAsWrapped() throws {
        let p = try deflatedGrabWorld(gravity: 0)
        let posB = Vector2(x: 1.15, y: 0.62)
        let posA = Vector2(x: 1.15, y: 1.05)
        let idB = try deflatedSpawn(p, shape: .bunny, at: posB, deflate: true)
        let idA = try deflatedSpawn(p, shape: .rabbitCookie, at: posA, deflate: true)
        for _ in 0..<60 {
            try p.step()
            p.world.setVelocity(of: idA, .zero); p.world.setVelocity(of: idB, .zero)
            try p.world.translate(id: idA, by: posA - p.body(idA).centroid)
            try p.world.translate(id: idB, by: posB - p.body(idB).centroid)
        }
        p.world.setVelocity(of: idA, Vector2(x: 0, y: -0.6))
        ContactSolver.diagnosticCounters = true
        ContactSolver.diagnosticWrapHits = 0
        defer { ContactSolver.diagnosticCounters = false }
        for _ in 0..<300 { try p.step() }
        let hits = ContactSolver.diagnosticWrapHits
        #expect(hits == 0, "two deflated balloons classified as wrapped \(hits) times")
    }

    // EarCaptureTests measures (copied; counting identical to the reference suite).
    private func earContour(_ b: SoftBalloon) -> [Int] {
        var out: [Int] = []
        var v = 0
        for _ in 0..<b.vertexCount {
            out.append(v)
            v = b.nextVertex[v]
            if v == 0 { break }
        }
        return out
    }

    private func earPointInside(_ p: Vector2, _ b: SoftBalloon, _ ring: [Int]) -> Bool {
        var inside = false
        var j = ring.count - 1
        for i in 0..<ring.count {
            let a = b.positions[ring[i]], c = b.positions[ring[j]]
            if (a.y > p.y) != (c.y > p.y) {
                let t = (p.y - a.y) / (c.y - a.y)
                if a.x + t * (c.x - a.x) > p.x { inside = !inside }
            }
            j = i
        }
        return inside
    }

    private func earVerticesInside(_ a: SoftBalloon, _ b: SoftBalloon, _ ringA: [Int], _ ringB: [Int]) -> Int {
        ringA.reduce(0) { $0 + (earPointInside(a.positions[$1], b, ringB) ? 1 : 0) }
    }

    private func earCrossPairs(_ a: SoftBalloon, _ b: SoftBalloon, _ ringA: [Int], _ ringB: [Int]) -> Int {
        var n = 0
        for i in 0..<ringA.count {
            let p1 = a.positions[ringA[i]], p2 = a.positions[ringA[(i + 1) % ringA.count]]
            for j in 0..<ringB.count {
                let q1 = b.positions[ringB[j]], q2 = b.positions[ringB[(j + 1) % ringB.count]]
                if PolygonMath.segmentsIntersect(p1, p2, q1, q2) { n += 1 }
            }
        }
        return n
    }

    /// EarCaptureTests.runEarImpact(shape:deflated: true, speed:settle:frames:) on the App's World:
    /// positioned births at the homes, the same pinned deflate-and-settle, then the other body is
    /// launched at the bunny's right ear tip. The reference tip vertex 34 belongs to the
    /// Resources/meshes bunny; here the tip is the NC7 bunny vertex farthest along the reference
    /// tip's direction (as WallGapCertificateReproTests.productionEar). Returns (inside, cross)
    /// after `frames` impact frames and at every multiple of 100 frames before it.
    private func prodEarImpact(shape: BalloonShape, speed: Double, settle: Int, frames: Int) throws
        -> (inside: Int, cross: Int, checkpoints: [(frame: Int, inside: Int, cross: Int)]) {
        var settings = PhysicsSettings()
        settings.gravity = 0
        settings.skinLeakEnabled = false
        settings.nozzleLeakEnabled = false
        let p = try ProductionWorld(settings, seed: 20260918, display: board13)
        let bunnyHome = Vector2(x: 1.15, y: 0.62), otherHome = Vector2(x: 1.95, y: 1.25)
        let bunnyID = try p.spawn(.bunny, at: bunnyHome)
        let otherID = try p.spawn(shape, at: otherHome)
        var prep: [WorldCommand] = [.tieNozzle(id: bunnyID), .tieNozzle(id: otherID), .inflate(id: otherID, mode: .toEmpty, cursor: nil)]
        for _ in 0..<settle {
            try p.step(prep)
            prep = []
            p.world.setVelocity(of: bunnyID, .zero)
            p.world.setVelocity(of: otherID, .zero)
            try p.world.translate(id: bunnyID, by: bunnyHome - p.body(bunnyID).centroid)
            try p.world.translate(id: otherID, by: otherHome - p.body(otherID).centroid)
        }
        func meanOf(_ q: [Vector2]) -> Vector2 { q.reduce(.zero, +) * (1 / Double(q.count)) }
        let ref = try BalloonMeshAsset.load(Data(contentsOf: ProductionWorld.resources
            .appendingPathComponent("meshes/bunny.balloonmesh"))).keyframes.standard
        let refDir = (ref[34] - meanOf(ref)).normalized(or: Vector2(x: 0, y: 1))
        let nc7 = try #require(p.asset(.bunny)).keyframes.standard
        let nc7Mean = meanOf(nc7)
        let tipVertex = try #require(nc7.indices.max { (nc7[$0] - nc7Mean).dot(refDir) < (nc7[$1] - nc7Mean).dot(refDir) })
        let bun = try p.body(bunnyID), oth = try p.body(otherID)
        let tip = bun.positions[tipVertex]
        let dir = (bun.centroid - tip).normalized(or: Vector2(x: 0, y: -1))
        let box = oth.boundingBox
        let reach = (box.width * box.width + box.height * box.height).squareRoot() * 0.5 + 0.02
        try p.world.translate(id: otherID, by: (tip - dir * reach) - oth.centroid)
        p.world.setVelocity(of: otherID, dir * speed)
        func measure() throws -> (inside: Int, cross: Int) {
            let bun = try p.body(bunnyID), oth = try p.body(otherID)
            let ringB = earContour(bun), ringO = earContour(oth)
            return (earVerticesInside(oth, bun, ringO, ringB) + earVerticesInside(bun, oth, ringB, ringO),
                    earCrossPairs(oth, bun, ringO, ringB))
        }
        var checkpoints: [(frame: Int, inside: Int, cross: Int)] = []
        for f in 1...frames {
            try p.step()
            if f % 100 == 0 { let m = try measure(); checkpoints.append((f, m.inside, m.cross)) }
        }
        let m = try measure()
        return (m.inside, m.cross, checkpoints)
    }

    /// EarCaptureTests.testDeflatedBalloonHittingBunnyEarSeparates on the App's World, its
    /// product twin: a deflated balloon (rabbit-cookie, 1.2 m/s) hitting a bunny's ear must come
    /// free, with no vertex left inside the other body's contour and no truly crossing edge pair
    /// after 600 frames, and still none in a fresh 900-frame run (not a borderline pass).
    @Test func prodDeflatedBalloonHittingBunnyEarSeparates() throws {
        let r = try prodEarImpact(shape: .rabbitCookie, speed: 1.20, settle: 300, frames: 600)
        #expect(r.inside == 0, "vertices still inside the other contour after 600 frames")
        #expect(r.cross == 0, "edge pairs still crossing after 600 frames")
        let later = try prodEarImpact(shape: .rabbitCookie, speed: 1.20, settle: 300, frames: 900)
        print("[prod] ear 600: inside \(r.inside) cross \(r.cross); 900-frame run: "
              + later.checkpoints.map { "\($0.frame):(\($0.inside),\($0.cross))" }.joined(separator: " "))
        #expect(later.inside == 0, "vertices inside the other contour again after 900 frames")
        #expect(later.cross == 0, "edge pairs crossing again after 900 frames")
    }

    // DeflatedIdleStabilityTests helpers (same measures as the reference suite).
    private func deformationVelocityRMS(_ body: SoftBalloon) -> Double {
        let (_, centerVelocity, omega) = body.rigidVelocity()
        let totalMass = body.masses.reduce(0, +)
        guard totalMass > 1e-12 else { return 0 }
        var sum = 0.0
        for i in body.positions.indices {
            let r = body.positions[i] - body.centroid
            let residual = body.velocities[i] - (centerVelocity + Vector2(x: -omega * r.y, y: omega * r.x))
            sum += body.masses[i] * residual.dot(residual)
        }
        return (sum / totalMass).squareRoot()
    }

    private func alignedDisplacement(_ positions: [Vector2], reference: [Vector2], masses: [Double]) -> [Vector2] {
        let totalMass = masses.reduce(0, +)
        guard positions.count == reference.count, positions.count == masses.count, totalMass > 1e-12 else { return [] }
        var currentCenter = Vector2.zero, referenceCenter = Vector2.zero
        for i in positions.indices {
            currentCenter += positions[i] * masses[i]
            referenceCenter += reference[i] * masses[i]
        }
        currentCenter *= 1.0 / totalMass
        referenceCenter *= 1.0 / totalMass
        var cross = 0.0, dot = 0.0
        for i in positions.indices {
            let p = positions[i] - currentCenter, q = reference[i] - referenceCenter
            cross += masses[i] * (q.x * p.y - q.y * p.x)
            dot += masses[i] * q.dot(p)
        }
        let angle = atan2(cross, dot)
        let c = cos(angle), s = sin(angle)
        var displacement = Array(repeating: Vector2.zero, count: positions.count)
        var mean = Vector2.zero
        for i in positions.indices {
            let p = positions[i] - currentCenter
            displacement[i] = referenceCenter + Vector2(x: c * p.x + s * p.y, y: -s * p.x + c * p.y) - reference[i]
            mean += displacement[i] * masses[i]
        }
        mean *= 1.0 / totalMass
        return displacement.map { $0 - mean }
    }

    private func weightedRMS(_ values: [Vector2], masses: [Double]) -> Double {
        let totalMass = masses.reduce(0, +)
        guard totalMass > 1e-12 else { return 0 }
        return (zip(values, masses).reduce(0) { $0 + $1.1 * $1.0.dot($1.0) } / totalMass).squareRoot()
    }

    private func idleWorld(_ shape: BalloonShape) throws -> (ProductionWorld, BalloonID) {
        var settings = PhysicsSettings()
        settings.gravity = 0
        settings.skinLeakEnabled = false
        settings.nozzleLeakEnabled = false
        let p = try ProductionWorld(settings, seed: 7, display: board13)
        let target = Vector2(x: 1.15, y: 0.75)
        let id = try p.spawn(shape, at: target)
        try p.world.translate(id: id, by: target - p.body(id).centroid)
        p.world.setVelocity(of: id, .zero)
        for frame in 1...240 { try p.step(frame == 1 ? [.tieNozzle(id: id)] : []) }
        for frame in 1...480 { try p.step(frame == 1 ? [.inflate(id: id, mode: .toEmpty, cursor: nil)] : []) }
        return (p, id)
    }

    /// DeflatedIdleStabilityTests.testDeflatedIdleStability on the App's World.
    @Test func prodDeflatedIdleStability() throws {
        for shape in [BalloonShape.treble, .notes] {
            let (p, id) = try idleWorld(shape)
            var reference: [Vector2]?, previous: [Vector2]?, previousPrevious: [Vector2]?
            var maxVelocity = 0.0, maxSecondDifference = 0.0
            for _ in 1...600 {
                try p.step()
                let body = try p.body(id)
                maxVelocity = max(maxVelocity, deformationVelocityRMS(body))
                if reference == nil { reference = body.positions }
                let displacement = alignedDisplacement(body.positions, reference: reference!, masses: body.masses)
                if let previous, let previousPrevious {
                    let second = zip(displacement, zip(previous, previousPrevious)).map { $0.0 - $0.1.0 * 2 + $0.1.1 }
                    maxSecondDifference = max(maxSecondDifference, weightedRMS(second, masses: body.masses))
                }
                previousPrevious = previous
                previous = displacement
            }
            print("[prod C2] \(shape.rawValue) deformation velocity RMS peak \(maxVelocity) m/s, second difference RMS peak \(maxSecondDifference) m")
            #expect(maxVelocity < 0.002, "\(shape.rawValue) idle deformation velocity RMS peak \(maxVelocity) m/s")
            #expect(maxSecondDifference < 0.0001, "\(shape.rawValue) idle second difference RMS peak \(maxSecondDifference) m")
        }
    }

    /// DeflatedIdleStabilityTests.testDeflatedReinflateRecovery on the App's World.
    ///
    /// The idle deformation rate is measured from the frame-to-frame vertex displacement with the rigid
    /// motion removed (what is drawn), not from `body.velocities`. (2026-12-05, known-issue review,
    /// docs/reviews/known-issues-20261205.md: on this World the reinflated treble falls asleep after about 60
    /// idle frames and the notes after about 20; `PhysicsWorld.commitIdleSleep` freezes the positions but
    /// leaves the last velocity array in place. That stale array read 5.3 mm/s deformation RMS, a constant
    /// from about frame 50 to frame 1200, while the drawn vertices did not move at all; awake, before sleeping,
    /// the displacement-derived rate is 0.07 to 0.25 mm/s. The sleep rule itself is displacement-based
    /// (`sleepMaxSpeed`, "Frame-to-frame vertex speed"). The 5 mm/s bound is unchanged.)
    @Test func prodDeflatedReinflateRecovery() throws {
        for shape in [BalloonShape.treble, .notes] {
            let (p, id) = try idleWorld(shape)
            for _ in 1...300 { try p.step() }
            for frame in 1...480 { try p.step(frame == 1 ? [.inflate(id: id, mode: .toStandard, cursor: nil)] : []) }
            var crossingFrames = 0, maxVelocity = 0.0
            var previous = try p.body(id).positions
            for _ in 1...600 {
                try p.step()
                let body = try p.body(id)
                if body.hasTrueSelfIntersection() { crossingFrames += 1 }
                let frameMove = alignedDisplacement(body.positions, reference: previous, masses: body.masses)
                maxVelocity = max(maxVelocity, weightedRMS(frameMove, masses: body.masses) * 60.0)
                previous = body.positions
            }
            let body = try p.body(id)
            var area = 0.0, standard = 0.0
            for region in body.regions where !region.isThroat { area += max(region.area, 0); standard += max(region.standardArea, 0) }
            let ratio = standard > 1e-12 ? area / standard : 0
            print("[prod C2] \(shape.rawValue) after reinflate: displacement-derived deformation RMS peak \(maxVelocity) m/s")
            #expect(crossingFrames == 0, "\(shape.rawValue) \(crossingFrames) of 600 idle frames after reinflate self-intersect")
            #expect(ratio >= 0.999, "\(shape.rawValue) chamber area ratio after reinflate \(ratio)")
            #expect(maxVelocity < 0.005, "\(shape.rawValue) idle deformation velocity RMS peak after reinflate \(maxVelocity) m/s")
        }
    }

    // LiquidCommandTests helpers.
    private func liquidWorld(shape: BalloonShape, gravity: Bool = false,
                             configure: ((inout PhysicsSettings) -> Void)? = nil) throws -> (ProductionWorld, BalloonID) {
        var settings = PhysicsSettings()
        settings.gravity = gravity ? PhysicsConstants.standardGravity : 0
        settings.skinLeakEnabled = false
        settings.nozzleLeakEnabled = false
        settings.overInflationRecoverySlider = 0
        configure?(&settings)
        let p = try ProductionWorld(settings, seed: 20260919, display: board13)
        let id = try p.spawn(shape, at: board13.frame.center)
        try p.step([.tieNozzle(id: id)])
        for _ in 0..<60 { try p.step() }
        return (p, id)
    }

    private func run(_ p: ProductionWorld, seconds: Double, commands: [WorldCommand] = []) throws {
        var pending = commands
        for _ in 0..<max(Int((seconds * 60).rounded()), 1) { try p.step(pending); pending = [] }
    }

    private func targetGeometricVolume(_ p: ProductionWorld, _ id: BalloonID) throws -> Double {
        let body = try p.body(id), gas = try p.gas(id)
        var total = 0.0
        for ci in gas.chamberIndices {
            let region = body.regions[ci]
            total += region.volume(area: region.deflatedArea * region.lambdaStd * region.lambdaStd)
        }
        return total
    }

    /// The App refuses setGas(.liquidWater) ("replacing existing contents with water is not
    /// implemented"), and filling an emptied body to standard with water throws capacityExceeded
    /// here; the App's own water fixture adds water as single puffs (setNextGas(.liquidWater) +
    /// inflate .once) on the air balloon. Used where the reference test replaces the contents with
    /// water, so these bodies hold air and water.
    /// Each puff first passes the App's admission check (R141OwnedAppRuntime runs
    /// validateSharedWaterInput before accepting a water inflate), so a refusal there is a
    /// refused command in the App, and anything thrown afterwards is a failed frame.
    enum WaterRoute: Error { case admissionRefused(String), frameFailed(String) }
    static func addWater(_ p: ProductionWorld, _ id: BalloonID, puffs: Int = 3) throws {
        for k in 0..<puffs {
            do { try p.world.validateSharedWaterInput(balloonID: id) }
            catch { throw WaterRoute.admissionRefused("puff \(k): \(error)") }
            do {
                try p.step([.setNextGas(species: .liquidWater), .inflate(id: id, mode: .once, cursor: nil)])
                for _ in 0..<59 { try p.step() }
            } catch { throw WaterRoute.frameFailed("puff \(k): \(error)") }
        }
        print("[prod] water fill: liquid \(try p.gas(id).totalLiquidVolume) m^3, moles \(try p.gas(id).totalMoles)")
    }
    private func fillWithWater(_ p: ProductionWorld, _ id: BalloonID) throws { try Self.addWater(p, id) }

    /// LiquidCommandTests.testFullDeflateEmptiesMultiChamberWater on the App's World
    /// (the App's Donut is the general single-cavity Donut; water by the App's fill route).
    /// (Known issue until waterfix 2026-12-05: the first water puff into the Donut threw intersectingBoundary in the
    /// frame after admission accepted it; the wet cavity now resolves local folds.)
    @Test func prodFullDeflateEmptiesMultiChamberWater() throws {
        let (p, id) = try liquidWorld(shape: .donut, gravity: true)
        try fillWithWater(p, id)
        #expect(try p.gas(id).totalLiquidVolume > 0)
        let standardVolume = try p.gas(id).standardVolume
        try run(p, seconds: 4.0, commands: [.inflate(id: id, mode: .toEmpty, cursor: nil)])
        let gas = try p.gas(id)
        #expect(gas.totalLiquidVolume < (standardVolume * 1e-3), "water left after a full deflate")
        #expect(gas.totalMoles < (gas.standardMoles * 1e-3), "gas left after a full deflate")
    }

    /// LiquidCommandTests.testFullDeflateCancelsPendingWaterPuff on the App's World.
    @Test func prodFullDeflateCancelsPendingWaterPuff() throws {
        let (p, id) = try liquidWorld(shape: .round) { $0.singlePuffSmoothingDuration = 2.0 }
        try run(p, seconds: 3.0, commands: [.setNextGas(species: .liquidWater),
                                            .inflate(id: id, mode: .once, cursor: nil),
                                            .inflate(id: id, mode: .toEmpty, cursor: nil)])
        let standardVolume = try targetGeometricVolume(p, id)
        let gas = try p.gas(id)
        #expect(gas.totalLiquidVolume < (standardVolume * 1e-3), "the pending water puff survived a full deflate")
        #expect(gas.totalMoles < (gas.standardMoles * 1e-3), "gas left after a full deflate")
    }

    /// LiquidCommandTests.testWaterPuffAfterFullDeflateStillWorks on the App's World.
    /// (Known issue until waterfix 2026-12-05: the wet model held no water at zero capacity; the water now holds its
    /// own volume, so the emptied body takes the puff.)
    @Test func prodWaterPuffAfterFullDeflateStillWorks() throws {
        let (p, id) = try liquidWorld(shape: .round)
        try fillWithWater(p, id)
        #expect(try p.gas(id).totalLiquidVolume > 0)
        try run(p, seconds: 2.0, commands: [.inflate(id: id, mode: .toEmpty, cursor: nil)])
        #expect(try p.gas(id).totalLiquidVolume < p.world.settings.singleInflateVolume * 0.05, "water left after a full deflate")
        let puff = p.world.settings.singleInflateVolume
        let before = try p.gas(id).totalLiquidVolume
        try Self.addWater(p, id, puffs: 1)
        let liquid = try p.gas(id).totalLiquidVolume - before
        #expect(abs(liquid - puff) <= puff * 0.05, "a new water puff after a full deflate did not take effect (\(liquid) vs \(puff))")
    }

    // LiquidCommandTests.testFullDeflateEmptiesChamberThatReceivesTransferredWater has no variant: it
    // needs water moving between chambers, and every family the App registers (NC7 five, general
    // single-cavity Donut, approved Treble) has a single chamber on this World.

    // NeckRootStretchTests / NozzleSqueezeTests helpers.
    private func squeezeSettings() -> PhysicsSettings {
        var s = PhysicsSettings()
        s.maxBalloonCount = 4
        s.skinLeakEnabled = false
        s.nozzleLeakEnabled = false
        s.retreatBehindEnabled = false
        s.retreatFrontEnabled = false
        s.maxSqueezeSlider = 100
        s.maxAreaDeficitSlider = 100
        s.maxBalloonSqueezeSlider = 100
        return s
    }

    private func mainChamberArea(_ body: SoftBalloon) -> Double {
        var best = -Double.infinity, area = 0.0
        for r in body.regions where !r.isThroat && r.standardArea > best { best = r.standardArea; area = r.area }
        return area
    }

    /// Born, fallen to the floor, centred, settled (NozzleSqueezeTests.settledWorld).
    private func settledRound(_ p: ProductionWorld, shape: BalloonShape = .round) throws -> BalloonID {
        let id = try p.spawn(shape, at: board13.frame.center)
        for _ in 0..<240 { try p.step() }
        let box = try p.body(id).boundingBox
        let f = board13.frame
        try p.world.translate(id: id, by: Vector2(x: f.minX + f.width / 2 - (box.minX + box.width / 2), y: 0))
        p.world.setVelocity(of: id, .zero)
        for _ in 0..<180 { try p.step() }
        return id
    }

    /// Window grows down from the top, proportional control on the main chamber area ratio.
    private func pressFromTop(_ p: ProductionWorld, _ id: BalloonID, to target: Double,
                              sample: (Int, SoftBalloon) -> Void) throws -> (ratio: Double, base: Double) {
        let f = board13.frame
        var baseArea = 0.0
        for _ in 0..<60 { try p.step(); baseArea += mainChamberArea(try p.body(id)) }
        baseArea /= 60
        var edge = try p.body(id).boundingBox.maxY + 0.02
        var previous: BoardRect? = nil
        let maxStep = (200.0 / 642.86) / 60.0
        var ratio = 1.0
        for k in 0..<630 {
            let rect = BoardRect(x: f.minX, y: edge, width: f.width, height: Swift.max(f.maxY - edge, 0.001))
            let v = previous.map { Vector2(x: 0, y: (rect.minY - $0.minY) * 60) } ?? Vector2.zero
            let window = WindowObstacle(id: 900, frame: rect, previousFrame: previous, velocity: v,
                                        layer: .normal, cornerRadius: 0.0012)
            previous = rect
            try p.step([], p.obstacles([window], timestamp: Double(k) / 60.0))
            let body = try p.body(id)
            ratio = mainChamberArea(body) / Swift.max(baseArea, 1e-18)
            sample(k, body)
            if k < 480 {
                edge -= Swift.max(-maxStep, Swift.min(maxStep, 0.05 * (ratio - target)))
                edge = Swift.max(edge, f.minY + 0.010)
            }
        }
        return (ratio, baseArea)
    }

    /// NeckRootStretchTests.testWindowPressDoesNotStretchNeckRootPastLambdaMax on the App's World.
    @Test func prodWindowPressDoesNotStretchNeckRootPastLambdaMax() throws {
        let settings = squeezeSettings()
        let p = try ProductionWorld(settings, seed: 20260917, display: board13)
        let asset = try #require(p.asset(.round))
        let id = try settledRound(p)
        let body0 = try p.body(id)
        try #require(body0.vertexCount == asset.vertexCount, "App round body does not match its asset's vertex count")
        let n = body0.vertexCount
        let lipA = asset.nozzle.lips[0], lipB = asset.nozzle.lips[1]
        var set = Set<Int>()
        for j in 0...4 { set.insert(((lipA - j) % n + n) % n); set.insert(((lipB + j) % n + n) % n) }
        let neckEdges = (0..<n).filter { set.contains($0) && set.contains(body0.nextVertex[$0]) }
        #expect(!neckEdges.isEmpty, "neck-root edge set is empty")
        let lambdaMax = settings.latex.law.lambdaMax
        var peak = 0.0
        let (held, _) = try pressFromTop(p, id, to: 0.95) { k, body in
            if k >= 120 { for e in neckEdges { peak = Swift.max(peak, body.edgeLength(e) / body.restEdgeLengths[e]) } }
        }
        #expect(abs(held - 0.95) <= 0.01, "window did not hold the main chamber at the target area ratio (\(held))")
        #expect(peak <= (lambdaMax * 1.001), Comment(rawValue: String(format: "neck-root edge lambda peak %.3f over lambdaMax %.3f (ratio %.4f)", peak, lambdaMax, held)))
    }

    /// NozzleSqueezeTests.testKnotWidthDoesNotFollowFlaredNeckRoot on the App's World.
    @Test func prodKnotWidthDoesNotFollowFlaredNeckRoot() throws {
        let p = try ProductionWorld(squeezeSettings(), seed: 20260918, display: board13)
        let asset = try #require(p.asset(.round))
        let id = try settledRound(p)
        let body0 = try p.body(id)
        try #require(body0.vertexCount == asset.vertexCount, "App round body does not match its asset's vertex count")
        let kA = asset.nozzle.knot[0], kB = asset.nozzle.knot[1]
        let free = body0.positions[kA].distance(to: body0.positions[kB])
        #expect(free > (1e-4), "free knot width unreadable")
        var peak = 0.0
        let (ratio, _) = try pressFromTop(p, id, to: 0.90) { k, b in
            if k >= 570 { peak = Swift.max(peak, b.positions[kA].distance(to: b.positions[kB])) }
        }
        #expect(abs(ratio - 0.90) <= 0.02, "window did not hold the main chamber at the target area ratio (\(ratio))")
        #expect((peak / free) <= 1.40, Comment(rawValue: String(format: "knot width %.2f mm -> %.2f mm (+%.0f%%)", free * 1000, peak * 1000, (peak / free - 1) * 100)))
    }

    /// NozzleSqueezeTests.testBeyondKnotEdgesDoNotStretchUnderSqueeze on the App's World (第2条下半：
    /// 结口之后那一小片不膨胀). Moved 2026-12-05: the reference twin's moving-window press hits
    /// unsupported_moving_window. The caps are the App heart asset's standard/max keyframe edge lengths.
    @Test func prodBeyondKnotEdgesDoNotStretchUnderSqueeze() throws {
        let p = try ProductionWorld(squeezeSettings(), seed: 20260918, display: board13)
        let asset = try #require(p.asset(.heart))
        let id = try settledRound(p, shape: .heart)
        try #require(try p.body(id).vertexCount == asset.vertexCount, "App heart body does not match its asset's vertex count")
        let kf = asset.keyframes
        let kA = asset.nozzle.knot[0], kB = asset.nozzle.knot[1]
        let lA = asset.nozzle.lips[0], lB = asset.nozzle.lips[1]
        let pairs = [(kA, lA), (lA, lB), (lB, kB)]
        func cap(_ a: Int, _ b: Int) -> Double {
            Swift.max(kf.standard[a].distance(to: kf.standard[b]), kf.max[a].distance(to: kf.max[b]))
        }
        var worst = 0.0, worstPair = 0
        let (ratio, _) = try pressFromTop(p, id, to: 0.90) { k, b in
            guard k >= 570 else { return }
            for (i, pair) in pairs.enumerated() {
                let r = b.positions[pair.0].distance(to: b.positions[pair.1]) / Swift.max(cap(pair.0, pair.1), 1e-12)
                if r > worst { worst = r; worstPair = i }
            }
        }
        #expect(abs(ratio - 0.90) <= 0.02, "window did not hold the main chamber at the target area ratio (\(ratio))")
        // 封顶余量 `knotBeyondAllowance` = 1.02，投影是半步收回加三轮扫掠，留到 1.10 当判据。
        #expect(worst <= 1.10, Comment(rawValue: String(format: "beyond-knot edge %d stretched to %.2f x its keyframe cap", worstPair, worst)))
    }

    /// NozzleSqueezeTests.testNozzleAgainstWallDoesNotOscillate on the App's World.
    ///
    /// The tip is measured once the balloon has come to rest against the wall: 600 frames after the
    /// translate, then 600 frames. (2026-12-05, known-issue review, docs/reviews/known-issues-20261205.md: on
    /// this World the translated body still travels about 180 mm and lands near frame 270, so the old 300-frame
    /// wait put the landing bounce into the window, 5.4 mm. The full series decays monotonically: the tip's
    /// distance from its final pose is 4.9 mm at frame 300, 0.29 mm at 420, 0.018 mm at 540, and the body is
    /// still and asleep from frame 566 to 1500. A self-sustained nozzle oscillation keeps the vertices above
    /// `sleepMaxSpeed`, keeps the body awake and shows in this window. The 5 mm bound is unchanged.)
    @Test func prodNozzleAgainstWallDoesNotOscillate() throws {
        let p = try ProductionWorld(squeezeSettings(), seed: 20260918, display: board13)
        let asset = try #require(p.asset(.round))
        let id = try p.spawn(.round, at: board13.frame.center)
        for _ in 0..<240 { try p.step() }
        let body = try p.body(id)
        var c = Vector2.zero
        for q in body.positions { c += q }
        c *= 1.0 / Double(body.vertexCount)
        let cs = Foundation.cos(-Double.pi / 2), sn = Foundation.sin(-Double.pi / 2)
        try body.beginExplicitRebuild(reason: "nozzle_wall_orientation_setup")
        body.setPositions(body.positions.map { q in
            let d = q - c
            return Vector2(x: c.x + cs * d.x - sn * d.y, y: c.y + sn * d.x + cs * d.y)
        }, resetVelocity: true)
        try body.sealColdProvenance(reason: "nozzle_wall_orientation_setup")
        for _ in 0..<60 { try p.step() }
        let box = try p.body(id).boundingBox
        let f = board13.frame
        try p.world.translate(id: id, by: Vector2(x: f.minX + 0.002 - box.minX, y: f.minY + 0.002 - box.minY))
        p.world.setVelocity(of: id, .zero)
        for _ in 0..<600 { try p.step() }
        let lA = asset.nozzle.lips[0], lB = asset.nozzle.lips[1]
        var samples: [Vector2] = []
        for _ in 0..<600 {
            try p.step()
            let b = try p.body(id)
            var cc = Vector2.zero
            for q in b.positions { cc += q }
            cc *= 1.0 / Double(b.vertexCount)
            samples.append((b.positions[lA] + b.positions[lB]) * 0.5 - cc)
        }
        var mean = Vector2.zero
        for s in samples { mean += s }
        mean *= 1.0 / Double(samples.count)
        let peakToPeak = samples.map { ($0 - mean).length }.max() ?? 0
        #expect((peakToPeak * 1000) <= 5.0, "\(String(format: "nozzle tip peak-to-peak %.2f mm relative to the centre", peakToPeak * 1000))")
    }

    // MARK: - 2. grabbing a balloon resting on the floor

    /// DeflatedGrabTests.testDeflatedBalloonOnFloorFollowsTheCursor on the App's World.
    @Test func prodDeflatedBalloonOnFloorFollowsTheCursor() throws {
        for shape in [BalloonShape.bunny, .donut, .notes] {
            let p = try deflatedGrabWorld(gravity: PhysicsConstants.standardGravity)
            let id = try deflatedSpawn(p, shape: shape, at: Vector2(x: 0.7, y: 0.14), deflate: true, pinned: false)
            #expect(try p.body(id).boundingBox.minY < 0.01, "\(shape.rawValue) is not resting on the floor")
            for _ in 0..<120 { try p.step() }
            var point = try p.body(id).centroid
            var cmds: [WorldCommand] = [.grabBegin(id: id, worldPoint: point)]
            for _ in 0..<30 { try p.step(cmds); cmds = [] }
            let start = try p.body(id).centroid
            let travel = 0.3, frames = 60
            for _ in 0..<frames {
                point = point + Vector2(x: travel / Double(frames), y: 0)
                try p.step([.grabMove(worldPoint: point)])
            }
            let moved = (try p.body(id).centroid - start).x
            #expect((moved / travel) > 0.5, "\(shape.rawValue) deflated on the floor does not follow: ratio \(moved / travel)")
            try p.step([.grabEnd])
        }
    }

    /// WaterGrabTests.followRatio on the App's World.
    private func waterFollowRatio(shape: BalloonShape, liquid: Bool) throws -> Double {
        var settings = PhysicsSettings()
        settings.gravity = PhysicsConstants.standardGravity
        settings.skinLeakEnabled = false
        settings.nozzleLeakEnabled = false
        let p = try ProductionWorld(settings, seed: 20260918, display: board13)
        let startPosition = Vector2(x: 0.7, y: 0.14)
        let id = try p.spawn(shape, at: Vector2(x: 0.7, y: liquid ? 0.4 : 0.75))
        if liquid {
            // The App refuses setGas(.liquidWater) ("replacing existing contents with water is
            // not implemented"); its water route is setNextGas(.liquidWater) + inflate .once puffs
            // (see addWater). The pinned translation to centroid height
            // 0.14 m is refused for the taller families (world_hard_wall_penetration at
            // external_transport), so the body lands on the floor under gravity instead.
            try p.step([.tieNozzle(id: id)])
            for _ in 0..<59 { try p.step() }
            try Self.addWater(p, id)
            for _ in 0..<180 { try p.step() }
            print("[prod] water \(shape.rawValue) liquid \(try p.gas(id).totalLiquidVolume) m^3, moles \(try p.gas(id).totalMoles), minY \(try p.body(id).boundingBox.minY)")
            #expect(try p.gas(id).totalLiquidVolume > 0, "\(shape.rawValue) holds no water")
        } else {
            try p.world.translate(id: id, by: startPosition - p.body(id).centroid)
            p.world.setVelocity(of: id, .zero)
            var commands: [WorldCommand] = [.tieNozzle(id: id)]
            for _ in 0..<420 {
                try p.step(commands)
                commands = []
                p.world.setVelocity(of: id, .zero)
                try p.world.translate(id: id, by: startPosition - p.body(id).centroid)
            }
        }
        for _ in 0..<120 { try p.step() }
        var commands: [WorldCommand]
        var cursor = try p.body(id).centroid
        commands = [.grabBegin(id: id, worldPoint: cursor)]
        for _ in 0..<30 { try p.step(commands); commands = [] }
        let centroidStart = try p.body(id).centroid
        let travel = 0.3
        for _ in 0..<60 {
            cursor += Vector2(x: travel / 60.0, y: 0)
            try p.step([.grabMove(worldPoint: cursor)])
        }
        let ratio = (try p.body(id).centroid - centroidStart).x / travel
        try p.step([.grabEnd])
        return ratio
    }

    /// WaterGrabTests.testAllWaterBalloonsFollowCursorAtDefaultGrabLimit on the App's World.
    /// (Known issue until waterfix 2026-12-05: water puffs into Heart, Round, Notes and Treble threw
    /// intersectingBoundary in the frame after admission accepted them; the wet cavity now resolves local folds.)
    @Test func prodAllWaterBalloonsFollowCursorAtDefaultGrabLimit() throws {
        for shape in [BalloonShape.bunny, .rabbitCookie, .heart, .round, .donut, .notes, .treble] {
            let ratio: Double
            do { ratio = try waterFollowRatio(shape: shape, liquid: true) }
            catch { Issue.record("\(shape.rawValue): \(error)"); continue }
            print("[prod] water \(shape.rawValue) follow ratio \(ratio)")
            #expect(ratio >= 0.3, "\(shape.rawValue) water balloon follow ratio \(ratio) below 0.3")
        }
    }

    /// WaterGrabTests.testDryAirGrabIsUnchangedByWeightScaling on the App's World.
    @Test func prodDryAirGrabIsUnchangedByWeightScaling() throws {
        let original = PhysicsWorld.grabMaxForceWeightMultiple
        defer { PhysicsWorld.grabMaxForceWeightMultiple = original }
        PhysicsWorld.grabMaxForceWeightMultiple = 0
        let disabled = try waterFollowRatio(shape: .round, liquid: false)
        PhysicsWorld.grabMaxForceWeightMultiple = 1
        let enabled = try waterFollowRatio(shape: .round, liquid: false)
        #expect(disabled > 0.8, "dry air grab does not follow the cursor (\(disabled))")
        #expect(abs(enabled - disabled) <= 1e-12, "weight multiple changed a dry air grab (\(disabled) vs \(enabled))")
    }

    // MARK: - 3. behaviour changes

    /// SpawnFitTests.testRoundWithNoRoomUnderAWindowRetreatsUnsquashedAndReturns on the App's World:
    /// a round born under a centred window covering 0.8 of the screen. `appPlacement` births it where
    /// the App's birth normalization puts it; otherwise it is born at the screen centre in the normal
    /// layer (under the window, as the reference grid scan puts it).
    /// Current requirement: v1 max squeeze, Q64 "fully covered also retreats", user 2026-10-30
    /// "covered triggers retreat directly" (superseding decision 169). The 79 mm margin cannot hold the
    /// 281 mm round within the default max squeeze, so it must end behind (or be born behind) unsquashed
    /// and return to the normal layer once the window leaves.
    @Test(arguments: [true, false])
    func prodRoundWithNoRoomUnderAWindowRetreatsUnsquashedAndReturns(appPlacement: Bool) throws {
        let board = board13.frame
        let side = 0.8.squareRoot()
        let w = board.width * side, h = board.height * side
        var win = WindowObstacle(id: 1, frame: BoardRect(x: (board.width - w) / 2, y: (board.height - h) / 2, width: w, height: h),
                                 velocity: .zero, layer: .normal, cornerRadius: 0.01)
        win.previousFrame = win.frame
        var settings = PhysicsSettings()
        settings.maxBalloonCount = 8
        let p = try ProductionWorld(settings, seed: 7, display: board13, windows: [win])
        let obstacles = p.obstacles([win])
        let births = appPlacement ? p.appBirths(.round, count: 1, obstacles: obstacles) : [p.birth(.round, at: board.center)]
        if let first = births.first, case let .positionedBirth(_, _, _, placement) = first {
            print("[prod] no-room round birth (appPlacement \(appPlacement)) at \(placement.position) layer \(placement.layer)")
        }
        var s = try p.step(births, obstacles)
        var guardCount = 0
        while s.balloons.isEmpty && guardCount < 8 { s = try p.step([], obstacles); guardCount += 1 }
        let id = try #require(s.balloons.first?.id)
        var worstDeficit = try p.body(id).standardAreaDeficit()
        for _ in 0..<120 {
            s = try p.step([], obstacles)
            worstDeficit = max(worstDeficit, try p.body(id).standardAreaDeficit())
        }
        print("[prod] no-room round (appPlacement \(appPlacement)): layer \(s.balloons.first!.layer), worst deficit \(worstDeficit)")
        #expect(s.balloons.first?.layer == .behind, "a round with no room under the window did not end behind (\(String(describing: s.balloons.first?.layer)))")
        #expect(worstDeficit < 0.02, "it was squashed on the way (worst area deficit \(worstDeficit))")
        let clear = p.obstacles([], timestamp: 10)
        var back = -1
        for f in 0..<60 {
            s = try p.step([], clear)
            if s.balloons.first?.layer == .normal { back = f; break }
        }
        #expect(back >= 0, "not back in the normal layer 60 frames after the window left")
    }

    private func worldTestsWorld(_ configure: (inout PhysicsSettings) -> Void) throws -> ProductionWorld {
        var s = PhysicsSettings()
        s.maxBalloonCount = 200
        configure(&s)
        return try ProductionWorld(s, seed: 1, display: board24)
    }

    /// WorldTests.testSingleDeepSampleDoesNotImmediatelyRetreat on the App's World.
    @Test func prodSingleDeepSampleDoesNotImmediatelyRetreat() throws {
        let p = try worldTestsWorld { $0.maxSqueezeSlider = 0 }
        let center = Vector2(x: 1.2, y: 0.8)
        let id = try p.spawn(.round, at: center)
        try p.world.translate(id: id, by: center - p.body(id).centroid)
        p.world.setVelocity(of: id, .zero)
        let covering = WindowObstacle(id: 42, frame: BoardRect(x: 1.1, y: 0.7, width: 0.2, height: 0.2), velocity: Vector2(x: 3, y: 0))
        let snap = try p.step([], p.obstacles([covering]))
        #expect(snap.balloons[0].layer == .normal, "layer after one deep sample: \(snap.balloons[0].layer)")
        #expect(!(p.world.retreatState(of: id)!.isRetreated), "retreated after one deep sample")
    }

    /// WorldTests.testSustainedCompressionRetreatsThenReturns on the App's World.
    /// Current requirement: user 2026-10-30 "covered triggers retreat directly" (the two windows are new
    /// and press deep on the first frame, so the balloon retreats at once); the decision-216 minimum
    /// dwell is an internal anti-flicker rule measured from the retreat-entry frame; the balloon returns
    /// to the normal layer after the windows leave.
    @Test func prodSustainedCompressionRetreatsThenReturns() throws {
        let p = try worldTestsWorld { s in
            s.gravity = 0
            s.maxSqueezeSlider = 20
            s.retreatBehindEnabled = true
            s.retreatBehindProbability = 100
            s.retreatFrontEnabled = false
        }
        let center = Vector2(x: 1.15, y: 0.8)
        let id = try p.spawn(.round, at: center)
        try p.world.translate(id: id, by: center - p.body(id).centroid)
        p.world.setVelocity(of: id, .zero)
        let left = WindowObstacle(id: 41, frame: BoardRect(x: 0.9, y: 0.5, width: 0.15, height: 0.6))
        let right = WindowObstacle(id: 42, frame: BoardRect(x: 1.25, y: 0.5, width: 0.15, height: 0.6))
        var entryFrame = -1
        for f in 1...60 {
            let snap = try p.step([], p.obstacles([left, right]))
            if snap.balloons[0].layer == .behind { entryFrame = f; break }
            #expect(snap.balloons[0].layer == .normal, "frame \(f): layer \(snap.balloons[0].layer)")
        }
        try #require(entryFrame > 0, "not behind after 60 squeezed frames")
        #expect((p.world.retreatState(of: id)!.blockerIDs) == ([41, 42]))
        let movedLeft = WindowObstacle(id: 41, frame: BoardRect(x: 0.1, y: 1.2, width: 0.15, height: 0.3))
        let movedRight = WindowObstacle(id: 42, frame: BoardRect(x: 2.0, y: 1.2, width: 0.15, height: 0.3))
        let dwell = RetreatStateMachine.minRetreatDwellSeconds
        let dt = p.dt
        var returnFrame = -1
        for f in 1...(Int((dwell / dt).rounded(.up)) + 60) {
            let snap = try p.step([], p.obstacles([movedLeft, movedRight]))
            if snap.balloons[0].layer == .normal { returnFrame = f; break }
            #expect(snap.balloons[0].layer == .behind, "frame \(f) after entry: layer \(snap.balloons[0].layer)")
        }
        print("[prod] sustained compression: entry frame \(entryFrame), return \(returnFrame) frames after entry")
        try #require(returnFrame > 0, "not back in the normal layer after the windows left")
        // Retreat takes effect at the start of the entry frame (before substeps) and the return is
        // decided at the end of a frame, so the simulated time behind is the entry frame plus returnFrame.
        #expect(Double(returnFrame + 1) * dt >= dwell - 1e-9, "returned \(returnFrame) frames after entry, before the \(dwell) s minimum dwell")
    }

    /// WindowCrowdingUnionTests.testTrulyFullScreenMovesEveryBalloonOutOfTheNormalLayer on the App's World
    /// (births through the App's placement; waits until they exist).
    /// `appPlacement: false` births the three rounds in the normal layer at fixed spots instead.
    /// Current requirement: with no free window-layer area every balloon leaves the normal layer
    /// (crowding retreat 2026-09-16, Q64, user 2026-10-30) and stays out while the screen is covered.
    /// The former assertion on `windowLayerCrowding()` was a diagnostic number: covered retreats are
    /// counted as covered, not crowded, so it reads 0 here (11-27 rule: fix such criteria).
    @Test(arguments: [true, false])
    func prodTrulyFullScreenMovesEveryBalloonOutOfTheNormalLayer(appPlacement: Bool) throws {
        let board = board13.frame
        func window(_ id: Int, _ r: BoardRect) -> WindowObstacle {
            WindowObstacle(id: id, frame: r, previousFrame: r, velocity: .zero, layer: .normal, cornerRadius: 0.0012)
        }
        let hw = board.width / 2, hh = board.height / 2
        let windows = [window(1, BoardRect(x: 0, y: 0, width: hw, height: hh)),
                       window(2, BoardRect(x: hw, y: 0, width: hw, height: hh)),
                       window(3, BoardRect(x: 0, y: hh, width: hw, height: hh)),
                       window(4, BoardRect(x: hw, y: hh, width: hw, height: hh))]
        var settings = PhysicsSettings()
        settings.maxBalloonCount = 12
        let p = try ProductionWorld(settings, seed: 7, display: board13, windows: windows)
        let obstacles = p.obstacles(windows, timestamp: 1)
        #expect(abs(PhysicsWorld.rectUnionArea(windows.map { $0.frame }, clippedTo: board) - (board.width * board.height)) <= 1e-9)
        let births = appPlacement ? p.appBirths(.round, count: 3, obstacles: obstacles)
            : [0.25, 0.5, 0.75].map { p.birth(.round, at: Vector2(x: board.width * $0, y: board.height * 0.5)) }
        var s = try p.step(births, obstacles)
        var guardCount = 0
        while s.balloons.count < 3 && guardCount < 8 {
            #expect(s.balloons.allSatisfy { $0.layer != .normal }, "a balloon is in the normal layer while births complete: \(s.balloons.map(\.layer))")
            s = try p.step([], obstacles); guardCount += 1
        }
        try #require(s.balloons.count == 3, "only \(s.balloons.count) of 3 balloons were born")
        print("[prod] full screen (appPlacement \(appPlacement)): layers \(s.balloons.map(\.layer)), crowding \(p.world.windowLayerCrowding())")
        for f in 0...120 {
            if f > 0 { s = try p.step([], obstacles) }
            let inNormal = s.balloons.filter { $0.layer == .normal }
            #expect(inNormal.isEmpty, "frame \(f): \(inNormal.count) balloons in the normal layer with the screen fully covered")
            if !inNormal.isEmpty { break }
        }
    }

    // MARK: - 4. surface press calibration (SurfaceForceTests)

    /// The App's meshes carry a dense neck, so the vertex-mean centroid sits far below the main chamber
    /// (Round: about 115 mm below its widest point). "Centroid plus half width" is then outside the balloon,
    /// next to the neck; press where a user does: just inside the widest outline vertex along `dir`.
    private func widestSide(_ body: SoftBalloon, _ dir: Vector2) -> (vertex: Int, point: Vector2) {
        let outer = body.loopRanges[0]
        let v = (outer.start..<(outer.start + outer.count)).max { body.positions[$0].dot(dir) < body.positions[$1].dot(dir) }!
        return (v, body.positions[v] - dir * 0.005)
    }

    /// Per outline vertex: turn (degrees) with 3 mm arc arms, and its distance from the midpoint of the arm ends.
    private func turnsAndFoldHeights(_ b: SoftBalloon) -> [(turn: Double, height: Double)] {
        var out = [(turn: Double, height: Double)](repeating: (0, 0), count: b.vertexCount)
        for r in b.loopRanges {
            let n = r.count
            func p(_ k: Int) -> Vector2 { b.positions[r.start + ((k % n) + n) % n] }
            for k in 0..<n {
                var back = k, acc = 0.0
                while acc < 0.003 && k - back < n / 4 { acc += p(back).distance(to: p(back - 1)); back -= 1 }
                var fwd = k; acc = 0
                while acc < 0.003 && fwd - k < n / 4 { acc += p(fwd).distance(to: p(fwd + 1)); fwd += 1 }
                let a = (p(k) - p(back)).normalized(or: .zero), c = (p(fwd) - p(k)).normalized(or: .zero)
                out[r.start + k] = (acos(max(-1.0, min(1.0, a.dot(c)))) * 180 / .pi, p(k).distance(to: (p(back) + p(fwd)) * 0.5))
            }
        }
        return out
    }

    /// Hold a side press or pull (original ⌘ normal style, with the grab, as the App sends it) for 4 s at
    /// `force` on the widest side. Returns the dent depth (press positive) and the largest new fold away
    /// from the dent: a vertex whose 3 mm turn rose by more than 60 degrees, measured by its fold height.
    private func holdSideForce(_ shape: BalloonShape, force: Double, mode: SurfaceForceMode,
                               boosted: Bool) throws -> (depth: Double, foldAway: Double, foldVertex: Int, knotDist: Double) {
        var settings = PhysicsSettings()
        settings.skinLeakEnabled = false
        settings.nozzleLeakEnabled = false
        settings.gravity = 0
        settings.surfaceGestureStyle = .normalPress
        settings.surfaceForceNewtons = force
        let p = try ProductionWorld(settings, seed: 3, display: board24)
        let centre = Vector2(x: 1.2, y: 0.8)
        let id = try p.spawn(shape, at: centre)
        try p.world.translate(id: id, by: centre - p.body(id).centroid)
        p.world.setVelocity(of: id, .zero)
        for _ in 0..<120 { try p.step() }
        let body = try p.body(id)
        let dir = Vector2(x: 1, y: 0)
        let (v, point) = widestSide(body, dir)
        let r0 = (body.positions[v] - body.centroid).dot(dir)
        let base = turnsAndFoldHeights(body)
        let near = body.positions.map { $0.distance(to: body.positions[v]) < 0.1 }
        var commands: [WorldCommand] = [.grabBegin(id: id, worldPoint: point),
                                        .surfaceForceBegin(id: id, worldPoint: point, mode: mode, boosted: boosted)]
        var foldAway = 0.0
        var foldVertex = -1
        var knotDist = Double.nan
        for k in 0..<240 {
            try p.step(commands); commands = []
            if k % 4 == 3 {
                let cur = try p.body(id)
                let t = turnsAndFoldHeights(cur)
                for i in t.indices where !near[i] && t[i].turn - base[i].turn > 60 {
                    let df = t[i].height - base[i].height
                    if df > foldAway {
                        foldAway = df
                        foldVertex = i
                        if let nz = cur.nozzle, nz.knotA >= 0 && nz.knotA < cur.positions.count {
                            knotDist = cur.positions[i].distance(to: cur.positions[nz.knotA])
                        } else {
                            knotDist = .nan
                        }
                    }
                }
            }
        }
        let b = try p.body(id)
        return (r0 - (b.positions[v] - b.centroid).dot(dir), foldAway, foldVertex, knotDist)
    }

    /// SurfaceForceTests.testPressIndentsAboutTwoCentimetres on the App's World: the default 1x force pressed
    /// on the widest side of a standard round, original (normal) ⌘ style, held 4 s with the grab.
    /// Q44 (user acceptance 2026-09-15): the deformation magnitude is "2 cm for 20 N, not 2 to 3 N", and the
    /// default force was calibrated to about 2 cm. 2026-12-06 the user raised the default (5 -> 30 N, range
    /// 0-50 N) without redoing physics; 30 N reaches about 1.3 mm there and 2 cm would need about 450 N, where
    /// the held body's knot folds (docs/requirements/confirmed-current.md 2026-12-06). Still open.
    @Test func prodPressIndentsAboutTwoCentimetres() throws {
        let r = try holdSideForce(.round, force: PhysicsSettings().surfaceForceNewtons, mode: .press, boosted: false)
        print("[prod] prodPressIndentsAboutTwoCentimetres depth=\(r.depth * 1000) mm foldAway=\(r.foldAway * 1000) mm")
        // The new default must at least make a dent the old 5 N did not (0.2 mm).
        #expect(r.depth > 0.001, "default press indents \(r.depth * 1000) mm")
        #expect(abs(r.depth - 0.02) <= 0.008, "1x press indents \(r.depth * 1000) mm")
    }

    /// SurfaceForceTests.testSurfaceForceSetSwitchesDirection on the App's World, widest side: switching press
    /// to pull mid-gesture (`surfaceForceSet`) turns the dent into a bulge without over-stretching the skin.
    /// The App always sends the grab with the press (InputRouter). A pinned balloon (context menu pin) takes the
    /// free, self-balanced branch instead, and a side press swings it around its pin: at the 30 N default about
    /// 55 degrees (centre 243 mm, dent 10.5 mm; 5 N: 1.7 degrees), as a hanging balloon pushed that hard would
    /// (4.5 N m of press torque against about 0.06 N m from gravity). The dent is measured radially so the swing
    /// does not count as depth; the stretch bound is the 1.25 lambda_max of SurfaceForceTests' held gestures
    /// (pinned at 30 N peaks at 1.21).
    @Test(arguments: [(false, 0.0), (true, 0.0)])
    func prodSurfaceForceSetSwitchesDirection(pinned: Bool, force: Double) throws {
        var settings = PhysicsSettings()
        settings.skinLeakEnabled = false
        settings.nozzleLeakEnabled = false
        settings.gravity = 0
        settings.surfaceGestureStyle = .normalPress
        if force > 0 { settings.surfaceForceNewtons = force }
        // A pinned balloon hangs from its pin under the App's gravity.
        if pinned { settings.gravity = PhysicsSettings().gravity }
        let p = try ProductionWorld(settings, seed: 3, display: board24)
        let centre = Vector2(x: 1.2, y: 0.8)
        let id = try p.spawn(.round, at: centre)
        try p.world.translate(id: id, by: centre - p.body(id).centroid)
        p.world.setVelocity(of: id, .zero)
        for _ in 0..<120 { try p.step() }
        if pinned {
            let b = try p.body(id)
            let top = b.positions.indices.max { b.positions[$0].y < b.positions[$1].y }!
            try p.step([.pin(id: id, worldPoint: b.positions[top] - Vector2(x: 0, y: 0.01))])
            for _ in 0..<30 { try p.step() }
        }
        let body = try p.body(id)
        let (v, point) = widestSide(body, Vector2(x: 1, y: 0))
        // See WorldSnapshot.swift:109-115: vertex-mean centroid is bottom-heavy due to dense nozzle
        // vertices, so unpinned horizontal compression + vertical bulge cancels radial shrinkage there;
        // areaCentroid is equator-centered and stays rotation-invariant for the pinned swing.
        let r0 = body.positions[v].distance(to: PhysicsWorld.areaCentroid(of: body))
        func dent() throws -> Double {
            let b = try p.body(id)
            return r0 - b.positions[v].distance(to: PhysicsWorld.areaCentroid(of: b))
        }
        var commands: [WorldCommand] = [.grabBegin(id: id, worldPoint: point),
                                        .surfaceForceBegin(id: id, worldPoint: point, mode: .press, boosted: false)]
        var lambda = 0.0
        for _ in 0..<180 { try p.step(commands); commands = []; lambda = max(lambda, try p.body(id).edgeLambdas().max() ?? 0) }
        let pressed = try dent()
        #expect(pressed > 0.0005, "pinned \(pinned) force \(force): press phase \(pressed * 1000) mm")
        commands = [.surfaceForceSet(mode: .pull, boosted: false)]
        for _ in 0..<300 { try p.step(commands); commands = []; lambda = max(lambda, try p.body(id).edgeLambdas().max() ?? 0) }
        let after = try dent()
        #expect(after < pressed - 0.001, "pinned \(pinned) force \(force): after switching to pull \(pressed * 1000) -> \(after * 1000) mm")
        #expect(lambda <= LatexLaw.calibrated.lambdaMax * 1.25, "pinned \(pinned) force \(force): edge stretch \(lambda)")
    }

    /// 2026-12-06 range: the default force, boosted (the strongest default gesture, 45 N), presses and pulls
    /// the widest side without folding the knot or neck (spikes are unacceptable). Round and Heart folded
    /// first in the sweep (Heart pull 0.9 mm at 70 N; Round and Heart 3.9 and 4.4 mm at 270 N).
    @Test(arguments: [BalloonShape.round, .heart])
    func prodBoostedDefaultForceKeepsTheKnotClean(shape: BalloonShape) throws {
        let force = PhysicsSettings().surfaceForceNewtons
        for mode in [SurfaceForceMode.press, .pull] {
            let r = try holdSideForce(shape, force: force, mode: mode, boosted: true)
            print("[prod] prodBoostedDefaultForceKeepsTheKnotClean \(shape) \(mode) depth=\(r.depth * 1000) mm foldAway=\(r.foldAway * 1000) mm foldVertex=\(r.foldVertex) knotDist=\(r.knotDist * 1000) mm")
            #expect(r.foldAway < 0.0005, "\(shape) \(mode) boosted: fold \(r.foldAway * 1000) mm away from the dent")
            #expect(abs(r.depth) > 0.001, "\(shape) \(mode) boosted: dent \(r.depth * 1000) mm")
        }
    }
}
