import Foundation
import Accelerate
import Darwin

// Decision 272 world contact core (data prototype): several bodies, static external polylines and a ground half-plane
// solved as one implicit problem per contact island. Every body keeps its own Kernel (topology, material reference,
// masses, cavity, fill and grab); the World only concatenates their DOFs and adds the cross-object contact energies.

/// One keyframe of a prescribed external-geometry translation.
struct KinematicKeyframe {
    let time: Double
    let offset: Vec2
}

/// Closed polyline of fixed size. It is a solid obstacle: a body inside the polygon is illegal. It has no mass and no
/// DOF; straight edges stay straight. `vertices` are the shape at zero offset; the prescribed translation W(t) is the
/// piecewise-linear interpolation of `keyframes` (constant before the first and after the last; empty means static).
struct KinematicPolyline {
    let vertices: [Vec2]
    var keyframes: [KinematicKeyframe] = []

    func offset(at time: Double) -> Vec2 {
        guard let first = keyframes.first, let last = keyframes.last else { return .zero }
        if time <= first.time { return first.offset }
        if time >= last.time { return last.offset }
        for k in 1..<keyframes.count where time <= keyframes[k].time {
            let a = keyframes[k - 1]
            let b = keyframes[k]
            let u = (time - a.time) / (b.time - a.time)
            return a.offset + (b.offset - a.offset) * u
        }
        return last.offset
    }

    func vertices(offset: Vec2) -> [Vec2] { vertices.map { $0 + offset } }
}

/// Collinear quadrature split of one external polyline for the reverse integral I(W->A). Every straight edge is split
/// into equal collinear pieces no longer than the spacing; node weights are the arc-length shares (half of the two
/// adjacent pieces), frozen for the substep.
struct KinematicQuadrature {
    let nodes: [Vec2]
    let weights: [Double]
    let cornerNodes: [Int]

    init(polyline: KinematicPolyline, spacing: Double) {
        var nodes: [Vec2] = []
        var corners: [Int] = []
        let vertices = polyline.vertices
        for k in vertices.indices {
            let a = vertices[k]
            let b = vertices[(k + 1) % vertices.count]
            // Relative slack keeps an exact multiple of the spacing from gaining a spurious extra piece.
            let segments = max(1, Int(((b - a).length / spacing * (1.0 - 1e-12)).rounded(.up)))
            corners.append(nodes.count)
            nodes.append(a)
            for j in 1..<segments { nodes.append(a + (b - a) * (Double(j) / Double(segments))) }
        }
        self.nodes = nodes
        self.cornerNodes = corners
        self.weights = BoundaryIntegratedContact.referenceWeights(
            restPositions: nodes, rings: [Ring(indices: Array(nodes.indices), role: .outer)], particleCount: nodes.count
        )
    }
}

/// Axis-aligned window rectangle [left, right] x [bottom, top] (m).
struct WindowRectangle: Equatable {
    var left: Double
    var right: Double
    var bottom: Double
    var top: Double

    static func + (a: WindowRectangle, b: WindowRectangle) -> WindowRectangle {
        WindowRectangle(left: a.left + b.left, right: a.right + b.right, bottom: a.bottom + b.bottom, top: a.top + b.top)
    }

    static func - (a: WindowRectangle, b: WindowRectangle) -> WindowRectangle {
        WindowRectangle(left: a.left - b.left, right: a.right - b.right, bottom: a.bottom - b.bottom, top: a.top - b.top)
    }

    static func * (a: WindowRectangle, s: Double) -> WindowRectangle {
        WindowRectangle(left: a.left * s, right: a.right * s, bottom: a.bottom * s, top: a.top * s)
    }
}

struct WindowKeyframe {
    let time: Double
    let rectangle: WindowRectangle
}

/// Solid rounded-rectangle window of fixed corner radius whose rectangle follows piecewise-linear keyframes (each edge
/// moves along its normal; a translation moves all four together; constant before the first and after the last). The
/// physical domain is the circumscribed polygon: each quarter circle is replaced by `quarterSegments` edges tangent to
/// the arc, vertices at radius r/cos(theta/2), so the polygon contains the true rounded rectangle with Hausdorff
/// deviation r(1/cos(theta/2)-1) <= h/4. Straight edges stay straight and carry the collinear quadrature split. The true
/// rounded-rectangle signed distance is used only as a broad phase; every decision is made on the polygon.
struct KinematicWindow {
    let radius: Double
    let keyframes: [WindowKeyframe]
    /// Layer the window blocks (1.x `WindowObstacle.layer`, `.normal` for an ordinary window): its pair with a body exists
    /// only while the body is in this layer (phase 3 design C.2).
    var layer: WorldLayer = .normal
    /// Real Dock background blocks every live balloon layer; ordinary windows retain their layer filter.
    var blocksAllBalloonLayers = false

    /// Maximum Hausdorff deviation of the circumscribed polygon from the true rounded rectangle (m).
    static let geometryTolerance = 0.25 * SelfContactBarrier.activationDistance

    /// Smallest n with r(1/cos(pi/(4n)) - 1) <= tolerance: n = ceil(pi / (4 acos(r/(r+tolerance)))), 1 for r = 0.
    static func quarterSegments(radius: Double, tolerance: Double = geometryTolerance) -> Int {
        guard radius > 0.0 else { return 1 }
        var n = max(1, Int((0.25 * Double.pi / acos(radius / (radius + tolerance))).rounded(.up)))
        while radius * (1.0 / cos(0.25 * Double.pi / Double(n)) - 1.0) > tolerance { n += 1 }
        return n
    }

    var quarterSegments: Int { Self.quarterSegments(radius: radius) }

    func rectangle(at time: Double) -> WindowRectangle {
        let first = keyframes[0]
        let last = keyframes[keyframes.count - 1]
        if time <= first.time { return first.rectangle }
        if time >= last.time { return last.rectangle }
        for k in 1..<keyframes.count where time <= keyframes[k].time {
            let a = keyframes[k - 1]
            let b = keyframes[k]
            return a.rectangle + (b.rectangle - a.rectangle) * ((time - a.time) / (b.time - a.time))
        }
        return last.rectangle
    }

    /// Keyframe interval containing `time`: the number of keyframes at or before it (interval i spans keyframes i-1..i).
    func interval(at time: Double) -> Int { keyframes.filter { $0.time <= time }.count }

    /// Circumscribed polygon, counter-clockwise from the first vertex of the bottom-right arc. The first and last vertex of
    /// every arc are written on the adjacent edge lines exactly, so the four straight edges are exactly axis-aligned.
    func polygon(_ rect: WindowRectangle) -> [Vec2] {
        let n = quarterSegments
        let r = radius
        let theta = 0.5 * Double.pi / Double(n)
        let t = r * tan(0.5 * theta)
        let rho = r / cos(0.5 * theta)
        let corners: [(center: Vec2, start: Double, first: Vec2, last: Vec2)] = [
            (Vec2(x: rect.right - r, y: rect.bottom + r), -0.5 * Double.pi,
             Vec2(x: rect.right - r + t, y: rect.bottom), Vec2(x: rect.right, y: rect.bottom + r - t)),
            (Vec2(x: rect.right - r, y: rect.top - r), 0.0,
             Vec2(x: rect.right, y: rect.top - r + t), Vec2(x: rect.right - r + t, y: rect.top)),
            (Vec2(x: rect.left + r, y: rect.top - r), 0.5 * Double.pi,
             Vec2(x: rect.left + r - t, y: rect.top), Vec2(x: rect.left, y: rect.top - r + t)),
            (Vec2(x: rect.left + r, y: rect.bottom + r), Double.pi,
             Vec2(x: rect.left, y: rect.bottom + r - t), Vec2(x: rect.left + r - t, y: rect.bottom)),
        ]
        var vertices: [Vec2] = []
        for corner in corners {
            for k in 0..<n {
                if k == 0 { vertices.append(corner.first); continue }
                if k == n - 1 { vertices.append(corner.last); continue }
                let angle = corner.start + (Double(k) + 0.5) * theta
                vertices.append(corner.center + Vec2(x: cos(angle), y: sin(angle)) * rho)
            }
        }
        return vertices
    }

    /// Signed distance to the true rounded rectangle (negative inside).
    func signedDistance(_ p: Vec2, _ rect: WindowRectangle) -> Double {
        let qx = abs(p.x - 0.5 * (rect.left + rect.right)) - (0.5 * (rect.right - rect.left) - radius)
        let qy = abs(p.y - 0.5 * (rect.bottom + rect.top)) - (0.5 * (rect.top - rect.bottom) - radius)
        let ox = max(qx, 0.0)
        let oy = max(qy, 0.0)
        return (ox * ox + oy * oy).squareRoot() + min(max(qx, qy), 0.0) - radius
    }

    /// Pieces of every polygon edge in keyframe interval `interval`: ceil(longest length in the interval / spacing).
    /// Edge lengths are affine in time inside an interval, so the longest is at one of its ends.
    func splitCounts(interval: Int, spacing: Double) -> [Int] {
        let ends = [keyframes[max(interval - 1, 0)].rectangle, keyframes[min(interval, keyframes.count - 1)].rectangle].map(polygon)
        let count = ends[0].count
        return (0..<count).map { e in
            let longest = ends.map { ($0[(e + 1) % count] - $0[e]).length }.max()!
            return max(1, Int((longest / spacing * (1.0 - 1e-12)).rounded(.up)))
        }
    }

    /// Nodes of the polygon split into `splitCounts` collinear pieces (each node at a fixed edge parameter, hence affine in
    /// the rectangle), their current arc-length share weights and the node index of every polygon vertex.
    func frame(_ rect: WindowRectangle, splitCounts: [Int]) -> ExternalFrame {
        let vertices = polygon(rect)
        var nodes: [Vec2] = []
        var corners: [Int] = []
        for k in vertices.indices {
            let a = vertices[k]
            let b = vertices[(k + 1) % vertices.count]
            corners.append(nodes.count)
            nodes.append(a)
            for j in 1..<splitCounts[k] { nodes.append(a + (b - a) * (Double(j) / Double(splitCounts[k]))) }
        }
        let weights = BoundaryIntegratedContact.referenceWeights(
            restPositions: nodes, rings: [Ring(indices: Array(nodes.indices), role: .outer)], particleCount: nodes.count
        )
        return ExternalFrame(nodes: nodes, weights: weights, corners: corners, window: (self, rect), translation: nil)
    }
}

/// State of one external geometry at one instant: quadrature nodes in world coordinates, their arc-length weights (frozen
/// while a segment is solved), the node index of every polygon vertex and, for a window, its true shape for the broad phase.
struct ExternalFrame {
    var nodes: [Vec2]
    var weights: [Double]
    var corners: [Int]
    var window: (shape: KinematicWindow, rectangle: WindowRectangle)?
    /// Translation of a polyline (its node motion between two frames is the offset difference); nil for a window.
    var translation: Vec2?

    /// Node displacements from `start` to `end` of the same split: the offset difference for a polyline, the node
    /// difference (exact, nodes are affine in the rectangle) for a window.
    static func displacements(from start: ExternalFrame, to end: ExternalFrame) -> [Vec2] {
        if let t0 = start.translation, let t1 = end.translation { return Array(repeating: t1 - t0, count: start.nodes.count) }
        return zip(end.nodes, start.nodes).map { $0 - $1 }
    }
}

extension BoundaryIntegratedContact.TargetGraph {
    /// Sub-graph of `graph` keeping the edges `keep` (ascending) in their order. When every edge within h of a source is
    /// kept, the source's active edges, PP corrections and their order are those of the full graph, so the evaluation
    /// is bitwise the same.
    init(subsetOf graph: Self, keeping keep: [Int], particleCount: Int) {
        var edges: [BoundaryIntegratedContact.Edge] = []
        var incoming = Array(repeating: -1, count: particleCount)
        var outgoing = Array(repeating: -1, count: particleCount)
        var vertices: [Int] = []
        for id in keep {
            let edge = graph.edges[id]
            outgoing[edge.a] = edges.count
            incoming[edge.b] = edges.count
            edges.append(edge)
            vertices.append(edge.a)
        }
        self.edges = edges
        self.incoming = incoming
        self.outgoing = outgoing
        self.vertices = vertices
    }
}

/// Inward unit normal n and offset d define the allowed side n·x > d.
/// N3 uses four such planes for each display; this first checkpoint verifies the contact row before scheduling walls.
struct WorldHalfPlane: Sendable {
    var normal: Vec2
    var offset: Double
}

/// Screen-boundary selection uses the same five modes and nearest-display distance as the 1.x world. The scene is a
/// committed input: callers replace it only at a piece boundary, before contact-pair admission.
enum WorldBoundaryMode: Sendable, Equatable {
    case hard, soft, connected, wideArea, selectedDisplays
}

struct WorldBoundaryScene: Sendable {
    var displays: [WindowRectangle]
    var mode: WorldBoundaryMode
    var touchTolerance = 1e-3

    private static func planes(_ r: WindowRectangle, open: (left: Bool, right: Bool, bottom: Bool, top: Bool) = (false, false, false, false)) -> [WorldHalfPlane] {
        var result: [WorldHalfPlane] = []
        if !open.left { result.append(WorldHalfPlane(normal: Vec2(x: 1.0, y: 0.0), offset: r.left)) }
        if !open.right { result.append(WorldHalfPlane(normal: Vec2(x: -1.0, y: 0.0), offset: -r.right)) }
        if !open.bottom { result.append(WorldHalfPlane(normal: Vec2(x: 0.0, y: 1.0), offset: r.bottom)) }
        if !open.top { result.append(WorldHalfPlane(normal: Vec2(x: 0.0, y: -1.0), offset: -r.top)) }
        return result
    }

    func planes(for centroid: Vec2, dragged: Bool = false, removing: Bool = false) -> [WorldHalfPlane] {
        if removing || (mode == .soft && dragged) || displays.isEmpty { return [] }
        if mode == .wideArea {
            let bounds = WindowRectangle(left: displays.map(\.left).min()!, right: displays.map(\.right).max()!,
                                         bottom: displays.map(\.bottom).min()!, top: displays.map(\.top).max()!)
            return Self.planes(bounds)
        }
        // Ties retain the first display, as in PhysicsWorld.wallsFor.
        var chosen = 0
        var bestDistance = Double.infinity
        for (index, region) in displays.enumerated() {
            let dx = max(region.left - centroid.x, 0.0, centroid.x - region.right)
            let dy = max(region.bottom - centroid.y, 0.0, centroid.y - region.top)
            let distance = dx * dx + dy * dy
            if distance < bestDistance { bestDistance = distance; chosen = index }
        }
        let region = displays[chosen]
        guard mode == .connected else { return Self.planes(region) }
        var open = (left: false, right: false, bottom: false, top: false)
        for (index, other) in displays.enumerated() where index != chosen {
            let overlapY = min(region.top, other.top) - max(region.bottom, other.bottom)
            let overlapX = min(region.right, other.right) - max(region.left, other.left)
            if overlapY > touchTolerance {
                if abs(other.right - region.left) <= touchTolerance { open.left = true }
                if abs(other.left - region.right) <= touchTolerance { open.right = true }
            }
            if overlapX > touchTolerance {
                if abs(other.top - region.bottom) <= touchTolerance { open.bottom = true }
                if abs(other.bottom - region.top) <= touchTolerance { open.top = true }
            }
        }
        return Self.planes(region, open: open)
    }
}

/// Product-only last resort after the ordinary and F1 split budgets are exhausted. The cap is on the positive
/// unexplained energy residual, not on physical input work; the correction gate keeps a friction branch cycle from
/// accepting a visibly unfinished position. Neither bound is a theorem about the distance to the exact solution.
struct WorldBoundedCommitPolicy: Sendable {
    var maximumCorrection = 1e-5  // m, final exact Newton direction
    var maximumPositiveEnergyResidual = 1e-5  // J per piece
    var kineticEnergyFraction = 0.02  // at most 2% of the kinetic energy at the piece start
    var energyFloor = 1e-9  // J, so a resting body has a finite numerical allowance

    static let standard = WorldBoundedCommitPolicy()

    var isValid: Bool {
        maximumCorrection > 0 && maximumCorrection.isFinite
            && maximumPositiveEnergyResidual >= 0 && maximumPositiveEnergyResidual.isFinite
            && kineticEnergyFraction >= 0 && kineticEnergyFraction.isFinite
            && energyFloor >= 0 && energyFloor.isFinite
    }
}

struct WorldBalloonSleepDiagnostic: Sendable, Equatable {
    let body: Int
    let blockedReasonMask: UInt64
    let componentBlockedReasonMask: UInt64
    let componentBodies: [Int]
    let quietSeconds: Double
    let maximumParticleSpeed: Double
    let maximumDisplacementSpeed: Double
    let converged: Bool
    let pendingWakeApplied: Bool
    let sleeping: Bool
}

struct WorldConfiguration {
    /// Boundary drag pass-down (docs/handoff/v2-boundary-drag-design-2026-09-24.md section 11 batch 3 and addendum A.1):
    /// set on every body's Kernel at construction; nil keeps the Kernels' own parameters. The default is the BFD with the
    /// addendum A low-speed terms; `.decision270` (phi_f = 0) is the decision 270 isotropic drag, bitwise the earlier World.
    /// Because the default is not nil it overrides whatever BFD fields a Kernel was built with (a Kernel made with
    /// `formDragShare: 0` still runs with phi_f = 1); pass nil to keep them. Invalid values make `World.init` throw
    /// `KernelInputError.invalidParameters`.
    var boundaryDrag: BoundaryDragConfiguration? = .standard
    var areaCoupling: GlobalMaterialAreaCoupling = .sharedCavity
    var selfContact: GlobalMaterialSelfContact = .boundaryIntegratedBarrier
    var shapeEnergy: GlobalMaterialShapeEnergy = .compressionResistant
    var inflationReferenceMode: GlobalMaterialInflationReferenceMode = .sharedGeometry
    /// Prototype input: world spacing of the collinear quadrature split of external straight edges (m).
    var kinematicQuadratureSpacing: Double = 5e-3
    var ground: Ground?
    /// Static screen half-planes. A changing multi-display scene will install selected planes at committed boundaries.
    var wallPlanes: [WorldHalfPlane] = []
    var obstacles: [KinematicPolyline] = []
    /// Rounded-rectangle windows; in the external index space they follow the polylines.
    var windows: [KinematicWindow] = []
    /// Nominal Newton outer budget B of an island solve (docs/handoff/v2-newton-budget-policy-design-2026-09-24.md 3.1,
    /// 4.1): it no longer truncates the solve; outers past it are counted as extensions (`extendedOuterIterations`) and
    /// are what the product's per-body extension allowance charges.
    var outerIterationBudget: Int = 8
    /// Outer cap C of an island solve (design 3.1, 3.2): a solve that has not converged after C outers fails with
    /// `outerBudgetExhausted` and the segment goes to the split; only converged segments are committed. Must be at least
    /// `outerIterationBudget` (otherwise `World.init` throws `invalidSegmentControl`). 64, not the design's 32: by the
    /// orchestrator's ruling 16 the cap is 64 when the census on the implemented sources has a gate or dynamic other than
    /// W23, W51 and W66 that the exhausted cap splits to depth 3, and at C = 32 W72 does
    /// (newton-budget-impl-2026-09-25/README.md).
    var outerIterationCap: Int = 64
    /// Q65 option, default off: when the host reports overload, relax only the Newton displacement stop from 1e-7 m
    /// to 1e-6 m (Q77 ruling 17). Friction slip, feasibility, line search and converged-only commit remain unchanged.
    /// The host must call `World.setOverloaded` when its performance alarm changes; this option alone has no effect.
    var reduceSolverIterationsWhenOverloaded: Bool = false
    /// Diagnostic cap behavior (design 4.1): a solve that reaches the cap without converging returns `completed` and goes
    /// through the normal acceptance check. The public data path uses this only to reproduce old references. The Q77
    /// product fallback enables it only in a private replay and commits that replay after separate correction and energy
    /// bounds; callers never receive the raw cap-commit switch from the replay.
    var commitAtCap: Bool = false
    /// Newton start of every segment. `.feasibleSeed` is the decision 272 algorithm; `.committedStart` starts from x0 with
    /// the external geometry already at W1 (the first-batch path) and is kept only for the W1 Kernel comparison and the
    /// naive-baseline gate.
    var newtonStart: WorldNewtonStart = .feasibleSeed
    /// Q82 diagnostic only: when the inertial seed has no contact constraint but its straight-line path would invert
    /// a material triangle, retry Newton from the already committed feasible state without changing the objective.
    var q82TriangleSeedRetryFromCommittedStart: Bool = false
    /// Q82 isolated trial: use the committed start pose to bias one inflation-stage graph allocation toward lower
    /// material reference energy, with each regional fill within 0.025 of the original graph solution. Default off.
    var q82BoundedMaterialFeedback: Bool = false
    /// Prototype input: a failed segment is halved at most this many times (same physical time, local h).
    var maxSplitDepth: Int = 3
    /// Experimental N4 preparation: grouped seed with post-seed box merge. Product only; default data gates unchanged.
    var productIslandSeed: Bool = false
    /// N4/F2 experimental product opt-in. A failed island may be held for one piece after the independent geometry
    /// gates; the normal product path leaves this off pending sustained F1-F4 and visual acceptance.
    var productIslandCommit: Bool = false
    /// Q77: optional bounded nonconverged replay at a final leaf before F2. The normal data path leaves this off.
    var productBoundedCommit: WorldBoundedCommitPolicy?
    /// F4 consecutive-piece threshold. Product value is 24; lower values are used only by isolated short gates.
    var productRecoveryThreshold: Int = 24
    /// Prototype input: space-time CCD rounds of the seed search per segment.
    var seedRoundBudget: Int = 128
    /// Zero-order hold of fill and grab commands (the decision 273 semantics): a command changes the Kernel value at once
    /// and every piece of the next step uses it. Kept only for the bitwise comparison with phase 2; the default lays every
    /// command out as an input over the next frame (`InputSchedule`).
    var inputHoldMode: Bool = false
    /// Diagnostic quantities that feed back into no state, step choice, acceptance or commit (all on in data, so every
    /// earlier gate and record is unchanged); switching one off changes only its own diagnostic fields.
    var diagnostics: WorldDiagnostics = .all
    /// Island K0 patterns and symbolic analyses kept by the World (`WorldPatternCache`); 0 rebuilds them for every island
    /// solve (the pre-cache path, kept for the bitwise comparison).
    var patternCacheCapacity: Int = 16
    /// Pure derived topology; zero preserves the uncached layout reference path.
    var layoutCacheCapacity: Int = 16
    /// Maximum simultaneous independent island solves (1...8). One keeps the serial reference path.
    /// Actual workers are also bounded by active CPUs and pending islands; a connected island remains one solve.
    var islandParallelism: Int = 1
    // Internal same-executable arithmetic candidate; retained Array reference remains the default.
    var sparseBaseValuesBuffered = false
    // One solveIsland owns each session; disabled retains fresh numeric factorization.
    var sparseNumericRefactorEnabled = false
    // Internal owned-input freshFactor reference for same-executable three-arm experiments.
    var sparseNumericReuseStorage = true
    var sparseNumericObserver: (@Sendable (SparseNumericSessionEvent) -> Void)? = nil
    // Test-only observation of actual base assembly mode and fold/retry mode; nil in performance arms.
    var sparseBaseValuesObserver: (@Sendable (Bool, Bool) -> Void)? = nil
    /// Internal experiment; no product UI. Dedicated helpers supplement fewer than four pending coordinators.
    var cohortAssemblyParallelism = false
    var cohortScheduleObserver: (@Sendable ([Int], [Int]) -> Void)? = nil
    var cohortAssemblyObserver: (@Sendable (Int, Int) -> Void)? = nil
    /// Q65 product bridge enables this explicitly; off preserves the historical math/reference path.
    var balloonSleepEnabled = false
    var balloonSleepAfterSeconds = 3.0
    /// The Newton system of an outer iteration after an accepted line-search step is the full assembly of the accepted
    /// trial (the same pure function of the same positions); false assembles it again (kept for the bitwise comparison).
    var reuseAcceptedAssembly: Bool = true
    /// Internal differential reference: false evaluates every backtracking trial with full derivative assembly.
    var energyOnlyLineSearchTrials: Bool = true
    /// Test-only observation; nil in product configurations and never consulted by an acceptance predicate.
    var lineSearchTrialObserver: (@Sendable (WorldLineSearchTrial) -> Void)? = nil
    /// Phase 3 A smooth-Coulomb friction coefficients (design A.2): body-body contacts use `balloonFriction`, body-window,
    /// body-polyline and body-ground contacts use `windowFriction` (the 1.x ground shares the window slider). 0 builds no
    /// friction frame, so the World is bitwise the phase 2 / P3-0 World (gate F5). `FrictionCoefficient.mu(slider:)` maps
    /// the product sliders (Q13, slider 100 to mu_cap).
    var balloonFriction: Double = 0.0
    var windowFriction: Double = 0.0
    /// Static-creep speed v_eps of the smooth Coulomb law; eps = v_eps * h on a piece of length h (design A.2, K item 21).
    var frictionCreepSpeed: Double = FrictionCoefficient.defaultCreepSpeed
    /// Addendum A.2.9: rotation settings at construction; changed while running only through `World.setHandRotation`.
    var handRotation: HandRotationSettings = .allowed
    /// Phase 3 H (design H.2, H.3): the retreat controller (P3-M `P3RetreatController`) run at every frame start on the
    /// committed readings, its layer events applied at the first piece of the frame and committed with it. nil runs no
    /// controller (every earlier gate).
    var retreat: WorldRetreatConfiguration?
    /// Phase 3 H: deferred body-window pairs whose domains overlap get the saturated separation potential E_sep with the
    /// window's polygon (design C.2, H.2 "返回后仍重叠的对由E_sep推出", HD5). false keeps the P3-C1 rule (a deferred window
    /// pair enters no energy, W35).
    var windowSeparation: Bool = false
    /// P3-C2: the end-chord cap is required; knot material also stays outside the partner's body and neck.
    var sharedNozzleContainment: WorldSharedNozzleContainment = .knotProtectedCap
    /// Phase 3 H (C4 and C5 of P3-C1): the one-sided separation drive of deferred body pairs; nil keeps the P3-C1 E_sep alone.
    var separationDrive: WorldSeparationDrive?
}

/// Boundary drag parameters the World passes to each body's Kernel (design 2.2, addendum A.1). The low-speed terms left
/// nil take the addendum A defaults when phi_f > 0 (v_n = v_t = 0.003 m/s, k_w = 0.6/s) and 0 otherwise; every term is
/// multiplied by phi_f inside the Kernel, so phi_f = 0 switches all of them off whatever they are set to.
struct BoundaryDragConfiguration: Equatable, Sendable {
    var formDragShare: Double = 1.0
    var leewardFraction: Double = 1.0
    var tangentialRatio: Double = 0.02
    var viscousNormalSpeed: Double?
    var viscousTangentialSpeed: Double?
    var rotationalDampingRate: Double?

    static let standard = BoundaryDragConfiguration()
    static let decision270 = BoundaryDragConfiguration(formDragShare: 0.0)
    static let defaultViscousSpeed = 0.003      // m/s, addendum A.1.2
    static let defaultRotationalDampingRate = 0.6 // 1/s, addendum A.1.1

    /// (v_n, v_t, k_w) handed to the Kernel.
    var lowSpeedTerms: (viscousNormal: Double, viscousTangential: Double, rotational: Double) {
        let on = formDragShare > 0.0
        return (
            viscousNormalSpeed ?? (on ? Self.defaultViscousSpeed : 0.0),
            viscousTangentialSpeed ?? (on ? Self.defaultViscousSpeed : 0.0),
            rotationalDampingRate ?? (on ? Self.defaultRotationalDampingRate : 0.0)
        )
    }

    /// Throws `KernelInputError.invalidParameters` for values outside `boundaryDragIsValid` (review M2).
    func apply(to kernel: inout Kernel) throws {
        let low = lowSpeedTerms
        try kernel.setBoundaryDrag(
            formDragShare: formDragShare, leewardFraction: leewardFraction, tangentialRatio: tangentialRatio,
            viscousNormalSpeed: low.viscousNormal, viscousTangentialSpeed: low.viscousTangential, rotationalDampingRate: low.rotational
        )
    }
}

/// Switches of the diagnostic quantities of `World.step`. Off values: NaN for doubles, nil gaps, 0 contact rows, empty
/// readings; the committed state (positions, velocities, inputs, admissions, times) is bitwise the same either way.
struct WorldDiagnostics: Equatable {
    /// Per-piece energy ledger: end-point and path external work, drag and material dissipation (`segmentLedger`, two full
    /// assemblies), gas input and hand work (`inputWork`) and the window re-split jump `resampleEnergy`.
    var ledger = true
    /// energyAfter of the converged outer iteration (one full assembly that only reports the energy after the last
    /// correction of at most `globalMaterialCorrectionTolerance`).
    var convergedEnergy = true
    /// Residual of every linear solve (`linearResidualNorm`, `relativeLinearResidual`).
    var linearResidual = true
    /// End-state contact rows and minimum gaps (`contactState`), momentum, grab forces and shared-cavity residuals of every
    /// committed piece.
    var segmentState = true
    /// Convergence readings of every outer iteration from its exact Newton direction (`WorldOuterDiagnostic`
    /// maximumCorrection, maximumCorrectionByBody, maximumSlipCorrection, correctionRatio, newtonDecrement; design 4.1).
    /// Off leaves these fields NaN and []; the q history of a frozen `exhaustedIsland` is read either way.
    var outerConvergence = true

    static let all = WorldDiagnostics()
    static let none = WorldDiagnostics(ledger: false, convergedEnergy: false, linearResidual: false, segmentState: false, outerConvergence: false)
}

// MARK: Input schedule (phase 3 design 0.3)

/// Value of a target input channel, interpolated linearly between knots; `a + (b - a) * s` returns `a` exactly when the
/// two knots are equal.
protocol ScheduledInputValue: Equatable {
    static func interpolate(_ a: Self, _ b: Self, _ s: Double) -> Self
}

extension Double: ScheduledInputValue {
    static func interpolate(_ a: Double, _ b: Double, _ s: Double) -> Double { a + (b - a) * s }
}

extension Vec2: ScheduledInputValue {
    static func interpolate(_ a: Vec2, _ b: Vec2, _ s: Double) -> Vec2 { a + (b - a) * s }
}

/// Target channel u(t): piecewise linear through time-ordered knots, constant before the first and after the last knot.
struct PiecewiseLinearInput<Value: ScheduledInputValue> {
    private(set) var knots: [(time: Double, value: Value)]

    init(_ value: Value, at time: Double) { knots = [(time, value)] }

    func value(at time: Double) -> Value {
        if time <= knots[0].time { return knots[0].value }
        for k in knots.indices.dropFirst() where time < knots[k].time {
            let a = knots[k - 1], b = knots[k]
            return Value.interpolate(a.value, b.value, (time - a.time) / (b.time - a.time))
        }
        return knots[knots.count - 1].value
    }

    /// A command arriving at `time`: one linear segment from u(time) to `value` at time + duration. Knots after `time` are
    /// replaced and knots before it are dropped (the committed input time never goes back).
    mutating func ramp(to value: Value, from time: Double, duration: Double) {
        knots = [(time, self.value(at: time)), (time + duration, value)]
    }
}

/// Rate channel: a piecewise constant rate on [start, end) intervals and zero elsewhere; the input of a piece [t0, t1]
/// is the exact integral.
struct PiecewiseConstantRateInput {
    private(set) var pieces: [(start: Double, end: Double, rate: Double)] = []

    func integral(from t0: Double, to t1: Double) -> Double {
        pieces.reduce(0.0) { $0 + $1.rate * max(0.0, min($1.end, t1) - max($1.start, t0)) }
    }

    /// A command arriving at `start`: rate `rate` on [start, end); later intervals are replaced.
    mutating func set(rate: Double, from start: Double, to end: Double) { pieces = [(start, end, rate)] }
}

/// Prescribed inputs of the World (phase 3 design 0.3). Commands arrive at a frame start; `World.step(dt:)` lays every
/// pending command out over its frame [inputTime, inputTime + dt]. Implicit Euler takes every input at the piece end:
/// a target channel is u(t1), a rate channel adds its integral over [t0, t1] to the committed value, so split pieces
/// advance the same time-parameterized input. The committed input time is `World.inputTime`; a failed piece does not
/// advance it, and the laid-out command stays scheduled.
/// This batch connects two channels: the grab target of every body (target class; grab creation, a changed vertex or
/// compliance and release are discrete and take effect at once) and the fill of every body (rate class, commanded as a
/// level reached at the end of the next frame, i.e. the rate (level - fill)/dt over that frame). Later batches add target
/// channels of the same `PiecewiseLinearInput` type (gravity, softness, environment density and pressure, rubber-band
/// window endpoints, tether rest lengths) and rate channels of `PiecewiseConstantRateInput` (per-chamber gas input,
/// leaks, automatic inflation, deflation), all taken at the piece end in the same way.
/// `holdMode` is the decision 273 zero-order hold: a command sets the Kernel value at once and the channels stay
/// constant; it exists only for the bitwise comparison with phase 2.
struct InputSchedule {
    let holdMode: Bool
    /// Grab target channel of every body; nil when the body is not grabbed.
    private(set) var grabTargets: [PiecewiseLinearInput<Vec2>?]
    /// Fill rate channel of every body (fill units per second).
    private(set) var fillRates: [PiecewiseConstantRateInput]
    /// P3-F: each balloon owns three independent target channels on the same command duration.
    private(set) var softnessValues: [PiecewiseLinearInput<Double>]
    private(set) var softnessResponseRatios: [PiecewiseLinearInput<Double>]
    private(set) var softnessFrozenMixes: [PiecewiseLinearInput<Double>]
    /// Commands waiting for the next frame start (ramp mode only).
    private(set) var pendingGrabTargets: [Vec2?]
    private(set) var pendingFills: [Double?]
    /// Discrete grab events since the last committed piece: `grabSwitched[b]` is true after a new grab, a release or a
    /// changed vertex or compliance, and `switchedGrabs[b]` is the grab the last such event left (nil after a release).
    /// Several events between two pieces telescope, so the last one is enough for the switched energy. Cleared on commit.
    private(set) var grabSwitched: [Bool]
    private(set) var switchedGrabs: [GrabConstraint?]

    init(holdMode: Bool, grabs: [GrabConstraint?], at time: Double) {
        self.holdMode = holdMode
        grabTargets = grabs.map { $0.map { PiecewiseLinearInput($0.target, at: time) } }
        fillRates = Array(repeating: PiecewiseConstantRateInput(), count: grabs.count)
        softnessValues = grabs.map { _ in PiecewiseLinearInput(50.0, at: time) }
        softnessResponseRatios = grabs.map { _ in PiecewiseLinearInput(1.0, at: time) }
        softnessFrozenMixes = grabs.map { _ in PiecewiseLinearInput(0.0, at: time) }
        pendingGrabTargets = Array(repeating: nil, count: grabs.count)
        pendingFills = Array(repeating: nil, count: grabs.count)
        grabSwitched = Array(repeating: false, count: grabs.count)
        switchedGrabs = Array(repeating: nil, count: grabs.count)
    }

    mutating func appendBody(grab: GrabConstraint?, at time: Double) {
        grabTargets.append(grab.map { PiecewiseLinearInput($0.target, at: time) })
        fillRates.append(PiecewiseConstantRateInput())
        softnessValues.append(PiecewiseLinearInput(50.0, at: time))
        softnessResponseRatios.append(PiecewiseLinearInput(1.0, at: time))
        softnessFrozenMixes.append(PiecewiseLinearInput(0.0, at: time))
        pendingGrabTargets.append(nil)
        pendingFills.append(nil)
        grabSwitched.append(false)
        switchedGrabs.append(nil)
    }

    mutating func removeBody(at body: Int) {
        grabTargets.remove(at: body)
        fillRates.remove(at: body)
        softnessValues.remove(at: body)
        softnessResponseRatios.remove(at: body)
        softnessFrozenMixes.remove(at: body)
        pendingGrabTargets.remove(at: body)
        pendingFills.remove(at: body)
        grabSwitched.remove(at: body)
        switchedGrabs.remove(at: body)
    }

    /// Grab command for `body` whose Kernel grab is `current`. A target move of the same grab is a scheduled input (held at
    /// once in hold mode); anything else is a discrete event that replaces the channel and is recorded for the input work.
    /// Returns the grab the Kernel must hold now.
    mutating func commandGrab(_ value: GrabConstraint?, current: GrabConstraint?, body: Int, at time: Double) -> GrabConstraint? {
        pendingGrabTargets[body] = nil
        let move = value != nil && current?.vertex == value?.vertex && current?.compliance == value?.compliance && grabTargets[body] != nil
        if !move {
            grabSwitched[body] = true
            switchedGrabs[body] = value
        }
        guard let value else {
            grabTargets[body] = nil
            return nil
        }
        guard !holdMode, move, let current else {
            grabTargets[body] = PiecewiseLinearInput(value.target, at: time)
            return value
        }
        pendingGrabTargets[body] = value.target
        return current
    }

    /// A piece committed: the recorded grab events are booked.
    mutating func clearGrabSwitches() {
        grabSwitched = Array(repeating: false, count: grabSwitched.count)
        switchedGrabs = Array(repeating: nil, count: switchedGrabs.count)
    }

    /// Fill command (ramp mode): the level to reach at the end of the next frame.
    mutating func commandFill(_ level: Double, body: Int) {
        pendingFills[body] = min(max(level, 0.0), 1.0)
    }

    mutating func commandSoftness(_ target: Double, body: Int, at time: Double, duration: Double, responseRatio: Double) {
        softnessValues[body].ramp(to: target, from: time, duration: duration)
        softnessResponseRatios[body].ramp(to: responseRatio, from: time, duration: duration)
        softnessFrozenMixes[body].ramp(to: P3SoftnessResponse.frozenMix(target), from: time, duration: duration)
    }

    /// Frame start: every pending command becomes an input over [time, time + dt]; `fills` are the committed fills.
    mutating func layOut(at time: Double, frame dt: Double, fills: [Double]) {
        for body in fillRates.indices {
            if let level = pendingFills[body] { fillRates[body].set(rate: (level - fills[body]) / dt, from: time, to: time + dt) }
            if let target = pendingGrabTargets[body] { grabTargets[body]?.ramp(to: target, from: time, duration: dt) }
            pendingFills[body] = nil
            pendingGrabTargets[body] = nil
        }
    }

    /// Fill of `body` at the end t1 of a piece that starts at the committed input time t0 with fill `start`.
    func fill(body: Int, start: Double, from t0: Double, to t1: Double) -> Double {
        start + fillRates[body].integral(from: t0, to: t1)
    }

    /// Grab target of `body` at the end t1 of a piece (nil without a grab channel).
    func grabTarget(body: Int, at t1: Double) -> Vec2? { grabTargets[body]?.value(at: t1) }
}

enum WorldNewtonStart {
    case feasibleSeed
    case committedStart
}

enum WorldInputError: Error, Equatable {
    case unsupportedSelfContact
    case invalidQuadratureSpacing
    case invalidSegmentControl
    case inflationReferenceModeUnsupported(body: Int)
    case angleConstraintsUnsupported(body: Int)
    case missingShearModulus(body: Int)
    case nonUniformShearModulus(body: Int)
    case zeroComplianceGrab(body: Int)
    case bodyTopologyInvalid(body: Int)
    case boundariesIntersect(first: Int, second: Int)
    case materialContainment(inner: Int, outer: Int)
    case invalidObstacle(obstacle: Int)
    case invalidWindow(window: Int)
    case invalidWallPlane(index: Int)
    case bodyOutsideWall(body: Int, wall: Int)
    case invalidDisplayRegion(index: Int)
    case obstacleIntersectsBody(obstacle: Int, body: Int)
    case bodyInsideObstacle(body: Int, obstacle: Int)
    case obstacleInsideBodyMaterial(obstacle: Int, body: Int)
    case bodyBelowGround(body: Int)
    case invalidWeightRatio(body: Int)
    case invalidBodyIndex(Int)
    /// `KernelParameters.dampingRate` is a uniform velocity decay in the inertial target; every 2.x model sets it to 0.
    case nonzeroDampingRate(body: Int)
    /// A friction coefficient is negative or not finite, or the creep speed is not positive and finite.
    case invalidFriction
    /// `layers` does not have one entry per body.
    case invalidLayers
    /// Q73 requires the same material topology and an existing gas cell.
    case invalidSizeReplacement(body: Int)
    case invalidSharedNozzle
    case invalidConnection
}

/// A C-b contact exception. `nozzleVertices` is the ordered boundary path of the asset's isNozzle throat,
/// including the neck, lips and knot. The lip width is measured in the reference geometry, not supplied by a caller.
struct WorldSharedNozzleMember {
    let body: Int
    let nozzleVertices: [Int]
    let lips: (Int, Int)
}

struct WorldSharedNozzle {
    let members: [WorldSharedNozzleMember]
}

struct WorldNozzleExclusion {
    /// Edge IDs have the same ring-flattened order as TargetGraph and the body's CCD list.
    let edges: Set<Int>
    let vertices: Set<Int>
    let knotEdges: Set<Int>
    let knotVertices: Set<Int>
    /// Each knot-path endpoint also belongs to a neck edge; keep its contact with another knot edge active.
    let knotRootVertices: Set<Int>
    /// The excluded boundary path closed by its end chord, used only to localize material-containment exemption.
    let cap: [Int]
    /// Knot material is the set of asset triangles whose three vertices belong to nozzle.vertices (P3-E1).
    let knotTriangles: [[Int]]
    /// Every other material triangle belongs to the body or neck and must not be entered by another knot triangle.
    let bodyAndNeckTriangles: [[Int]]
}

enum WorldSharedNozzleContainment: String {
    /// Membership in the two members' excluded boundary paths alone exempts a contained source vertex.
    case excludedPaths
    /// The contained source must also lie in the target's nozzle path closed by its end chord.
    case endChordCap
    /// The end-chord cap, with knot material forbidden from overlapping the partner's body or neck triangles.
    case knotProtectedCap
}

enum WorldStopReason: String {
    case completed
    case converged
    case stalled
    case factorizationFailed
    case nonFiniteState
    case invalidTopology
    case localFillFailed
    case crossBodyIntersection
    case obstacleIntersection
    case groundPenetration
    /// `.committedStart` only: x0 is not a legal state against the external geometry at W1.
    case infeasibleStart
    /// Seed search: the committed start already touches along the space-time path (should not happen for a legal start).
    case seedStartInContact
    /// Seed search: the accumulated relative normal constraints admit no position (LDP/NNLS certificate).
    case seedInfeasible
    /// Seed search: the round budget ran out with contact still predicted along the path.
    case seedBudgetExhausted
    /// Seed search: the contact-free candidate inverts or flattens a material triangle along x0 -> z.
    case seedTriangleInfeasible
    /// Seed search: the small NNLS system could not be factorized or did not terminate within its iteration cap.
    case seedSolverFailed
    /// Acceptance: the space-time path (x0, W0) -> (x, W1) reaches contact.
    case acceptPathContact
    /// Acceptance: a material triangle inverts or flattens along x0 -> x.
    case acceptTriangleInfeasible
    /// Newton: an island solve reached `outerIterationCap` outer iterations without converging (design 3.1); the segment
    /// fails and goes to the split like any other failure.
    case outerBudgetExhausted

    var isSuccess: Bool { self == .completed || self == .converged }
}

struct WorldBody {
    var kernel: Kernel
    /// Uniform triangle shear modulus mu_A of this body (N/m).
    let shearModulusMu2D: Double
    /// Weight over inertial mass (latex + content - displaced ambient medium over latex + content + ambient added
    /// mass). The Kernel masses are the inertial masses used by inertia, drag, grab and contact; gravity acts on the body
    /// as g times this ratio, so added inertia is not counted as weight.
    let weightRatio: Double
    /// Normal-reference boundary weights w_i (half the adjacent reference edge lengths), local particle index.
    let boundaryWeights: [Double]
    /// Boundary vertices in ring order, local particle index.
    let boundaryVertices: [Int]
    /// P3-F material and contact modulus at the committed piece end.
    var softnessMaterialScale = 1.0
    var effectiveShearModulusMu2D: Double {
        softnessMaterialScale == 1.0 ? shearModulusMu2D : shearModulusMu2D * softnessMaterialScale
    }
}

/// Per-balloon committed softness and command-time frozen form. The snapshot is an input event and is retained through
/// the release ramp; it is cleared only after the mixed weight reaches zero on a committed piece.
struct WorldSoftnessState {
    var value = 50.0
    var responseRatio = 1.0
    var frozenMix = 0.0
    var snapshot: [Vec2]?
    var snapshotArea: Double?
    var snapshotGasVolume: Double?
    var snapshotRegionVolume: Double?
    var materialScale: Double {
        let base = P3SoftnessResponse.materialModulusRatio(value)
        let rigid = 1.0 + (P3SoftnessResponse.rigidMaterialRatio - 1.0) * frozenMix
        return base == 1.0 && rigid == 1.0 ? 1.0 : base * rigid
    }
}

/// P3-G connection selection. Pinning is deliberately separate: disconnect(.all) never unpins a body.
struct WorldConnectionKinds: OptionSet {
    let rawValue: Int
    static let rubberBandBalloon = Self(rawValue: 1 << 0)
    static let rubberBandWindow = Self(rawValue: 1 << 1)
    static let sharedNozzle = Self(rawValue: 1 << 2)
    static let all: Self = [.rubberBandBalloon, .rubberBandWindow, .sharedNozzle]
}

struct WorldNozzleAnchor: Equatable {
    let body: Int
    let knot: (Int, Int)

    static func == (a: Self, b: Self) -> Bool {
        a.body == b.body && a.knot.0 == b.knot.0 && a.knot.1 == b.knot.1
    }
}

struct WorldWindowEdgeAnchor: Equatable {
    enum Edge: String { case left, right, bottom, top }
    let edge: Edge
    let t: Double
    var isValid: Bool { t.isFinite && (0...1).contains(t) }
    func point(in r: WindowRectangle) -> Vec2? {
        guard isValid, r.left.isFinite, r.right.isFinite, r.bottom.isFinite, r.top.isFinite,
              r.right > r.left, r.top > r.bottom,
              (r.right - r.left).isFinite, (r.top - r.bottom).isFinite else { return nil }
        switch edge {
        case .left: return Vec2(x: r.left, y: r.bottom + t * (r.top - r.bottom))
        case .right: return Vec2(x: r.right, y: r.bottom + t * (r.top - r.bottom))
        case .bottom: return Vec2(x: r.left + t * (r.right - r.left), y: r.bottom)
        case .top: return Vec2(x: r.left + t * (r.right - r.left), y: r.top)
        }
    }
}

enum WorldBandEndpoint: Equatable {
    case body(WorldNozzleAnchor)
    /// Index into WorldConfiguration.windows, or -1 while absent; offset is from the rectangle's left-bottom origin.
    case window(index: Int, localOffset: Vec2)
}

struct WorldRubberBand: Equatable {
    let id: Int
    let source: WorldNozzleAnchor
    var endpoint: WorldBandEndpoint
    let restLength: Double
    let stiffness: Double
    /// c_b = 2 dampingRatio sqrt(k_b m_red); both the ratio and slack activation length are explicit until Q58 fixes defaults.
    let dampingRatio: Double
    let activationLength: Double
    var isActive: Bool
    /// Product window identity survives N2's compacted index table while the window is not tracked.
    var stableWindowID: Int? = nil
    /// Last committed endpoint while the window was present; retained throughout a temporary absence.
    var lastVisibleEndpoint: Vec2? = nil
    var windowEdgeAnchor: WorldWindowEdgeAnchor? = nil
}

struct WorldPin {
    let body: Int
    let particles: [Int]
    let weights: [Double]
    let target: Vec2
    let stiffness: Double
    let damping: Double
}

struct WorldBandPiece {
    let startLength: Double
    let taut: Double
    let damping: Double
}

/// A shared nozzle remains an ordinary set of per-body particles. Only the anchor positions are coupled.
struct WorldBindNode {
    var members: [WorldNozzleAnchor]
    var initialRests: [Double]
    var startedAt: Double
    var duration: Double
    var joined = false
    var equalities: [WorldBindEquality] = []

    func rest(_ member: Int, at time: Double) -> Double {
        let u = min(1.0, max(0.0, (time - startedAt) / duration))
        return initialRests[member] * (1.0 - u * u * (3.0 - 2.0 * u))
    }
}

/// A shared knot with three or more members needs space for each neck. The ordered throat path supplies opposing pairs.
struct WorldNozzlePinch {
    let first: Int
    let second: Int
    let initialWidth: Double
    let startedAt: Double
    let duration: Double
    let stiffness: Double

    func rest(at time: Double) -> Double {
        let u = min(1.0, max(0.0, (time - startedAt) / duration))
        return initialWidth * (1.0 - 0.7 * u * u * (3.0 - 2.0 * u))
    }
}

/// A quadratic, rigid-motion-covariant target for particles sampled from the neck region. The knot and a shoulder
/// cross section supply the moving local frame. The transverse coefficient changes with the bind schedule;
/// eligible boundary and interior particles can follow without an instantaneous edit.
struct WorldNozzlePreform {
    let particle: Int
    let knot: (Int, Int)
    let shoulder: (Int, Int)
    let along: Double
    let transverse: Double
    let finalScale: Double
    let startedAt: Double
    let duration: Double
    let stiffness: Double

    func scale(at time: Double) -> Double {
        let u = min(1.0, max(0.0, (time - startedAt) / duration))
        return 1.0 - (1.0 - finalScale) * u * u * (3.0 - 2.0 * u)
    }

    func residual(positions: [Vec2], at time: Double) -> Vec2 {
        let origin = (positions[knot.0] + positions[knot.1]) * 0.5
        let shoulderCenter = (positions[shoulder.0] + positions[shoulder.1]) * 0.5
        let axis = shoulderCenter - origin
        return positions[particle] - origin - axis * along - axis.perpendicularCCW * (transverse * scale(at: time))
    }

    func energy(positions: [Vec2], at time: Double) -> Double {
        let r = residual(positions: positions, at: time)
        return 0.5 * stiffness * Vec2.dot(r, r)
    }

    func add(to system: inout GlobalEnergySystem, positions: [Vec2], at time: Double,
             offset: Int, dofByParticle: [Int]) {
        let r = residual(positions: positions, at: time)
        let lateral = transverse * scale(at: time)
        system.energy += 0.5 * stiffness * Vec2.dot(r, r)
        func row(_ axis: Int) -> [GlobalEnergyJacobianEntry] {
            var values: [Int: Double] = [:]
            func add(_ particle: Int, _ component: Int, _ weight: Double) {
                let dof = dofByParticle[offset + particle]
                if dof >= 0 { values[dof + component, default: 0.0] += weight }
            }
            add(particle, axis, 1.0)
            for index in [knot.0, knot.1] {
                add(index, axis, -0.5 * (1.0 - along))
                add(index, 1 - axis, axis == 0 ? -0.5 * lateral : 0.5 * lateral)
            }
            for index in [shoulder.0, shoulder.1] {
                add(index, axis, -0.5 * along)
                add(index, 1 - axis, axis == 0 ? 0.5 * lateral : -0.5 * lateral)
            }
            return values.keys.sorted().compactMap { dof in
                let value = values[dof]!
                return value == 0.0 ? nil : GlobalEnergyJacobianEntry(dof: dof, value: value)
            }
        }
        for (axis, residual) in [r.x, r.y].enumerated() {
            let jacobian = row(axis)
            for entry in jacobian { system.gradient[entry.dof] += stiffness * residual * entry.value }
            system.lowRankRows.append(GlobalLowRankRow(firstDerivative: stiffness * residual,
                                                       secondDerivative: stiffness, jacobian: jacobian))
        }
    }
}

struct WorldBindEquality {
    let a: WorldNozzleAnchor
    let b: WorldNozzleAnchor
    let initialOffset: Vec2
    let startedAt: Double

    func target(at time: Double) -> Vec2 {
        let u = min(1.0, max(0.0, (time - startedAt) / 0.1))
        return initialOffset * (1.0 - u * u * (3.0 - 2.0 * u))
    }
}

struct WorldConnections {
    var bands: [WorldRubberBand] = []
    var bindNodes: [WorldBindNode] = []
    var pins: [WorldPin?]
    var bandPieces: [Int: WorldBandPiece] = [:]
    var bindPieces: [[WorldBandPiece]] = []
    var pinStarts: [Vec2?]
    var nextBandID = 0
    /// Sum of connection potential changes from commands since the last committed piece.
    var pendingSwitchEnergy = 0.0
    /// Discrete endpoint jump when an absent window returns at a different position.
    var pendingBandWork = 0.0

    init(bodyCount: Int) {
        pins = Array(repeating: nil, count: bodyCount)
        pinStarts = Array(repeating: nil, count: bodyCount)
    }

    mutating func removeBody(at removed: Int) {
        func shifted(_ anchor: WorldNozzleAnchor) -> WorldNozzleAnchor? {
            guard anchor.body != removed else { return nil }
            return WorldNozzleAnchor(body: anchor.body > removed ? anchor.body - 1 : anchor.body, knot: anchor.knot)
        }
        bands = bands.compactMap { band in
            guard let source = shifted(band.source) else { return nil }
            let endpoint: WorldBandEndpoint
            switch band.endpoint {
            case .body(let anchor):
                guard let next = shifted(anchor) else { return nil }
                endpoint = .body(next)
            case .window(let index, let offset): endpoint = .window(index: index, localOffset: offset)
            }
            return WorldRubberBand(id: band.id, source: source, endpoint: endpoint, restLength: band.restLength,
                                   stiffness: band.stiffness, dampingRatio: band.dampingRatio,
                                   activationLength: band.activationLength, isActive: band.isActive,
                                   stableWindowID: band.stableWindowID,
                                   lastVisibleEndpoint: band.lastVisibleEndpoint,
                                   windowEdgeAnchor: band.windowEdgeAnchor)
        }
        bindNodes = bindNodes.compactMap { node in
            var next = node
            next.members = node.members.compactMap(shifted)
            next.initialRests = node.members.indices.filter { node.members[$0].body != removed }.map { node.initialRests[$0] }
            next.equalities = node.equalities.compactMap { equality in
                guard let a = shifted(equality.a), let b = shifted(equality.b) else { return nil }
                return WorldBindEquality(a: a, b: b, initialOffset: equality.initialOffset, startedAt: equality.startedAt)
            }
            return next.members.count > 1 ? next : nil
        }
        pins.remove(at: removed)
        pinStarts.remove(at: removed)
        for index in pins.indices {
            guard let pin = pins[index] else { continue }
            pins[index] = WorldPin(body: index, particles: pin.particles, weights: pin.weights,
                                   target: pin.target, stiffness: pin.stiffness, damping: pin.damping)
        }
        bandPieces = bandPieces.filter { id, _ in bands.contains { $0.id == id } }
        bindPieces = []
    }
}

enum WorldConnectionMath {
    typealias Coefficient = (particle: Int, weight: Double)

    struct Equality {
        let jacobian: [GlobalEnergyJacobianEntry]
        /// J x - d at the current Newton iterate.
        let residual: Double

        func dot(_ vector: [Double]) -> Double { jacobian.reduce(0.0) { $0 + $1.value * vector[$1.dof] } }
    }

    /// Exact KKT Schur solve: equality rows have zero inverse stiffness in the small Schur block. The Kernel performs
    /// one K0 factorization for the gradient, ordinary low-rank rows and all equality Jacobians together.
    static func solveConstrained(system: GlobalEnergySystem, pattern: inout GlobalSparsePattern,
                                 equalities: [Equality], residualCheck: Bool,
                                 bufferedBaseValues: Bool = false, baseValuesObserver: ((Bool, Bool) -> Void)? = nil,
                                 numericSession: SparseNumericFactorSession? = nil,
                                 numericObserver: ((SparseNumericSessionEvent) -> Void)? = nil,
                                 numericSource: SparseNumericSolveSource = .direct) -> SparseSolveResult? {
        if equalities.isEmpty {
            return Kernel.solveSparsePositiveDefinite(system: system, pattern: &pattern, residualCheck: residualCheck,
                bufferedBaseValues: bufferedBaseValues, baseValuesObserver: baseValuesObserver,
                numericSession: numericSession, numericObserver: numericObserver, numericSource: numericSource)
        }
        var constrained = system
        constrained.lowRankRows.append(contentsOf: equalities.map {
            GlobalLowRankRow(firstDerivative: 0.0, secondDerivative: 0.0, jacobian: $0.jacobian,
                             equalityResidual: $0.residual)
        })
        return Kernel.solveSparsePositiveDefinite(system: constrained, pattern: &pattern, residualCheck: residualCheck,
                bufferedBaseValues: bufferedBaseValues, baseValuesObserver: baseValuesObserver,
                numericSession: numericSession, numericObserver: numericObserver, numericSource: numericSource)
    }

    static func constraintMultipliers(gradient: [Double], equalities: [Equality]) -> [Double]? {
        let n = equalities.count
        if n == 0 { return [] }
        var gram = Array(repeating: Array(repeating: 0.0, count: n), count: n)
        var rhs = Array(repeating: 0.0, count: n)
        for i in 0..<n {
            rhs[i] = -equalities[i].dot(gradient)
            for j in 0..<n {
                gram[i][j] = equalities[i].jacobian.reduce(0.0) { sum, entry in
                    sum + entry.value * equalities[j].jacobian.reduce(0.0) {
                        $0 + ($1.dof == entry.dof ? $1.value : 0.0)
                    }
                }
            }
        }
        return solveDenseSPD(gram, rhs)
    }

    static func solveDenseSPD(_ matrix: [[Double]], _ rhs: [Double]) -> [Double]? {
        let n = rhs.count
        var lower = Array(repeating: Array(repeating: 0.0, count: n), count: n)
        for i in 0..<n {
            for j in 0...i {
                var value = matrix[i][j]
                for k in 0..<j { value -= lower[i][k] * lower[j][k] }
                if i == j {
                    guard value > 0.0 && value.isFinite else { return nil }
                    lower[i][j] = sqrt(value)
                } else { lower[i][j] = value / lower[j][j] }
            }
        }
        var y = Array(repeating: 0.0, count: n)
        for i in 0..<n {
            y[i] = (rhs[i] - (0..<i).reduce(0.0) { $0 + lower[i][$1] * y[$1] }) / lower[i][i]
        }
        var x = Array(repeating: 0.0, count: n)
        for i in (0..<n).reversed() {
            x[i] = (y[i] - ((i + 1)..<n).reduce(0.0) { $0 + lower[$1][i] * x[$1] }) / lower[i][i]
        }
        return x
    }

    static func point(_ terms: [Coefficient], positions: [Vec2]) -> Vec2 {
        terms.reduce(.zero) { $0 + positions[$1.particle] * $1.weight }
    }

    /// A low-rank row for a scalar displacement along `direction`. It records the full gradient even when curvature
    /// is zero, so the K0 + Schur split remains exact for the first derivative.
    static func addRow(_ terms: [Coefficient], direction: Vec2, slope: Double, curvature: Double,
                       dofByParticle: [Int], to system: inout GlobalEnergySystem) {
        var jacobian: [GlobalEnergyJacobianEntry] = []
        for term in terms {
            let dof = dofByParticle[term.particle]
            if dof < 0 { continue }
            jacobian.append(GlobalEnergyJacobianEntry(dof: dof, value: term.weight * direction.x))
            jacobian.append(GlobalEnergyJacobianEntry(dof: dof + 1, value: term.weight * direction.y))
        }
        if jacobian.isEmpty { return }
        for entry in jacobian { system.gradient[entry.dof] += slope * entry.value }
        if curvature > 0.0 {
            system.lowRankRows.append(GlobalLowRankRow(firstDerivative: slope, secondDerivative: curvature, jacobian: jacobian))
        } else {
            for entry in jacobian { system.baseGradient[entry.dof] += slope * entry.value }
        }
    }

    /// Unilateral spring plus frozen tautness damping. The radial and tangent rows form the positive-semidefinite
    /// curvature approximation of G.2; the damping gradient keeps its exact (possibly negative) unloading value.
    static func addBand(_ terms: [Coefficient], fixed: Vec2, rest: Double, stiffness: Double,
                        piece: WorldBandPiece?, h: Double, positions: [Vec2], dofByParticle: [Int],
                        to system: inout GlobalEnergySystem) {
        let q = point(terms, positions: positions) - fixed
        let length = q.length
        let n = length > 1e-12 ? q / length : Vec2(x: 1.0, y: 0.0)
        let tangent = n.perpendicularCCW
        if length > rest {
            let stretch = length - rest
            system.energy += 0.5 * stiffness * stretch * stretch
            addRow(terms, direction: n, slope: stiffness * stretch, curvature: stiffness,
                   dofByParticle: dofByParticle, to: &system)
            addRow(terms, direction: tangent, slope: 0.0, curvature: stiffness * (1.0 - rest / length),
                   dofByParticle: dofByParticle, to: &system)
        } else if rest == 0.0 && length == 0.0 {
            // E = k|q|²/2 has a well-defined Hessian at coincident, zero-rest endpoints.
            addRow(terms, direction: Vec2(x: 1.0, y: 0.0), slope: 0.0, curvature: stiffness,
                   dofByParticle: dofByParticle, to: &system)
            addRow(terms, direction: Vec2(x: 0.0, y: 1.0), slope: 0.0, curvature: stiffness,
                   dofByParticle: dofByParticle, to: &system)
        }
        if let piece, piece.taut > 0.0, piece.damping > 0.0 {
            let rate = piece.damping * piece.taut * piece.taut / h
            let change = length - piece.startLength
            system.energy += 0.5 * rate * change * change
            addRow(terms, direction: n, slope: rate * change, curvature: rate,
                   dofByParticle: dofByParticle, to: &system)
            if length > 1e-12 {
                addRow(terms, direction: tangent, slope: 0.0, curvature: rate * max(0.0, change) / length,
                       dofByParticle: dofByParticle, to: &system)
            }
        }
    }

    static func addPin(_ terms: [Coefficient], target: Vec2, stiffness: Double, damping: Double,
                       start: Vec2?, h: Double, positions: [Vec2], dofByParticle: [Int],
                       to system: inout GlobalEnergySystem) {
        let anchor = point(terms, positions: positions)
        let spring = anchor - target
        system.energy += 0.5 * stiffness * Vec2.dot(spring, spring)
        addRow(terms, direction: Vec2(x: 1.0, y: 0.0), slope: stiffness * spring.x, curvature: stiffness,
               dofByParticle: dofByParticle, to: &system)
        addRow(terms, direction: Vec2(x: 0.0, y: 1.0), slope: stiffness * spring.y, curvature: stiffness,
               dofByParticle: dofByParticle, to: &system)
        if let start, damping > 0.0 {
            let delta = anchor - start
            let rate = damping / h
            system.energy += 0.5 * rate * Vec2.dot(delta, delta)
            addRow(terms, direction: Vec2(x: 1.0, y: 0.0), slope: rate * delta.x, curvature: rate,
                   dofByParticle: dofByParticle, to: &system)
            addRow(terms, direction: Vec2(x: 0.0, y: 1.0), slope: rate * delta.y, curvature: rate,
                   dofByParticle: dofByParticle, to: &system)
        }
    }
}

/// Internal differential-test trace of the unmodified line-search decision.
struct WorldLineSearchTrial: Sendable {
    let island: Int
    let outer: Int
    let candidate: Int
    let first: Bool
    let scale: Double
    let energyBefore: Double
    let trialEnergy: Double
    let accepted: Bool
}

struct WorldOuterDiagnostic {
    var island: Int
    var outerIteration: Int
    var energyBefore: Double
    var energyAfter: Double
    var acceptedStepScale: Double
    var linearResidualNorm: Double
    var relativeLinearResidual: Double
    var cpuSeconds: Double
    var crossRows: Int
    var externalRows: Int
    var groundRows: Int
    var selfRows: Int
    /// Friction rows (sticking frozen frames, |s| < eps) of the system assembled at the start of this outer iteration.
    var frictionRows: Int = 0
    /// Convergence readings of the exact Newton direction d of this outer iteration (`diagnostics.outerConvergence`; read
    /// from the linear solution only, they feed back into nothing; NaN when off or when the factorization failed, 0 when
    /// the gradient is exactly 0): the largest DOF correction |d_p| (m), the same per island body (island order), the
    /// largest predicted slip correction |J_q d| of a friction row (m, 0 without friction), the ratio
    /// q = max(|d|_inf / active displacement tolerance, max_q |J_q d| / (1e-3 eps)) of the stop test
    /// (the displacement tolerance is 1e-7 m normally and 1e-6 m with Q65 during overload), and the Newton decrement
    /// -g.d (J).
    var maximumCorrection: Double = .nan
    var maximumCorrectionByBody: [Double] = []
    var maximumSlipCorrection: Double = .nan
    var correctionRatio: Double = .nan
    var newtonDecrement: Double = .nan
}

/// One island solve of a segment (design 4.1, gate NB4), in solve order, including the solves an island merge later
/// replaced (`superseded`): its bodies, outer iterations and stop reason.
struct WorldIslandSolveRecord: Equatable {
    var bodies: [Int]
    var outerIterations: Int
    var stopReason: WorldStopReason
    var superseded: Bool
}

/// The island solve that failed a segment with `outerBudgetExhausted` (design 4.1, 4.4): its bodies and, per outer
/// iteration, q and the largest correction of every island body (island order), for offline reproduction and for naming
/// the body of the product's F4 rebuild. Filled with the outer-convergence diagnostic on or off (`WorldDiagnostics.none`
/// too): C entries each, the same values bitwise (gate NB6).
struct WorldExhaustedIsland {
    var bodies: [Int]
    var correctionRatios: [Double]
    var maximumCorrectionByBody: [[Double]]
}

/// One failed piece of a step, in order (the failure chain; design 4.1): start, local h, split depth, reason and the outer
/// iterations its island solves spent (0 for a seed failure).
struct WorldFailedPiece {
    var time: Double
    var h: Double
    var splitDepth: Int
    var reason: WorldStopReason
    var outerIterations: Int
    var islandSolves: [WorldIslandSolveRecord]
}

struct WorldSegmentDiagnostic {
    /// Policy-held geometry, distinct from failed/frozen islands and from executed Newton solves.
    var sleepingIslands: [[Int]] = []
    var sleepEnteredBodies: [Int] = []
    var sleepWokenBodies: [Int] = []
    var sleepKineticLoss = 0.0
    var time: Double
    var h: Double
    var stopReason: WorldStopReason
    var islands: [[Int]]
    var islandMerges: Int
    /// F2 experimental partial piece: bodies held at x0, with v1 = 0. Empty on ordinary commits.
    var frozenIslands: [[Int]] = []
    /// Each island kinetic row is evaluated independently from its particles; their sums must equal the whole piece.
    var islandKinetic: [WorldIslandKineticRow] = []
    /// Experimental core ledger rows; global gas/medium/friction/retreat rows still need separate attribution.
    var islandEnergy: [WorldIslandEnergyRow] = []
    var heldKineticLoss: Double = 0.0
    /// Q77 product fallback. These readings are present only when an exhausted leaf was accepted under the bounded
    /// nonconverged policy; `.completed` alone can still be the old data diagnostic `commitAtCap`.
    var boundedUnconvergedCommit = false
    var boundedMaximumCorrection = Double.nan
    var boundedEnergyResidual = Double.nan
    var boundedEnergyAllowance = Double.nan
    /// F4 attribution staging: only bodies named by the failed island event advance their consecutive count.
    var freezeCountedBodies: [Int] = []
    var consecutiveFreezeCounts: [Int] = []
    /// F4 experimental terminal event at this piece boundary. Recovery energy books the entire geometry and pair-state
    /// jump once; the listed pairs are diagnostic only and do not add a second release/admission row.
    var recoveredBody: Int?
    var recoveryEnergy: Double = 0.0
    var recoveryDeferredPairs: [WorldPairKey] = []
    var recoveryCount: Int = 0
    var outer: [WorldOuterDiagnostic]
    var crossRows: Int
    var externalRows: Int
    var groundRows: Int
    var selfRows: Int
    var minimumCrossGap: Double?
    var minimumExternalGap: Double?
    var minimumGroundGap: Double?
    var linearMomentum: Vec2
    var angularMomentum: Double
    var cpuSeconds: Double
    /// Halvings of the physical segment that produced this committed piece (0 = unsplit).
    var splitDepth: Int = 0
    /// Newton work of the piece (design 4.1): every island solve in solve order (including solves an island merge
    /// replaced), the most outer iterations of one of them, the outers past the nominal budget B summed over all of them
    /// (Sum max(0, n - B)) and the solves that used at least B outers.
    var islandSolves: [WorldIslandSolveRecord] = []
    var maximumOuterIterations: Int = 0
    var extendedOuterIterations: Int = 0
    var nominalBudgetFilledSolves: Int = 0
    /// Space-time CCD rounds and relative normal constraints of the seed search.
    var seedRounds: Int = 0
    var seedConstraints: Int = 0
    var q82TriangleSeedRetriedFromCommittedStart: Bool = false
    /// External-geometry work (dE/dW . dW at the committed end state), drag and material dissipation of this piece (J).
    var externalWork: Double = 0.0
    /// External-geometry work as the line integral of dE/dW . dW along the accepted space-time path of this piece (J).
    var pathExternalWork: Double = 0.0
    /// CPU time of the energy ledger of this piece (diagnostic; included in cpuSeconds, not needed by the solve).
    var ledgerCPUSeconds: Double = 0.0
    var dragDissipation: Double = 0.0
    var materialDissipation: Double = 0.0
    /// Potential jump of a window re-split at the start of this piece (new minus old split, at the start state, J): an
    /// external input event booked apart from the work.
    var resampleEnergy: Double = 0.0
    var obstacleOffsets: [Vec2] = []
    var windowRectangles: [WindowRectangle] = []
    /// Keyframe interval (split) of every window on this piece.
    var windowIntervals: [Int] = []
    /// Body-window pairs admitted at the start of this piece and the contact potential they switch on at the start
    /// state (an external input event booked apart from the work, like `resampleEnergy`).
    var pairAdmissions: [WorldPairEvent] = []
    var admissionEnergy: Double = 0.0
    /// Body-window pairs still deferred on this piece.
    var deferredPairs: Int = 0
    /// Legs of the solver polyline that certified the piece when the straight chord x0 -> x did not (0: chord accepted).
    var polylineLegs: Int = 0
    /// Earliest contact of the straight chord when the polyline certified the piece (nil: chord accepted, or ground).
    var chordEvent: WorldSeedConstraint?
    /// Committed input time after the piece (its end t1) and the inputs every body took there (fill, grab target).
    var inputTime: Double = 0.0
    var fills: [Double] = []
    var grabTargets: [Vec2?] = []
    /// End-point input work (dE/du)(x1; u1).(u1 - u0) of the fill (gas input) and of the grab target (hand), u0 being the
    /// inputs committed by the previous piece (`World.inputWork`); positive when the input does positive work on the bodies.
    var gasInputWork: Double = 0.0
    /// Q82 exact material-reference work from regional redistribution at fixed end moles and accepted positions.
    var localFillEventWork: Double = 0.0
    #if BALLOON_PRODUCT_LOCAL_FILL
    /// Regional allocation diagnostics only; these are not additional World ledger dissipation rows.
    var localAllocationDissipation: Double = 0.0
    var localAllocationRelease: Double = 0.0
    var localTransportDissipation: Double = 0.0
    #endif
    /// P3-F end-point potential change at fixed accepted positions and moles, new softness minus previous softness.
    var softnessChangeWork: Double = 0.0
    /// Work of the piece-start frozen uniform nozzle force and of the jet air field (P3-D3); zero without a jet.
    var jetWork: Double = 0.0
    var handWork: Double = 0.0
    /// Readings at x1: grab force on every grabbed body (target - x_v)/compliance, and the shared-cavity residual
    /// A(x1) - A_goal(f1) of every body.
    var grabForces: [Vec2?] = []
    var areaResiduals: [Double] = []
    /// Phase 3 B hands (`HandInputs`): dissipation of the relative hand damping on this piece (J, >= 0; its hand work is in
    /// `handWork`), and the hand force readings at x1 of every active grab or move.
    var handDissipation: Double = 0.0
    var handReadings: [WorldHandReading] = []
    /// G: command potential jumps, prescribed window-endpoint work and connection damping on this piece.
    var connectionSwitchEnergy: Double = 0.0
    var bandWork: Double = 0.0
    var bindTargetWork: Double = 0.0
    var connectionDissipation: Double = 0.0
    /// Friction frames frozen at the start of this piece (design A.2) and the friction dissipation
    /// Sum_q mu*lambda_q*f1(|s_q(x1)|)*|s_q(x1)| >= 0 at the committed end state (NaN with the ledger off).
    var frictionFrames: Int = 0
    var frictionDissipation: Double = 0.0
    /// Work the prescribed external geometry does on the bodies through friction (the end-point rule of design 0.4
    /// applied to D_fric): Sum_q mu*lambda_q*f1(|s_q(x1)|)*sgn(s_q(x1))*c_q, c_q the prescribed part of s_q(x1) (the
    /// window or polyline nodes' W1 - W0); positive when the geometry does positive work (NaN with the ledger off).
    var frictionInputWork: Double = 0.0
    /// Phase 3 C-a (`World.advancePairStates`): pair transitions at the start of this piece in their fixed order, the
    /// potential of admitted pairs removed there (-E_pair(x0) summed, J, <= 0; `admissionEnergy` holds the admitted ones,
    /// body-external, body-body and ground), the separation potential E_sep(x0) switched on in body pairs entering the
    /// deferred state (input, J, >= 0) and removed from deferred pairs that were admitted or excluded (negative input, J,
    /// <= 0), the committed layers, the deferred body pairs after the piece and the separation potential E_sep(x1) stored
    /// in them (segmentState; NaN when off).
    var pairTransitions: [WorldPairTransition] = []
    var releaseEnergy: Double = 0.0
    var separationAdmission: Double = 0.0
    var separationRelease: Double = 0.0
    var layers: [WorldLayer] = []
    var deferredBodyPairs: Int = 0
    var separationEnergy: Double = 0.0
    /// Phase 3 D1 gas ledger rows, readings and events of the piece (nil without a gas body).
    var gas: WorldGasRecord?
    /// P3-E1 medium record (nil unless the environment channels are on or a body has per-particle masses).
    var medium: WorldMediumRecord?
    /// Addendum A.2.7: orientation-hold readings at x1 (with `diagnostics.segmentState`); their work and dissipation are in
    /// `handWork` and `handDissipation`.
    var orientationReadings: [WorldOrientationReading] = []
    /// Phase 3 H: separation drive terms of this piece and the work they did on the bodies, E_d(x0) - E_d(x1) (an input,
    /// J; NaN with the ledger off), and the retreat events committed with this piece (the first piece of their frame).
    var separationDrives: Int = 0
    var separationDriveWork: Double = 0.0
    var retreatEvents: [WorldRetreatEvent] = []
    /// P3-H follow-up: rigid-mode hold terms of this piece and their dissipation grad E_hold(x1).(x1 - x0) (J; NaN with the
    /// ledger off).
    var retreatHolds: Int = 0
    var retreatHoldDissipation: Double = 0.0
}

struct WorldIslandKineticRow {
    var bodies: [Int]
    /// Committed kinetic energy before the piece-start mass update; the outflow/accretion rows account for its jump.
    var before: Double
    var after: Double
    /// Only a frozen island: kinetic energy after its mass update and before its velocity is zeroed.
    var heldLoss: Double
}

struct WorldIslandEnergyRow {
    var bodies: [Int]
    var storedStart: Double
    var storedEnd: Double
    var externalWork: Double
    var pathExternalWork: Double
    var dragDissipation: Double
    var materialDissipation: Double
    var jetAirWork: Double
    var fillInputWork: Double
    var handWork: Double
    var gasMoleWork: Double = 0.0
    var localFillEventWork: Double = 0.0
    var mediumChangeWork: Double = 0.0
    var gravityWork: Double = 0.0
    var jetWork: Double = 0.0
    var massAccretionLoss: Double = 0.0
    var massOutflowKinetic: Double = 0.0
    var recoveryEnergy: Double = 0.0
    var frictionDissipation: Double = 0.0
    var frictionInputWork: Double = 0.0
    var handDissipation: Double = 0.0
    var retreatHoldDissipation: Double = 0.0
    var softnessChangeWork: Double = 0.0
    var separationDriveWork: Double = 0.0
    var admissionEnergy: Double = 0.0
    var releaseEnergy: Double = 0.0
    var separationAdmission: Double = 0.0
    var separationRelease: Double = 0.0
    var resampleEnergy: Double = 0.0

    /// One island owns every booked input row; cross-body stored terms follow the ascending-island prefix convention.
    var ledgerInput: Double {
        let ordinary = externalWork + frictionInputWork + resampleEnergy + admissionEnergy + releaseEnergy
            + separationAdmission + separationRelease + fillInputWork + gasMoleWork + mediumChangeWork
            + softnessChangeWork + handWork + jetWork + separationDriveWork + massOutflowKinetic + recoveryEnergy
        return localFillEventWork == 0.0 ? ordinary : ordinary + localFillEventWork
    }

    var ledgerDissipation: Double {
        dragDissipation + materialDissipation + frictionDissipation + handDissipation
            + retreatHoldDissipation + massAccretionLoss
    }

    /// Algebraic residual of this island's recorded rows. It may include implicit-Euler numerical dissipation.
    func ledgerResidual(kinetic: WorldIslandKineticRow) -> Double {
        kinetic.after - kinetic.before + storedEnd - storedStart - gravityWork
            + ledgerDissipation + kinetic.heldLoss - ledgerInput
    }
}

/// Relative normal displacement constraint n.[(z_p-x0_p)-((1-s)(z_a-x0_a)+s(z_b-x0_b))] >= 0 built from the earliest
/// space-time event. Indices are in the all-body layout (bodies' particles, then external quadrature nodes); owners are
/// the body index or -1-k for external geometry k. The ground has edge0 = edge1 = -1 and normal +y.
struct WorldSeedConstraint {
    var point: Int
    var edge0: Int
    var edge1: Int
    var pointOwner: Int
    var edgeOwner: Int
    var edgeParameter: Double
    var normal: Vec2
    var eventFraction: Double
}

/// A nonnegative Lawson-Hanson multiplier on one original seed row. `weight` is the NNLS solution in the normalized
/// augmented system; it is absent for a zero-norm row, which never entered that system.
struct WorldSeedCertificateRow {
    var rowIndex: Int
    var weight: Double?
    var constraint: WorldSeedConstraint?

    /// The ground and self-contact have no body-window pair. External owner -1-k denotes window k.
    var bodyWindowPair: (body: Int, external: Int)? {
        guard let constraint else { return nil }
        if constraint.pointOwner >= 0 && constraint.edgeOwner < 0 && constraint.edgeOwner != Int.min {
            return (constraint.pointOwner, -1 - constraint.edgeOwner)
        }
        if constraint.edgeOwner >= 0 && constraint.pointOwner < 0 && constraint.pointOwner != Int.min {
            return (constraint.edgeOwner, -1 - constraint.pointOwner)
        }
        return nil
    }
}

enum WorldSeedCertificateKind {
    case nnls
    case zeroNorm
}

struct WorldSeedInfeasibilityCertificate {
    var kind: WorldSeedCertificateKind
    var rows: [WorldSeedCertificateRow]

    /// Q79: sum positive NNLS row weights for each body-window pair. Stable product IDs break exact ties, while
    /// local body/external indices remain the returned World pair. Zero-norm rows have no rankable weight.
    func dominantBodyWindowPair(bodyID: (Int) -> Int, windowID: (Int) -> Int) -> (body: Int, external: Int)? {
        guard kind == .nnls else { return nil }
        var pairs: [(body: Int, external: Int, weight: Double)] = []
        for row in rows.sorted(by: { $0.rowIndex < $1.rowIndex }) {
            guard let pair = row.bodyWindowPair, let weight = row.weight,
                  weight.isFinite, weight > 0 else { continue }
            if let index = pairs.firstIndex(where: { $0.body == pair.body && $0.external == pair.external }) {
                pairs[index].weight += weight
            } else {
                pairs.append((pair.body, pair.external, weight))
            }
        }
        guard let selected = pairs.sorted(by: { lhs, rhs in
            if lhs.weight != rhs.weight { return lhs.weight > rhs.weight }
            let leftBody = bodyID(lhs.body), rightBody = bodyID(rhs.body)
            if leftBody != rightBody { return leftBody < rightBody }
            return windowID(lhs.external) < windowID(rhs.external)
        }).first else { return nil }
        return (selected.body, selected.external)
    }

    var involvedBodies: [Int] {
        var result: [Int] = []
        for row in rows {
            guard let constraint = row.constraint else { continue }
            for owner in [constraint.pointOwner, constraint.edgeOwner] where owner >= 0 && !result.contains(owner) {
                result.append(owner)
            }
        }
        return result.sorted()
    }
}

/// Why a body-window pair without a legal motion history is not strictly legal (the first failing check).
enum WorldPairBlock: String {
    case boundariesIntersect
    case bodyInsideObstacle
    case obstacleInsideBodyMaterial
    /// No crossing or containment, but some distance is zero (the contact energy is infinite).
    case touching
    /// Body pair only: a boundary vertex of one body lies in the other's material (phase 3 C-a).
    case materialContainment
}

/// Insertion (deferral) or admission of one body-window pair.
struct WorldPairEvent {
    var time: Double
    var body: Int
    var external: Int
    /// false: the pair was inserted deferred (with `block` when it was not strictly legal then); true: admitted.
    var admitted: Bool
    var block: WorldPairBlock?
    /// E_AW of the pair at the checked state when it was strictly legal; at admission this potential is switched on and
    /// booked as an input (`WorldSegmentDiagnostic.admissionEnergy`).
    var energy: Double?
}

/// Product Q79: a currently admitted body-window pair is held deferred until the end of a transactional frame retry.
/// The command changes no committed pair state; the transition and its potential release occur on a successful piece.
struct WorldWindowDeferral {
    var body: Int
    var external: Int
    var until: Double
}

/// Frozen inputs of a failed segment: committed start state, inertial target y, Newton initial iterate (the seed z when
/// one was found), external-geometry offsets W0/W1, the seed constraints and the unresolved event.
struct WorldFrozenSegment {
    var time: Double
    var h: Double
    var positions: [[Vec2]]
    var velocities: [[Vec2]]
    var inverseMasses: [[Double]]
    var inertialTarget: [[Vec2]]
    var initialIterate: [[Vec2]]
    var fills: [Double]
    var grabs: [GrabConstraint?]
    var reason: WorldStopReason = .completed
    /// Q82 failure stage, populated only for a rejected local-fill candidate.
    var localFillDetail: String?
    var splitDepth: Int = 0
    var obstacleTime: Double = 0.0
    var obstacleOffsetsStart: [Vec2] = []
    var obstacleOffsetsEnd: [Vec2] = []
    var windowRectanglesStart: [WindowRectangle] = []
    var windowRectanglesEnd: [WindowRectangle] = []
    var seedRounds: Int = 0
    var seedConstraints: [WorldSeedConstraint] = []
    /// Q82 seed diagnosis. Scale is the largest straight-line fraction of x0 to z that keeps material triangles feasible.
    var seedTriangleScale: Double = 1
    var seedLimitingBody: Int = -1
    var seedLimitingTriangle: Int = -1
    /// Why the committed-start retry did not replace this seed. Empty when the failure is not a triangle seed.
    var seedRetryBlock: String = ""
    var failingEvent: WorldSeedConstraint?
    var seedCertificate: WorldSeedInfeasibilityCertificate?
    /// Failures after Newton only: the solved end state x and the solver polyline (seed z, then the accepted Newton
    /// iterates) that the acceptance check tried after the chord.
    var solvedPositions: [[Vec2]] = []
    var solverPolyline: [[[Vec2]]] = []
    /// N4 candidate positions of successful islands when another island failed; not a committed state.
    var partialPositions: [[Vec2]] = []
    var failedIslands: [[Int]] = []
    var successfulIslands: [[Int]] = []
    var frozenBoxOverlaps: [WorldFrozenIslandOverlap] = []
    var staticContactRechecks: [WorldFrozenIslandOverlap] = []
    /// F3 safety gate: admitted real-window pairs already illegal at the candidate piece start.
    var invalidAdmittedWindows: [(body: Int, external: Int)] = []
    /// Committed input time at the piece start, and the inputs the failed piece took at its end (fill, grab).
    var inputTime: Double = 0.0
    var inputFills: [Double] = []
    var inputGrabs: [GrabConstraint?] = []
    /// Hand anchors [kind][body] the failed piece took at its end (targets at t1).
    var inputHands: [[HandAnchor?]] = []
    /// Layers, removal flags and pair admissions the failed piece took after its start transitions (phase 3 C-a).
    var inputPairFilter: WorldPairFilter?
    /// Phase 3 D1: end-point moles of the failed piece's gas bodies (nil for a non-gas or bypassed body).
    var inputMoles: [Double?] = []
    /// Orientation holds [body] of the failed piece (addendum A.2.7).
    var inputOrientations: [OrientationHold?] = []
    /// Newton work of the failed piece (design 4.1): its island solves and their outer iterations, and with
    /// `outerBudgetExhausted` the q history of the failed island solve.
    var islandSolves: [WorldIslandSolveRecord] = []
    var outerIterations: Int = 0
    var exhaustedIsland: WorldExhaustedIsland?
}

struct WorldStepResult {
    var stopReason: WorldStopReason
    var segments: [WorldSegmentDiagnostic]
    var failure: WorldFrozenSegment?
    /// Number of segment halvings performed during this step (successful or not).
    var splits: Int = 0
    /// Stop reason of every failed piece that was halved, in order (splits == splitCauses.count).
    var splitCauses: [WorldStopReason] = []
    /// Every failed piece of this step in order, the halved ones and the final one of a failed step (design 4.1), and the
    /// outer iterations they spent (Sum of their `outerIterations`): with the committed pieces' outers the step's real work.
    var failedPieces: [WorldFailedPiece] = []
    var failedOuterIterations: Int = 0
    /// Number of Q79 deferral retries actually queued at a failed segment start.
    var seedDeferralRetries: Int = 0
    /// F1 prototype work beyond the ordinary depth-three split tree; zero on all data and default product paths.
    var productExtraSegments: Int = 0
}

struct WorldSegmentSolution {
    var positions: [[Vec2]]
    var stopReason: WorldStopReason
    var islands: [[Int]]
    var islandMerges: Int
    var outer: [WorldOuterDiagnostic]
    /// Whole-world states after every accepted Newton step, island after island (the other islands held at the initial
    /// iterate); the last one equals `positions`. Empty on failure.
    var path: [[[Vec2]]] = []
    /// Every island solve in solve order (`WorldIslandSolveRecord`), and on `outerBudgetExhausted` the failed one.
    var islandSolves: [WorldIslandSolveRecord] = []
    var exhaustedIsland: WorldExhaustedIsland?
    /// All failed islands that exhausted Newton's budget in an experimental partial solve; exhaustedIsland above keeps
    /// the legacy first-failure frozen-record contract.
    var exhaustedIslands: [WorldExhaustedIsland] = []
    /// N4 experimental result: failures do not discard the accepted Newton candidates of distant islands. These are
    /// diagnostic candidates only until the frozen-box and static-contact recheck can authorize a partial commit.
    var failedIslands: [[Int]] = []
    var successfulIslands: [[Int]] = []
    var frozenBoxOverlaps: [WorldFrozenIslandOverlap] = []
    var staticContactRechecks: [WorldFrozenIslandOverlap] = []
}

struct WorldFrozenIslandOverlap {
    var moving: [Int]
    var frozen: [Int]
}

/// Index space of one island: island bodies' particles concatenated, then every external quadrature node.
struct IslandLayout {
    let bodyIndices: [Int]
    let particleOffsets: [Int]
    let particleCounts: [Int]
    let obstacleNodeOffsets: [Int]
    let particleCount: Int
    let bodyDOFMaps: [[Int]]
    let dofByParticle: [Int]
    let dofCount: Int
    let rowDOFs: [[Int]]
    let rowOffsets: [Int]
    let includeDragCoupling: Bool
    let bodyRings: [[Ring]]
    let bodyTargets: [BoundaryIntegratedContact.TargetGraph]
    let bodySources: [[Int]]
    let bodySourceWeights: [[Double]]
    let obstacleTargets: [BoundaryIntegratedContact.TargetGraph]
    let obstacleSources: [[Int]]
    let obstacleCornerNodes: [[Int]]
    /// Body ring edges and polyline edges; window edges are tested separately behind the SDF broad phase.
    let ccdEdges: [(i0: Int, i1: Int)]
    let ccdOwners: [Int]
    let ccdNozzleExcluded: [Bool]
    let ccdNozzleKnot: [Bool]
    /// Every body ring edge in island index space and its local body.
    let bodyEdges: [(i0: Int, i1: Int)]
    let bodyEdgeOwners: [Int]
    /// Admission of every (local body, external) pair; a deferred pair enters no energy, CCD or acceptance check.
    let admitted: [[Bool]]
    /// External index and polygon edges of every window.
    let windowEdges: [(external: Int, edges: [(i0: Int, i1: Int)])]
}

struct WorldContactCounts {
    var crossRows = 0
    var externalRows = 0
    var groundRows = 0
    var selfRows = 0
    var frictionRows = 0
}

/// K0 patterns of the islands a World solves, each with its symbolic analysis (the Accelerate symbolic factorization, or
/// the portable ordering, elimination tree and supernodes of `PortableSparseCholesky`), most recently used first. The key
/// is exact: sparse backend, DOF count, drag coupling and the row DOF lists of the island layout (they change with the
/// island's bodies, fixed particles and grab rows); an entry is returned only when its whole key compares equal. A
/// pattern is a pure function of its key, so a hit returns the arrays a rebuild gives, nothing depends on what was cached
/// before, and a failed piece may leave entries behind without effect on committed state. Owned by one World (its value
/// copies share it and see the same pure function); not thread-safe. With capacity 0 every lookup builds a pattern that
/// the caller releases.
final class WorldPatternCache {
    /// Compared field by field in declaration order, so a differing DOF count or row count rejects an entry at once.
    struct Key: Equatable {
        let backend: SparseBackend
        let dofCount: Int
        let includeDragCoupling: Bool
        let rowDOFs: [[Int]]
    }

    let capacity: Int
    private var entries: [(key: Key, pattern: GlobalSparsePattern)] = []
    private(set) var hits = 0
    private(set) var misses = 0
    private(set) var evictions = 0

    init(capacity: Int) {
        precondition(capacity >= 0)
        self.capacity = capacity
    }

    deinit {
        for entry in entries { Self.release(entry.pattern) }
    }

    var count: Int { entries.count }

    static func release(_ pattern: GlobalSparsePattern) {
        if let symbolic = pattern.symbolicFactorization { SparseCleanup(symbolic) }
    }

    /// The pattern of the key; `callerReleases` is true when the cache does not keep it (capacity 0), and the caller then
    /// releases it with `release` after its last solve. A kept pattern stays valid until a later lookup evicts it.
    func pattern(
        rowDOFs: [[Int]], dofCount: Int, includeDragCoupling: Bool, backend: SparseBackend = .selected
    ) -> (pattern: GlobalSparsePattern, callerReleases: Bool)? {
        let key = Key(backend: backend, dofCount: dofCount, includeDragCoupling: includeDragCoupling, rowDOFs: rowDOFs)
        if capacity == 0 {
            misses += 1
            return Kernel.makeGlobalSparsePattern(rowDOFs: rowDOFs, dofCount: dofCount, includeDragCoupling: includeDragCoupling, backend: backend)
                .map { ($0, true) }
        }
        if let index = entries.firstIndex(where: { $0.key == key }) {
            hits += 1
            let entry = entries.remove(at: index)
            entries.insert(entry, at: 0)
            return (entry.pattern, false)
        }
        misses += 1
        guard let pattern = Kernel.makeGlobalSparsePattern(
            rowDOFs: rowDOFs, dofCount: dofCount, includeDragCoupling: includeDragCoupling, backend: backend
        ) else { return nil }
        entries.insert((key, pattern), at: 0)
        if entries.count > capacity {
            Self.release(entries.removeLast().pattern)
            evictions += 1
        }
        return (pattern, false)
    }
}

/// Exact topology-derived layout cache. Transaction copies share it; no numerical state is stored.
/// Keys strongly retain reference tokens to prevent address reuse, and a lock protects worker access.
final class WorldLayoutCache {
    struct BodyKey: Equatable {
        let referenceIdentity: AnyObject
        let particleCount: Int
        let freeParticles: [Bool]
        let grabVertex: Int?
        let materialRelaxationActive: Bool
        let needsDragCoupling: Bool
        let boundaryVertices: [Int]
        let boundaryWeightBits: [UInt64]
        let excludedEdges: Set<Int>?
        let knotEdges: Set<Int>?
        let admitted: [Bool]
        static func == (a: Self, b: Self) -> Bool {
            a.referenceIdentity === b.referenceIdentity && a.particleCount == b.particleCount
                && a.freeParticles == b.freeParticles && a.grabVertex == b.grabVertex
                && a.materialRelaxationActive == b.materialRelaxationActive
                && a.needsDragCoupling == b.needsDragCoupling && a.boundaryVertices == b.boundaryVertices
                && a.boundaryWeightBits == b.boundaryWeightBits && a.excludedEdges == b.excludedEdges
                && a.knotEdges == b.knotEdges && a.admitted == b.admitted
        }
    }
    struct ExternalKey: Equatable {
        let nodeCount: Int
        let corners: [Int]
        let isWindow: Bool
    }
    struct Key: Equatable {
        let bodyIndices: [Int]
        let bodies: [BodyKey]
        let external: [ExternalKey]
        let areaCoupling: GlobalMaterialAreaCoupling
        let shapeEnergy: GlobalMaterialShapeEnergy
    }
    let capacity: Int
    private let lock = NSLock()
    private var entries: [(key: Key, layout: IslandLayout)] = []
    private var hitCount = 0
    private var missCount = 0
    init(capacity: Int) { precondition(capacity >= 0); self.capacity = capacity }
    var readings: (hits: Int, misses: Int, count: Int) {
        lock.lock(); defer { lock.unlock() }
        return (hitCount, missCount, entries.count)
    }
    func layout(for key: Key, build: () -> IslandLayout) -> IslandLayout {
        lock.lock(); defer { lock.unlock() }
        if capacity > 0, let index = entries.firstIndex(where: { $0.key == key }) {
            hitCount += 1
            return entries[index].layout
        }
        missCount += 1
        let layout = build()
        if capacity > 0 {
            if entries.count == capacity { entries.removeFirst() }
            entries.append((key, layout))
        }
        return layout
    }
}

struct World {
    private(set) var bodies: [WorldBody]
    private(set) var configuration: WorldConfiguration
    /// Host performance-alarm state. It affects the Newton stop only when the Q65 option is enabled.
    private(set) var isOverloaded: Bool = false
    private(set) var sleepingBodies: [Bool] = []
    private(set) var balloonSleepDiagnostics: [WorldBalloonSleepDiagnostic] = []
    private(set) var sleepQuietSeconds: [Double] = []
    private var pendingSleepWake = false
    private var sleepGravity: Vec2?
    let quadratures: [KinematicQuadrature]
    private(set) var time: Double = 0.0
    /// Committed external-geometry clock and translations W(obstacleTime); written only together with the body state.
    private(set) var obstacleTime: Double = 0.0
    private(set) var obstacleOffsets: [Vec2]
    /// Committed keyframe interval of every window (it fixes the split counts); written with the body state.
    private(set) var windowIntervals: [Int]
    /// Admission of every body-external pair [body][external]. Pairs of the initial configuration are admitted (the
    /// initial state is checked strictly); a window inserted later starts deferred for every body and a deferred pair is
    /// admitted at the first piece start where it is strictly legal. Written with the body state.
    private(set) var pairAdmitted: [[Bool]]
    /// Every deferral and admission, in order; written with the body state.
    private(set) var pairEvents: [WorldPairEvent] = []
    /// Windows inserted since the last committed piece, for revaluing pending separation when bodies are born or removed.
    private(set) var pendingInsertedWindows: [Int] = []
    /// Product Q79 commands awaiting the next successful piece. A failed piece preserves each command.
    private(set) var windowDeferrals: [WorldWindowDeferral] = []
    /// Quadrature change when a streaming window's two-keyframe interval replaces the committed interval.
    private(set) var pendingWindowResamples: [Double] = []
    /// Per-body sources of pending window jumps for the experimental N4 island ledger, indexed [window][body].
    private(set) var pendingWindowResampleByBody: [[Double]] = []
    /// Potential removed by a window that disappeared at the committed boundary, booked by the next accepted piece.
    private(set) var pendingWindowReleaseEnergy = 0.0
    private(set) var pendingWindowSeparationRelease = 0.0
    private(set) var pendingWindowReleaseByBody: [Double] = []
    private(set) var pendingWindowSeparationReleaseByBody: [Double] = []
    /// Committed screen planes per body. The initial fixed list comes from `configuration.wallPlanes`; a boundary scene
    /// replaces the list at a committed boundary and may give different bodies different display walls.
    private(set) var wallPlanes: [[WorldHalfPlane]]
    private(set) var boundaryScene: WorldBoundaryScene?
    private(set) var pendingWallReleaseEnergy = 0.0
    /// Scene changes before a piece are discrete pair transitions; the next successful piece reports them together with
    /// its normal admission transitions. A failed piece leaves them pending.
    private(set) var pendingWallTransitions: [WorldPairTransition] = []
    /// Committed input time (it equals `time`); written only together with the body state, so a failed piece leaves it.
    private(set) var inputTime: Double = 0.0
    private(set) var inputs: InputSchedule
    private(set) var softness: [WorldSoftnessState]
    /// Inputs committed by the last piece: u0 of the next piece's end-point input work. A hold-mode command changes the
    /// Kernel value at once, so its jump is booked by the next piece. Written with the body state.
    private(set) var inputStartFills: [Double]
    private(set) var inputStartGrabs: [GrabConstraint?]
    /// Phase 3 B grab and move anchors, their target channels and the committed hand inputs; written with the body state.
    private(set) var hands: HandInputs
    /// Phase 3 C-a pair filter (design C.2, C.3): committed layer and removal flag of every body, the admission of every
    /// body pair [a][b] (symmetric) and of every body's ground pair, the filter commands waiting for the next piece start and
    /// every transition in order. A pair is excluded while its filter fails, deferred while the filter holds and it is not
    /// admitted, admitted otherwise (`WorldPairState`); admitted implies the filter holds. Written with the body state.
    private(set) var pairFilter: WorldPairFilter
    /// A body belongs to at most one shared nozzle. These masks are immutable during C-b; G will command node changes.
    private(set) var sharedNozzleGroup: [Int?]
    private(set) var nozzleExclusions: [WorldNozzleExclusion?]
    private var nozzlePinches: [[WorldNozzlePinch]]
    private var nozzlePreforms: [[WorldNozzlePreform]]
    private var nextSharedNozzleGroupID: Int
    private var dynamicSharedNozzleGroupIDs: Set<Int> = []
    /// P3-G connections and the damping references frozen at the current trial piece start.
    private(set) var connections: WorldConnections
    /// Phase 3 D1 single-cell gas (WorldGas.swift): cells, rate channels, settings and events; written with the body state.
    private(set) var gas = WorldGas()
    #if BALLOON_PRODUCT_LOCAL_FILL
    /// Default nil. Regional Q82 history and the associated material reference move only with a committed trial.
    var localFills: [WorldLocalFillCell?] = []
    #endif
    /// P3-E1 environment channels (WorldGas.swift `WorldEnvironment`); nil keeps the step's gravity and the gas settings'
    /// ambient (every earlier gate). Written only through commands at the committed input time.
    private(set) var environment: WorldEnvironment?
    /// P3-E1: the fill maps of the piece end pressure p_env(t1) (trial only, committed into the cells with the piece).
    private(set) var gasPieceMaps: [P3FillMap?] = []
    /// Phase 3 H retreat controller state (`WorldRetreat`): per-body timers and cause, the RNG, the flags and commands, the
    /// frame computed at the frame start and every committed event; written with the body state.
    private(set) var retreat: WorldRetreat
    /// F4 staging state. A successful non-frozen piece resets a body's consecutive freeze count.
    private(set) var consecutiveFreezeCounts: [Int]
    private(set) var recoveryCount: Int = 0
    /// Phase 3 H: separation drive terms frozen at the start of the piece being solved (set on the trial only, cleared
    /// before the commit, so a committed World never carries them and `storedEnergy` never sees them).
    private(set) var pieceDrives: [WorldSeparationDriveTerm] = []
    /// P3-H follow-up: the rigid-mode hold terms frozen at the start of the piece being solved (trial only, like pieceDrives).
    private(set) var pieceHolds: [WorldRetreatHoldTerm] = []
    /// Derived solver data only (see `WorldPatternCache`), never part of the committed state.
    let patternCache: WorldPatternCache
    private let layoutCache: WorldLayoutCache
    var layoutCacheReadings: (hits: Int, misses: Int, count: Int) { layoutCache.readings }
    /// Each lane exclusively owns its mutable sparse factorization cache. World value copies share these derived
    /// caches, but World advancement remains confined to the owning physics thread and the synchronous join.
    private let islandWorkerCaches: [WorldPatternCache]
    /// Shared by World value copies; a lease is acquired before any enabled outer execution/cache access.
    private let cohortAssemblyTeam = BoundedAssemblyTeam()
    func releaseCohortAssemblyResources() { cohortAssemblyTeam.stopHelpers() }
    var cohortAssemblyHelperCount: Int { cohortAssemblyTeam.helperCount }
    mutating func configureCohortAssemblyParallelism(_ enabled: Bool) {
        if !enabled { cohortAssemblyTeam.stopHelpers() }
        configuration.cohortAssemblyParallelism = enabled
    }

    /// `layers` (default all `.normal`) is the committed layer of every body; the initial state is checked strictly only for
    /// the pairs whose filter holds (a restored state may overlap a body of another layer).
    init(bodies kernels: [Kernel], configuration: WorldConfiguration = WorldConfiguration(), weightRatios: [Double]? = nil, layers: [WorldLayer]? = nil, sharedNozzles: [WorldSharedNozzle] = []) throws {
        guard configuration.selfContact == .disabled || configuration.selfContact == .boundaryIntegratedBarrier else {
            throw WorldInputError.unsupportedSelfContact
        }
        guard configuration.kinematicQuadratureSpacing > 0.0, configuration.kinematicQuadratureSpacing.isFinite else {
            throw WorldInputError.invalidQuadratureSpacing
        }
        guard weightRatios.map({ $0.count == kernels.count }) ?? true else { throw WorldInputError.invalidWeightRatio(body: -1) }
        guard layers.map({ $0.count == kernels.count }) ?? true else { throw WorldInputError.invalidLayers }
        var bodies: [WorldBody] = []
        for (index, given) in kernels.enumerated() {
            let weightRatio = weightRatios?[index] ?? 1.0
            bodies.append(try Self.makeBody(given, index: index, configuration: configuration, weightRatio: weightRatio))
        }
        for (index, obstacle) in configuration.obstacles.enumerated() {
            guard Self.obstacleIsValid(obstacle) else { throw WorldInputError.invalidObstacle(obstacle: index) }
        }
        for (index, window) in configuration.windows.enumerated() {
            guard Self.windowIsValid(window) else { throw WorldInputError.invalidWindow(window: index) }
        }
        for (index, plane) in configuration.wallPlanes.enumerated() {
            guard plane.normal.isFinite, plane.offset.isFinite,
                  abs(plane.normal.lengthSquared - 1.0) <= 1e-12 else { throw WorldInputError.invalidWallPlane(index: index) }
        }
        guard configuration.maxSplitDepth >= 0, configuration.seedRoundBudget > 0, configuration.patternCacheCapacity >= 0,
              (1...8).contains(configuration.islandParallelism),
              configuration.outerIterationBudget > 0, configuration.outerIterationCap >= configuration.outerIterationBudget,
              configuration.productRecoveryThreshold > 0,
              configuration.productBoundedCommit?.isValid ?? true else {
            throw WorldInputError.invalidSegmentControl
        }
        guard configuration.balloonFriction >= 0.0, configuration.balloonFriction.isFinite,
              configuration.windowFriction >= 0.0, configuration.windowFriction.isFinite,
              configuration.frictionCreepSpeed > 0.0, configuration.frictionCreepSpeed.isFinite else {
            throw WorldInputError.invalidFriction
        }
        guard configuration.layoutCacheCapacity >= 0 else { throw WorldInputError.invalidSegmentControl }
        guard configuration.balloonSleepAfterSeconds.isFinite,
              (0.5...60.0).contains(configuration.balloonSleepAfterSeconds) else {
            throw WorldInputError.invalidSegmentControl
        }
        self.layoutCache = WorldLayoutCache(capacity: configuration.layoutCacheCapacity)
        self.patternCache = WorldPatternCache(capacity: configuration.patternCacheCapacity)
        self.islandWorkerCaches = configuration.islandParallelism > 1
            ? (0..<configuration.islandParallelism).map { _ in
                WorldPatternCache(capacity: configuration.patternCacheCapacity)
            } : []
        self.bodies = bodies
        self.sleepingBodies = Array(repeating: false, count: bodies.count)
        self.sleepQuietSeconds = Array(repeating: 0.0, count: bodies.count)
        #if BALLOON_PRODUCT_LOCAL_FILL
        self.localFills = Array(repeating: nil, count: bodies.count)
        #endif
        self.pairAdmitted = Array(repeating: Array(repeating: true, count: configuration.obstacles.count + configuration.windows.count), count: bodies.count)
        self.obstacleOffsets = configuration.obstacles.map { $0.offset(at: 0.0) }
        self.windowIntervals = configuration.windows.map { $0.interval(at: 0.0) }
        self.pendingWindowResamples = Array(repeating: 0.0, count: configuration.windows.count)
        self.pendingWindowResampleByBody = Array(
            repeating: Array(repeating: 0.0, count: bodies.count), count: configuration.windows.count)
        self.pendingWindowReleaseByBody = Array(repeating: 0.0, count: bodies.count)
        self.pendingWindowSeparationReleaseByBody = Array(repeating: 0.0, count: bodies.count)
        self.wallPlanes = Array(repeating: configuration.wallPlanes, count: bodies.count)
        self.boundaryScene = nil
        self.configuration = configuration
        self.inputs = InputSchedule(holdMode: configuration.inputHoldMode, grabs: kernels.map(\.grab), at: 0.0)
        self.softness = Array(repeating: WorldSoftnessState(), count: kernels.count)
        self.inputStartFills = kernels.map(\.fill)
        self.inputStartGrabs = kernels.map(\.grab)
        self.hands = HandInputs(holdMode: configuration.inputHoldMode, bodyCount: kernels.count, rotation: configuration.handRotation)
        self.pairFilter = WorldPairFilter(layers: layers ?? Array(repeating: .normal, count: kernels.count), wallCount: configuration.wallPlanes.count)
        var nozzleGroups = [Int?](repeating: nil, count: kernels.count)
        var nozzleMasks = [WorldNozzleExclusion?](repeating: nil, count: kernels.count)
        for (group, node) in sharedNozzles.enumerated() {
            guard node.members.count >= 2 else { throw WorldInputError.invalidSharedNozzle }
            for member in node.members {
                guard kernels.indices.contains(member.body), nozzleGroups[member.body] == nil,
                      let mask = Self.nozzleExclusion(member, rings: kernels[member.body].reference.rings,
                                                      reference: kernels[member.body].reference.restPositions,
                                                      triangles: kernels[member.body].reference.triangleConstraints) else {
                    throw WorldInputError.invalidSharedNozzle
                }
                nozzleGroups[member.body] = group
                nozzleMasks[member.body] = mask
            }
        }
        self.sharedNozzleGroup = nozzleGroups
        self.nozzleExclusions = nozzleMasks
        self.nozzlePinches = Array(repeating: [], count: kernels.count)
        self.nozzlePreforms = Array(repeating: [], count: kernels.count)
        self.nextSharedNozzleGroupID = sharedNozzles.count
        self.connections = WorldConnections(bodyCount: kernels.count)
        self.retreat = WorldRetreat(bodyCount: kernels.count, seed: configuration.retreat?.seed ?? 0)
        self.consecutiveFreezeCounts = Array(repeating: 0, count: kernels.count)
        self.quadratures = configuration.obstacles.map {
            KinematicQuadrature(polyline: $0, spacing: configuration.kinematicQuadratureSpacing)
        }
        for b in bodies.indices {
            for k in 0..<externalCount where !externalPairFilter(body: b, external: k, pairFilter) { pairAdmitted[b][k] = false }
        }
        try validateInitialState()
    }

    /// The same per-body validation and drag pass-down for construction and runtime birth.
    private static func makeBody(_ given: Kernel, index: Int, configuration: WorldConfiguration, weightRatio: Double) throws -> WorldBody {
        var kernel = given
        try configuration.boundaryDrag?.apply(to: &kernel)
        guard configuration.inflationReferenceMode == .sharedGeometry
            || (configuration.areaCoupling == .sharedCavity && kernel.reference.inflationReferenceGeometry != nil) else {
            throw WorldInputError.inflationReferenceModeUnsupported(body: index)
        }
        guard kernel.reference.angleConstraints.isEmpty else { throw WorldInputError.angleConstraintsUnsupported(body: index) }
        guard let mu = kernel.reference.triangleConstraints.first?.shearModulusMu2D else {
            throw WorldInputError.missingShearModulus(body: index)
        }
        guard kernel.reference.triangleConstraints.allSatisfy({ $0.shearModulusMu2D == mu }) else {
            throw WorldInputError.nonUniformShearModulus(body: index)
        }
        guard kernel.grab?.compliance != 0.0 else { throw WorldInputError.zeroComplianceGrab(body: index) }
        guard kernel.parameters.dampingRate == 0.0 else { throw WorldInputError.nonzeroDampingRate(body: index) }
        guard kernel.topologyIsValid(positions: kernel.state.positions, checkOrientation: true) else {
            throw WorldInputError.bodyTopologyInvalid(body: index)
        }
        guard weightRatio.isFinite else { throw WorldInputError.invalidWeightRatio(body: index) }
        return WorldBody(
            kernel: kernel,
            shearModulusMu2D: mu,
            weightRatio: weightRatio,
            boundaryWeights: BoundaryIntegratedContact.referenceWeights(
                restPositions: kernel.reference.restPositions, rings: kernel.reference.rings,
                particleCount: kernel.state.positions.count
            ),
            boundaryVertices: kernel.reference.rings.flatMap(\.indices)
        )
    }

    private static func massCentroid(_ state: ParticleState) -> Vec2 {
        var mass = 0.0
        var sum = Vec2.zero
        for p in state.positions.indices where state.inverseMasses[p] > 0.0 {
            let value = 1.0 / state.inverseMasses[p]
            mass += value
            sum += state.positions[p] * value
        }
        if mass > 0.0 { return sum / mass }
        return state.positions.reduce(Vec2.zero, +) / Double(state.positions.count)
    }

    /// Install the display scene at the committed boundary. An unchanged plane keeps its admission; removed planes
    /// release their potential and new planes start deferred, then enter on the next legal piece start. Call each frame
    /// so that a body crossing to another nearest display is reassigned. `draggedBodies` carries the product's current
    /// drag/grab selection for soft mode; removing bodies are taken from the committed and pending filter state.
    mutating func setBoundaryScene(_ scene: WorldBoundaryScene, draggedBodies: Set<Int> = []) throws {
        guard scene.touchTolerance >= 0.0, scene.touchTolerance.isFinite else {
            throw WorldInputError.invalidDisplayRegion(index: -1)
        }
        for (index, r) in scene.displays.enumerated() {
            guard [r.left, r.right, r.bottom, r.top].allSatisfy(\.isFinite), r.left < r.right, r.bottom < r.top else {
                throw WorldInputError.invalidDisplayRegion(index: index)
            }
        }
        let positions = bodies.map(\.kernel.state.positions)
        var nextPlanes: [[WorldHalfPlane]] = []
        var nextAdmissions: [[Bool]] = []
        let transitionStart = pendingWallTransitions.count
        for b in bodies.indices {
            let removing = pairFilter.pendingRemoving[b] ?? pairFilter.removing[b]
            let selected = scene.planes(for: Self.massCentroid(bodies[b].kernel.state),
                                        dragged: draggedBodies.contains(b), removing: removing)
            var retained = Set<Int>()
            var admitted: [Bool] = []
            var entering: [WorldPairTransition] = []
            for plane in selected {
                let newIndex = admitted.count
                let matching = wallPlanes[b].indices.first { old in
                    !retained.contains(old) && wallPlanes[b][old].normal.x == plane.normal.x
                        && wallPlanes[b][old].normal.y == plane.normal.y && wallPlanes[b][old].offset == plane.offset
                }
                if let matching {
                    retained.insert(matching)
                    admitted.append(pairFilter.wallAdmitted[b][matching])
                } else {
                    admitted.append(false)
                    let blocked = positions[b].contains { Vec2.dot(plane.normal, $0) <= plane.offset }
                    entering.append(WorldPairTransition(
                        time: time, pair: .wall(body: b, wall: newIndex), from: .excluded, to: .deferred,
                        block: blocked ? .bodyInsideObstacle : nil, switchedEnergy: 0.0, separationSwitched: 0.0
                    ))
                }
            }
            for old in wallPlanes[b].indices where !retained.contains(old) {
                let wasAdmitted = pairFilter.wallAdmitted[b][old]
                let prior = Self.state(filter: wallPairFilter(body: b, pairFilter), admitted: wasAdmitted)
                if prior == .excluded { continue }
                let switched = wasAdmitted ? -wallPairEnergy(b, wall: old, positions: positions) : 0.0
                pendingWallReleaseEnergy += switched
                pendingWallTransitions.append(WorldPairTransition(
                    time: time, pair: .wall(body: b, wall: old), from: prior, to: .excluded,
                    block: nil, switchedEnergy: switched, separationSwitched: 0.0
                ))
            }
            pendingWallTransitions.append(contentsOf: entering)
            nextPlanes.append(selected)
            nextAdmissions.append(admitted)
        }
        if configuration.balloonSleepEnabled,
           wallPlanes.map({ $0.map { [$0.normal.x, $0.normal.y, $0.offset] } })
            != nextPlanes.map({ $0.map { [$0.normal.x, $0.normal.y, $0.offset] } }) {
            requestSleepWake()
        }
        wallPlanes = nextPlanes
        pairFilter.wallAdmitted = nextAdmissions
        pairFilter.transitions.append(contentsOf: pendingWallTransitions[transitionStart...])
        boundaryScene = scene
    }

    /// Birth at the committed boundary. Existing bodies and their scheduled inputs are retained exactly. All new contact
    /// pairs start deferred, so an overlap at birth enters neither CCD nor the barrier until a later legal piece start.
    /// Product IDs are owned by the facade; the returned index may change after a later `removeBody`.
    mutating func insertBody(_ kernel: Kernel, weightRatio: Double = 1.0, layer: WorldLayer = .normal) throws -> Int {
        let index = bodies.count
        let body = try Self.makeBody(kernel, index: index, configuration: configuration, weightRatio: weightRatio)
        discardPendingRetreatFrame()
        bodies.append(body)
        sleepingBodies.append(false)
        balloonSleepDiagnostics = []
        sleepQuietSeconds.append(0.0)
        requestSleepWake()
        #if BALLOON_PRODUCT_LOCAL_FILL
        localFills.append(nil)
        #endif
        for window in pendingWindowResampleByBody.indices { pendingWindowResampleByBody[window].append(0.0) }
        pendingWindowReleaseByBody.append(0.0)
        pendingWindowSeparationReleaseByBody.append(0.0)
        inputs.appendBody(grab: body.kernel.grab, at: inputTime)
        softness.append(WorldSoftnessState())
        inputStartFills.append(body.kernel.fill)
        inputStartGrabs.append(body.kernel.grab)
        hands.appendBody()
        sharedNozzleGroup.append(nil)
        nozzleExclusions.append(nil)
        nozzlePinches.append([])
        nozzlePreforms.append([])
        connections.pins.append(nil)
        connections.pinStarts.append(nil)
        pairFilter.layers.append(layer)
        pairFilter.removing.append(false)
        for row in pairFilter.bodyAdmitted.indices { pairFilter.bodyAdmitted[row].append(false) }
        pairFilter.bodyAdmitted.append(Array(repeating: false, count: bodies.count))
        pairFilter.groundAdmitted.append(false)
        let planes = boundaryScene.map { $0.planes(for: Self.massCentroid(body.kernel.state), removing: false) } ?? configuration.wallPlanes
        wallPlanes.append(planes)
        pairFilter.wallAdmitted.append(Array(repeating: false, count: planes.count))
        pairFilter.pendingLayers.append(nil)
        pairFilter.pendingRemoving.append(nil)
        pairAdmitted.append(Array(repeating: false, count: externalCount))
        if !gas.cells.isEmpty {
            gas.cells.append(nil)
            gas.channels.append(GasRateChannel())
        }
        retreat.states.append(P3RetreatState())
        consecutiveFreezeCounts.append(0)
        retreat.disabled.append(false)
        retreat.commands.append([])
        retreat.pendingDisabled.append(nil)
        retreat.holds.append(nil)
        retreat.lastReadings = []
        let positions = bodies.map(\.kernel.state.positions)
        let frames = committedExternal
        for k in 0..<externalCount where externalPairFilter(body: index, external: k, pairFilter) {
            let check = pairBlock(body: index, external: k, positions: positions, frames: frames)
            pairEvents.append(WorldPairEvent(time: time, body: index, external: k, admitted: false, block: check.block, energy: check.energy))
        }
        recomputePendingInsertedWindowSeparation()
        return index
    }

    /// Physically removes a body after the facade decides its removal animation has left the display. Pending input and
    /// contact state of every surviving body shifts with its index; per-index diagnostic histories start a new epoch.
    mutating func removeBody(at body: Int) throws {
        guard bodies.indices.contains(body) else { throw WorldInputError.invalidBodyIndex(body) }
        discardPendingRetreatFrame()
        disconnect([body], kinds: .all)
        connections.removeBody(at: body)
        bodies.remove(at: body)
        sleepingBodies.remove(at: body)
        balloonSleepDiagnostics = []
        sleepQuietSeconds.remove(at: body)
        #if BALLOON_PRODUCT_LOCAL_FILL
        localFills.remove(at: body)
        #endif
        for window in pendingWindowResampleByBody.indices { pendingWindowResampleByBody[window].remove(at: body) }
        for window in pendingWindowResamples.indices {
            pendingWindowResamples[window] = pendingWindowResampleByBody[window].reduce(0.0, +)
        }
        pendingWindowReleaseByBody.remove(at: body)
        pendingWindowSeparationReleaseByBody.remove(at: body)
        pendingWindowReleaseEnergy = pendingWindowReleaseByBody.reduce(0.0, +)
        pendingWindowSeparationRelease = pendingWindowSeparationReleaseByBody.reduce(0.0, +)
        inputs.removeBody(at: body)
        softness.remove(at: body)
        inputStartFills.remove(at: body)
        inputStartGrabs.remove(at: body)
        hands.removeBody(at: body)
        sharedNozzleGroup.remove(at: body)
        nozzleExclusions.remove(at: body)
        nozzlePinches.remove(at: body)
        nozzlePreforms.remove(at: body)
        for survivor in sharedNozzleGroup.indices {
            guard let group = sharedNozzleGroup[survivor], dynamicSharedNozzleGroupIDs.contains(group) else { continue }
            if sharedNozzleGroup.filter({ $0 == group }).count < 2 {
                sharedNozzleGroup[survivor] = nil
                nozzleExclusions[survivor] = nil
                nozzlePinches[survivor] = []
                nozzlePreforms[survivor] = []
            }
        }
        pairFilter.layers.remove(at: body)
        pairFilter.removing.remove(at: body)
        pairFilter.bodyAdmitted.remove(at: body)
        for row in pairFilter.bodyAdmitted.indices { pairFilter.bodyAdmitted[row].remove(at: body) }
        pairFilter.groundAdmitted.remove(at: body)
        pairFilter.wallAdmitted.remove(at: body)
        wallPlanes.remove(at: body)
        pendingWallTransitions = pendingWallTransitions.compactMap { transition in
            guard case .wall(let owner, let wall) = transition.pair, owner != body else { return nil }
            var survivor = transition
            survivor.pair = .wall(body: owner > body ? owner - 1 : owner, wall: wall)
            return survivor
        }
        pendingWallReleaseEnergy = pendingWallTransitions.reduce(0.0) { $0 + $1.switchedEnergy }
        pairFilter.pendingLayers.remove(at: body)
        pairFilter.pendingRemoving.remove(at: body)
        pairFilter.transitions = pendingWallTransitions
        pairAdmitted.remove(at: body)
        windowDeferrals = windowDeferrals.compactMap { deferral in
            guard deferral.body != body else { return nil }
            var survivor = deferral
            if survivor.body > body { survivor.body -= 1 }
            return survivor
        }
        pairEvents = []
        if !gas.cells.isEmpty {
            gas.cells.remove(at: body)
            gas.channels.remove(at: body)
        }
        gas.events = []
        if !gasPieceMaps.isEmpty { gasPieceMaps.remove(at: body) }
        retreat.states.remove(at: body)
        consecutiveFreezeCounts.remove(at: body)
        retreat.disabled.remove(at: body)
        retreat.commands.remove(at: body)
        retreat.pendingDisabled.remove(at: body)
        retreat.holds.remove(at: body)
        retreat.events = []
        retreat.lastReadings = []
        recomputePendingInsertedWindowSeparation()
        requestSleepWake()
    }

    /// Q73 physical resize at a committed boundary. The facade builds a new reference Kernel with the same topology and
    /// already scaled current positions; this method replaces only this body's physical baseline, retaining its index,
    /// velocity field, input schedules, gas switches, layer, retreat state and the other bodies. Contact pairs involving
    /// the changed geometry restart deferred, as at runtime birth. The resize itself is an externally commanded jump;
    /// a product ledger needs an explicit size-change work row before enabling diagnostics for this command.
    mutating func replaceBodySize(at body: Int, kernel given: Kernel, registration: WorldGasRegistration) throws {
        guard bodies.indices.contains(body) else { throw WorldInputError.invalidBodyIndex(body) }
        let previous = bodies[body]
        #if BALLOON_PRODUCT_LOCAL_FILL
        guard localFills[body] == nil else { throw WorldInputError.invalidSizeReplacement(body: body) }
        #endif
        guard let priorCell = gas.cell(body), priorCell.liquidVolume == 0,
              priorCell.standardMoles > 0, registration.standardMoles > 0,
              given.state.positions.count == previous.kernel.state.positions.count,
              given.reference.rings.count == previous.kernel.reference.rings.count,
              zip(given.reference.rings, previous.kernel.reference.rings).allSatisfy({ $0.indices == $1.indices && $0.role == $1.role }),
              given.reference.triangleConstraints.count == previous.kernel.reference.triangleConstraints.count,
              given.state.velocities == previous.kernel.state.velocities,
              inputs.pendingFills[body] == nil,
              inputs.grabTargets[body] == nil,
              HandKind.allCases.indices.allSatisfy({ hands.anchors[$0][body] == nil && hands.pending[$0][body] == nil }) else {
            throw WorldInputError.invalidSizeReplacement(body: body)
        }
        let ratio = registration.standardMoles / priorCell.standardMoles
        guard ratio.isFinite, ratio > 0 else { throw WorldInputError.invalidSizeReplacement(body: body) }
        var cell = priorCell
        cell.registration = registration
        cell.map = P3FillMap(response: registration.response, tensionRatio: priorCell.map.tensionRatio,
                             ambientPressure: priorCell.map.ambientPressure, liquidVolume: 0)
        cell.moles *= ratio
        cell.mixture.scale(to: cell.moles)
        cell.initialMoles *= ratio
        cell.totalInput *= ratio
        cell.totalOutput *= ratio
        cell.totalVented *= ratio
        guard cell.moles.isFinite, cell.moles > 0 else { throw WorldInputError.invalidSizeReplacement(body: body) }
        var kernel = given
        kernel.setFill(cell.fill(moles: cell.moles))
        kernel.updateActiveInflationReference(mode: configuration.inflationReferenceMode)
        var replacement = try Self.makeBody(kernel, index: body, configuration: configuration, weightRatio: previous.weightRatio)
        replacement.softnessMaterialScale = previous.softnessMaterialScale
        let oldPositions = previous.kernel.state.positions
        let newPositions = kernel.state.positions
        let oldCenter = previous.boundaryVertices.reduce(Vec2.zero) { $0 + oldPositions[$1] }
            / Double(previous.boundaryVertices.count)
        let newCenter = replacement.boundaryVertices.reduce(Vec2.zero) { $0 + newPositions[$1] }
            / Double(replacement.boundaryVertices.count)
        let scale = sqrt(max(Geometry.netArea(positions: newPositions, rings: kernel.reference.rings), 0)
                         / max(Geometry.netArea(positions: oldPositions, rings: previous.kernel.reference.rings), 1e-18))
        guard scale.isFinite, scale > 0, (newCenter - oldCenter).length <= 1e-8 else {
            throw WorldInputError.invalidSizeReplacement(body: body)
        }
        var scaledSoftness = softness[body]
        scaledSoftness.snapshot = scaledSoftness.snapshot?.map { oldCenter + ($0 - oldCenter) * scale }
        scaledSoftness.snapshotArea = scaledSoftness.snapshotArea.map { $0 * scale * scale }
        scaledSoftness.snapshotGasVolume = scaledSoftness.snapshotGasVolume.map { $0 * scale * scale * scale }
        scaledSoftness.snapshotRegionVolume = scaledSoftness.snapshotRegionVolume.map { $0 * scale * scale * scale }
        let target = cell.masses(moles: cell.moles, ambientDensity: gas.settings.ambientDensity,
                                 frozenMix: scaledSoftness.frozenMix, snapshotRegionVolume: scaledSoftness.snapshotRegionVolume)
        var state = replacement.kernel.state
        if let oldDistribution = priorCell.distribution {
            let distribution = WorldMassDistribution(kernel: replacement.kernel, nozzleVertices: registration.nozzleVertices,
                                                      knotThickness: oldDistribution.knotThickness)
            cell.distribution = distribution
            let parts = cell.massParts(moles: cell.moles, ambientDensity: gas.settings.ambientDensity,
                                       frozenMix: scaledSoftness.frozenMix, snapshotRegionVolume: scaledSoftness.snapshotRegionVolume)
            let masses = distribution.masses(latex: parts.latex, content: parts.content, displaced: parts.displaced, added: parts.added)
            for i in state.inverseMasses.indices where state.inverseMasses[i] > 0 { state.inverseMasses[i] = 1.0 / masses.inertial[i] }
            cell.weightRatios = zip(masses.weight, masses.inertial).map { $0 / $1 }
        } else {
            let currentMass = HandAnchor.inertialMass(replacement.kernel)
            let massRatio = target.inertial / currentMass
            for i in state.inverseMasses.indices where state.inverseMasses[i] > 0 { state.inverseMasses[i] /= massRatio }
        }
        replacement.kernel.state = state
        cell.inertialMass = target.inertial
        cell.weightRatio = target.weight / target.inertial
        cell.baseAirDrag = replacement.kernel.parameters.airDragCoefficient
        if environment != nil, cell.referenceDensity > 0 {
            try replacement.kernel.setAirDragCoefficient(cell.baseAirDrag * gas.settings.ambientDensity / cell.referenceDensity)
        }
        discardPendingRetreatFrame()
        bodies[body] = replacement
        gas.cells[body] = cell
        gas.channels[body].scaleAmounts(by: ratio)
        softness[body] = scaledSoftness
        inputStartFills[body] = replacement.kernel.fill
        if body < gasPieceMaps.count { gasPieceMaps[body] = nil }
        for other in bodies.indices where other != body {
            pairFilter.bodyAdmitted[body][other] = false
            pairFilter.bodyAdmitted[other][body] = false
        }
        pairFilter.groundAdmitted[body] = false
        pairAdmitted[body] = Array(repeating: false, count: externalCount)
        pairFilter.transitions = []
        retreat.lastReadings = []
        recomputePendingInsertedWindowSeparation()
        requestSleepWake()
    }

    private mutating func recomputePendingInsertedWindowSeparation() {
        guard configuration.windowSeparation else { return }
        let frames = committedExternal
        let positions = bodies.map(\.kernel.state.positions)
        pairFilter.insertedSeparation = pendingInsertedWindows.reduce(0.0) { total, k in
            total + bodies.indices.reduce(0.0) { sum, b in
                sum + (externalPairFilter(body: b, external: k, pairFilter)
                    ? windowSeparationEnergy(body: b, external: k, positions: positions, frames: frames) : 0.0)
            }
        }
    }

    static func pairShearModulus(_ first: Double, _ second: Double) -> Double {
        2.0 * first * second / (first + second)
    }

    /// Fill command. Hold mode sets the Kernel fill at once; otherwise `amount` is reached at the end of the next frame.
    mutating func setFill(_ amount: Double, body: Int) {
        precondition(amount.isFinite, "fill must be finite")
        precondition(gas.cell(body) == nil, "a gas body takes gas commands, not fill levels")
        if inputs.holdMode { bodies[body].kernel.setFill(amount) } else { inputs.commandFill(amount, body: body) }
        requestSleepWake()
    }

    /// A setting command starts its slope at the committed input time. Capture the last committed shape before changing
    /// any target channel, so a direct 50 -> 0 command freezes the shape the user sees at command arrival.
    mutating func setSoftness(_ target: Double, body: Int) {
        precondition(target.isFinite && (0.0...100.0).contains(target), "softness must be in [0, 100]")
        precondition(bodies.indices.contains(body))
        if target < P3SoftnessResponse.freezeThreshold && softness[body].frozenMix == 0.0 && softness[body].snapshot == nil {
            captureSoftnessSnapshot(body: body)
        }
        let ratio = target < P3SoftnessResponse.freezeThreshold
            ? softness[body].responseRatio : P3SoftnessResponse.responseTensionRatio(target)
        inputs.commandSoftness(target, body: body, at: inputTime, duration: gas.settings.effectiveTransitionDuration, responseRatio: ratio)
        requestSleepWake()
    }

    private mutating func captureSoftnessSnapshot(body: Int) {
        let positions = bodies[body].kernel.state.positions
        softness[body].snapshot = positions
        softness[body].snapshotArea = Geometry.netArea(positions: positions, rings: bodies[body].kernel.reference.rings)
        populateSoftnessGasSnapshot(body: body)
    }

    private mutating func populateSoftnessGasSnapshot(body: Int) {
        guard let positions = softness[body].snapshot, let cell = gas.cell(body) else { return }
        let chamberArea = cell.registration.chamberLoops.map { loops in
            loops.reduce(0.0) { $0 + PolygonArea.signed(positions, $1) }
        } ?? PolygonArea.signed(positions, cell.registration.chamber.vertexIDs)
        softness[body].snapshotGasVolume = max(cell.registration.response.volume(area: chamberArea) - cell.liquidVolume,
            P3GasConstants.minimumGasVolumeFraction * cell.registration.limitVolume)
        softness[body].snapshotRegionVolume = cell.registration.regions.reduce(0.0) { total, region in
            let area = PolygonArea.signed(positions, region.vertexIDs)
            let volume: Double
            switch region.volumeModel {
            case let .blob(coefficient): volume = coefficient * pow(max(area - region.deflatedArea, 0.0), 1.5)
            case let .tube(length):
                let excess = max(area - region.deflatedArea, 0.0)
                volume = Double.pi / 2.0 * excess * excess / length
            }
            return total + volume
        }
    }

    /// Evaluate the three prescribed channels at the implicit piece end. Rebuild only the maps whose k_r changed.
    private mutating func applySoftness(at time: Double) {
        func value(_ channel: PiecewiseLinearInput<Double>) -> Double {
            let end = channel.knots[channel.knots.count - 1]
            let tolerance = 16.0 * Double.ulpOfOne * max(1.0, abs(end.time))
            return time >= end.time - tolerance ? end.value : channel.value(at: time)
        }
        for b in bodies.indices {
            let softnessValue = value(inputs.softnessValues[b])
            let response = value(inputs.softnessResponseRatios[b])
            let mix = value(inputs.softnessFrozenMixes[b])
            softness[b].value = softnessValue
            softness[b].responseRatio = response
            softness[b].frozenMix = mix
            bodies[b].softnessMaterialScale = softness[b].materialScale
            if var cell = gas.cell(b) {
                if cell.map.tensionRatio != response {
                    cell.map = P3FillMap(response: cell.registration.response, tensionRatio: response,
                                         ambientPressure: gas.settings.ambientPressure, liquidVolume: cell.liquidVolume)
                    cell.onMolePath = true
                    gas.cells[b] = cell
                }
            }
        }
    }

    private mutating func configureSoftnessKernel(body b: Int, moles: Double?) {
        let input = softness[b]
        let gasGoal: Double?
        #if BALLOON_PRODUCT_LOCAL_FILL
        let regionalGasGoal = localFills[b] != nil
        #else
        let regionalGasGoal = false
        #endif
        if let cell = gas.cell(b), let moles, input.value != 50.0 || input.frozenMix > 0.0 || regionalGasGoal {
            gasGoal = cell.state(moles: moles, frozenMix: 0.0, snapshotGasVolume: nil, snapshotArea: nil).targetArea
        } else {
            gasGoal = nil
        }
        bodies[b].kernel.configureSoftness(materialScale: input.materialScale, frozenMix: input.frozenMix,
                                            snapshot: input.snapshot, gasAreaGoal: gasGoal)
        bodies[b].kernel.updateActiveInflationReference(mode: configuration.inflationReferenceMode)
    }

    /// Product setting and performance alarm are independent: the relaxed stop is active only when both are true.
    /// The host sends these commands between `step` calls, so every segment of a frame uses one tolerance.
    mutating func setReduceSolverIterationsWhenOverloaded(_ enabled: Bool) {
        configuration.reduceSolverIterationsWhenOverloaded = enabled
    }

    mutating func setOverloaded(_ overloaded: Bool) { isOverloaded = overloaded }

    /// Grab command. A new grab, a changed vertex or compliance and a release take effect at once; a target move of the same
    /// grab is laid out over the next frame (at once in hold mode).
    mutating func setGrab(_ value: GrabConstraint?, body: Int) {
        bodies[body].kernel.setGrab(inputs.commandGrab(value, current: bodies[body].kernel.grab, body: body, at: inputTime))
        requestSleepWake()
    }

    // MARK: External geometry frames

    var externalCount: Int { configuration.obstacles.count + configuration.windows.count }

    /// Frames of every external geometry: polylines translated by `offsets`, windows at `time` split as in `intervals`.
    func externalFrames(offsets: [Vec2], time: Double, intervals: [Int]) -> [ExternalFrame] {
        var frames = quadratures.indices.map { k in
            ExternalFrame(nodes: quadratures[k].nodes.map { $0 + offsets[k] }, weights: quadratures[k].weights, corners: quadratures[k].cornerNodes, window: nil, translation: offsets[k])
        }
        for (k, window) in configuration.windows.enumerated() {
            frames.append(window.frame(window.rectangle(at: time), splitCounts: window.splitCounts(interval: intervals[k], spacing: configuration.kinematicQuadratureSpacing)))
        }
        return frames
    }

    /// Committed frames: W(obstacleTime) with the committed window split.
    var committedExternal: [ExternalFrame] { externalFrames(offsets: obstacleOffsets, time: obstacleTime, intervals: windowIntervals) }

    /// Frames at `time` with the committed window split (for evaluations inside the committed keyframe interval).
    func externalFrames(at time: Double) -> [ExternalFrame] {
        externalFrames(offsets: configuration.obstacles.map { $0.offset(at: time) }, time: time, intervals: windowIntervals)
    }

    // MARK: Initial legality

    private func validateInitialState() throws {
        let positions = bodies.map(\.kernel.state.positions)
        for a in bodies.indices {
            for b in bodies.indices where b > a && pairFilter.bodyAdmitted[a][b] {
                if bodyPairIntersects(a, b, positions: positions) {
                    throw WorldInputError.boundariesIntersect(first: a, second: b)
                }
            }
        }
        for a in bodies.indices {
            for b in bodies.indices where b != a && pairFilter.bodyAdmitted[a][b] {
                if bodyContainsNonexemptVertex(source: a, target: b, positions: positions) {
                    throw WorldInputError.materialContainment(inner: a, outer: b)
                }
            }
        }
        for (k, frame) in committedExternal.enumerated() {
            let vertices = frame.corners.map { frame.nodes[$0] }
            let ring = [Ring(indices: Array(vertices.indices), role: .outer)]
            for a in bodies.indices where pairAdmitted[a][k] {
                if Self.ringSetsIntersect(ring, vertices, bodies[a].kernel.reference.rings, positions[a]) {
                    throw WorldInputError.obstacleIntersectsBody(obstacle: k, body: a)
                }
                if bodies[a].boundaryVertices.contains(where: { Self.pointInRing(positions[a][$0], indices: ring[0].indices, positions: vertices) }) {
                    throw WorldInputError.bodyInsideObstacle(body: a, obstacle: k)
                }
                if vertices.contains(where: { Self.pointInMaterial($0, rings: bodies[a].kernel.reference.rings, positions: positions[a]) }) {
                    throw WorldInputError.obstacleInsideBodyMaterial(obstacle: k, body: a)
                }
            }
        }
        if let ground = configuration.ground {
            for a in bodies.indices where positions[a].contains(where: { $0.y <= ground.y }) {
                throw WorldInputError.bodyBelowGround(body: a)
            }
        }
        for a in bodies.indices {
            for (wall, plane) in wallPlanes[a].enumerated() where positions[a].contains(where: { Vec2.dot(plane.normal, $0) <= plane.offset }) {
                throw WorldInputError.bodyOutsideWall(body: a, wall: wall)
            }
        }
    }

    private static func obstacleIsValid(_ obstacle: KinematicPolyline) -> Bool {
        let v = obstacle.vertices
        guard v.count >= 3, v.allSatisfy(\.isFinite) else { return false }
        guard obstacle.keyframes.allSatisfy({ $0.time.isFinite && $0.offset.isFinite }),
              zip(obstacle.keyframes, obstacle.keyframes.dropFirst()).allSatisfy({ $0.time < $1.time }) else { return false }
        for k in v.indices where (v[(k + 1) % v.count] - v[k]).length <= 0.0 { return false }
        for i in v.indices {
            for j in v.indices where j > i + 1 && !(i == 0 && j == v.count - 1) {
                if Geometry.segmentsIntersect(v[i], v[(i + 1) % v.count], v[j], v[(j + 1) % v.count]) { return false }
            }
        }
        return abs(Geometry.signedArea(positions: v, indices: Array(v.indices))) > 0.0
    }

    /// Radius >= 0, keyframes finite and strictly increasing, every rectangle at least 2r wide and high and not degenerate.
    private static func windowIsValid(_ window: KinematicWindow) -> Bool {
        let r = window.radius
        guard r >= 0.0, r.isFinite, !window.keyframes.isEmpty,
              zip(window.keyframes, window.keyframes.dropFirst()).allSatisfy({ $0.time < $1.time }) else { return false }
        return window.keyframes.allSatisfy { k in
            let q = k.rectangle
            return k.time.isFinite && [q.left, q.right, q.bottom, q.top].allSatisfy(\.isFinite)
                && q.right - q.left >= 2.0 * r && q.top - q.bottom >= 2.0 * r && q.right > q.left && q.top > q.bottom
        }
    }

    static func pointInRing(_ point: Vec2, indices: [Int], positions: [Vec2]) -> Bool {
        var inside = false
        for offset in indices.indices {
            let a = positions[indices[offset]]
            let b = positions[indices[(offset + 1) % indices.count]]
            if (a.y > point.y) != (b.y > point.y) {
                let crossingX = (b.x - a.x) * (point.y - a.y) / (b.y - a.y) + a.x
                if point.x < crossingX { inside.toggle() }
            }
        }
        return inside
    }

    /// Material domain = inside the outer ring and outside every hole ring.
    static func pointInMaterial(_ point: Vec2, rings: [Ring], positions: [Vec2]) -> Bool {
        guard let outer = rings.first(where: { $0.role == .outer }),
              pointInRing(point, indices: outer.indices, positions: positions) else { return false }
        return !rings.contains { $0.role == .hole && pointInRing(point, indices: $0.indices, positions: positions) }
    }

    /// The nozzle throat is one contiguous path of the outer ring. Extend its two ends by whole boundary edges until
    /// each extension covers at least the reference lip-to-lip width. Whole edges make the same mask usable by energy,
    /// CCD, intersection and friction; the overshoot is bounded by one edge of the mesh at each end.
    static func nozzleExclusion(_ member: WorldSharedNozzleMember, rings: [Ring], reference: [Vec2],
                                triangles: [TriangleShapeConstraint]) -> WorldNozzleExclusion? {
        guard let outerIndex = rings.firstIndex(where: { $0.role == .outer }) else { return nil }
        let ring = rings[outerIndex].indices
        let nozzle = member.nozzleVertices
        guard ring.count >= 4, nozzle.count >= 2, nozzle.count < ring.count - 2,
              Set(nozzle).count == nozzle.count, nozzle.allSatisfy(reference.indices.contains),
              Set([member.lips.0, member.lips.1]).isSubset(of: Set(nozzle)) else { return nil }
        let location = Dictionary(uniqueKeysWithValues: ring.enumerated().map { ($0.element, $0.offset) })
        guard nozzle.allSatisfy({ location[$0] != nil }) else { return nil }
        var path = nozzle.map { location[$0]! }
        let count = ring.count
        if !zip(path, path.dropFirst()).allSatisfy({ ($0 + 1) % count == $1 }) {
            path.reverse()
            guard zip(path, path.dropFirst()).allSatisfy({ ($0 + 1) % count == $1 }) else { return nil }
        }
        let knotPath = path
        let width = (reference[member.lips.0] - reference[member.lips.1]).length
        guard width > 0.0, width.isFinite else { return nil }
        func edgeLength(_ a: Int, _ b: Int) -> Double { (reference[ring[a]] - reference[ring[b]]).length }
        var left = 0.0, right = 0.0
        while left < width && path.count < count - 1 {
            let previous = (path[0] - 1 + count) % count
            left += edgeLength(previous, path[0])
            path.insert(previous, at: 0)
        }
        while right < width && path.count < count - 1 {
            let next = (path[path.count - 1] + 1) % count
            right += edgeLength(path[path.count - 1], next)
            path.append(next)
        }
        guard left >= width, right >= width, path.count < count - 1 else { return nil }
        let ringOffset = rings[..<outerIndex].reduce(0) { $0 + $1.indices.count }
        let edges = Set(path.dropLast().map { ringOffset + $0 })
        let vertices = Set(path.map { ring[$0] })
        let knotVertices = Set(nozzle)
        let knotRootVertices = Set([ring[knotPath.first!], ring[knotPath.last!]])
        let knotEdges = Set(knotPath.dropLast().map { ringOffset + $0 })
        let material = triangles.map { [$0.i0, $0.i1, $0.i2] }
        let knot = material.filter { $0.allSatisfy(knotVertices.contains) }
        guard !knot.isEmpty else { return nil }
        let ordinary = material.filter { !$0.allSatisfy(knotVertices.contains) }
        return WorldNozzleExclusion(edges: edges, vertices: vertices, knotEdges: knotEdges,
                                    knotVertices: knotVertices, knotRootVertices: knotRootVertices, cap: path.map { ring[$0] },
                                    knotTriangles: knot, bodyAndNeckTriangles: ordinary)
    }

    func sharedNozzlePair(_ first: Int, _ second: Int) -> Bool {
        first != second && sharedNozzleGroup[first] != nil && sharedNozzleGroup[first] == sharedNozzleGroup[second]
    }

    /// Two candidate readings of the C.2 containment exemption. Every other contact mask remains identical.
    func bodyContainsNonexemptVertex(source: Int, target: Int, positions: [[Vec2]]) -> Bool {
        let shared = sharedNozzlePair(source, target)
        let sourceMask = nozzleExclusions[source]
        let targetMask = nozzleExclusions[target]
        return bodies[source].boundaryVertices.contains { vertex in
            let p = positions[source][vertex]
            guard Self.pointInMaterial(p, rings: bodies[target].kernel.reference.rings, positions: positions[target]) else { return false }
            guard shared && sourceMask!.vertices.contains(vertex) else { return true }
            switch configuration.sharedNozzleContainment {
            case .excludedPaths:
                return false
            case .endChordCap, .knotProtectedCap:
                return !Self.pointInRing(p, indices: targetMask!.cap, positions: positions[target])
            }
        }
    }

    func bodyPairIntersects(_ first: Int, _ second: Int, positions: [[Vec2]]) -> Bool {
        let a = nozzleExclusions[first], b = nozzleExclusions[second]
        let strict = configuration.sharedNozzleContainment == .knotProtectedCap
        let filter: ((Int, Int) -> Bool)? = sharedNozzlePair(first, second) ? { edgeA, edgeB in
            if !a!.edges.contains(edgeA) || !b!.edges.contains(edgeB) { return true }
            return strict && a!.knotEdges.contains(edgeA) != b!.knotEdges.contains(edgeB)
        } : nil
        if Self.ringSetsIntersect(bodies[first].kernel.reference.rings, positions[first],
                                  bodies[second].kernel.reference.rings, positions[second], edgePairAllowed: filter) { return true }
        guard sharedNozzlePair(first, second), configuration.sharedNozzleContainment == .knotProtectedCap else { return false }
        return Self.knotOverlapsBodyOrNeck(knot: a!, knotPositions: positions[first], target: b!, targetPositions: positions[second])
            || Self.knotOverlapsBodyOrNeck(knot: b!, knotPositions: positions[second], target: a!, targetPositions: positions[first])
    }

    /// Shared knot material may overlap the partner's knot material, but no triangle of it may enter the partner's
    /// ordinary material, including its neck. Positive-area triangle overlap is tested, so boundary touching is legal.
    static func knotOverlapsBodyOrNeck(knot: WorldNozzleExclusion, knotPositions: [Vec2],
                                       target: WorldNozzleExclusion, targetPositions: [Vec2]) -> Bool {
        for sourceTriangle in knot.knotTriangles {
            let source = sourceTriangle.map { knotPositions[$0] }
            let sx0 = source.map(\.x).min()!, sx1 = source.map(\.x).max()!
            let sy0 = source.map(\.y).min()!, sy1 = source.map(\.y).max()!
            for targetTriangle in target.bodyAndNeckTriangles {
                let other = targetTriangle.map { targetPositions[$0] }
                guard other.map(\.x).min()! < sx1 && sx0 < other.map(\.x).max()!,
                      other.map(\.y).min()! < sy1 && sy0 < other.map(\.y).max()! else { continue }
                if Self.triangleInteriorsOverlap(source, other) { return true }
            }
        }
        return false
    }

    static func triangleInteriorsOverlap(_ first: [Vec2], _ second: [Vec2]) -> Bool {
        for triangle in [first, second] {
            for i in 0..<3 {
                let edge = triangle[(i + 1) % 3] - triangle[i]
                let axis = edge.perpendicularCCW
                let margin = 1e-10 * axis.length
                let a = first.map { Vec2.dot($0, axis) }
                let b = second.map { Vec2.dot($0, axis) }
                if a.max()! <= b.min()! + margin || b.max()! <= a.min()! + margin { return false }
            }
        }
        return true
    }

    static func ringSetsIntersect(_ first: [Ring], _ firstPositions: [Vec2], _ second: [Ring], _ secondPositions: [Vec2],
                                  edgePairAllowed: ((Int, Int) -> Bool)? = nil) -> Bool {
        let certificate = P3StaticBoundaryBounds.certificate(rings: [first, second], positions: [firstPositions, secondPositions])
        if let certificate, !certificate.boxes[0].mayOverlap(certificate.boxes[1], margin: certificate.margin) { return false }
        var firstOffset = 0
        for ringA in first {
            for i in ringA.indices.indices {
                let a = firstPositions[ringA.indices[i]]
                let b = firstPositions[ringA.indices[(i + 1) % ringA.indices.count]]
                var secondOffset = 0
                for ringB in second {
                    for j in ringB.indices.indices {
                        if let edgePairAllowed, !edgePairAllowed(firstOffset + i, secondOffset + j) { continue }
                        if let certificate, !certificate.edgeBoxes[0][firstOffset + i].mayOverlap(certificate.edgeBoxes[1][secondOffset + j], margin: certificate.margin) { continue }
                        let c = secondPositions[ringB.indices[j]]
                        let d = secondPositions[ringB.indices[(j + 1) % ringB.indices.count]]
                        if Geometry.segmentsIntersect(a, b, c, d) { return true }
                    }
                    secondOffset += ringB.indices.count
                }
            }
            firstOffset += ringA.indices.count
        }
        return false
    }

    // MARK: Island layout

    /// Island index space for `bodyIndices` and the external node counts of `external` (default: committed frames).
    func makeLayout(bodyIndices: [Int], external: [ExternalFrame]? = nil) -> IslandLayout {
        let frames = external ?? committedExternal
        if layoutCache.capacity == 0 { return makeLayoutUncached(bodyIndices: bodyIndices, external: frames) }
        let key = makeLayoutCacheKey(bodyIndices: bodyIndices, external: frames)
        return layoutCache.layout(for: key) { makeLayoutUncached(bodyIndices: bodyIndices, external: frames) }
    }

    /// Every input used by makeLayoutUncached, excluding geometry values that the layout never reads.
    func makeLayoutCacheKey(bodyIndices: [Int], external frames: [ExternalFrame]) -> WorldLayoutCache.Key {
        return WorldLayoutCache.Key(bodyIndices: bodyIndices, bodies: bodyIndices.map { body in
            let kernel = bodies[body].kernel
            return WorldLayoutCache.BodyKey(referenceIdentity: kernel.immutableReferenceIdentity,
                particleCount: kernel.state.positions.count,
                freeParticles: kernel.state.positions.indices.map { kernel.state.inverseMasses[$0] > 0.0 },
                grabVertex: kernel.grab?.vertex,
                materialRelaxationActive: kernel.parameters.materialRelaxationTime > 0.0,
                needsDragCoupling: kernel.needsDragCoupling,
                boundaryVertices: bodies[body].boundaryVertices,
                boundaryWeightBits: bodies[body].boundaryVertices.map { bodies[body].boundaryWeights[$0].bitPattern },
                excludedEdges: nozzleExclusions[body]?.edges, knotEdges: nozzleExclusions[body]?.knotEdges,
                admitted: frames.indices.map { pairAdmitted[body][$0] })
        }, external: frames.map {
            WorldLayoutCache.ExternalKey(nodeCount: $0.nodes.count, corners: $0.corners, isWindow: $0.window != nil)
        }, areaCoupling: configuration.areaCoupling, shapeEnergy: configuration.shapeEnergy)

    }

    /// Original topology construction, retained verbatim for exact differential validation.
    func makeLayoutUncached(bodyIndices: [Int], external: [ExternalFrame]? = nil) -> IslandLayout {
        let external = external ?? committedExternal
        var particleOffsets: [Int] = []
        var particleCounts: [Int] = []
        var bodyDOFMaps: [[Int]] = []
        var dofByParticle: [Int] = []
        var rowDOFs: [[Int]] = []
        var rowOffsets: [Int] = []
        var nextParticle = 0
        var nextDOF = 0
        for body in bodyIndices {
            let kernel = bodies[body].kernel
            particleOffsets.append(nextParticle)
            particleCounts.append(kernel.state.positions.count)
            var map = Array(repeating: -1, count: kernel.state.positions.count)
            for particle in map.indices where kernel.state.inverseMasses[particle] > 0.0 {
                map[particle] = nextDOF
                nextDOF += 2
            }
            bodyDOFMaps.append(map)
            dofByParticle.append(contentsOf: map)
            nextParticle += kernel.state.positions.count
        }
        for (k, body) in bodyIndices.enumerated() {
            rowOffsets.append(rowDOFs.count)
            rowDOFs.append(contentsOf: bodies[body].kernel.makeGlobalRowDOFs(
                dofByParticle: bodyDOFMaps[k], areaCoupling: configuration.areaCoupling, shapeEnergy: configuration.shapeEnergy
            ))
        }
        var obstacleNodeOffsets: [Int] = []
        for frame in external {
            obstacleNodeOffsets.append(nextParticle)
            dofByParticle.append(contentsOf: Array(repeating: -1, count: frame.nodes.count))
            nextParticle += frame.nodes.count
        }
        let particleCount = nextParticle
        var bodyRings: [[Ring]] = []
        var bodyTargets: [BoundaryIntegratedContact.TargetGraph] = []
        var bodySources: [[Int]] = []
        var bodySourceWeights: [[Double]] = []
        var ccdEdges: [(i0: Int, i1: Int)] = []
        var ccdOwners: [Int] = []
        var ccdNozzleExcluded: [Bool] = []
        var ccdNozzleKnot: [Bool] = []
        var bodyEdges: [(i0: Int, i1: Int)] = []
        var bodyEdgeOwners: [Int] = []
        var windowEdges: [(external: Int, edges: [(i0: Int, i1: Int)])] = []
        for (k, body) in bodyIndices.enumerated() {
            let offset = particleOffsets[k]
            let rings = bodies[body].kernel.reference.rings.map { ring in
                Ring(indices: ring.indices.map { $0 + offset }, role: ring.role)
            }
            bodyRings.append(rings)
            bodyTargets.append(BoundaryIntegratedContact.TargetGraph(rings: rings, particleCount: particleCount))
            bodySources.append(bodies[body].boundaryVertices.map { $0 + offset })
            bodySourceWeights.append(bodies[body].boundaryVertices.map { bodies[body].boundaryWeights[$0] })
            var bodyEdgeIndex = 0
            for ring in rings {
                for edge in ring.indices.indices {
                    ccdEdges.append((ring.indices[edge], ring.indices[(edge + 1) % ring.indices.count]))
                    ccdOwners.append(k)
                    ccdNozzleExcluded.append(nozzleExclusions[body]?.edges.contains(bodyEdgeIndex) ?? false)
                    ccdNozzleKnot.append(nozzleExclusions[body]?.knotEdges.contains(bodyEdgeIndex) ?? false)
                    bodyEdges.append((ring.indices[edge], ring.indices[(edge + 1) % ring.indices.count]))
                    bodyEdgeOwners.append(k)
                    bodyEdgeIndex += 1
                }
            }
        }
        var obstacleTargets: [BoundaryIntegratedContact.TargetGraph] = []
        var obstacleSources: [[Int]] = []
        var obstacleCornerNodes: [[Int]] = []
        for (k, frame) in external.enumerated() {
            let offset = obstacleNodeOffsets[k]
            let nodes = frame.nodes.indices.map { $0 + offset }
            obstacleTargets.append(BoundaryIntegratedContact.TargetGraph(rings: [Ring(indices: nodes, role: .outer)], particleCount: particleCount))
            obstacleSources.append(nodes)
            let corners = frame.corners.map { $0 + offset }
            obstacleCornerNodes.append(corners)
            let edges = corners.indices.map { (i0: corners[$0], i1: corners[($0 + 1) % corners.count]) }
            if frame.window != nil {
                windowEdges.append((k, edges))
                continue
            }
            for edge in edges {
                ccdEdges.append(edge)
                ccdOwners.append(-1 - k)
                ccdNozzleExcluded.append(false)
                ccdNozzleKnot.append(false)
            }
        }
        return IslandLayout(
            bodyIndices: bodyIndices,
            particleOffsets: particleOffsets,
            particleCounts: particleCounts,
            obstacleNodeOffsets: obstacleNodeOffsets,
            particleCount: particleCount,
            bodyDOFMaps: bodyDOFMaps,
            dofByParticle: dofByParticle,
            dofCount: nextDOF,
            rowDOFs: rowDOFs,
            rowOffsets: rowOffsets,
            includeDragCoupling: bodyIndices.contains { bodies[$0].kernel.needsDragCoupling },
            bodyRings: bodyRings,
            bodyTargets: bodyTargets,
            bodySources: bodySources,
            bodySourceWeights: bodySourceWeights,
            obstacleTargets: obstacleTargets,
            obstacleSources: obstacleSources,
            obstacleCornerNodes: obstacleCornerNodes,
            ccdEdges: ccdEdges,
            ccdOwners: ccdOwners,
            ccdNozzleExcluded: ccdNozzleExcluded,
            ccdNozzleKnot: ccdNozzleKnot,
            bodyEdges: bodyEdges,
            bodyEdgeOwners: bodyEdgeOwners,
            admitted: bodyIndices.map { body in external.indices.map { pairAdmitted[body][$0] } },
            windowEdges: windowEdges
        )
    }

    /// Island index-space positions; external nodes are those of `external` (default: committed frames).
    func islandPositions(layout: IslandLayout, bodyPositions: [[Vec2]], external: [ExternalFrame]? = nil) -> [Vec2] {
        let external = external ?? committedExternal
        var positions: [Vec2] = []
        positions.reserveCapacity(layout.particleCount)
        for k in layout.bodyIndices.indices { positions.append(contentsOf: bodyPositions[k]) }
        for frame in external { positions.append(contentsOf: frame.nodes) }
        return positions
    }

    func bodySlice(_ values: [Vec2], layout: IslandLayout, body k: Int) -> [Vec2] {
        Array(values[layout.particleOffsets[k]..<(layout.particleOffsets[k] + layout.particleCounts[k])])
    }

    // MARK: Contact energies

    private static func bounds(_ indices: [Int], positions: [Vec2]) -> (lower: Vec2, upper: Vec2) {
        var lower = Vec2(x: Double.infinity, y: Double.infinity)
        var upper = Vec2(x: -Double.infinity, y: -Double.infinity)
        for index in indices {
            let p = positions[index]
            lower = Vec2(x: min(lower.x, p.x), y: min(lower.y, p.y))
            upper = Vec2(x: max(upper.x, p.x), y: max(upper.y, p.y))
        }
        return (lower, upper)
    }

    /// Sum_q kappa_q Psi_target(x_q) with kappa_q = mu*w_q/(2h), restricted to sources inside the bounds of the target
    /// edges grown by h; other sources have no active target edge, so the restriction does not change any value.
    static func sourceContact(
        positions: [Vec2], sources: [Int], weights: [Double], mu: Double,
        target: BoundaryIntegratedContact.TargetGraph, dofByParticle: [Int], dofCount: Int, energyOnly: Bool = false
    ) -> BoundaryIntegratedContribution? {
        let h = SelfContactBarrier.activationDistance
        let box = bounds(target.edges.flatMap { [$0.a, $0.b] }, positions: positions)
        var selected: [Int] = []
        var kappas: [Double] = []
        for (local, q) in sources.enumerated() {
            let p = positions[q]
            if p.x < box.lower.x - h || p.x > box.upper.x + h || p.y < box.lower.y - h || p.y > box.upper.y + h { continue }
            selected.append(q)
            kappas.append(mu * weights[local] / (2.0 * h))
        }
        if selected.isEmpty { return nil }
        return BoundaryIntegratedContact.evaluate(
            positions: positions, sources: selected, kappas: kappas, target: target,
            dofByParticle: dofByParticle, dofCount: dofCount, energyOnly: energyOnly
        )
    }

    static func accumulate(_ contribution: BoundaryIntegratedContribution?, into total: inout BoundaryIntegratedContribution) {
        guard let contribution else { return }
        total.energy += contribution.energy
        for dof in total.gradient.indices {
            total.gradient[dof] += contribution.gradient[dof]
            total.baseGradient[dof] += contribution.baseGradient[dof]
        }
        total.rows.append(contentsOf: contribution.rows)
    }

    /// E_AB = mu_AB*(I(A->B)+I(B->A))/(2h) for island bodies `first` and `second`.
    func crossContact(layout: IslandLayout, positions: [Vec2], first: Int, second: Int, energyOnly: Bool = false) -> BoundaryIntegratedContribution {
        let mu = Self.pairShearModulus(bodies[layout.bodyIndices[first]].effectiveShearModulusMu2D, bodies[layout.bodyIndices[second]].effectiveShearModulusMu2D)
        var total = BoundaryIntegratedContribution(
            energy: 0.0, gradient: Array(repeating: 0.0, count: energyOnly ? 0 : layout.dofCount),
            baseGradient: Array(repeating: 0.0, count: energyOnly ? 0 : layout.dofCount), rows: []
        )
        func addDirection(_ source: Int, _ target: Int) {
            let sourceBody = layout.bodyIndices[source], targetBody = layout.bodyIndices[target]
            if !sharedNozzlePair(sourceBody, targetBody) {
                Self.accumulate(Self.sourceContact(
                    positions: positions, sources: layout.bodySources[source], weights: layout.bodySourceWeights[source], mu: mu,
                    target: layout.bodyTargets[target], dofByParticle: layout.dofByParticle, dofCount: layout.dofCount, energyOnly: energyOnly
                ), into: &total)
                return
            }
            let excludedSources = nozzleExclusions[sourceBody]!.vertices
            let sourceMask = nozzleExclusions[sourceBody]!
            let targetMask = nozzleExclusions[targetBody]!
            let excludedEdges = targetMask.edges
            let reduced = BoundaryIntegratedContact.TargetGraph(
                subsetOf: layout.bodyTargets[target],
                keeping: layout.bodyTargets[target].edges.indices.filter { !excludedEdges.contains($0) },
                particleCount: layout.particleCount
            )
            var regular: [Int] = [], regularWeights: [Double] = []
            var nozzle: [Int] = [], nozzleWeights: [Double] = []
            var knot: [Int] = [], knotWeights: [Double] = []
            for (local, q) in layout.bodySources[source].enumerated() {
                let vertex = q - layout.particleOffsets[source]
                if configuration.sharedNozzleContainment == .knotProtectedCap
                    && sourceMask.knotVertices.contains(vertex) && !sourceMask.knotRootVertices.contains(vertex) {
                    knot.append(q)
                    knotWeights.append(layout.bodySourceWeights[source][local])
                } else if excludedSources.contains(vertex) {
                    nozzle.append(q)
                    nozzleWeights.append(layout.bodySourceWeights[source][local])
                } else {
                    regular.append(q)
                    regularWeights.append(layout.bodySourceWeights[source][local])
                }
            }
            Self.accumulate(Self.sourceContact(
                positions: positions, sources: regular, weights: regularWeights, mu: mu,
                target: layout.bodyTargets[target], dofByParticle: layout.dofByParticle, dofCount: layout.dofCount, energyOnly: energyOnly
            ), into: &total)
            Self.accumulate(Self.sourceContact(
                positions: positions, sources: nozzle, weights: nozzleWeights, mu: mu,
                target: configuration.sharedNozzleContainment == .knotProtectedCap
                    ? BoundaryIntegratedContact.TargetGraph(
                        subsetOf: layout.bodyTargets[target],
                        keeping: layout.bodyTargets[target].edges.indices.filter {
                            !excludedEdges.contains($0) || targetMask.knotEdges.contains($0)
                        }, particleCount: layout.particleCount)
                    : reduced,
                dofByParticle: layout.dofByParticle, dofCount: layout.dofCount, energyOnly: energyOnly
            ), into: &total)
            if configuration.sharedNozzleContainment == .knotProtectedCap {
                let withoutTargetKnot = BoundaryIntegratedContact.TargetGraph(
                    subsetOf: layout.bodyTargets[target],
                    keeping: layout.bodyTargets[target].edges.indices.filter { !targetMask.knotEdges.contains($0) },
                    particleCount: layout.particleCount
                )
                Self.accumulate(Self.sourceContact(
                    positions: positions, sources: knot, weights: knotWeights, mu: mu,
                    target: withoutTargetKnot, dofByParticle: layout.dofByParticle, dofCount: layout.dofCount, energyOnly: energyOnly
                ), into: &total)
            }
        }
        addDirection(first, second)
        addDirection(second, first)
        return total
    }

    /// Broad-phase band of the window SDF: contact distance h plus the polygon deviation h/4.
    static let windowBand = SelfContactBarrier.activationDistance + KinematicWindow.geometryTolerance

    /// Window broad phase at the positions of one evaluation: body boundary points with SDF < band + margin (sources of
    /// I(A->W)) and body target edges whose SDF lower bound min(sd(a), sd(b)) - |b-a|/2 - margin is below the band
    /// (targets of I(W->A)). A point within h of the polygon has SDF < h + h/4 because the polygon lies within h/4 outside
    /// the true shape; the SDF is 1-Lipschitz, so no point of an excluded edge comes within h of a polygon node.
    static func windowCandidates(
        positions: [Vec2], sources: [Int], edges: [BoundaryIntegratedContact.Edge], window: KinematicWindow,
        rectangle: WindowRectangle, band: Double = windowBand, particleRange: Range<Int>? = nil,
        margin: (Int) -> Double = { _ in 0.0 }
    ) -> (sources: [Int], edges: [Int]) {
        // Particle indices are dense within this evaluation. Keep the SDF lazy and local
        // while avoiding a dictionary allocation and hashing for every candidate endpoint.
        let range = particleRange ?? positions.indices
        var distance = Array<Double?>(repeating: nil, count: range.count)
        func sd(_ i: Int) -> Double {
            let local = i - range.lowerBound
            if let value = distance[local] { return value }
            let value = window.signedDistance(positions[i], rectangle)
            distance[local] = value
            return value
        }
        let selected = sources.indices.filter { sd(sources[$0]) - margin(sources[$0]) < band }
        let selectedEdges = edges.indices.filter { e in
            let a = edges[e].a
            let b = edges[e].b
            return min(sd(a), sd(b)) - 0.5 * (positions[b] - positions[a]).length - max(margin(a), margin(b)) < band
        }
        return (selected, selectedEdges)
    }

    /// Sides of E_AW for external geometry `obstacle` in `frame`: body sources of I(A->W) with the external target graph,
    /// and the body target graph of I(W->A). A polyline uses both whole boundaries. A window uses its SDF candidates
    /// (nil when there is none) and, as I(A->W) target, the window pieces meeting the candidate sources' bounds grown by h
    /// (every piece within h of a candidate source is kept, in order).
    func externalSides(layout: IslandLayout, positions: [Vec2], body: Int, obstacle: Int, frame: ExternalFrame)
        -> (sources: [Int], weights: [Double], externalTarget: BoundaryIntegratedContact.TargetGraph, target: BoundaryIntegratedContact.TargetGraph)? {
        guard let window = frame.window else {
            return (layout.bodySources[body], layout.bodySourceWeights[body], layout.obstacleTargets[obstacle], layout.bodyTargets[body])
        }
        let candidates = Self.windowCandidates(
            positions: positions, sources: layout.bodySources[body], edges: layout.bodyTargets[body].edges,
            window: window.shape, rectangle: window.rectangle,
            particleRange: layout.particleOffsets[body]..<(layout.particleOffsets[body] + layout.particleCounts[body])
        )
        if candidates.sources.isEmpty && candidates.edges.isEmpty { return nil }
        let sources = candidates.sources.map { layout.bodySources[body][$0] }
        var pieces: [Int] = []
        if !sources.isEmpty {
            let box = Self.bounds(sources, positions: positions)
            let h = SelfContactBarrier.activationDistance
            let graph = layout.obstacleTargets[obstacle]
            pieces = graph.edges.indices.filter { e in
                let a = positions[graph.edges[e].a], b = positions[graph.edges[e].b]
                return max(a.x, b.x) >= box.lower.x - h && min(a.x, b.x) <= box.upper.x + h && max(a.y, b.y) >= box.lower.y - h && min(a.y, b.y) <= box.upper.y + h
            }
        }
        return (
            sources, candidates.sources.map { layout.bodySourceWeights[body][$0] },
            BoundaryIntegratedContact.TargetGraph(subsetOf: layout.obstacleTargets[obstacle], keeping: pieces, particleCount: layout.particleCount),
            BoundaryIntegratedContact.TargetGraph(subsetOf: layout.bodyTargets[body], keeping: candidates.edges, particleCount: layout.particleCount)
        )
    }

    /// The two parts I(A->W) and I(W->A) of E_AW = mu_A*(I(A->W)+I(W->A))/(2h), with the W sources carrying the frame's
    /// arc-length weights (frozen for the segment). For a window only the SDF candidates enter; W33 checks the result
    /// equals the full evaluation.
    func externalParts(
        layout: IslandLayout, positions: [Vec2], body: Int, obstacle: Int, frame: ExternalFrame, dofByParticle: [Int], dofCount: Int, energyOnly: Bool = false
    ) -> [BoundaryIntegratedContribution?] {
        guard let sides = externalSides(layout: layout, positions: positions, body: body, obstacle: obstacle, frame: frame) else { return [] }
        let mu = bodies[layout.bodyIndices[body]].effectiveShearModulusMu2D
        return [
            sides.externalTarget.edges.isEmpty ? nil : Self.sourceContact(
                positions: positions, sources: sides.sources, weights: sides.weights, mu: mu,
                target: sides.externalTarget, dofByParticle: dofByParticle, dofCount: dofCount, energyOnly: energyOnly
            ),
            sides.target.edges.isEmpty ? nil : Self.sourceContact(
                positions: positions, sources: layout.obstacleSources[obstacle], weights: frame.weights, mu: mu,
                target: sides.target, dofByParticle: dofByParticle, dofCount: dofCount, energyOnly: energyOnly
            ),
        ]
    }

    /// E_AW = mu_A*(I(A->W)+I(W->A))/(2h) of island body `body` and external geometry `obstacle` of `external` (default:
    /// committed frames).
    func externalContact(layout: IslandLayout, positions: [Vec2], body: Int, obstacle: Int, external: [ExternalFrame]? = nil, energyOnly: Bool = false) -> BoundaryIntegratedContribution {
        var total = BoundaryIntegratedContribution(
            energy: 0.0, gradient: Array(repeating: 0.0, count: energyOnly ? 0 : layout.dofCount),
            baseGradient: Array(repeating: 0.0, count: energyOnly ? 0 : layout.dofCount), rows: []
        )
        let frame = (external ?? committedExternal)[obstacle]
        for part in externalParts(layout: layout, positions: positions, body: body, obstacle: obstacle, frame: frame, dofByParticle: layout.dofByParticle, dofCount: layout.dofCount, energyOnly: energyOnly) {
            Self.accumulate(part, into: &total)
        }
        return total
    }

    /// E_ground = mu_A/h*Sum_i w_i b(g_i) over boundary points with exact signed height g_i < h; no PP term. Each active
    /// free point gives one rank-one y row (Schur side, not K0), so the gradient is carried by the row, not baseGradient.
    func groundContact(layout: IslandLayout, positions: [Vec2], body: Int, ground: Ground, energyOnly: Bool = false) -> (energy: Double, gradient: [Int: Double], rows: [GlobalLowRankRow]) {
        let h = SelfContactBarrier.activationDistance
        let mu = bodies[layout.bodyIndices[body]].effectiveShearModulusMu2D
        var energy = 0.0
        var gradient: [Int: Double] = [:]
        var rows: [GlobalLowRankRow] = []
        for (local, q) in layout.bodySources[body].enumerated() {
            let gap = positions[q].y - ground.y
            if gap >= h { continue }
            guard gap > 0.0 else { return (.infinity, gradient, rows) }
            let barrier = SelfContactBarrier.evaluate(distance: gap, stiffnessKappa: mu * layout.bodySourceWeights[body][local] / h)
            energy += barrier.energy
            if energyOnly { continue }
            let base = layout.dofByParticle[q]
            if base < 0 { continue }
            gradient[base + 1, default: 0.0] += barrier.firstDerivative
            rows.append(GlobalLowRankRow(
                firstDerivative: barrier.firstDerivative,
                secondDerivative: barrier.secondDerivative,
                jacobian: [GlobalEnergyJacobianEntry(dof: base + 1, value: 1.0)]
            ))
        }
        return (energy, gradient, rows)
    }

    /// The ground barrier extended to an inward unit normal. Wall scheduling, per-display ownership and filtering are
    /// separate N3 steps; this pure row is the mathematical base for side walls and ceilings.
    func halfPlaneContact(layout: IslandLayout, positions: [Vec2], body: Int, plane: WorldHalfPlane, energyOnly: Bool = false) -> (energy: Double, gradient: [Int: Double], rows: [GlobalLowRankRow]) {
        let h = SelfContactBarrier.activationDistance
        let mu = bodies[layout.bodyIndices[body]].effectiveShearModulusMu2D
        var energy = 0.0
        var gradient: [Int: Double] = [:]
        var rows: [GlobalLowRankRow] = []
        for (local, q) in layout.bodySources[body].enumerated() {
            let gap = Vec2.dot(plane.normal, positions[q]) - plane.offset
            if gap >= h { continue }
            guard gap > 0.0 else { return (.infinity, gradient, rows) }
            let barrier = SelfContactBarrier.evaluate(distance: gap, stiffnessKappa: mu * layout.bodySourceWeights[body][local] / h)
            energy += barrier.energy
            if energyOnly { continue }
            let base = layout.dofByParticle[q]
            if base < 0 { continue }
            var jacobian: [GlobalEnergyJacobianEntry] = []
            if plane.normal.x != 0.0 {
                gradient[base, default: 0.0] += barrier.firstDerivative * plane.normal.x
                jacobian.append(GlobalEnergyJacobianEntry(dof: base, value: plane.normal.x))
            }
            if plane.normal.y != 0.0 {
                gradient[base + 1, default: 0.0] += barrier.firstDerivative * plane.normal.y
                jacobian.append(GlobalEnergyJacobianEntry(dof: base + 1, value: plane.normal.y))
            }
            rows.append(GlobalLowRankRow(firstDerivative: barrier.firstDerivative,
                                         secondDerivative: barrier.secondDerivative, jacobian: jacobian))
        }
        return (energy, gradient, rows)
    }

    private static func boxesOverlap(_ first: (lower: Vec2, upper: Vec2), _ second: (lower: Vec2, upper: Vec2), margin: Double) -> Bool {
        first.upper.x + margin >= second.lower.x && second.upper.x + margin >= first.lower.x
            && first.upper.y + margin >= second.lower.y && second.upper.y + margin >= first.lower.y
    }

    private static func addContact(_ contribution: BoundaryIntegratedContribution, to system: inout GlobalEnergySystem, energyOnly: Bool = false) -> Int {
        system.energy += contribution.energy
        if energyOnly { return 0 }
        for dof in system.gradient.indices {
            system.gradient[dof] += contribution.gradient[dof]
            system.baseGradient[dof] += contribution.baseGradient[dof]
        }
        for row in contribution.rows {
            system.lowRankRows.append(GlobalLowRankRow(
                firstDerivative: row.firstDerivative,
                secondDerivative: row.secondDerivative,
                jacobian: zip(row.dofs, row.values).map { GlobalEnergyJacobianEntry(dof: $0.0, value: $0.1) }
            ))
        }
        return contribution.rows.count
    }

    /// One island system: body inertia/material/drag/dissipation/self-contact/area rows on shifted DOFs, then the
    /// cross-body, external and ground rows, all in one K0 + Schur system.
    /// `includeDrag: false` leaves out the decision 270, BFD and D_w terms (they store no energy): the conservative
    /// assemblies of the ledger (design 5.4), where the segment start equals the evaluated state.
    /// energyOnly preserves every scalar energy operation and loop order, but skips unused derivative rows.
    /// Counts and derivative fields of that internal trial evaluation are not solver or diagnostic results.
    func assemble(
        layout: IslandLayout, positions: [Vec2], substepStart: [[Vec2]], inertialTarget: [[Vec2]], h: Double,
        external: [ExternalFrame]? = nil, friction: [FrictionRow] = [], includeDrag: Bool = true,
        connectionTargetTime: Double? = nil, energyOnly: Bool = false,
        preparedFrozenDamping: [PreparedFrozenDampingJacobians?]? = nil, assemblyCohort: BoundedAssemblyTeam.Cohort? = nil
    ) -> (system: GlobalEnergySystem, counts: WorldContactCounts) {
        assert(preparedFrozenDamping == nil || preparedFrozenDamping!.count == layout.bodyIndices.count)
        let external = external ?? committedExternal
        var counts = WorldContactCounts()
        let areaRows = configuration.areaCoupling == .sharedCavity ? 1 : 0
        let parts: [GlobalEnergySystem]?
        if let assemblyCohort, assemblyCohort.budget > 1 {
            // Freeze only body/material values. Helper closures do not retain World, the team, or a cache lease.
            let kernels = layout.bodyIndices.map { bodies[$0].kernel }
            let areaCoupling = configuration.areaCoupling, selfContact = configuration.selfContact
            let shapeEnergy = configuration.shapeEnergy
            let makePart: (Int) -> GlobalEnergySystem = { k in
                let offset = layout.particleOffsets[k]
                let bodyPositions = Array(positions[offset..<(offset + layout.particleCounts[k])])
                return kernels[k].makeGlobalEnergySystem(
                    positions: bodyPositions, inertialTarget: inertialTarget[k], substepStart: substepStart[k], h: h,
                    dofByParticle: layout.bodyDOFMaps[k], dofCount: layout.dofCount,
                    areaCoupling: areaCoupling, selfContact: selfContact, selfContactKappas: nil,
                    shapeEnergy: shapeEnergy, includeDrag: includeDrag, energyOnly: energyOnly,
                    preparedFrozenDamping: preparedFrozenDamping?[k])
            }
            configuration.cohortAssemblyObserver?(layout.bodyIndices.count, assemblyCohort.budget)
            parts = assemblyCohort.map(count: layout.bodyIndices.count, work: makePart)
        } else { parts = nil }
        var system: GlobalEnergySystem?
        for k in layout.bodyIndices.indices {
            let body = bodies[layout.bodyIndices[k]]
            let part = parts?[k] ?? body.kernel.makeGlobalEnergySystem(
                positions: bodySlice(positions, layout: layout, body: k),
                inertialTarget: inertialTarget[k],
                substepStart: substepStart[k],
                h: h,
                dofByParticle: layout.bodyDOFMaps[k],
                dofCount: layout.dofCount,
                areaCoupling: configuration.areaCoupling,
                selfContact: configuration.selfContact,
                selfContactKappas: nil,
                shapeEnergy: configuration.shapeEnergy,
                includeDrag: includeDrag, energyOnly: energyOnly,
                preparedFrozenDamping: preparedFrozenDamping?[k]
            )
            counts.selfRows += part.lowRankRows.count - areaRows - part.rigidRotationRows
            guard var merged = system else {
                system = part
                continue
            }
            merged.energy += part.energy
            if energyOnly { system = merged; continue }
            for dof in 0..<layout.dofCount {
                merged.gradient[dof] += part.gradient[dof]
                merged.baseGradient[dof] += part.baseGradient[dof]
                merged.baseDiagonal[dof] += part.baseDiagonal[dof]
            }
            for index in merged.dragOffDiagonal.indices { merged.dragOffDiagonal[index] += part.dragOffDiagonal[index] }
            let offset = layout.rowOffsets[k]
            merged.rows.append(contentsOf: part.rows.map {
                GlobalEnergyRow(patternIndex: $0.patternIndex + offset, residual: $0.residual, inverseCompliance: $0.inverseCompliance, jacobian: $0.jacobian)
            })
            merged.lowRankRows.append(contentsOf: part.lowRankRows)
            system = merged
        }
        guard var total = system else { preconditionFailure("island must contain a body") }
        let h0 = SelfContactBarrier.activationDistance
        let boxes = layout.bodySources.map { Self.bounds($0, positions: positions) }
        for first in layout.bodyIndices.indices {
            for second in layout.bodyIndices.indices where second > first {
                if !Self.boxesOverlap(boxes[first], boxes[second], margin: h0) { continue }
                if !pairFilter.bodyAdmitted[layout.bodyIndices[first]][layout.bodyIndices[second]] { continue }
                counts.crossRows += Self.addContact(crossContact(layout: layout, positions: positions, first: first, second: second, energyOnly: energyOnly), to: &total, energyOnly: energyOnly)
            }
        }
        for obstacle in external.indices {
            let box = Self.bounds(layout.obstacleSources[obstacle], positions: positions)
            for body in layout.bodyIndices.indices where layout.admitted[body][obstacle] && Self.boxesOverlap(boxes[body], box, margin: h0) {
                counts.externalRows += Self.addContact(externalContact(layout: layout, positions: positions, body: body, obstacle: obstacle, external: external, energyOnly: energyOnly), to: &total, energyOnly: energyOnly)
            }
        }
        if let ground = configuration.ground {
            for body in layout.bodyIndices.indices where boxes[body].lower.y - ground.y < h0 && pairFilter.groundAdmitted[layout.bodyIndices[body]] {
                let contact = groundContact(layout: layout, positions: positions, body: body, ground: ground, energyOnly: energyOnly)
                total.energy += contact.energy
                for (dof, value) in contact.gradient { total.gradient[dof] += value }
                total.lowRankRows.append(contentsOf: contact.rows)
                counts.groundRows += contact.rows.count
            }
        }
        for body in layout.bodyIndices.indices {
            for (wall, plane) in wallPlanes[layout.bodyIndices[body]].enumerated() where pairFilter.wallAdmitted[layout.bodyIndices[body]][wall] {
                let contact = halfPlaneContact(layout: layout, positions: positions, body: body, plane: plane, energyOnly: energyOnly)
                total.energy += contact.energy
                for (dof, value) in contact.gradient { total.gradient[dof] += value }
                total.lowRankRows.append(contentsOf: contact.rows)
                counts.groundRows += contact.rows.count
            }
        }
        addHandTerms(layout: layout, positions: positions, to: &total)
        addConnectionTerms(layout: layout, positions: positions, external: external, h: h,
                           targetTime: connectionTargetTime ?? time + h, includeDamping: includeDrag, to: &total)
        addSeparationTerms(layout: layout, positions: positions, to: &total)
        addRetreatHoldTerms(layout: layout, positions: positions, to: &total)
        if !friction.isEmpty { counts.frictionRows = Self.addFriction(friction, positions: positions, layout: layout, to: &total) }
        return (total, counts)
    }

    // MARK: CCD

    /// Window CCD pair lists behind the SDF broad phase: for every window, the body edges whose SDF lower bound at the path
    /// start (window at `external`) minus the largest endpoint displacement and the largest polygon-vertex displacement is
    /// below the band, against every polygon edge. Contact at a fraction tau puts a point of the edge on the polygon, whose
    /// SDF there is at most h/4; the start SDF of that edge point differs by at most its own and the window's motion.
    /// All body edges share owner 0, so only body-window pairs are tested; edges of bodies whose pair with the window is
    /// deferred are left out.
    func windowCCDLists(layout: IslandLayout, positions: [Vec2], displacements: [Vec2], external: [ExternalFrame]) -> [(edges: [(i0: Int, i1: Int)], owners: [Int])] {
        layout.windowEdges.compactMap { entry in
            let window = external[entry.external].window!
            let allowed = layout.bodyEdges.indices.filter { layout.admitted[layout.bodyEdgeOwners[$0]][entry.external] }
            if allowed.isEmpty { return nil }
            let shift = entry.edges.reduce(0.0) { max($0, displacements[$1.i0].length) }
            let candidates = Self.windowCandidates(
                positions: positions, sources: [], edges: allowed.map { BoundaryIntegratedContact.Edge(a: layout.bodyEdges[$0].i0, b: layout.bodyEdges[$0].i1) },
                window: window.shape, rectangle: window.rectangle,
                particleRange: 0..<(layout.particleOffsets.last! + layout.particleCounts.last!),
                margin: { displacements[$0].length + shift }
            )
            let edges = candidates.edges.map { layout.bodyEdges[allowed[$0]] } + entry.edges
            return (edges, Array(repeating: 0, count: candidates.edges.count) + Array(repeating: -1 - entry.external, count: entry.edges.count))
        }
    }

    /// Earliest contact fraction of the linear motion (bodies, polylines, windows behind their broad phase, ground);
    /// `external` holds the frames at the start of the motion (default: committed).
    func earliestContactFraction(layout: IslandLayout, positions: [Vec2], displacements: [Vec2], external: [ExternalFrame]? = nil) -> Double? {
        var fraction = BoundaryCCD.earliestContactFraction(
            positions: positions, displacements: displacements,
            edges: layout.ccdEdges, owners: layout.ccdOwners,
            includeSameOwner: configuration.selfContact != .disabled, ownerPairAllowed: ccdOwnerFilter(layout: layout),
            edgePairAllowed: ccdNozzleFilter(layout: layout)
        )
        if configuration.sharedNozzleContainment == .knotProtectedCap,
           let knotFraction = knotBodyNeckContactFraction(layout: layout, positions: positions, displacements: displacements) {
            fraction = min(fraction ?? knotFraction, knotFraction)
        }
        if !layout.windowEdges.isEmpty {
            for list in windowCCDLists(layout: layout, positions: positions, displacements: displacements, external: external ?? committedExternal) {
                if let f = BoundaryCCD.earliestContactFraction(positions: positions, displacements: displacements, edges: list.edges, owners: list.owners, includeSameOwner: false) {
                    fraction = min(fraction ?? f, f)
                }
            }
        }
        if let ground = configuration.ground {
            for (k, sources) in layout.bodySources.enumerated() where pairFilter.groundAdmitted[layout.bodyIndices[k]] {
                for q in sources where layout.dofByParticle[q] >= 0 {
                    let gap = positions[q].y - ground.y
                    let dy = displacements[q].y
                    if gap <= 0.0 {
                        fraction = 0.0
                    } else if dy < 0.0 && gap + dy <= 0.0 {
                        let root = gap / -dy
                        fraction = min(fraction ?? root, root)
                    }
                }
            }
        }
        for (k, sources) in layout.bodySources.enumerated() {
            for (wall, plane) in wallPlanes[layout.bodyIndices[k]].enumerated() where pairFilter.wallAdmitted[layout.bodyIndices[k]][wall] {
                for q in sources where layout.dofByParticle[q] >= 0 {
                    let gap = Vec2.dot(plane.normal, positions[q]) - plane.offset
                    let delta = Vec2.dot(plane.normal, displacements[q])
                    if gap <= 0.0 { fraction = 0.0 }
                    else if delta < 0.0 && gap + delta <= 0.0 {
                        let root = gap / -delta
                        fraction = min(fraction ?? root, root)
                    }
                }
            }
        }
        return fraction
    }

    /// The knot/neck boundary inside a material mesh is not an outer-ring edge, so the ordinary boundary CCD cannot
    /// see a knot triangle pass through it. Test moving knot-triangle edges against non-knot material triangles.
    func knotBodyNeckContactFraction(layout: IslandLayout, positions: [Vec2], displacements: [Vec2]) -> Double? {
        func triangle(_ indices: [Int], offset: Int, at fraction: Double) -> [Vec2] {
            indices.map { positions[$0 + offset] + displacements[$0 + offset] * fraction }
        }
        func sweptBox(_ indices: [Int], offset: Int) -> (minX: Double, maxX: Double, minY: Double, maxY: Double) {
            let points = indices.flatMap { index -> [Vec2] in
                let i = index + offset
                return [positions[i], positions[i] + displacements[i]]
            }
            return (points.map(\.x).min()!, points.map(\.x).max()!, points.map(\.y).min()!, points.map(\.y).max()!)
        }
        var earliest: Double?
        for a in layout.bodyIndices.indices {
            for b in layout.bodyIndices.indices where b != a {
                let source = layout.bodyIndices[a], target = layout.bodyIndices[b]
                guard pairFilter.bodyAdmitted[source][target], sharedNozzlePair(source, target),
                      let sourceMask = nozzleExclusions[source], let targetMask = nozzleExclusions[target] else { continue }
                for knot in sourceMask.knotTriangles {
                    let sourceBox = sweptBox(knot, offset: layout.particleOffsets[a])
                    for ordinary in targetMask.bodyAndNeckTriangles {
                        let targetBox = sweptBox(ordinary, offset: layout.particleOffsets[b])
                        guard sourceBox.minX <= targetBox.maxX && targetBox.minX <= sourceBox.maxX,
                              sourceBox.minY <= targetBox.maxY && targetBox.minY <= sourceBox.maxY else { continue }
                        let first = triangle(knot, offset: layout.particleOffsets[a], at: 0)
                        let second = triangle(ordinary, offset: layout.particleOffsets[b], at: 0)
                        if Self.triangleInteriorsOverlap(first, second) { return 0 }
                        for i in 0..<3 {
                            for j in 0..<3 {
                                let u0 = knot[i] + layout.particleOffsets[a]
                                let u1 = knot[(i + 1) % 3] + layout.particleOffsets[a]
                                let v0 = ordinary[j] + layout.particleOffsets[b]
                                let v1 = ordinary[(j + 1) % 3] + layout.particleOffsets[b]
                                guard let f = BoundaryCCD.firstContactFraction(
                                    firstStart0: positions[u0], firstStart1: positions[u1],
                                    firstDisplacement0: displacements[u0], firstDisplacement1: displacements[u1],
                                    secondStart0: positions[v0], secondStart1: positions[v1],
                                    secondDisplacement0: displacements[v0], secondDisplacement1: displacements[v1]
                                ) else { continue }
                                let after = min(1.0, f + 1e-6)
                                if Self.triangleInteriorsOverlap(triangle(knot, offset: layout.particleOffsets[a], at: after),
                                                                 triangle(ordinary, offset: layout.particleOffsets[b], at: after)) {
                                    earliest = min(earliest ?? f, f)
                                }
                            }
                        }
                    }
                }
            }
        }
        return earliest
    }

    // MARK: Island solve

    struct IslandResult {
        var slept = false
        var positions: [[Vec2]]
        var stopReason: WorldStopReason
        var outer: [WorldOuterDiagnostic]
        var pathLower: [Vec2]
        var pathUpper: [Vec2]
        /// Island body positions after every accepted Newton step (each step is contact-free by the CCD and
        /// triangle-feasible by the material scale).
        var iterates: [[[Vec2]]] = []
        /// Per outer iteration, q and the largest correction of every island body of the exact Newton direction, read
        /// whatever `diagnostics.outerConvergence` says (NaN and [] after a failed factorization): the frozen
        /// `exhaustedIsland` of an `outerBudgetExhausted` failure takes them (design 4.1, 4.4; review N3).
        var correctionRatios: [Double] = []
        var maximumCorrectionByBody: [[Double]] = []
    }

    func solveIsland(
        layout: IslandLayout, islandIndex: Int, initialIterate: [[Vec2]],
        substepStart: [[Vec2]], inertialTarget: [[Vec2]], h: Double, external: [ExternalFrame]? = nil,
        friction frictionFrames: [WorldFrictionFrame] = [], cache: WorldPatternCache? = nil, assemblyCohort: BoundedAssemblyTeam.Cohort? = nil
    ) -> IslandResult {
        let external = external ?? committedExternal
        let friction = islandFrictionRows(frictionFrames, layout: layout, h: h)
        let preparedFrozenDamping = layout.bodyIndices.indices.map { k in
            bodies[layout.bodyIndices[k]].kernel.prepareFrozenDampingJacobians(
                substepStart: substepStart[k], dofByParticle: layout.bodyDOFMaps[k])
        }
        // A friction frame resolves the slip on the scale eps = v_eps h (4.2e-7 m at h = 1/240 s), of the order of the
        // displacement tolerance; the Newton stop must resolve the slip well below eps or the sticking force keeps a bias
        // of order mu lambda (correction / eps) (P3-A README, gate W54). So with friction the predicted slip correction
        // J_q d of every row must also be at most 1e-3 eps; the displacement tolerance normally stays 1e-7 m,
        // or 1e-6 m while the optional Q65 overload reduction is active. The slip tolerance is never relaxed.
        let slipTolerance = World.frictionCorrectionFraction * configuration.frictionCreepSpeed * h
        let correctionTolerance = configuration.reduceSolverIterationsWhenOverloaded && isOverloaded
            ? 1e-6 : Kernel.globalMaterialCorrectionTolerance
        var positions = islandPositions(layout: layout, bodyPositions: initialIterate, external: external)
        var pathLower: [Vec2] = []
        var pathUpper: [Vec2] = []
        for k in layout.bodyIndices.indices {
            let all = substepStart[k] + initialIterate[k]
            let box = Self.bounds(Array(all.indices), positions: all)
            pathLower.append(box.lower)
            pathUpper.append(box.upper)
        }
        var iterates: [[[Vec2]]] = []
        // q and the per-body largest correction of every outer iteration, kept for `exhaustedIsland` even with the
        // outer-convergence diagnostic off (they read the linear solution only).
        var correctionRatios: [Double] = []
        var maximumCorrectionByBody: [[Double]] = []
        func finish(_ reason: WorldStopReason, _ outer: [WorldOuterDiagnostic]) -> IslandResult {
            IslandResult(
                positions: layout.bodyIndices.indices.map { bodySlice(positions, layout: layout, body: $0) },
                stopReason: reason, outer: outer, pathLower: pathLower, pathUpper: pathUpper, iterates: iterates,
                correctionRatios: correctionRatios, maximumCorrectionByBody: maximumCorrectionByBody
            )
        }
        var outerDiagnostics: [WorldOuterDiagnostic] = []
        guard let lookup = (cache ?? patternCache).pattern(
            rowDOFs: layout.rowDOFs, dofCount: layout.dofCount, includeDragCoupling: layout.includeDragCoupling
        ) else { return finish(.factorizationFailed, outerDiagnostics) }
        var pattern = lookup.pattern
        // The session owns an additional symbolic reference and its immutable CSC buffers.
        var numericSession: SparseNumericFactorSession?
        defer {
            numericSession?.close(observer: configuration.sparseNumericObserver)
            if lookup.callerReleases { WorldPatternCache.release(pattern) }
        }
        if configuration.sparseNumericRefactorEnabled && pattern.symbolicFactorization != nil {
            guard let session = SparseNumericFactorSession(pattern: pattern, dimension: layout.dofCount, reuseNumeric: configuration.sparseNumericReuseStorage) else {
                return finish(.factorizationFailed, outerDiagnostics)
            }
            numericSession = session
        }
        let diagnostics = configuration.diagnostics
        let contactCCD = configuration.selfContact != .disabled || layout.bodyIndices.count > 1
            || !external.isEmpty || configuration.ground != nil || wallPlanes.contains(where: { !$0.isEmpty })
        func energy(_ trial: [Vec2]) -> Double {
            assemble(layout: layout, positions: trial, substepStart: substepStart, inertialTarget: inertialTarget, h: h, external: external, friction: friction, preparedFrozenDamping: preparedFrozenDamping, assemblyCohort: assemblyCohort).system.energy
        }
        func record(_ accepted: [Vec2]) {
            iterates.append(layout.bodyIndices.indices.map { bodySlice(accepted, layout: layout, body: $0) })
            for k in layout.bodyIndices.indices {
                let slice = bodySlice(accepted, layout: layout, body: k)
                let box = Self.bounds(Array(slice.indices), positions: slice)
                pathLower[k] = Vec2(x: min(pathLower[k].x, box.lower.x), y: min(pathLower[k].y, box.lower.y))
                pathUpper[k] = Vec2(x: max(pathUpper[k].x, box.upper.x), y: max(pathUpper[k].y, box.upper.y))
            }
        }
        var stopReason: WorldStopReason = .completed
        // Full assembly of the accepted line-search trial: the Newton system of the next outer iteration at those positions.
        var carried: (system: GlobalEnergySystem, counts: WorldContactCounts)?
        // Design 3.1: the solve runs up to the cap C (the nominal budget B truncates nothing); the loop leaves early only by
        // convergence, a stall or a failed factorization, so a solve that uses all C outers has not converged.
        for outerIteration in 0..<configuration.outerIterationCap {
            let cpuStarted = clock()
            let (system, counts) = carried ?? assemble(layout: layout, positions: positions, substepStart: substepStart, inertialTarget: inertialTarget, h: h, external: external, friction: friction, preparedFrozenDamping: preparedFrozenDamping, assemblyCohort: assemblyCohort)
            carried = nil
            let bindRows = bindEqualities(layout: layout, positions: positions, at: time + h)
            let bindResidual = bindRows.reduce(0.0) { max($0, abs($1.residual)) }
            var convergence = (correction: Double.nan, byBody: [Double](), slip: Double.nan, ratio: Double.nan, decrement: Double.nan)
            func diagnostic(after: Double, scale: Double, residual: Double, relative: Double) -> WorldOuterDiagnostic {
                WorldOuterDiagnostic(
                    island: islandIndex, outerIteration: outerIteration, energyBefore: system.energy, energyAfter: after,
                    acceptedStepScale: scale, linearResidualNorm: residual, relativeLinearResidual: relative,
                    cpuSeconds: Kernel.cpuSeconds(since: cpuStarted), crossRows: counts.crossRows,
                    externalRows: counts.externalRows, groundRows: counts.groundRows, selfRows: counts.selfRows,
                    frictionRows: counts.frictionRows, maximumCorrection: convergence.correction,
                    maximumCorrectionByBody: convergence.byBody, maximumSlipCorrection: convergence.slip,
                    correctionRatio: convergence.ratio, newtonDecrement: convergence.decrement
                )
            }
            let gradientNormSquared = system.gradient.reduce(0.0) { $0 + $1 * $1 }
            if gradientNormSquared == 0.0 && bindResidual <= 1e-12 {
                correctionRatios.append(0.0)
                maximumCorrectionByBody.append(Array(repeating: 0.0, count: layout.bodyIndices.count))
                if diagnostics.outerConvergence {
                    convergence = (0.0, Array(repeating: 0.0, count: layout.bodyIndices.count), 0.0, 0.0, 0.0)
                }
                outerDiagnostics.append(diagnostic(after: system.energy, scale: 0.0, residual: 0.0, relative: 0.0))
                stopReason = .converged
                break
            }
            guard let linear = WorldConnectionMath.solveConstrained(system: system, pattern: &pattern,
                                                                    equalities: bindRows, residualCheck: diagnostics.linearResidual,
                                                                    bufferedBaseValues: configuration.sparseBaseValuesBuffered,
                                                                    baseValuesObserver: configuration.sparseBaseValuesObserver,
                                                                    numericSession: numericSession, numericObserver: configuration.sparseNumericObserver,
                                                                    numericSource: .worldMain) else {
                correctionRatios.append(.nan)
                maximumCorrectionByBody.append([])
                outerDiagnostics.append(diagnostic(after: system.energy, scale: 0.0, residual: .infinity, relative: .infinity))
                stopReason = .factorizationFailed
                break
            }
            let readings = outerConvergence(
                linear.solution, gradient: system.gradient, layout: layout, friction: friction,
                correctionTolerance: correctionTolerance, slipTolerance: slipTolerance
            )
            correctionRatios.append(readings.ratio)
            maximumCorrectionByBody.append(readings.byBody)
            if diagnostics.outerConvergence { convergence = readings }
            // With friction the slip-state prediction (`frictionDirection`) is tried first when it is a descent direction of
            // the exact objective; when its line search finds no decrease, the exact Newton direction follows in the same
            // outer iteration. Convergence is declared only on the exact direction. Without friction there is one candidate.
            var candidates = [(solution: linear.solution, predicted: 0)]
            if !friction.isEmpty && bindRows.isEmpty {
                let predicted = frictionDirection(system: system, friction: friction, positions: positions, layout: layout, pattern: &pattern, exact: linear.solution, numericSession: numericSession)
                if predicted.predicted > 0 && zip(system.gradient, predicted.solution).reduce(0.0, { $0 + $1.0 * $1.1 }) < 0.0 {
                    candidates.insert(predicted, at: 0)
                }
            }
            var converged = false
            var accepted: (positions: [Vec2], assembly: (system: GlobalEnergySystem, counts: WorldContactCounts)?)?
            for (candidate, direction) in candidates.enumerated() {
                var displacements = Array(repeating: Vec2.zero, count: layout.particleCount)
                for particle in 0..<layout.particleCount {
                    let base = layout.dofByParticle[particle]
                    if base >= 0 { displacements[particle] = Vec2(x: direction.solution[base], y: direction.solution[base + 1]) }
                }
                let maximumCorrection = displacements.reduce(0.0) { max($0, $1.length) }
                let slipCorrection = friction.reduce(0.0) { worst, row in
                    var relative = Vec2.zero
                    for (k, particle) in row.frame.particles.enumerated() { relative += displacements[particle] * row.frame.coefficients[k] }
                    return max(worst, abs(Vec2.dot(row.frame.tangent, relative)))
                }
                var materialScale = 1.0
                for k in layout.bodyIndices.indices {
                    materialScale = min(materialScale, bodies[layout.bodyIndices[k]].kernel.feasiblePredictionScale(
                        positions: bodySlice(positions, layout: layout, body: k),
                        displacements: bodySlice(displacements, layout: layout, body: k)
                    ))
                }
                var feasibilityScale = materialScale
                if contactCCD && materialScale > 0.0 {
                    let materialLimitedDisplacements = displacements.map { $0 * materialScale }
                    if let fraction = earliestContactFraction(layout: layout, positions: positions, displacements: materialLimitedDisplacements, external: external) {
                        feasibilityScale *= 0.9 * fraction
                    }
                }
                if maximumCorrection <= correctionTolerance && slipCorrection <= slipTolerance
                    && feasibilityScale == 1.0 && direction.predicted == 0 {
                    let trial = zip(positions, displacements).map { $0 + $1 }
                    let trialResidual = bindEqualities(layout: layout, positions: trial, at: time + h)
                        .reduce(0.0) { max($0, abs($1.residual)) }
                    if trialResidual > 1e-12 { continue }
                    outerDiagnostics.append(diagnostic(
                        after: diagnostics.convergedEnergy ? energy(trial) : .nan, scale: 1.0,
                        residual: linear.residualNorm, relative: linear.relativeResidual
                    ))
                    positions = trial
                    record(trial)
                    converged = true
                    break
                }
                var acceptedScale = feasibilityScale
                var acceptedPositions: [Vec2]?
                var acceptedEnergy = system.energy
                var acceptedAssembly: (system: GlobalEnergySystem, counts: WorldContactCounts)?
                var firstTrial = true
                while acceptedScale >= Double.ulpOfOne {
                    let trial = zip(positions, displacements).map { $0 + $1 * acceptedScale }
                    // The common full-step acceptance keeps its already assembled Newton system. Rejected retries
                    // need only the same ordered scalar energy; derivative rows cannot affect the acceptance test.
                    let trialAssembly = (firstTrial || !configuration.energyOnlyLineSearchTrials) ? assemble(layout: layout, positions: trial, substepStart: substepStart, inertialTarget: inertialTarget, h: h, external: external, friction: friction, preparedFrozenDamping: preparedFrozenDamping, assemblyCohort: assemblyCohort) : nil
                    let trialEnergy = trialAssembly?.system.energy ?? assemble(layout: layout, positions: trial, substepStart: substepStart, inertialTarget: inertialTarget, h: h, external: external, friction: friction, energyOnly: true, preparedFrozenDamping: preparedFrozenDamping, assemblyCohort: assemblyCohort).system.energy
                    let wasFirstTrial = firstTrial
                    firstTrial = false
                    let trialBindResidual = bindRows.isEmpty ? 0.0 : bindEqualities(layout: layout, positions: trial, at: time + h)
                        .reduce(0.0) { max($0, abs($1.residual)) }
                    let acceptsTrial = trialEnergy.isFinite && (trialEnergy < system.energy
                        || (bindResidual > 1e-12 && trialBindResidual < bindResidual * (1.0 - 0.25 * acceptedScale)))
                    configuration.lineSearchTrialObserver?(WorldLineSearchTrial(
                        island: islandIndex, outer: outerIteration, candidate: candidate, first: wasFirstTrial,
                        scale: acceptedScale, energyBefore: system.energy, trialEnergy: trialEnergy, accepted: acceptsTrial
                    ))
                    if acceptsTrial {
                        acceptedPositions = trial
                        acceptedEnergy = trialEnergy
                        acceptedAssembly = trialAssembly ?? assemble(layout: layout, positions: trial, substepStart: substepStart, inertialTarget: inertialTarget, h: h, external: external, friction: friction, preparedFrozenDamping: preparedFrozenDamping, assemblyCohort: assemblyCohort)
                        break
                    }
                    acceptedScale *= 0.5
                }
                if acceptedPositions == nil && candidate + 1 < candidates.count { continue }
                // With friction the slip stop lies at 1e-3 eps; when the exact full step is feasible and already below the
                // frictionless tolerance but no line-search trial lowers the energy (the predicted decrease g.d is below
                // the rounding of the assembled energy), the island has converged to the resolution the energy allows.
                if acceptedPositions == nil && !friction.isEmpty && bindRows.isEmpty && direction.predicted == 0 && feasibilityScale == 1.0
                    && maximumCorrection <= correctionTolerance {
                    let trial = zip(positions, displacements).map { $0 + $1 }
                    outerDiagnostics.append(diagnostic(
                        after: diagnostics.convergedEnergy ? energy(trial) : .nan, scale: 1.0,
                        residual: linear.residualNorm, relative: linear.relativeResidual
                    ))
                    positions = trial
                    record(trial)
                    converged = true
                    break
                }
                outerDiagnostics.append(diagnostic(
                    after: acceptedEnergy, scale: acceptedPositions == nil ? 0.0 : acceptedScale,
                    residual: linear.residualNorm, relative: linear.relativeResidual
                ))
                accepted = acceptedPositions.map { ($0, acceptedAssembly) }
                break
            }
            if converged {
                stopReason = .converged
                break
            }
            guard let accepted else {
                stopReason = .stalled
                break
            }
            let acceptedPositions = accepted.positions
            let acceptedAssembly = accepted.assembly
            positions = acceptedPositions
            record(acceptedPositions)
            if configuration.reuseAcceptedAssembly { carried = acceptedAssembly }
        }
        // All C outers used without converging: the segment fails (design 3.1), unless the data diagnostic `commitAtCap`
        // keeps the earlier rule (`completed`, acceptance check and commit).
        if stopReason == .completed && !configuration.commitAtCap { stopReason = .outerBudgetExhausted }
        return finish(stopReason, outerDiagnostics)
    }

    /// Convergence readings of the exact Newton direction `solution` (design 4.1): the largest DOF correction overall and
    /// per island body, the largest predicted slip correction |t.(J_q d)| of a friction row, q of the stop test and the
    /// Newton decrement -g.d. Reads the linear solution only.
    private func outerConvergence(
        _ solution: [Double], gradient: [Double], layout: IslandLayout, friction: [FrictionRow],
        correctionTolerance: Double, slipTolerance: Double
    ) -> (correction: Double, byBody: [Double], slip: Double, ratio: Double, decrement: Double) {
        var byBody = Array(repeating: 0.0, count: layout.bodyIndices.count)
        for k in layout.bodyIndices.indices {
            for local in 0..<layout.particleCounts[k] {
                let base = layout.dofByParticle[layout.particleOffsets[k] + local]
                if base >= 0 { byBody[k] = max(byBody[k], Vec2(x: solution[base], y: solution[base + 1]).length) }
            }
        }
        let correction = byBody.max() ?? 0.0
        var slip = 0.0
        for row in friction {
            var relative = Vec2.zero
            for (k, particle) in row.frame.particles.enumerated() {
                let base = layout.dofByParticle[particle]
                if base >= 0 { relative += Vec2(x: solution[base], y: solution[base + 1]) * row.frame.coefficients[k] }
            }
            slip = max(slip, abs(Vec2.dot(row.frame.tangent, relative)))
        }
        var decrement = 0.0
        for dof in 0..<layout.dofCount { decrement -= gradient[dof] * solution[dof] }
        let ratio = max(correction / correctionTolerance, friction.isEmpty ? 0.0 : slip / slipTolerance)
        return (correction, byBody, slip, ratio, decrement)
    }

    // MARK: Segment

    /// N4 frozen-island recheck. A successful path whose h-expanded box meets a frozen island's x0 box cannot be
    /// committed independently: it must be re-solved with the frozen body as static contact geometry. The caller keeps
    /// the original segment atomic until that re-solve exists. Both group lists are in ascending body-index order.
    func frozenIslandOverlaps(moving: [[Int]], frozen: [[Int]], pathBounds: [Int: (lower: Vec2, upper: Vec2)],
                              x0: [[Vec2]]) -> [WorldFrozenIslandOverlap] {
        let margin = SelfContactBarrier.activationDistance
        var overlaps: [WorldFrozenIslandOverlap] = []
        for movers in moving {
            for holders in frozen {
                var overlapsThisPair = false
                for a in movers {
                    guard let path = pathBounds[a] else { continue }
                    for b in holders where bodyPairFilter(a, b, pairFilter) {
                        let box = Self.bounds(Array(x0[b].indices), positions: x0[b])
                        if Self.boxesOverlap(path, box, margin: margin) {
                            overlapsThisPair = true
                            break
                        }
                    }
                    if overlapsThisPair { break }
                }
                if overlapsThisPair { overlaps.append(WorldFrozenIslandOverlap(moving: movers, frozen: holders)) }
            }
        }
        return overlaps
    }

    /// N4 experimental grouping. A separation drive joins its two bodies even when their geometry boxes are distant:
    /// the term's equal-and-opposite force must be solved in one island. The default World path keeps its prior groups.
    func interactionGroups(boxes: [(lower: Vec2, upper: Vec2)], margin: Double,
                           driveLinks: [(Int, Int)]? = nil) -> [[Int]] {
        var parent = Array(bodies.indices)
        func root(_ index: Int) -> Int {
            var current = index
            while parent[current] != current { current = parent[current] }
            return current
        }
        for a in bodies.indices {
            for b in bodies.indices where b > a && bodyPairFilter(a, b, pairFilter)
                && Self.boxesOverlap(boxes[a], boxes[b], margin: margin) {
                parent[root(b)] = root(a)
            }
        }
        if configuration.productIslandSeed {
            for (a, b) in driveLinks ?? pieceDrives.map({ ($0.a, $0.b) }) {
                parent[root(b)] = root(a)
            }
        }
        for band in connections.bands {
            if case .body(let other) = band.endpoint { parent[root(other.body)] = root(band.source.body) }
        }
        for node in connections.bindNodes {
            guard let first = node.members.first else { continue }
            for member in node.members.dropFirst() { parent[root(member.body)] = root(first.body) }
        }
        var groups: [[Int]] = []
        for body in bodies.indices {
            if let index = groups.firstIndex(where: { root($0[0]) == root(body) }) { groups[index].append(body) }
            else { groups.append([body]) }
        }
        return groups
    }

    /// N4 static-contact re-solve for a successful island whose path reaches a failed island's frozen x0 geometry.
    /// Frozen particles are fixed DOFs in a trial World; their unrelated external, ground and mutual contacts are
    /// disabled only in that trial, while moving-to-frozen body contact stays admitted. A failed seed, Newton solve or
    /// acceptance returns nil and the caller must freeze the moving island too. This never mutates the committed World.
    func resolveMovingIslandAgainstFrozen(moving: [Int], frozen: [Int], x0: [[Vec2]], y: [[Vec2]],
                                           from w0: [ExternalFrame], to w1: [ExternalFrame], h: Double) -> IslandResult? {
        let frozenSet = Set(frozen)
        let group = (moving + frozen).sorted()
        var fixed = self
        for body in frozen {
            var state = fixed.bodies[body].kernel.state
            state.inverseMasses = Array(repeating: 0.0, count: state.inverseMasses.count)
            state.velocities = Array(repeating: .zero, count: state.velocities.count)
            fixed.bodies[body].kernel.state = state
            fixed.pairAdmitted[body] = Array(repeating: false, count: fixed.pairAdmitted[body].count)
            fixed.pairFilter.groundAdmitted[body] = false
            fixed.pairFilter.wallAdmitted[body] = Array(repeating: false, count: fixed.pairFilter.wallAdmitted[body].count)
        }
        for a in frozen {
            for b in frozen where b > a {
                fixed.pairFilter.bodyAdmitted[a][b] = false
                fixed.pairFilter.bodyAdmitted[b][a] = false
            }
        }
        let start = group.map { x0[$0] }
        let target = group.map { frozenSet.contains($0) ? x0[$0] : y[$0] }
        let seed = fixed.feasibleSeed(x0: start, y: target, from: w0, to: w1,
                                      bindingTargetTime: time + h, bodyIndices: group)
        guard let z = seed.z else { return nil }
        let layout = fixed.makeLayout(bodyIndices: group, external: w1)
        let friction = fixed.frictionFrames(x0: x0, external: w0)
        let result = fixed.solveIsland(layout: layout, islandIndex: 0, initialIterate: z,
                                       substepStart: start, inertialTarget: target, h: h, external: w1,
                                       friction: friction)
        guard result.stopReason.isSuccess else { return nil }
        var candidate = x0
        var first = x0
        for (local, body) in group.enumerated() {
            if !frozenSet.contains(body) {
                candidate[body] = result.positions[local]
                first[body] = z[local]
            }
        }
        var polyline = [first]
        var iterate = first
        for point in result.iterates {
            for (local, body) in group.enumerated() where !frozenSet.contains(body) {
                iterate[body] = point[local]
            }
            polyline.append(iterate)
        }
        let accepted = fixed.acceptance(x0: x0, x: candidate, from: w0, to: w1,
                                        via: polyline, bodyIndices: group)
        guard accepted.violation == nil else { return nil }
        return result
    }

    /// Newton from `initialIterate` toward the implicit target built on the committed start state x0 and the true
    /// inertial prediction y, with the external geometry fixed at `external` (default: committed frames). Contact
    /// islands start from the x0/y/initial-iterate bounds grown by h; after solving, any two bodies of different
    /// islands whose Newton-path bounds come within h are merged and re-solved.
    func solveSegment(
        initialIterate: [[Vec2]], inertialTarget: [[Vec2]], h: Double, external: [ExternalFrame]? = nil,
        externalStart: [ExternalFrame]? = nil, friction: [WorldFrictionFrame] = [],
        forcedFailureBodies: Set<Int> = []
    ) -> WorldSegmentSolution {
        // Enabled World copies share derived caches/team, so acquire even for a zero-helper fast-path session.
        // Historical cap8 bypasses this experiment, including helper creation; its existing ownership contract stays.
        let teamSession = configuration.cohortAssemblyParallelism && configuration.islandParallelism <= 4
            ? cohortAssemblyTeam.acquire(budgets: [1]) : nil
        defer { withExtendedLifetime(teamSession) {} }
        let external = external ?? committedExternal
        let externalStart = externalStart ?? committedExternal
        let substepStart = bodies.map(\.kernel.state.positions)
        let h0 = SelfContactBarrier.activationDistance
        let initialBoxes = bodies.indices.map { b -> (lower: Vec2, upper: Vec2) in
            let all = substepStart[b] + inertialTarget[b] + initialIterate[b]
            return Self.bounds(Array(all.indices), positions: all)
        }
        var groups = interactionGroups(boxes: initialBoxes, margin: h0)
        var solved: [[Int]: IslandResult] = [:]
        var merges = 0
        // Every island solve in solve order; a solve whose group a merge replaces is marked superseded (design 4.1).
        var solves: [WorldIslandSolveRecord] = []
        while true {
            let pending = groups.enumerated().filter { solved[$0.element] == nil }
            let cohorts: [BoundedAssemblyTeam.Cohort]?
            if let teamSession, !pending.isEmpty {
                let cap = min(4, configuration.islandParallelism, max(1, ProcessInfo.processInfo.activeProcessorCount))
                let bodyCounts = pending.map { $0.element.count }
                let budgets = BoundedAssemblyTeam.budgets(bodyCounts: bodyCounts, cap: cap)
                teamSession.prepare(budgets: budgets)
                configuration.cohortScheduleObserver?(bodyCounts, budgets)
                cohorts = pending.indices.map { teamSession.cohort($0) }
            } else { cohorts = nil }
            // Workers read a frozen World and solve whole islands. Only the ordered loop below may change segment
            // bookkeeping. CCD path merges, frozen-island rechecks, acceptance and atomic commit stay on the caller.
            let solveTask: (Int, Int?) -> IslandResult = { task, lane in
                let (index, group) = pending[task]
                if self.configuration.balloonSleepEnabled && group.contains(where: { self.sleepingBodies[$0] }) {
                    let allSleeping = group.allSatisfy { self.sleepingBodies[$0] }
                    let boxes = group.map { Self.bounds(Array(substepStart[$0].indices), positions: substepStart[$0]) }
                    // A mixed group must be restarted awake from its committed state by advanceSegment.
                    return IslandResult(slept: allSleeping, positions: group.map { substepStart[$0] },
                                        stopReason: allSleeping ? .converged : .stalled, outer: [],
                                        pathLower: boxes.map(\.lower), pathUpper: boxes.map(\.upper))
                }
                if !forcedFailureBodies.isDisjoint(with: group) {
                    return IslandResult(positions: group.map { substepStart[$0] }, stopReason: .stalled,
                                        outer: [], pathLower: [], pathUpper: [])
                }
                let layout = self.makeLayout(bodyIndices: group, external: external)
                return self.solveIsland(
                    layout: layout, islandIndex: index,
                    initialIterate: group.map { initialIterate[$0] },
                    substepStart: group.map { substepStart[$0] },
                    inertialTarget: group.map { inertialTarget[$0] },
                    h: h, external: external, friction: friction,
                    cache: lane.map { self.islandWorkerCaches[$0] }, assemblyCohort: cohorts?[task]
                )
            }
            let parallel = min(pending.count, configuration.islandParallelism, ProcessInfo.processInfo.activeProcessorCount) > 1
            let results = parallel ? BoundedIslandExecutor.map(count: pending.count, maximumWorkers: configuration.islandParallelism, solve: solveTask) : nil
            for (task, item) in pending.enumerated() {
                let group = item.element
                // Preserve serial early-failure/cache behavior when no actual parallel execution is possible.
                let result = results?[task] ?? solveTask(task, nil)
                solved[group] = result
                if !result.slept {
                    solves.append(WorldIslandSolveRecord(bodies: group, outerIterations: result.outer.count, stopReason: result.stopReason, superseded: false))
                }
                if !result.stopReason.isSuccess && !configuration.productIslandSeed {
                    var failed = WorldSegmentSolution(
                        positions: substepStart, stopReason: result.stopReason, islands: groups,
                        islandMerges: merges, outer: groups.compactMap { solved[$0]?.outer }.flatMap { $0 }
                    )
                    failed.islandSolves = solves
                    if result.stopReason == .outerBudgetExhausted {
                        failed.exhaustedIsland = WorldExhaustedIsland(
                            bodies: group, correctionRatios: result.correctionRatios,
                            maximumCorrectionByBody: result.maximumCorrectionByBody
                        )
                    }
                    return failed
                }
            }
            var failedGroups = groups.filter { !(solved[$0]?.stopReason.isSuccess ?? false) }
            if !failedGroups.isEmpty {
                var successfulGroups = groups.filter { solved[$0]?.stopReason.isSuccess == true }
                // A failed island must not prevent two successful islands whose paths meet from being
                // merged and solved together. Otherwise their separate candidates could both pass their
                // local gates while intersecting each other in the same physical piece.
                var successfulMerge: (Int, Int)?
                successfulSearch: for i in groups.indices where successfulGroups.contains(groups[i]) {
                    for j in groups.indices where j > i && successfulGroups.contains(groups[j]) {
                        let left = solved[groups[i]]!
                        let right = solved[groups[j]]!
                        for (aLocal, a) in groups[i].enumerated() {
                            for (bLocal, b) in groups[j].enumerated()
                                where bodyPairFilter(a, b, pairFilter)
                                    && Self.boxesOverlap((left.pathLower[aLocal], left.pathUpper[aLocal]),
                                                         (right.pathLower[bLocal], right.pathUpper[bLocal]), margin: h0) {
                                successfulMerge = (i, j)
                                break successfulSearch
                            }
                        }
                    }
                }
                if let (i, j) = successfulMerge {
                    for s in solves.indices where solves[s].bodies == groups[i] || solves[s].bodies == groups[j] {
                        solves[s].superseded = true
                    }
                    let merged = (groups[i] + groups[j]).sorted()
                    groups.remove(at: j)
                    groups[i] = merged
                    merges += 1
                    continue
                }
                var candidates = substepStart
                var pathBounds: [Int: (lower: Vec2, upper: Vec2)] = [:]
                for group in successfulGroups {
                    guard let result = solved[group] else { continue }
                    for (local, body) in group.enumerated() {
                        candidates[body] = result.positions[local]
                        pathBounds[body] = (result.pathLower[local], result.pathUpper[local])
                    }
                }
                var certifiedFrozenBodies: [[Int]: Set<Int>] = [:]
                var staticRechecks: [WorldFrozenIslandOverlap] = []
                var staticAttempts = 0
                while staticAttempts < 64 {
                    let overlaps = frozenIslandOverlaps(moving: successfulGroups, frozen: failedGroups,
                                                         pathBounds: pathBounds, x0: substepStart)
                    var acted = false
                    for movers in successfulGroups {
                        let holders = Array(Set(overlaps.filter { $0.moving == movers }.flatMap(\.frozen))).sorted()
                        let certified = certifiedFrozenBodies[movers] ?? Set<Int>()
                        guard !holders.isEmpty, !Set(holders).isSubset(of: certified) else { continue }
                        acted = true
                        staticAttempts += 1
                        if let result = resolveMovingIslandAgainstFrozen(moving: movers, frozen: holders,
                                                                          x0: substepStart, y: inertialTarget,
                                                                          from: externalStart, to: external, h: h) {
                            let combined = (movers + holders).sorted()
                            for body in movers {
                                let local = combined.firstIndex(of: body)!
                                candidates[body] = result.positions[local]
                                pathBounds[body] = (result.pathLower[local], result.pathUpper[local])
                            }
                            certifiedFrozenBodies[movers] = Set(holders)
                            staticRechecks.append(WorldFrozenIslandOverlap(moving: movers, frozen: holders))
                            solves.append(WorldIslandSolveRecord(bodies: combined, outerIterations: result.outer.count,
                                                                 stopReason: result.stopReason, superseded: false))
                        } else {
                            successfulGroups.removeAll { $0 == movers }
                            failedGroups.append(movers)
                            failedGroups.sort { $0[0] < $1[0] }
                            for body in movers { candidates[body] = substepStart[body]; pathBounds.removeValue(forKey: body) }
                            certifiedFrozenBodies.removeValue(forKey: movers)
                        }
                        break
                    }
                    if !acted { break }
                }
                let overlaps = frozenIslandOverlaps(moving: successfulGroups, frozen: failedGroups,
                                                     pathBounds: pathBounds, x0: substepStart).filter {
                    !Set($0.frozen).isSubset(of: certifiedFrozenBodies[$0.moving] ?? Set<Int>())
                }
                let firstFailed = failedGroups[0]
                let failedResult = solved[firstFailed]!
                var partial = WorldSegmentSolution(
                    positions: candidates, stopReason: failedResult.stopReason, islands: groups,
                    islandMerges: merges, outer: groups.compactMap { solved[$0]?.outer }.flatMap { $0 }
                )
                partial.islandSolves = solves
                partial.failedIslands = failedGroups
                partial.successfulIslands = successfulGroups
                partial.frozenBoxOverlaps = overlaps
                partial.staticContactRechecks = staticRechecks
                partial.exhaustedIslands = failedGroups.compactMap { failed -> WorldExhaustedIsland? in
                    guard let result = solved[failed], result.stopReason == .outerBudgetExhausted else { return nil }
                    return WorldExhaustedIsland(bodies: failed, correctionRatios: result.correctionRatios,
                                                maximumCorrectionByBody: result.maximumCorrectionByBody)
                }
                if failedResult.stopReason == .outerBudgetExhausted {
                    partial.exhaustedIsland = partial.exhaustedIslands.first { $0.bodies == firstFailed }
                }
                return partial
            }
            func pathBox(_ body: Int) -> (lower: Vec2, upper: Vec2) {
                let group = groups.first { $0.contains(body) }!
                let local = group.firstIndex(of: body)!
                let result = solved[group]!
                return (result.pathLower[local], result.pathUpper[local])
            }
            var mergePair: (Int, Int)?
            search: for i in groups.indices {
                for j in groups.indices where j > i {
                    for a in groups[i] {
                        for b in groups[j] where bodyPairFilter(a, b, pairFilter) && Self.boxesOverlap(pathBox(a), pathBox(b), margin: h0) {
                            mergePair = (i, j)
                            break search
                        }
                    }
                }
            }
            guard let (i, j) = mergePair else { break }
            for s in solves.indices where solves[s].bodies == groups[i] || solves[s].bodies == groups[j] { solves[s].superseded = true }
            let merged = (groups[i] + groups[j]).sorted()
            groups.remove(at: j)
            groups[i] = merged
            merges += 1
        }
        var positions = substepStart
        var reason: WorldStopReason = .converged
        var outer: [WorldOuterDiagnostic] = []
        var current = initialIterate
        var path: [[[Vec2]]] = []
        for group in groups {
            let result = solved[group]!
            for (local, body) in group.enumerated() { positions[body] = result.positions[local] }
            for iterate in result.iterates {
                for (local, body) in group.enumerated() { current[body] = iterate[local] }
                path.append(current)
            }
            if result.stopReason == .completed { reason = .completed }
            outer.append(contentsOf: result.outer)
        }
        return WorldSegmentSolution(positions: positions, stopReason: reason, islands: groups, islandMerges: merges, outer: outer, path: path, islandSolves: solves)
    }

    /// End-state feasibility of a solved segment against every body pair, external geometry (its polygon in `external`,
    /// default committed) and the ground.
    func endStateViolation(_ positions: [[Vec2]], external: [ExternalFrame]? = nil,
                           bodyIndices: [Int]? = nil) -> WorldStopReason? {
        let external = external ?? committedExternal
        let selected = bodyIndices ?? Array(bodies.indices)
        if !selected.allSatisfy({ positions[$0].allSatisfy(\.isFinite) }) { return .nonFiniteState }
        for b in selected where !bodies[b].kernel.topologyIsValid(positions: positions[b], checkOrientation: true) {
            return .invalidTopology
        }
        for a in selected {
            for b in selected where b > a && pairFilter.bodyAdmitted[a][b] {
                if bodyPairIntersects(a, b, positions: positions) {
                    return .crossBodyIntersection
                }
                if sharedNozzlePair(a, b)
                    && (bodyContainsNonexemptVertex(source: a, target: b, positions: positions)
                        || bodyContainsNonexemptVertex(source: b, target: a, positions: positions)) {
                    return .crossBodyIntersection
                }
            }
        }
        for (k, frame) in external.enumerated() {
            let vertices = frame.corners.map { frame.nodes[$0] }
            let ring = [Ring(indices: Array(vertices.indices), role: .outer)]
            for b in selected where pairAdmitted[b][k] {
                if Self.ringSetsIntersect(ring, vertices, bodies[b].kernel.reference.rings, positions[b])
                    || bodies[b].boundaryVertices.contains(where: { Self.pointInRing(positions[b][$0], indices: ring[0].indices, positions: vertices) }) {
                    return .obstacleIntersection
                }
            }
        }
        if let ground = configuration.ground {
            for b in selected where pairFilter.groundAdmitted[b] && positions[b].contains(where: { $0.y <= ground.y }) { return .groundPenetration }
        }
        for b in selected {
            for (wall, plane) in wallPlanes[b].enumerated() where pairFilter.wallAdmitted[b][wall]
                && positions[b].contains(where: { Vec2.dot(plane.normal, $0) <= plane.offset }) { return .groundPenetration }
        }
        return nil
    }

    // MARK: Space-time path

    /// Island-space start positions (bodies at `start`, external geometry at W0) and displacements (bodies `end - start`,
    /// external geometry W1 - W0) of the linear space-time path (start, W0) -> (end, W1).
    func relativePath(layout: IslandLayout, start: [[Vec2]], end: [[Vec2]], from w0: [ExternalFrame], to w1: [ExternalFrame]) -> (positions: [Vec2], displacements: [Vec2]) {
        let positions = islandPositions(layout: layout, bodyPositions: start, external: w0)
        var displacements = Array(repeating: Vec2.zero, count: layout.particleCount)
        for k in layout.bodyIndices.indices {
            for particle in 0..<layout.particleCounts[k] {
                displacements[layout.particleOffsets[k] + particle] = end[k][particle] - start[k][particle]
            }
        }
        for k in w0.indices {
            let delta = ExternalFrame.displacements(from: w0[k], to: w1[k])
            for node in delta.indices { displacements[layout.obstacleNodeOffsets[k] + node] = delta[node] }
        }
        return (positions, displacements)
    }

    struct SpaceTimeEvent {
        var fraction: Double
        /// Moving point reaching `edge0`-`edge1`; -1 when the pair already touches at the start.
        var point: Int
        /// -1 for the ground half-plane.
        var edge0: Int
        var edge1: Int
        /// Non-nil for a half-plane event; edge0 and edge1 are then -1.
        var wallNormal: Vec2? = nil
    }

    /// Earliest contact along the linear path: every body boundary edge pair (same body when self contact is on), every
    /// body edge against the unsplit external polyline edges and window polygon edges (both moving; windows behind the SDF
    /// broad phase with the start frames `external`), and every boundary point against the ground.
    func earliestSpaceTimeEvent(layout: IslandLayout, positions: [Vec2], displacements: [Vec2], external: [ExternalFrame]? = nil) -> SpaceTimeEvent? {
        var event = BoundaryCCD.earliestContactEvent(
            positions: positions, displacements: displacements, edges: layout.ccdEdges, owners: layout.ccdOwners,
            includeSameOwner: configuration.selfContact != .disabled, ownerPairAllowed: ccdOwnerFilter(layout: layout),
            edgePairAllowed: ccdNozzleFilter(layout: layout)
        ).map { SpaceTimeEvent(fraction: $0.fraction, point: $0.point, edge0: $0.edge0, edge1: $0.edge1) }
        if !layout.windowEdges.isEmpty {
            for list in windowCCDLists(layout: layout, positions: positions, displacements: displacements, external: external ?? committedExternal) {
                if let found = BoundaryCCD.earliestContactEvent(positions: positions, displacements: displacements, edges: list.edges, owners: list.owners, includeSameOwner: false),
                   found.fraction < (event?.fraction ?? .infinity) {
                    event = SpaceTimeEvent(fraction: found.fraction, point: found.point, edge0: found.edge0, edge1: found.edge1)
                }
            }
        }
        if let ground = configuration.ground {
            for (k, sources) in layout.bodySources.enumerated() where pairFilter.groundAdmitted[layout.bodyIndices[k]] {
                for q in sources {
                    let gap = positions[q].y - ground.y
                    let dy = displacements[q].y
                    let root: Double? = gap <= 0.0 ? 0.0 : (dy < 0.0 && gap + dy <= 0.0 ? gap / -dy : nil)
                    if let root, root < (event?.fraction ?? .infinity) {
                        event = SpaceTimeEvent(fraction: root, point: gap <= 0.0 ? -1 : q, edge0: -1, edge1: -1)
                    }
                }
            }
        }
        for (k, sources) in layout.bodySources.enumerated() {
            for (wall, plane) in wallPlanes[layout.bodyIndices[k]].enumerated() where pairFilter.wallAdmitted[layout.bodyIndices[k]][wall] {
                for q in sources {
                    let gap = Vec2.dot(plane.normal, positions[q]) - plane.offset
                    let delta = Vec2.dot(plane.normal, displacements[q])
                    let root: Double? = gap <= 0.0 ? 0.0 : (delta < 0.0 && gap + delta <= 0.0 ? gap / -delta : nil)
                    if let root, root < (event?.fraction ?? .infinity) {
                        event = SpaceTimeEvent(fraction: root, point: gap <= 0.0 ? -1 : q, edge0: -1, edge1: -1, wallNormal: plane.normal)
                    }
                }
            }
        }
        return event
    }

    func particleOwner(layout: IslandLayout, particle: Int) -> Int {
        for k in layout.bodyIndices.indices.reversed() where particle >= layout.particleOffsets[k] {
            if particle < layout.particleOffsets[k] + layout.particleCounts[k] { return layout.bodyIndices[k] }
        }
        for k in layout.obstacleNodeOffsets.indices.reversed() where particle >= layout.obstacleNodeOffsets[k] { return -1 - k }
        return Int.min
    }

    /// Relative normal constraint of an event: normal and edge parameter at the contact fraction, oriented toward the side
    /// the point approaches from (the strictly positive-gap side just before contact).
    func seedConstraint(layout: IslandLayout, event: SpaceTimeEvent, positions: [Vec2], displacements: [Vec2]) -> WorldSeedConstraint {
        let t = event.fraction
        let owner = particleOwner(layout: layout, particle: event.point)
        guard event.edge0 >= 0 else {
            return WorldSeedConstraint(point: event.point, edge0: -1, edge1: -1, pointOwner: owner, edgeOwner: Int.min, edgeParameter: 0.0, normal: event.wallNormal ?? Vec2(x: 0.0, y: 1.0), eventFraction: t)
        }
        let p0 = positions[event.point], a0 = positions[event.edge0], b0 = positions[event.edge1]
        let dp = displacements[event.point], da = displacements[event.edge0], db = displacements[event.edge1]
        let p = p0 + dp * t, a = a0 + da * t, b = b0 + db * t
        let edge = b - a
        let lengthSquared = edge.lengthSquared
        let s = lengthSquared > 0.0 ? min(max(Vec2.dot(p - a, edge) / lengthSquared, 0.0), 1.0) : 0.0
        // c(tau) = cross(b-a, p-a) vanishes at t; the approach side is the sign of c just before t, i.e. -sign(c'(t)).
        let slope = Vec2.cross(db - da, p - a) + Vec2.cross(edge, dp - da)
        let c0 = Vec2.cross(b0 - a0, p0 - a0)
        var normal: Vec2
        if slope != 0.0 || c0 != 0.0 {
            let side = slope != 0.0 ? (slope < 0.0 ? 1.0 : -1.0) : (c0 > 0.0 ? 1.0 : -1.0)
            normal = edge.perpendicularCCW * (side / sqrt(lengthSquared))
        } else {
            let away = p0 - (a0 + (b0 - a0) * s)
            normal = away.length > 0.0 ? away / away.length : edge.perpendicularCCW / sqrt(lengthSquared)
        }
        return WorldSeedConstraint(
            point: event.point, edge0: event.edge0, edge1: event.edge1, pointOwner: owner,
            edgeOwner: particleOwner(layout: layout, particle: event.edge0), edgeParameter: s, normal: normal, eventFraction: t
        )
    }

    enum SeedProjection {
        case solved([Double])
        case infeasible(WorldSeedInfeasibilityCertificate)
        case solverFailed
    }

    /// min Sum_i m_i |z_i - y_i|^2/2 subject to a_c . z >= b_c. The rows are scaled to unit norm in the mass metric and the
    /// least-distance problem is solved exactly by Lawson-Hanson NNLS on its Gram matrix (Lawson and Hanson, ch. 23): a
    /// zero NNLS residual certifies that the constraints admit no position.
    static func seedProjection(rows: [[(dof: Int, value: Double)]], rhs: [Double], target: [Double], mass: [Double]) -> SeedProjection {
        var unitRows: [[(dof: Int, value: Double)]] = []
        var unitRHS: [Double] = []
        var originalRows: [Int] = []
        for (c, row) in rows.enumerated() {
            let scaled = row.map { (dof: $0.dof, value: $0.value / sqrt(mass[$0.dof])) }
            let norm = sqrt(scaled.reduce(0.0) { $0 + $1.value * $1.value })
            let violation = rhs[c] - row.reduce(0.0) { $0 + $1.value * target[$1.dof] }
            if norm == 0.0 {
                if violation > 0.0 {
                    return .infeasible(WorldSeedInfeasibilityCertificate(kind: .zeroNorm, rows: [WorldSeedCertificateRow(rowIndex: c, weight: nil, constraint: nil)]))
                }
                continue
            }
            unitRows.append(scaled.map { (dof: $0.dof, value: $0.value / norm) })
            unitRHS.append(violation / norm)
            originalRows.append(c)
        }
        let scale = unitRHS.reduce(0.0) { max($0, $1) }
        if scale == 0.0 { return .solved(target) }
        let r = unitRHS.map { $0 / scale }
        let m = r.count
        var q = Array(repeating: Array(repeating: 0.0, count: m), count: m)
        // Rows sorted by DOF and merged: the Gram products are summed in a fixed order (a Dictionary walk would follow the
        // per-process hash seed and change the last bits from run to run).
        let sparse = unitRows.map { row -> [(dof: Int, value: Double)] in
            var merged: [(dof: Int, value: Double)] = []
            for entry in row.sorted(by: { $0.dof < $1.dof }) {
                if let last = merged.last, last.dof == entry.dof { merged[merged.count - 1].value += entry.value } else { merged.append(entry) }
            }
            return merged
        }
        for i in 0..<m {
            for j in i..<m {
                var dot = 0.0
                var a = 0
                var b = 0
                while a < sparse[i].count && b < sparse[j].count {
                    if sparse[i][a].dof == sparse[j][b].dof {
                        dot += sparse[i][a].value * sparse[j][b].value
                        a += 1
                        b += 1
                    } else if sparse[i][a].dof < sparse[j][b].dof {
                        a += 1
                    } else {
                        b += 1
                    }
                }
                q[i][j] = dot + r[i] * r[j]
                q[j][i] = q[i][j]
            }
        }
        var w = Array(repeating: 0.0, count: m)
        var passive = Array(repeating: false, count: m)
        let tolerance = 1e-13
        func solvePassive() -> [Double]? {
            let indices = (0..<m).filter { passive[$0] }
            let n = indices.count
            var l = Array(repeating: Array(repeating: 0.0, count: n), count: n)
            for i in 0..<n {
                for j in 0...i {
                    var sum = q[indices[i]][indices[j]]
                    for k in 0..<j { sum -= l[i][k] * l[j][k] }
                    if i == j {
                        guard sum > 0.0 else { return nil }
                        l[i][i] = sqrt(sum)
                    } else {
                        l[i][j] = sum / l[j][j]
                    }
                }
            }
            var v = indices.map { r[$0] }
            for i in 0..<n {
                for k in 0..<i { v[i] -= l[i][k] * v[k] }
                v[i] /= l[i][i]
            }
            for i in (0..<n).reversed() {
                for k in (i + 1)..<n { v[i] -= l[k][i] * v[k] }
                v[i] /= l[i][i]
            }
            var full = Array(repeating: 0.0, count: m)
            for (k, index) in indices.enumerated() { full[index] = v[k] }
            return full
        }
        var terminated = false
        for _ in 0..<(3 * m + 3) {
            var best = -1
            var bestGradient = tolerance
            for j in 0..<m where !passive[j] {
                var gradient = r[j]
                for k in 0..<m { gradient -= q[j][k] * w[k] }
                if gradient > bestGradient { best = j; bestGradient = gradient }
            }
            if best < 0 { terminated = true; break }
            passive[best] = true
            while true {
                guard let candidate = solvePassive() else { return .solverFailed }
                if (0..<m).allSatisfy({ !passive[$0] || candidate[$0] > 0.0 }) {
                    w = candidate
                    break
                }
                var alpha = 1.0
                for i in 0..<m where passive[i] && candidate[i] <= 0.0 { alpha = min(alpha, w[i] / (w[i] - candidate[i])) }
                for i in 0..<m where passive[i] {
                    w[i] += alpha * (candidate[i] - w[i])
                    if w[i] <= tolerance * 1e-3 { w[i] = 0.0; passive[i] = false }
                }
                if !passive.contains(true) { break }
            }
        }
        guard terminated else { return .solverFailed }
        var rw = 0.0
        var wqw = 0.0
        for i in 0..<m {
            rw += r[i] * w[i]
            for j in 0..<m { wqw += w[i] * q[i][j] * w[j] }
        }
        let residualSquared = wqw - 2.0 * rw + 1.0
        if residualSquared <= 1e-12 || 1.0 - rw <= 0.0 {
            let support = w.indices.filter { w[$0] > 0.0 }.map {
                WorldSeedCertificateRow(rowIndex: originalRows[$0], weight: w[$0], constraint: nil)
            }
            return .infeasible(WorldSeedInfeasibilityCertificate(kind: .nnls, rows: support))
        }
        var z = target
        let factor = scale / (1.0 - rw)
        for (c, row) in unitRows.enumerated() where w[c] != 0.0 {
            for entry in row { z[entry.dof] += factor * w[c] * entry.value / sqrt(mass[entry.dof]) }
        }
        return .solved(z)
    }

    /// Mass-metric projection with permanent-bind equalities and the seed's non-penetration inequalities. First project
    /// onto E z=d, then run the same NNLS active set in the mass-orthogonal nullspace of E. An ordinary seed never enters
    /// this path, preserving the second-phase arithmetic and bitwise gates.
    static func seedProjectionWithEqualities(
        rows: [[(dof: Int, value: Double)]], rhs: [Double], equalityRows: [[(dof: Int, value: Double)]],
        equalityRHS: [Double], target: [Double], mass: [Double]
    ) -> SeedProjection {
        guard !equalityRows.isEmpty, equalityRows.count == equalityRHS.count else { return .solverFailed }
        let n = target.count, e = equalityRows.count
        func dot(_ row: [(dof: Int, value: Double)], _ vector: [Double]) -> Double {
            row.reduce(0.0) { $0 + $1.value * vector[$1.dof] }
        }
        var gram = Array(repeating: Array(repeating: 0.0, count: e), count: e)
        for j in 0..<e {
            var weighted = Array(repeating: 0.0, count: n)
            for entry in equalityRows[j] { weighted[entry.dof] += entry.value / mass[entry.dof] }
            for i in 0..<e { gram[i][j] = dot(equalityRows[i], weighted) }
        }
        let equalityError = equalityRows.indices.map { equalityRHS[$0] - dot(equalityRows[$0], target) }
        guard let firstLambda = WorldConnectionMath.solveDenseSPD(gram, equalityError) else { return .solverFailed }
        var equalityTarget = target
        for i in 0..<e {
            for entry in equalityRows[i] { equalityTarget[entry.dof] += firstLambda[i] * entry.value / mass[entry.dof] }
        }
        var activeRows: [[(dof: Int, value: Double)]] = []
        var originalRows: [Int] = []
        var directions: [[Double]] = []
        var norms: [Double] = []
        var rawRHS: [Double] = []
        for (index, row) in rows.enumerated() {
            var direction = Array(repeating: 0.0, count: n)
            for entry in row { direction[entry.dof] += entry.value / mass[entry.dof] }
            let coupling = equalityRows.map { dot($0, direction) }
            guard let lambda = WorldConnectionMath.solveDenseSPD(gram, coupling) else { return .solverFailed }
            for i in 0..<e {
                for entry in equalityRows[i] { direction[entry.dof] -= lambda[i] * entry.value / mass[entry.dof] }
            }
            let normSquared = dot(row, direction)
            let violation = rhs[index] - dot(row, equalityTarget)
            if normSquared <= 1e-24 {
                if violation > 1e-12 {
                    return .infeasible(WorldSeedInfeasibilityCertificate(
                        kind: .zeroNorm, rows: [WorldSeedCertificateRow(rowIndex: index, weight: nil, constraint: nil)]
                    ))
                }
                continue
            }
            let norm = sqrt(normSquared)
            activeRows.append(row)
            originalRows.append(index)
            directions.append(direction.map { $0 / norm })
            norms.append(norm)
            rawRHS.append(violation / norm)
        }
        let scale = rawRHS.reduce(0.0) { max($0, $1) }
        if scale == 0.0 { return .solved(equalityTarget) }
        let r = rawRHS.map { $0 / scale }
        let m = r.count
        var q = Array(repeating: Array(repeating: 0.0, count: m), count: m)
        for i in 0..<m {
            for j in i..<m {
                let value = dot(activeRows[i], directions[j]) / norms[i] + r[i] * r[j]
                q[i][j] = value
                q[j][i] = value
            }
        }
        var w = Array(repeating: 0.0, count: m)
        var passive = Array(repeating: false, count: m)
        let tolerance = 1e-13
        func solvePassive() -> [Double]? {
            let indices = (0..<m).filter { passive[$0] }
            let submatrix = indices.map { i in indices.map { j in q[i][j] } }
            let subRHS = indices.map { r[$0] }
            guard let answer = WorldConnectionMath.solveDenseSPD(submatrix, subRHS) else { return nil }
            var full = Array(repeating: 0.0, count: m)
            for (k, index) in indices.enumerated() { full[index] = answer[k] }
            return full
        }
        var terminated = false
        for _ in 0..<(3 * m + 3) {
            var best = -1, bestGradient = tolerance
            for j in 0..<m where !passive[j] {
                var gradient = r[j]
                for k in 0..<m { gradient -= q[j][k] * w[k] }
                if gradient > bestGradient { best = j; bestGradient = gradient }
            }
            if best < 0 { terminated = true; break }
            passive[best] = true
            while true {
                guard let candidate = solvePassive() else { return .solverFailed }
                if (0..<m).allSatisfy({ !passive[$0] || candidate[$0] > 0.0 }) { w = candidate; break }
                var alpha = 1.0
                for i in 0..<m where passive[i] && candidate[i] <= 0.0 { alpha = min(alpha, w[i] / (w[i] - candidate[i])) }
                for i in 0..<m where passive[i] {
                    w[i] += alpha * (candidate[i] - w[i])
                    if w[i] <= tolerance * 1e-3 { w[i] = 0.0; passive[i] = false }
                }
                if !passive.contains(true) { break }
            }
        }
        guard terminated else { return .solverFailed }
        var rw = 0.0, wqw = 0.0
        for i in 0..<m {
            rw += r[i] * w[i]
            for j in 0..<m { wqw += w[i] * q[i][j] * w[j] }
        }
        if wqw - 2.0 * rw + 1.0 <= 1e-12 || 1.0 - rw <= 0.0 {
            let support = w.indices.filter { w[$0] > 0.0 }.map {
                WorldSeedCertificateRow(rowIndex: originalRows[$0], weight: w[$0], constraint: nil)
            }
            return .infeasible(WorldSeedInfeasibilityCertificate(kind: .nnls, rows: support))
        }
        var z = equalityTarget
        let factor = scale / (1.0 - rw)
        for i in 0..<m where w[i] != 0.0 {
            for dof in 0..<n { z[dof] += factor * w[i] * directions[i][dof] }
        }
        return .solved(z)
    }

    struct SeedOutcome {
        var z: [[Vec2]]?
        var reason: WorldStopReason
        var rounds: Int
        var constraints: [WorldSeedConstraint]
        var failingEvent: WorldSeedConstraint?
        var certificate: WorldSeedInfeasibilityCertificate? = nil
        /// Straight-line feasibility of x0 to the rejected seed. 1 means no material triangle limited the step.
        var triangleScale: Double = 1
        var limitingBody: Int = -1
        var limitingTriangle: Int = -1
    }

    /// Feasible Newton start z for the segment (x0, W0) -> (., W1): starts at y; while the space-time CCD of
    /// (x0, W0) -> (z, W1) finds an event, adds the relative normal constraint of the earliest event and re-projects y
    /// onto all constraints in the mass metric; finally the material triangles must stay feasible along x0 -> z.
    func feasibleSeed(x0: [[Vec2]], y: [[Vec2]], from w0: [ExternalFrame], to w1: [ExternalFrame],
                      bindingTargetTime: Double? = nil, bodyIndices: [Int]? = nil) -> SeedOutcome {
        let layout = makeLayout(bodyIndices: bodyIndices ?? Array(bodies.indices), external: w0)
        var target = Array(repeating: 0.0, count: layout.dofCount)
        var mass = Array(repeating: 0.0, count: layout.dofCount)
        var start = Array(repeating: Vec2.zero, count: layout.particleCount)
        var known = Array(repeating: Vec2.zero, count: layout.particleCount)
        for k in layout.bodyIndices.indices {
            let state = bodies[layout.bodyIndices[k]].kernel.state
            for particle in 0..<layout.particleCounts[k] {
                let index = layout.particleOffsets[k] + particle
                start[index] = x0[k][particle]
                let base = layout.dofByParticle[index]
                if base < 0 { continue }
                target[base] = y[k][particle].x
                target[base + 1] = y[k][particle].y
                mass[base] = 1.0 / state.inverseMasses[particle]
                mass[base + 1] = mass[base]
            }
        }
        for k in w0.indices {
            let delta = ExternalFrame.displacements(from: w0[k], to: w1[k])
            for node in delta.indices { known[layout.obstacleNodeOffsets[k] + node] = delta[node] }
        }
        var z = y
        var constraints: [WorldSeedConstraint] = []
        var rows: [[(dof: Int, value: Double)]] = []
        var rhs: [Double] = []
        let binding = bindEqualities(layout: layout,
                                     positions: islandPositions(layout: layout, bodyPositions: y, external: w1),
                                     at: bindingTargetTime ?? time)
        let bindingRows = binding.map { $0.jacobian.map { (dof: $0.dof, value: $0.value) } }
        let bindingRHS = binding.indices.map { bindingRows[$0].reduce(0.0) { $0 + $1.value * target[$1.dof] } - binding[$0].residual }
        func project() -> SeedProjection {
            bindingRows.isEmpty
                ? Self.seedProjection(rows: rows, rhs: rhs, target: target, mass: mass)
                : Self.seedProjectionWithEqualities(rows: rows, rhs: rhs, equalityRows: bindingRows,
                                                    equalityRHS: bindingRHS, target: target, mass: mass)
        }
        func install(_ solution: [Double]) {
            for k in layout.bodyIndices.indices {
                for particle in 0..<layout.particleCounts[k] {
                    let base = layout.dofByParticle[layout.particleOffsets[k] + particle]
                    if base >= 0 { z[k][particle] = Vec2(x: solution[base], y: solution[base + 1]) }
                }
            }
        }
        if !bindingRows.isEmpty {
            switch project() {
            case .solved(let solution): install(solution)
            case .infeasible(let certificate):
                return SeedOutcome(z: nil, reason: .seedInfeasible, rounds: 0, constraints: [], failingEvent: nil, certificate: certificate)
            case .solverFailed: return SeedOutcome(z: nil, reason: .seedSolverFailed, rounds: 0, constraints: [], failingEvent: nil)
            }
        }
        for round in 1...configuration.seedRoundBudget {
            let path = relativePath(layout: layout, start: x0, end: z, from: w0, to: w1)
            guard let event = earliestSpaceTimeEvent(layout: layout, positions: path.positions, displacements: path.displacements, external: w0) else {
                for k in layout.bodyIndices.indices {
                    let displacement = zip(z[k], x0[k]).map { $0 - $1 }
                    let limit = bodies[layout.bodyIndices[k]].kernel.limitingFeasiblePrediction(
                        positions: x0[k], displacements: displacement)
                    if limit.scale < 1.0 {
                        return SeedOutcome(z: nil, reason: .seedTriangleInfeasible, rounds: round,
                                            constraints: constraints, failingEvent: nil,
                                            triangleScale: limit.scale, limitingBody: layout.bodyIndices[k],
                                            limitingTriangle: limit.triangle)
                    }
                }
                return SeedOutcome(z: z, reason: .converged, rounds: round, constraints: constraints, failingEvent: nil)
            }
            guard event.point >= 0 else {
                return SeedOutcome(z: nil, reason: .seedStartInContact, rounds: round, constraints: constraints, failingEvent: nil)
            }
            let constraint = seedConstraint(layout: layout, event: event, positions: path.positions, displacements: path.displacements)
            constraints.append(constraint)
            if round == configuration.seedRoundBudget {
                return SeedOutcome(z: nil, reason: .seedBudgetExhausted, rounds: round, constraints: constraints, failingEvent: constraint)
            }
            // n.[(z_p-x0_p) - (1-s)(z_a-x0_a) - s(z_b-x0_b)] >= 0; known displacements (external nodes, fixed particles) move to the right side.
            let terms: [(particle: Int, coefficient: Double)] = constraint.edge0 < 0
                ? [(constraint.point, 1.0)]
                : [(constraint.point, 1.0), (constraint.edge0, -(1.0 - constraint.edgeParameter)), (constraint.edge1, -constraint.edgeParameter)]
            var row: [(dof: Int, value: Double)] = []
            var bound = 0.0
            for term in terms {
                let base = layout.dofByParticle[term.particle]
                if base >= 0 {
                    row.append((base, term.coefficient * constraint.normal.x))
                    row.append((base + 1, term.coefficient * constraint.normal.y))
                    bound += term.coefficient * Vec2.dot(constraint.normal, start[term.particle])
                } else {
                    bound -= term.coefficient * Vec2.dot(constraint.normal, known[term.particle])
                }
            }
            rows.append(row)
            rhs.append(bound)
            switch project() {
            case .infeasible(var certificate):
                for i in certificate.rows.indices { certificate.rows[i].constraint = constraints[certificate.rows[i].rowIndex] }
                return SeedOutcome(z: nil, reason: .seedInfeasible, rounds: round, constraints: constraints, failingEvent: constraint, certificate: certificate)
            case .solverFailed:
                return SeedOutcome(z: nil, reason: .seedSolverFailed, rounds: round, constraints: constraints, failingEvent: constraint)
            case .solved(let solution):
                install(solution)
            }
        }
        preconditionFailure("seed loop returns inside the budget")
    }

    struct IslandSeedOutcome {
        var seed: SeedOutcome
        var candidate: [[Vec2]]
        var groups: [[Int]]
        var groupOutcomes: [SeedOutcome]
        var merges: Int
    }

    /// F4 attribution for one accepted partial piece. N7's certificate owners take precedence over the last CCD
    /// event; outer-budget exhaustion names the body with the largest final correction. Remaining failures without
    /// named owners charge the whole failed island. Non-frozen bodies are never charged.
    static func freezeAttribution(failedIslands: [[Int]], groupedSeed: IslandSeedOutcome?,
                                  exhaustedIslands: [WorldExhaustedIsland] = []) -> [Int] {
        var counted: Set<Int> = []
        for island in failedIslands {
            let members = Set(island)
            var matchedSeedFailure = false
            if let groupedSeed {
                for (group, outcome) in zip(groupedSeed.groups, groupedSeed.groupOutcomes)
                    where outcome.z == nil && !members.isDisjoint(with: group) {
                    matchedSeedFailure = true
                    let certified = outcome.certificate?.involvedBodies ?? []
                    let event = [outcome.failingEvent?.pointOwner, outcome.failingEvent?.edgeOwner]
                        .compactMap { $0 }.filter { $0 >= 0 }
                    let named = (certified.isEmpty ? event : certified).filter { members.contains($0) }
                    counted.formUnion(named.isEmpty ? group.filter { members.contains($0) } : named)
                }
            }
            if !matchedSeedFailure {
                if let exhaustedIsland = exhaustedIslands.first(where: { $0.bodies == island }),
                   let final = exhaustedIsland.maximumCorrectionByBody.last,
                   final.count == exhaustedIsland.bodies.count,
                   let maximum = final.enumerated().filter({
                       members.contains(exhaustedIsland.bodies[$0.offset]) && $0.element.isFinite
                   })
                    .max(by: { left, right in
                        left.element == right.element
                            ? exhaustedIsland.bodies[left.offset] > exhaustedIsland.bodies[right.offset]
                            : left.element < right.element
                    }) {
                    counted.insert(exhaustedIsland.bodies[maximum.offset])
                } else {
                    counted.formUnion(island)
                }
            }
        }
        return counted.sorted()
    }

    /// F4's single-body choice after a committed frozen piece: highest consecutive count, then material strain energy
    /// density, then the stable body index. Non-finite density cannot outrank a finite measurement.
    static func recoveryBody(counts: [Int], strainDensities: [Double], threshold: Int = 24) -> Int? {
        precondition(counts.count == strainDensities.count)
        return counts.indices.filter { counts[$0] >= threshold }.max { a, b in
            if counts[a] != counts[b] { return counts[a] < counts[b] }
            let da = strainDensities[a].isFinite ? strainDensities[a] : -.infinity
            let db = strainDensities[b].isFinite ? strainDensities[b] : -.infinity
            if da != db { return da < db }
            return a > b
        }
    }

    /// Place the current-fill reference without scale or shear, matching mass centroids and principal-axis orientation.
    /// A near-isotropic axis uses the mass-weighted Procrustes rotation; the principal axis's 180-degree ambiguity is
    /// resolved by the lower residual against the current particle positions.
    func recoveryPose(body b: Int) -> [Vec2]? {
        let kernel = bodies[b].kernel
        let now = kernel.state.positions
        let free: [Vec2]
        if let geometry = kernel.reference.inflationReferenceGeometry {
            free = geometry.positions(at: kernel.fill)
        } else {
            let area = Geometry.netArea(positions: kernel.reference.restPositions, rings: kernel.reference.rings)
            let scale = area > 0.0 ? sqrt(kernel.areaGoal / area) : 1.0
            free = kernel.reference.restPositions.map { $0 * scale }
        }
        guard free.count == now.count else { return nil }
        let weights = kernel.state.inverseMasses.map { $0 > 0.0 ? 1.0 / $0 : 0.0 }
        let mass = weights.reduce(0.0, +)
        guard mass > 0.0 && mass.isFinite else { return nil }
        func center(_ positions: [Vec2]) -> Vec2 {
            zip(positions, weights).reduce(Vec2.zero) { $0 + $1.0 * $1.1 } / mass
        }
        let cNow = center(now), cFree = center(free)
        func principalAngle(_ positions: [Vec2], center: Vec2) -> (angle: Double, anisotropy: Double) {
            var xx = 0.0, xy = 0.0, yy = 0.0
            for (point, weight) in zip(positions, weights) {
                let d = point - center
                xx += weight * d.x * d.x
                xy += weight * d.x * d.y
                yy += weight * d.y * d.y
            }
            let anisotropy = hypot(xx - yy, 2.0 * xy)
            return (0.5 * atan2(2.0 * xy, xx - yy), anisotropy / max(xx + yy, 1e-30))
        }
        let oldAxis = principalAngle(free, center: cFree)
        let newAxis = principalAngle(now, center: cNow)
        var angle = newAxis.angle - oldAxis.angle
        if min(oldAxis.anisotropy, newAxis.anisotropy) < 1e-8 {
            var dot = 0.0, cross = 0.0
            for i in now.indices {
                let u = free[i] - cFree, v = now[i] - cNow
                dot += weights[i] * Vec2.dot(u, v)
                cross += weights[i] * Vec2.cross(u, v)
            }
            angle = atan2(cross, dot)
        }
        func placed(_ rotation: Double) -> [Vec2] {
            let c = cos(rotation), s = sin(rotation)
            return free.map { point in
                let d = point - cFree
                return cNow + Vec2(x: c * d.x - s * d.y, y: s * d.x + c * d.y)
            }
        }
        let first = placed(angle), second = placed(angle + .pi)
        func residual(_ posed: [Vec2]) -> Double {
            now.indices.reduce(0.0) { result, i in
                let d = posed[i] - now[i]
                return result + weights[i] * Vec2.dot(d, d)
            }
        }
        let chosen = residual(first) <= residual(second) ? first : second
        let pinnedStayFixed = chosen.indices.allSatisfy {
            kernel.state.inverseMasses[$0] > 0.0 || (chosen[$0] - now[$0]).length <= 1e-12
        }
        return pinnedStayFixed && chosen.allSatisfy(\.isFinite)
            && kernel.topologyIsValid(positions: chosen, checkOrientation: true)
            ? chosen : nil
    }

    struct RecoveryEvent {
        var body: Int
        var energy: Double
        var deferredPairs: [WorldPairKey]
    }

    /// F4 boundary jump after the frozen piece itself has been committed. A failed pose, non-finite energy or invalid
    /// remaining admitted pair leaves the World unchanged. The potential difference includes all newly deferred
    /// separation terms and removed contacts, so callers must not also book per-pair release energy for this event.
    mutating func applyRecoveryIfNeeded() -> RecoveryEvent? {
        let densities = bodies.map { $0.kernel.materialStrainEnergyDensity(shapeEnergy: configuration.shapeEnergy) }
        guard let b = Self.recoveryBody(counts: consecutiveFreezeCounts, strainDensities: densities,
                                        threshold: configuration.productRecoveryThreshold),
              let posed = recoveryPose(body: b) else { return nil }
        let beforePositions = bodies.map(\.kernel.state.positions)
        let external = committedExternal
        let before = storedEnergy(positions: beforePositions, external: external)
        guard before.isFinite else { return nil }
        var candidate = self
        var state = candidate.bodies[b].kernel.state
        state.positions = posed
        state.previousPositions = posed
        state.velocities = Array(repeating: .zero, count: posed.count)
        candidate.bodies[b].kernel.state = state
        var deferred: [WorldPairKey] = []
        for other in candidate.bodies.indices where other != b {
            if candidate.pairFilter.bodyAdmitted[b][other] {
                deferred.append(.bodies(min(b, other), max(b, other)))
            }
            candidate.pairFilter.bodyAdmitted[b][other] = false
            candidate.pairFilter.bodyAdmitted[other][b] = false
        }
        for k in 0..<candidate.externalCount {
            if candidate.pairAdmitted[b][k] { deferred.append(.external(body: b, external: k)) }
            candidate.pairAdmitted[b][k] = false
        }
        if candidate.configuration.ground != nil && candidate.pairFilter.groundAdmitted[b] {
            deferred.append(.ground(body: b))
        }
        candidate.pairFilter.groundAdmitted[b] = false
        for wall in candidate.pairFilter.wallAdmitted[b].indices {
            if candidate.pairFilter.wallAdmitted[b][wall] { deferred.append(.wall(body: b, wall: wall)) }
            candidate.pairFilter.wallAdmitted[b][wall] = false
        }
        let afterPositions = candidate.bodies.map(\.kernel.state.positions)
        let after = candidate.storedEnergy(positions: afterPositions, external: external)
        guard after.isFinite, candidate.endStateViolation(afterPositions, external: external) == nil else { return nil }
        candidate.consecutiveFreezeCounts[b] = 0
        candidate.recoveryCount += 1
        candidate.retreat.lastReadings = []
        self = candidate
        return RecoveryEvent(body: b, energy: after - before, deferredPairs: deferred)
    }

    /// N4 seed preparation. Initial groups use only committed positions and inertial targets, never an unverified seed.
    /// Each group gets its own CCD/projection. If two seed path boxes meet, merge the first pair in body-index order and
    /// redo that merged group's seed. No World state changes here; a failed group still needs N4's independent commit.
    func feasibleIslandSeeds(x0: [[Vec2]], y: [[Vec2]], from w0: [ExternalFrame], to w1: [ExternalFrame],
                             bindingTargetTime: Double? = nil) -> IslandSeedOutcome {
        let margin = SelfContactBarrier.activationDistance
        let initialBoxes = bodies.indices.map { b -> (lower: Vec2, upper: Vec2) in
            let points = x0[b] + y[b]
            return Self.bounds(Array(points.indices), positions: points)
        }
        var groups = interactionGroups(boxes: initialBoxes, margin: margin)
        var merges = 0
        while true {
            var z = x0
            var rounds = 0
            var constraints: [WorldSeedConstraint] = []
            var groupOutcomes: [SeedOutcome] = []
            for group in groups {
                if configuration.balloonSleepEnabled && group.allSatisfy({ sleepingBodies[$0] }) {
                    groupOutcomes.append(SeedOutcome(z: group.map { x0[$0] }, reason: .converged,
                                                     rounds: 0, constraints: [], failingEvent: nil))
                    continue
                }
                let outcome = feasibleSeed(x0: group.map { x0[$0] }, y: group.map { y[$0] },
                                           from: w0, to: w1, bindingTargetTime: bindingTargetTime,
                                           bodyIndices: group)
                groupOutcomes.append(outcome)
                if let found = outcome.z {
                    for (local, body) in group.enumerated() { z[body] = found[local] }
                }
                rounds += outcome.rounds
                constraints.append(contentsOf: outcome.constraints)
            }
            if let failed = groupOutcomes.first(where: { $0.z == nil }) {
                return IslandSeedOutcome(seed: failed, candidate: z, groups: groups,
                                         groupOutcomes: groupOutcomes, merges: merges)
            }
            let pathBoxes = bodies.indices.map { b -> (lower: Vec2, upper: Vec2) in
                let points = x0[b] + y[b] + z[b]
                return Self.bounds(Array(points.indices), positions: points)
            }
            var mergePair: (Int, Int)?
            search: for i in groups.indices {
                for j in groups.indices where j > i {
                    for a in groups[i] {
                        for b in groups[j] where bodyPairFilter(a, b, pairFilter)
                            && Self.boxesOverlap(pathBoxes[a], pathBoxes[b], margin: margin) {
                            mergePair = (i, j)
                            break search
                        }
                    }
                }
            }
            guard let (i, j) = mergePair else {
                return IslandSeedOutcome(seed: SeedOutcome(z: z, reason: .converged, rounds: rounds,
                                                           constraints: constraints, failingEvent: nil), candidate: z,
                                         groups: groups, groupOutcomes: groupOutcomes, merges: merges)
            }
            let merged = (groups[i] + groups[j]).sorted()
            groups.remove(at: j)
            groups[i] = merged
            merges += 1
        }
    }

    // MARK: Energy ledger

    /// Stored potential of a state: every energy term of the implicit objective except inertia, drag and material
    /// dissipation (target = start = positions), including self, cross-body, external and ground contact.
    func storedEnergy(positions bodyPositions: [[Vec2]], external: [ExternalFrame]? = nil) -> Double {
        if bodies.isEmpty { return 0.0 }
        let external = external ?? committedExternal
        let layout = makeLayout(bodyIndices: Array(bodies.indices), external: external)
        let positions = islandPositions(layout: layout, bodyPositions: bodyPositions, external: external)
        return assemble(layout: layout, positions: positions, substepStart: bodyPositions, inertialTarget: bodyPositions,
                        h: 1.0, external: external, includeDrag: false, connectionTargetTime: time).system.energy
    }

    /// Stored potential restricted to a growing, deterministically ordered set of bodies. Differences between adjacent
    /// prefixes assign a cross-island pair's potential to the later island exactly once.
    func storedEnergy(positions bodyPositions: [[Vec2]], external: [ExternalFrame], bodyIndices: [Int]) -> Double {
        if bodyIndices.isEmpty { return 0.0 }
        let local = bodyIndices.map { bodyPositions[$0] }
        let layout = makeLayout(bodyIndices: bodyIndices, external: external)
        let positions = islandPositions(layout: layout, bodyPositions: local, external: external)
        return assemble(layout: layout, positions: positions, substepStart: local,
                        inertialTarget: local, h: 1.0, external: external, includeDrag: false).system.energy
    }

    /// External-geometry contact energy Sum_A E_AW of external geometry k at a state.
    func externalEnergy(positions bodyPositions: [[Vec2]], external: [ExternalFrame], obstacle k: Int,
                        bodyIndices: [Int]? = nil) -> Double {
        let selected = bodyIndices ?? Array(bodies.indices)
        let layout = makeLayout(bodyIndices: selected, external: external)
        let positions = islandPositions(layout: layout, bodyPositions: selected.map { bodyPositions[$0] }, external: external)
        return layout.bodyIndices.indices.filter { layout.admitted[$0][k] }.reduce(0.0) {
            $0 + externalContact(layout: layout, positions: positions, body: $1, obstacle: k, external: external).energy
        }
    }

    /// Frame of external geometry k at fraction s of the piece w0 -> w1: nodes, weights, translation and rectangle
    /// interpolated linearly (all are affine in W, and W is linear on a piece; the weights stay the current arc-length
    /// shares because edge lengths change linearly for translation and normal edge motion).
    static func interpolatedFrame(_ w0: ExternalFrame, _ w1: ExternalFrame, _ s: Double) -> ExternalFrame {
        var frame = w1
        frame.nodes = zip(w0.nodes, w1.nodes).map { $0 + ($1 - $0) * s }
        frame.weights = zip(w0.weights, w1.weights).map { $0 + ($1 - $0) * s }
        if let t0 = w0.translation, let t1 = w1.translation { frame.translation = t0 + (t1 - t0) * s }
        if let a = w0.window, let b = w1.window { frame.window = (a.shape, a.rectangle + (b.rectangle - a.rectangle) * s) }
        return frame
    }

    /// Rate dE/dW . (W1 - W0) of external geometry k at the body state x and frame `frame`: Sum_j dE/dq_j . dq_j over its
    /// nodes (both integrals) plus Sum_j dE/domega_j domega_j, where dE/domega_j = mu_A Psi_A(q_j)/(2h), i.e. the reverse
    /// integral evaluated with the weight changes as weights. For a polyline dq_j is its translation and domega = 0.
    func externalRate(
        positions bodyPositions: [[Vec2]], frames: [ExternalFrame], obstacle k: Int, nodeChange: [Vec2], weightChange: [Double],
        layout prebuilt: IslandLayout? = nil
    ) -> Double {
        let layout = prebuilt ?? makeLayout(bodyIndices: Array(bodies.indices), external: frames)
        let positions = islandPositions(layout: layout, bodyPositions: bodyPositions, external: frames)
        let dofByParticle = Array(stride(from: 0, to: 2 * layout.particleCount, by: 2))
        let dofCount = 2 * layout.particleCount
        var force = Vec2.zero
        var rate = 0.0
        let translated = frames[k].translation != nil
        for body in layout.bodyIndices.indices where layout.admitted[body][k] {
            for part in externalParts(layout: layout, positions: positions, body: body, obstacle: k, frame: frames[k], dofByParticle: dofByParticle, dofCount: dofCount).compactMap({ $0 }) {
                for (j, node) in layout.obstacleSources[k].enumerated() {
                    let gradient = Vec2(x: part.gradient[2 * node], y: part.gradient[2 * node + 1])
                    if translated { force += gradient } else { rate += Vec2.dot(gradient, nodeChange[j]) }
                }
            }
            if !translated, weightChange.contains(where: { $0 != 0.0 }),
               let sides = externalSides(layout: layout, positions: positions, body: body, obstacle: k, frame: frames[k]), !sides.target.edges.isEmpty {
                // The reverse integral is linear in the weights; growing and shrinking nodes are evaluated with |dw| apart.
                for sign in [1.0, -1.0] {
                    let nodes = weightChange.indices.filter { sign * weightChange[$0] > 0.0 }
                    if nodes.isEmpty { continue }
                    rate += sign * (Self.sourceContact(
                        positions: positions, sources: nodes.map { layout.obstacleSources[k][$0] }, weights: nodes.map { sign * weightChange[$0] },
                        mu: bodies[layout.bodyIndices[body]].effectiveShearModulusMu2D, target: sides.target, dofByParticle: dofByParticle, dofCount: dofCount
                    )?.energy ?? 0.0)
                }
            }
        }
        if !translated && configuration.windowSeparation && k >= configuration.obstacles.count {
            rate += windowSeparationRate(layout: layout, positions: positions, obstacle: k, frame: frames[k], nodeChange: nodeChange)
        }
        return translated ? Vec2.dot(force, nodeChange[0]) : rate
    }

    /// Sub-intervals of the work quadrature on the path (x0, W0) -> (x1, W1): the relative displacement of every body
    /// boundary point and external node that can come within interaction range (h plus the longest body or external edge
    /// plus both displacements) is at most h/8 on each sub-interval.
    func workSubintervals(x0: [[Vec2]], x1: [[Vec2]], from w0: ExternalFrame, to w1: ExternalFrame, external k: Int) -> Int {
        let h = SelfContactBarrier.activationDistance
        let nodeChange = ExternalFrame.displacements(from: w0, to: w1)
        let nodeReach = zip(w0.nodes, w0.nodes.dropFirst() + [w0.nodes[0]]).reduce(0.0) { max($0, ($1.1 - $1.0).length) }
        var relative = 0.0
        for b in bodies.indices where pairAdmitted[b][k] {
            let ring = bodies[b].boundaryVertices
            var reach = nodeReach
            for r in bodies[b].kernel.reference.rings {
                for e in r.indices.indices { reach = max(reach, (x0[b][r.indices[(e + 1) % r.indices.count]] - x0[b][r.indices[e]]).length) }
            }
            for i in ring {
                let d = x1[b][i] - x0[b][i]
                for j in w0.nodes.indices {
                    let move = (nodeChange[j] - d).length
                    if move > relative && (w0.nodes[j] - x0[b][i]).length < h + reach + nodeChange[j].length + d.length { relative = move }
                }
            }
        }
        return max(1, Int((relative / (0.125 * h)).rounded(.up)))
    }

    /// End-point external work of geometry k on one piece: dE/dW(x1, W1) . (W1 - W0), the rate at the committed end
    /// state, where implicit Euler evaluates the contact force (for a translation it equals the translation times the
    /// impulse delivered, W15).
    func endPointExternalWork(x1: [[Vec2]], from w0: [ExternalFrame], to w1: [ExternalFrame], obstacle k: Int) -> Double {
        externalRate(
            positions: x1, frames: w1, obstacle: k, nodeChange: ExternalFrame.displacements(from: w0[k], to: w1[k]),
            weightChange: zip(w1[k].weights, w0[k].weights).map { $0 - $1 }
        )
    }

    /// Path external work of geometry k on one piece: the line integral of dE/dW . dW along the accepted linear
    /// space-time path (x(s), W(s)), s in [0, 1], by two-point Gauss-Legendre on `workSubintervals` equal sub-intervals.
    /// It includes the weight derivative of a resizing window and, unlike the end-point rule, the potential changes of
    /// nodes sliding past body features inside the piece; at fixed x it equals E(x, W1) - E(x, W0) to quadrature error (W32).
    func pathExternalWork(x0: [[Vec2]], x1: [[Vec2]], from w0: [ExternalFrame], to w1: [ExternalFrame], obstacle k: Int) -> Double {
        let nodeChange = ExternalFrame.displacements(from: w0[k], to: w1[k])
        let weightChange = zip(w1[k].weights, w0[k].weights).map { $0 - $1 }
        let pieces = workSubintervals(x0: x0, x1: x1, from: w0[k], to: w1[k], external: k)
        let gauss = [0.5 - 0.5 / 3.0.squareRoot(), 0.5 + 0.5 / 3.0.squareRoot()]
        let layout = makeLayout(bodyIndices: Array(bodies.indices), external: w1)
        var work = 0.0
        for m in 0..<pieces {
            for g in gauss {
                let s = (Double(m) + g) / Double(pieces)
                var frames = w1
                frames[k] = Self.interpolatedFrame(w0[k], w1[k], s)
                let x = zip(x0, x1).map { zip($0, $1).map { $0 + ($1 - $0) * s } }
                work += 0.5 / Double(pieces) * externalRate(positions: x, frames: frames, obstacle: k, nodeChange: nodeChange, weightChange: weightChange, layout: layout)
            }
        }
        return work
    }

    /// Whether the straight chord (x0, W0) -> (x, W1) has a space-time CCD event between external geometry k and a body
    /// admitted to it (body-body, other external and ground events are ignored: all body edges share one owner).
    func chordMeetsExternal(x0: [[Vec2]], x: [[Vec2]], from w0: [ExternalFrame], to w1: [ExternalFrame], external k: Int) -> Bool {
        let layout = makeLayout(bodyIndices: Array(bodies.indices), external: w0)
        let path = relativePath(layout: layout, start: x0, end: x, from: w0, to: w1)
        if w0[k].window != nil {
            return windowCCDLists(layout: layout, positions: path.positions, displacements: path.displacements, external: w0).contains { list in
                list.owners.last == -1 - k
                    && BoundaryCCD.earliestContactFraction(positions: path.positions, displacements: path.displacements, edges: list.edges, owners: list.owners, includeSameOwner: false) != nil
            }
        }
        let selected = layout.ccdEdges.indices.filter {
            let owner = layout.ccdOwners[$0]
            return owner >= 0 ? pairAdmitted[layout.bodyIndices[owner]][k] : owner == -1 - k
        }
        return BoundaryCCD.earliestContactFraction(
            positions: path.positions, displacements: path.displacements, edges: selected.map { layout.ccdEdges[$0] },
            owners: selected.map { min(layout.ccdOwners[$0], 0) }, includeSameOwner: false
        ) != nil
    }

    /// External work (end-point and path rule) and the drag and material dissipation F_diss(x1).(x1-x0) of one piece.
    /// The path rule of geometry k runs along the chord (x0, W0) -> (x1, W1) unless the chord meets k itself, where its
    /// integrand is evaluated inside k and means nothing; only then, when the solver polyline certified the piece
    /// (`polylineSeed` is its seed z), it runs along the polyline leg that carries the external motion, (x0, W0) -> (z, W1)
    /// (the later legs keep W1 and add no external work). A chord rejected only for a cross-body corner cut therefore
    /// keeps the chord integral, independent of z; where the chord meets k the booked value depends on z (W38).
    func segmentLedger(x0: [[Vec2]], x1: [[Vec2]], from w0: [ExternalFrame], to w1: [ExternalFrame], h: Double, polylineSeed: [[Vec2]]? = nil) -> (external: Double, path: Double, drag: Double, material: Double, jetAir: Double) {
        if bodies.isEmpty { return (0.0, 0.0, 0.0, 0.0, 0.0) }
        var external = 0.0
        var path = 0.0
        for k in w0.indices where w0[k].translation.map({ $0 != w1[k].translation }) ?? (w0[k].nodes != w1[k].nodes) {
            external += endPointExternalWork(x1: x1, from: w0, to: w1, obstacle: k)
            let legEnd = polylineSeed.flatMap { chordMeetsExternal(x0: x0, x: x1, from: w0, to: w1, external: k) ? $0 : nil } ?? x1
            path += pathExternalWork(x0: x0, x1: legEnd, from: w0, to: w1, obstacle: k)
        }
        let layout = makeLayout(bodyIndices: Array(bodies.indices), external: w1)
        let positions = islandPositions(layout: layout, bodyPositions: x1, external: w1)
        let dissipative = assemble(layout: layout, positions: positions, substepStart: x0, inertialTarget: x1, h: h, external: w1).system.gradient
        let conservative = assemble(layout: layout, positions: positions, substepStart: x1, inertialTarget: x1, h: h, external: w1, includeDrag: false).system.gradient
        var total = 0.0
        var drag = 0.0
        var jetAir = 0.0
        for k in layout.bodyIndices.indices {
            let kernel = bodies[layout.bodyIndices[k]].kernel
            // BFD and D_w dissipation grad D(x1; x0) . (x1 - x0) (design 5.7, BR7), booked as drag and not as material.
            let formDrag = kernel.formDragEvaluation(positions: x1[k], substepStart: x0[k], h: h)
            for particle in 0..<layout.particleCounts[k] {
                let base = layout.dofByParticle[layout.particleOffsets[k] + particle]
                if base < 0 { continue }
                let delta = x1[k][particle] - x0[k][particle]
                total += (dissipative[base] - conservative[base]) * delta.x + (dissipative[base + 1] - conservative[base + 1]) * delta.y
                let air = kernel.localAirDisplacement?[particle] ?? .zero
                let relative = delta - air
                let isotropic = QuadraticAirDrag.evaluate(displacement: relative, coefficient: kernel.airDragCoefficients[particle], h: h).gradient
                drag += Vec2.dot(isotropic, relative)
                drag += Vec2.dot(formDrag.gradient[particle], delta) - Vec2.dot(formDrag.windGradient[particle], air)
                jetAir -= Vec2.dot(isotropic + formDrag.windGradient[particle], air)
            }
        }
        return (external, path, drag, total - drag + jetAir, jetAir)
    }

    /// Experimental N4 core ledger. External rates and input work are evaluated directly for each island; dissipative
    /// gradients are read from the same full assembly as the global ledger and partitioned by body DOFs. Stored
    /// cross-island contact is attributed to the later island in ascending body order via prefix differences.
    func islandEnergyRows(groups: [[Int]], x0: [[Vec2]], x1: [[Vec2]], from w0: [ExternalFrame],
                          to w1: [ExternalFrame], h: Double, polylineSeed: [[Vec2]]? = nil, fills0: [Double],
                          grabs0: [GrabConstraint?]) -> [WorldIslandEnergyRow] {
        if groups.isEmpty { return [] }
        let layout = makeLayout(bodyIndices: Array(bodies.indices), external: w1)
        let positions = islandPositions(layout: layout, bodyPositions: x1, external: w1)
        let dissipative = assemble(layout: layout, positions: positions, substepStart: x0,
                                   inertialTarget: x1, h: h, external: w1).system.gradient
        let conservative = assemble(layout: layout, positions: positions, substepStart: x1,
                                    inertialTarget: x1, h: h, external: w1, includeDrag: false).system.gradient
        var bodyDissipation = Array(repeating: (drag: 0.0, material: 0.0, jetAir: 0.0), count: bodies.count)
        for b in bodies.indices {
            let kernel = bodies[b].kernel
            let formDrag = kernel.formDragEvaluation(positions: x1[b], substepStart: x0[b], h: h)
            var total = 0.0
            var drag = 0.0
            var jetAir = 0.0
            for particle in 0..<layout.particleCounts[b] {
                let base = layout.dofByParticle[layout.particleOffsets[b] + particle]
                if base < 0 { continue }
                let delta = x1[b][particle] - x0[b][particle]
                total += (dissipative[base] - conservative[base]) * delta.x
                    + (dissipative[base + 1] - conservative[base + 1]) * delta.y
                let air = kernel.localAirDisplacement?[particle] ?? .zero
                let relative = delta - air
                let isotropic = QuadraticAirDrag.evaluate(displacement: relative,
                    coefficient: kernel.airDragCoefficients[particle], h: h).gradient
                drag += Vec2.dot(isotropic, relative)
                drag += Vec2.dot(formDrag.gradient[particle], delta) - Vec2.dot(formDrag.windGradient[particle], air)
                jetAir -= Vec2.dot(isotropic + formDrag.windGradient[particle], air)
            }
            bodyDissipation[b] = (drag, total - drag + jetAir, jetAir)
        }
        func externalWork(_ group: [Int]) -> (end: Double, path: Double) {
            let localLayout = makeLayout(bodyIndices: group, external: w1)
            let endPositions = group.map { x1[$0] }
            var end = 0.0
            var path = 0.0
            for k in w0.indices where w0[k].translation.map({ $0 != w1[k].translation }) ?? (w0[k].nodes != w1[k].nodes) {
                let change = ExternalFrame.displacements(from: w0[k], to: w1[k])
                let weights = zip(w1[k].weights, w0[k].weights).map { $0 - $1 }
                let legEnd = polylineSeed.flatMap {
                    chordMeetsExternal(x0: x0, x: x1, from: w0, to: w1, external: k) ? $0 : nil
                } ?? x1
                end += externalRate(positions: endPositions, frames: w1, obstacle: k,
                                    nodeChange: change, weightChange: weights, layout: localLayout)
                let pieces = workSubintervals(x0: x0, x1: legEnd, from: w0[k], to: w1[k], external: k)
                let gauss = [0.5 - 0.5 / 3.0.squareRoot(), 0.5 + 0.5 / 3.0.squareRoot()]
                for m in 0..<pieces {
                    for g in gauss {
                        let s = (Double(m) + g) / Double(pieces)
                        var frames = w1
                        frames[k] = Self.interpolatedFrame(w0[k], w1[k], s)
                        let local = group.map { b in
                            zip(x0[b], legEnd[b]).map { $0 + ($1 - $0) * s }
                        }
                        path += 0.5 / Double(pieces) * externalRate(
                            positions: local, frames: frames, obstacle: k,
                            nodeChange: change, weightChange: weights, layout: localLayout)
                    }
                }
            }
            return (end, path)
        }
        var earlier: [Int] = []
        var previousStart = 0.0
        var previousEnd = 0.0
        var rows: [WorldIslandEnergyRow] = []
        for group in groups {
            earlier = (earlier + group).sorted()
            let currentStart = storedEnergy(positions: x0, external: w0, bodyIndices: earlier)
            let currentEnd = storedEnergy(positions: x1, external: w1, bodyIndices: earlier)
            let outside = externalWork(group)
            let input = inputWork(x0: x0, x1: x1, h: h, fills0: fills0, grabs0: grabs0,
                                  bodyIndices: group)
            let drag = group.reduce(0.0) { $0 + bodyDissipation[$1].drag }
            let material = group.reduce(0.0) { $0 + bodyDissipation[$1].material }
            let jetAir = group.reduce(0.0) { $0 + bodyDissipation[$1].jetAir }
            rows.append(WorldIslandEnergyRow(
                bodies: group, storedStart: currentStart - previousStart,
                storedEnd: currentEnd - previousEnd, externalWork: outside.end,
                pathExternalWork: outside.path, dragDissipation: drag,
                materialDissipation: material, jetAirWork: jetAir,
                fillInputWork: input.gas, handWork: input.hand
            ))
            previousStart = currentStart
            previousEnd = currentEnd
        }
        return rows
    }

    /// End-point input work of one piece: W = (dE/du)(x1; u1).(u1 - u0) over the stored terms that depend on the input,
    /// the rule of `externalWork` (design 0.4 wrote the difference Phi(x1; u1) - Phi(x1; u0); it differs by
    /// -(1/2) E_uu du^2, which for a stiff grab tracking a moving target is k du^2/2 per piece and turns the booked work
    /// negative, while the implicit Euler identity Delta KE + Delta Pi + grad_x D.dx = W - (1/2)[dx; du]^T H [dx; du]
    /// - (1/2)|dv|_M^2 holds for the derivative of the stored energy E at the end, see README). u1 are the inputs held by
    /// `self` (the trial at the piece end), u0 = (`fills0`, `grabs0`) those committed by the previous piece.
    /// Fill: the body's stored energy at x1 (shared-cavity row and material energy, both moving with the inflation
    /// reference; evaluated with start = target = x1, so inertia, drag and the 271 material dissipation vanish: the
    /// dissipation potential is booked as grad_x D.dx by `segmentLedger` and its fill dependence is not an input of the
    /// identity), differentiated in the fill by the one-sided second-order stencil (3 E(f1) - 4 E(f1 - d) + E(f1 - 2d))/(2d)
    /// with |d| = min(1e-6, |f1 - f0|/2) on the side of f0, so the stencil stays inside [f0, f1] and a keyframe kink of the
    /// reference at f1 is approached from the piece's own side.
    /// Grab: a discrete event since the last piece (new grab, release, other vertex or compliance; `InputSchedule` records
    /// it) books the switched energy at the piece start, E_grab(x0; gs) - E_grab(x0; g0) with gs the grab the last event
    /// left, like `admissionEnergy`; a target move from gs (or from g0 without an event) to g1 books ((u1 - x1_v)/c).(u1 - u0).
    /// A release and a regrab between two pieces are therefore booked alike whether or not a piece lies between them.
    /// Same sign as `externalWork` (positive when the input does positive work on the bodies).
    func inputWork(x0: [[Vec2]], x1: [[Vec2]], h: Double, fills0: [Double], grabs0: [GrabConstraint?],
                   bodyIndices: [Int]? = nil) -> (gas: Double, hand: Double) {
        func storedPotential(_ kernel: Kernel, fill: Double, body b: Int) -> Double {
            var probe = kernel
            probe.setGrab(nil)
            probe.setFill(fill)
            probe.updateActiveInflationReference(mode: configuration.inflationReferenceMode)
            var dofByParticle = Array(repeating: -1, count: probe.state.positions.count)
            var dofCount = 0
            for particle in dofByParticle.indices where probe.state.inverseMasses[particle] > 0.0 {
                dofByParticle[particle] = dofCount
                dofCount += 2
            }
            return probe.makeGlobalEnergySystem(
                positions: x1[b], inertialTarget: x1[b], substepStart: x1[b], h: h, dofByParticle: dofByParticle, dofCount: dofCount,
                areaCoupling: configuration.areaCoupling, selfContact: .disabled, selfContactKappas: nil, shapeEnergy: configuration.shapeEnergy,
                includeDrag: false
            ).energy
        }
        func grabEnergy(_ grab: GrabConstraint?, at positions: [Vec2], body b: Int) -> Double {
            guard let grab, bodies[b].kernel.state.inverseMasses[grab.vertex] > 0.0 else { return 0.0 }
            let r = positions[grab.vertex] - grab.target
            let stiffness = 1.0 / grab.compliance
            return 0.5 * stiffness * r.x * r.x + 0.5 * stiffness * r.y * r.y
        }
        var gas = 0.0
        var hand = 0.0
        for b in bodyIndices ?? Array(bodies.indices) {
            let kernel = bodies[b].kernel
            let f1 = kernel.fill, f0 = fills0[b]
            if f1 != f0 && !(self.gas.cell(b)?.onMolePath ?? false) {
                let d = (f1 > f0 ? 1.0 : -1.0) * min(World.fillDerivativeStep, 0.5 * abs(f1 - f0))
                let derivative = (3.0 * storedPotential(kernel, fill: f1, body: b) - 4.0 * storedPotential(kernel, fill: f1 - d, body: b) + storedPotential(kernel, fill: f1 - 2.0 * d, body: b)) / (2.0 * d)
                gas += derivative * (f1 - f0)
            }
            let g1 = kernel.grab
            var moveStart = grabs0[b]
            if inputs.grabSwitched[b] {
                hand += grabEnergy(inputs.switchedGrabs[b], at: x0[b], body: b) - grabEnergy(grabs0[b], at: x0[b], body: b)
                moveStart = inputs.switchedGrabs[b]
            }
            if let g1, let moveStart, g1.target != moveStart.target && kernel.state.inverseMasses[g1.vertex] > 0.0 {
                hand += Vec2.dot((g1.target - x1[b][g1.vertex]) / g1.compliance, g1.target - moveStart.target)
            }
        }
        return (gas, hand)
    }

    /// Contract of the input dispatcher, checked for every committed piece whatever the diagnostics switches: since the
    /// piece start a grab changes its vertex or compliance only through an event recorded by `InputSchedule`, so the grab
    /// the last recorded event left (or `grabs0` without one) has the current vertex and compliance. `inputWork` relies on
    /// it. Returns the first body that breaks it.
    func unrecordedGrabChange(grabs0: [GrabConstraint?]) -> Int? {
        for b in bodies.indices {
            let g1 = bodies[b].kernel.grab
            let moveStart = inputs.grabSwitched[b] ? inputs.switchedGrabs[b] : grabs0[b]
            if g1?.vertex != moveStart?.vertex || g1?.compliance != moveStart?.compliance { return b }
        }
        return nil
    }

    /// Fill step of the one-sided derivative stencil of the gas input work.
    static let fillDerivativeStep = 1e-6

    // MARK: World state transitions

    /// First reason the pair (body b, external k) is not strictly legal at `positions` with the external geometry at
    /// `frames` (boundary intersection, a body boundary point inside the polygon, a polygon vertex in the body's material),
    /// or nil with its contact energy E_AW there. At a strictly positive gap E_AW is finite and at most of order
    /// mu*w*h*log(h/d), so admission switches on a small, booked potential.
    func pairBlock(body b: Int, external k: Int, positions: [[Vec2]], frames: [ExternalFrame]) -> (block: WorldPairBlock?, energy: Double?) {
        let frame = frames[k]
        let vertices = frame.corners.map { frame.nodes[$0] }
        let ring = Array(vertices.indices)
        let rings = bodies[b].kernel.reference.rings
        if Self.ringSetsIntersect([Ring(indices: ring, role: .outer)], vertices, rings, positions[b]) { return (.boundariesIntersect, nil) }
        if bodies[b].boundaryVertices.contains(where: { Self.pointInRing(positions[b][$0], indices: ring, positions: vertices) }) {
            return (.bodyInsideObstacle, nil)
        }
        if vertices.contains(where: { Self.pointInMaterial($0, rings: rings, positions: positions[b]) }) { return (.obstacleInsideBodyMaterial, nil) }
        let layout = makeLayout(bodyIndices: [b], external: frames)
        let positions = islandPositions(layout: layout, bodyPositions: [positions[b]], external: frames)
        let energy = externalContact(layout: layout, positions: positions, body: 0, obstacle: k, external: frames).energy
        return energy.isFinite ? (nil, energy) : (.touching, nil)
    }

    /// F3 conservative gate. Only true windows are scanned: static polylines and display half-planes have different
    /// ownership and must not be mistaken for a window that could be deferred by the product policy.
    func invalidAdmittedWindows(positions: [[Vec2]], frames: [ExternalFrame]) -> [(body: Int, external: Int)] {
        var result: [(body: Int, external: Int)] = []
        for b in bodies.indices {
            for k in configuration.obstacles.count..<externalCount where pairAdmitted[b][k]
                && externalPairFilter(body: b, external: k, pairFilter)
                && pairBlock(body: b, external: k, positions: positions, frames: frames).block != nil {
                result.append((b, k))
            }
        }
        return result
    }

    /// World state transition: `window` appears at the committed time without a legal motion history (a new window, a
    /// restored interleaved archive whose windows are inserted after its bodies, a layer re-join); it is not swept in
    /// from anywhere. Every body's pair with it starts deferred (the event records why it is not strictly legal now, if
    /// so) and enters no energy, CCD or acceptance check until the first piece start where it is strictly legal, which
    /// admits it and books the potential switched on. Every other contact of the body is unchanged. Returns the external
    /// index of the window.
    mutating func insertWindow(_ window: KinematicWindow) throws -> Int {
        guard Self.windowIsValid(window) else { throw WorldInputError.invalidWindow(window: configuration.windows.count) }
        configuration.windows.append(window)
        windowIntervals.append(window.interval(at: obstacleTime))
        pendingWindowResamples.append(0.0)
        pendingWindowResampleByBody.append(Array(repeating: 0.0, count: bodies.count))
        for b in bodies.indices { pairAdmitted[b].append(false) }
        let k = externalCount - 1
        if configuration.windowSeparation { pendingInsertedWindows.append(k) }
        let frames = committedExternal
        let positions = bodies.map(\.kernel.state.positions)
        for b in bodies.indices where externalPairFilter(body: b, external: k, pairFilter) {
            let check = pairBlock(body: b, external: k, positions: positions, frames: frames)
            pairEvents.append(WorldPairEvent(time: time, body: b, external: k, admitted: false, block: check.block, energy: check.energy))
            if configuration.windowSeparation { pairFilter.insertedSeparation += windowSeparationEnergy(body: b, external: k, positions: positions, frames: frames) }
        }
        requestSleepWake()
        return k
    }

    /// Replace one window's completed history with a single segment from the committed rectangle to `rectangle`.
    /// The caller supplies the next simulation-time boundary; a discontinuity or radius/layer change uses removal and
    /// insertion instead. Re-basing the interval also re-bases the reverse-integral split and books its potential jump.
    mutating func streamWindow(at index: Int, rectangle: WindowRectangle, until endTime: Double) throws {
        guard configuration.windows.indices.contains(index), endTime.isFinite, endTime > obstacleTime else {
            throw WorldInputError.invalidWindow(window: index)
        }
        let old = configuration.windows[index]
        let current = old.rectangle(at: obstacleTime)
        let replacement = KinematicWindow(radius: old.radius, keyframes: [
            WindowKeyframe(time: obstacleTime, rectangle: current),
            WindowKeyframe(time: endTime, rectangle: rectangle)
        ], layer: old.layer, blocksAllBalloonLayers: old.blocksAllBalloonLayers)
        guard Self.windowIsValid(replacement) else { throw WorldInputError.invalidWindow(window: index) }
        if current != rectangle { requestSleepWake() }
        let external = quadratures.count + index
        let positions = bodies.map(\.kernel.state.positions)
        let oldFrames = committedExternal
        let before = configuration.diagnostics.ledger ? externalEnergy(positions: positions, external: oldFrames, obstacle: external) : 0.0
        configuration.windows[index] = replacement
        windowIntervals[index] = replacement.interval(at: obstacleTime)
        if configuration.diagnostics.ledger {
            let newFrames = committedExternal
            let after = externalEnergy(positions: positions, external: newFrames, obstacle: external)
            pendingWindowResamples[index] += after - before
            for body in bodies.indices {
                pendingWindowResampleByBody[index][body] += externalEnergy(
                    positions: positions, external: newFrames, obstacle: external, bodyIndices: [body])
                    - externalEnergy(positions: positions, external: oldFrames, obstacle: external, bodyIndices: [body])
            }
        }
    }

    /// Remove a disappeared window at a committed boundary. External indices above it shift by one; old indexed
    /// diagnostic histories are discarded. The removed contact and deferred separation potentials are booked once on
    /// the next accepted piece, while all other windows and body inputs retain their committed state.
    mutating func removeWindow(at index: Int) throws {
        guard configuration.windows.indices.contains(index) else { throw WorldInputError.invalidWindow(window: index) }
        discardPendingRetreatFrame()
        // G bands retain their identity but must release their spring before the indexed window is compacted.
        // A missing endpoint uses index -1 only while the band is inactive; it cannot act on the next window.
        setConnectionWindowPresent(false, window: index)
        for bandIndex in connections.bands.indices {
            guard case .window(let oldIndex, let offset) = connections.bands[bandIndex].endpoint else { continue }
            if oldIndex == index {
                connections.bands[bandIndex].endpoint = .window(index: -1, localOffset: offset)
            } else if oldIndex > index {
                connections.bands[bandIndex].endpoint = .window(index: oldIndex - 1, localOffset: offset)
            }
        }
        let external = quadratures.count + index
        let frames = committedExternal
        let positions = bodies.map(\.kernel.state.positions)
        if configuration.diagnostics.ledger {
            pendingWindowReleaseEnergy -= externalEnergy(positions: positions, external: frames, obstacle: external)
            pendingWindowReleaseEnergy += pendingWindowResamples[index]
            for body in bodies.indices {
                pendingWindowReleaseByBody[body] -= externalEnergy(
                    positions: positions, external: frames, obstacle: external, bodyIndices: [body])
                pendingWindowReleaseByBody[body] += pendingWindowResampleByBody[index][body]
            }
            if configuration.windowSeparation && !pendingInsertedWindows.contains(external) {
                pendingWindowSeparationRelease -= bodies.indices.reduce(0.0) { total, body in
                    total + (!pairAdmitted[body][external] && externalPairFilter(body: body, external: external, pairFilter)
                        ? windowSeparationEnergy(body: body, external: external, positions: positions, frames: frames) : 0.0)
                }
                for body in bodies.indices where !pairAdmitted[body][external]
                    && externalPairFilter(body: body, external: external, pairFilter) {
                    pendingWindowSeparationReleaseByBody[body] -= windowSeparationEnergy(
                        body: body, external: external, positions: positions, frames: frames)
                }
            }
        }
        configuration.windows.remove(at: index)
        windowIntervals.remove(at: index)
        pendingWindowResamples.remove(at: index)
        pendingWindowResampleByBody.remove(at: index)
        // Retreat state stores current window-table indices. Preserve surviving blockers through compaction and drop
        // only the removed window; otherwise an old blocker silently becomes the next window at the same index.
        retreat.removeWindow(at: index)
        for body in bodies.indices { pairAdmitted[body].remove(at: external) }
        windowDeferrals = windowDeferrals.compactMap { deferral in
            guard deferral.external != external else { return nil }
            var survivor = deferral
            if survivor.external > external { survivor.external -= 1 }
            return survivor
        }
        pendingInsertedWindows = pendingInsertedWindows.compactMap { $0 == external ? nil : ($0 > external ? $0 - 1 : $0) }
        recomputePendingInsertedWindowSeparation()
        pairEvents = []
        pairFilter.transitions = []
        retreat.lastReadings = []
        requestSleepWake()
    }

    /// Restore current window-table indices for an active retreat after product identity reconciliation.
    mutating func setRetreatBlockers(_ blockers: [Int], body: Int) -> Bool {
        guard retreat.states.indices.contains(body), retreat.states[body].isRetreated,
              blockers.allSatisfy({ configuration.windows.indices.contains($0) }) else { return false }
        retreat.states[body].blockers = blockers
        return true
    }

    /// The product scene supplies the committed display and window free-area test before the controller frame.
    mutating func setRetreatCrowded(_ crowded: Bool) {
        if crowded != retreat.crowded { requestSleepWake() }
        retreat.crowded = crowded
    }

    // MARK: Q65 sleeping components

    /// A conservative policy threshold, never used by an awake solver's convergence/acceptance tests.
    static let sleepVelocityThreshold = 1e-4

    mutating func setBalloonSleep(enabled: Bool, after seconds: Double) {
        precondition(seconds.isFinite && (0.5...60.0).contains(seconds))
        guard enabled != configuration.balloonSleepEnabled || seconds != configuration.balloonSleepAfterSeconds else { return }
        configuration.balloonSleepEnabled = enabled
        configuration.balloonSleepAfterSeconds = seconds
        if enabled { requestSleepWake() } else {
            sleepingBodies = Array(repeating: false, count: bodies.count)
            sleepQuietSeconds = Array(repeating: 0.0, count: bodies.count)
            balloonSleepDiagnostics = []
            pendingSleepWake = false
        }
    }

    mutating func requestSleepWake() {
        if configuration.balloonSleepEnabled { pendingSleepWake = true }
    }

    private mutating func wakeSleeping(_ selected: [Int]) {
        for body in selected {
            sleepingBodies[body] = false
            sleepQuietSeconds[body] = 0.0
        }
    }

    /// Wake before seed formation, including the full connection/contact component of an affected body.
    private mutating func prepareSleep(blocked: [Bool], gravity: Vec2, x0: [[Vec2]], y: [[Vec2]]) {
        guard configuration.balloonSleepEnabled else { return }
        if pendingSleepWake || sleepGravity != gravity { wakeSleeping(Array(bodies.indices)) }
        pendingSleepWake = false
        sleepGravity = gravity
        let boxes = bodies.indices.map { b -> (lower: Vec2, upper: Vec2) in
            let points = sleepingBodies[b] ? x0[b] : x0[b] + y[b]
            return Self.bounds(Array(points.indices), positions: points)
        }
        for group in interactionGroups(boxes: boxes, margin: SelfContactBarrier.activationDistance) {
            if group.contains(where: { blocked[$0] })
                || (group.contains(where: { sleepingBodies[$0] }) && group.contains(where: { !sleepingBodies[$0] })) {
                wakeSleeping(group)
            }
        }
    }

    /// Called only on the accepted trial. A component enters together and records its removed kinetic energy once.
    private mutating func commitSleep(h: Double, x0: [[Vec2]], blocked: [Bool], converged: Bool,
                                     reasonMasks: [UInt64], pendingWakeApplied: Bool) -> (entered: [Int], loss: Double) {
        guard configuration.balloonSleepEnabled else { return ([], 0.0) }
        let boxes = bodies.map { Self.bounds(Array($0.kernel.state.positions.indices), positions: $0.kernel.state.positions) }
        var entered: [Int] = []
        var loss = 0.0
        let groups = interactionGroups(boxes: boxes, margin: SelfContactBarrier.activationDistance)
        let maximumSpeeds = bodies.map { $0.kernel.state.velocities.map(\.length).max() ?? 0.0 }
        let maximumDisplacements = bodies.indices.map { b in
            bodies[b].kernel.state.positions.indices.map { p in
                (bodies[b].kernel.state.positions[p] - x0[b][p]).length / h
            }.max() ?? 0.0
        }
        for group in groups {
            if group.allSatisfy({ sleepingBodies[$0] }) { continue }
            let quiet = converged && group.allSatisfy { b in
                !blocked[b] && bodies[b].kernel.state.positions.indices.allSatisfy { p in
                    bodies[b].kernel.state.velocities[p].length <= Self.sleepVelocityThreshold
                        && (bodies[b].kernel.state.positions[p] - x0[b][p]).length / h <= Self.sleepVelocityThreshold
                }
            }
            guard quiet else { wakeSleeping(group); continue }
            let duration = group.map { sleepQuietSeconds[$0] }.min()! + h
            for b in group { sleepQuietSeconds[b] = duration }
            guard duration >= configuration.balloonSleepAfterSeconds else { continue }
            for b in group {
                var state = bodies[b].kernel.state
                for p in state.velocities.indices where state.inverseMasses[p] > 0.0 {
                    loss += 0.5 / state.inverseMasses[p] * Vec2.dot(state.velocities[p], state.velocities[p])
                }
                state.velocities = Array(repeating: .zero, count: state.velocities.count)
                state.previousPositions = state.positions
                bodies[b].kernel.state = state
                sleepingBodies[b] = true
                entered.append(b)
            }
        }
        balloonSleepDiagnostics = groups.flatMap { group in
            let componentMask = group.reduce(UInt64(0)) { $0 | reasonMasks[$1] }
            return group.map { b in
                WorldBalloonSleepDiagnostic(body: b, blockedReasonMask: reasonMasks[b],
                    componentBlockedReasonMask: componentMask, componentBodies: group,
                    quietSeconds: sleepQuietSeconds[b], maximumParticleSpeed: maximumSpeeds[b],
                    maximumDisplacementSpeed: maximumDisplacements[b], converged: converged,
                    pendingWakeApplied: pendingWakeApplied, sleeping: sleepingBodies[b])
            }
        }.sorted { $0.body < $1.body }
        return (entered.sorted(), loss)
    }

    /// Tied nozzles still report potential jet geometry. Only actual gas transfer/venting blocks sleep;
    /// the jet force itself requires vented > 0, independently of those passive readings.
    static func sleepGasInputActive(_ input: WorldGasPieceInput?) -> Bool {
        guard var input else { return false }
        input.nozzleFlow = nil
        return input != WorldGasPieceInput()
    }

    private mutating func restartAwakeSleepSegment(_ wake: [Int], h: Double, gravity: Vec2,
                                                   splitDepth: Int, allowPartialCommit: Bool) -> SegmentOutcome {
        var restarted = self
        restarted.wakeSleeping(wake)
        let outcome = restarted.advanceSegment(h: h, gravity: gravity, splitDepth: splitDepth,
                                               allowPartialCommit: allowPartialCommit)
        if case .committed(var diagnostic) = outcome {
            diagnostic.sleepWokenBodies = Array(Set(diagnostic.sleepWokenBodies + wake)).sorted()
            self = restarted
            return .committed(diagnostic)
        }
        return outcome
    }

    // MARK: Segment advance

    /// Acceptance of a solved segment: the end state is feasible against W1 and x is reached from x0 by a certified path,
    /// i.e. one that is contact-free by the space-time CCD with every material triangle feasible along it. The straight
    /// chord (x0, W0) -> (x, W1) is tried first. When it is not certified and a `polyline` is given (the seed z and the
    /// accepted Newton iterates), the path (x0, W0) -> (z, W1) -> iterates -> x at W1 is checked leg by leg with the same
    /// CCD and triangle test; a tangential slide past a convex corner at contact distance is reached that way while its
    /// chord cuts the corner. `violation` is the end-state violation, or the chord violation when neither path is
    /// certified; `polylineLegs` counts the legs when the polyline certified the piece, and `chord` is then the chord
    /// violation that the polyline overrode.
    func acceptance(x0: [[Vec2]], x: [[Vec2]], from w0: [ExternalFrame], to w1: [ExternalFrame],
                    via polyline: [[[Vec2]]], bodyIndices: [Int]? = nil) -> (violation: (reason: WorldStopReason, event: WorldSeedConstraint?)?, polylineLegs: Int, chord: (reason: WorldStopReason, event: WorldSeedConstraint?)?) {
        if let violation = endStateViolation(x, external: w1, bodyIndices: bodyIndices) { return ((violation, nil), 0, nil) }
        guard let chord = pathViolation(x0: x0, x: x, from: w0, to: w1, bodyIndices: bodyIndices) else { return (nil, 0, nil) }
        if polyline.isEmpty { return (chord, 0, chord) }
        var start = x0
        var frames = w0
        for point in polyline + [x] {
            if pathViolation(x0: start, x: point, from: frames, to: w1, bodyIndices: bodyIndices) != nil { return (chord, 0, chord) }
            start = point
            frames = w1
        }
        return (nil, polyline.count + 1, chord)
    }

    /// Acceptance by the straight chord alone.
    func acceptanceViolation(x0: [[Vec2]], x: [[Vec2]], from w0: [ExternalFrame], to w1: [ExternalFrame]) -> (reason: WorldStopReason, event: WorldSeedConstraint?)? {
        acceptance(x0: x0, x: x, from: w0, to: w1, via: []).violation
    }

    /// First violation of the straight space-time path (x0, W0) -> (x, W1): a CCD event, or a material triangle that is
    /// infeasible along x0 -> x.
    func pathViolation(x0: [[Vec2]], x: [[Vec2]], from w0: [ExternalFrame], to w1: [ExternalFrame],
                       bodyIndices: [Int]? = nil) -> (reason: WorldStopReason, event: WorldSeedConstraint?)? {
        let selected = bodyIndices ?? Array(bodies.indices)
        let layout = makeLayout(bodyIndices: selected, external: w0)
        let path = relativePath(layout: layout, start: selected.map { x0[$0] }, end: selected.map { x[$0] }, from: w0, to: w1)
        if let event = earliestSpaceTimeEvent(layout: layout, positions: path.positions, displacements: path.displacements, external: w0) {
            let constraint = event.point >= 0 ? seedConstraint(layout: layout, event: event, positions: path.positions, displacements: path.displacements) : nil
            return (.acceptPathContact, constraint)
        }
        for b in selected where bodies[b].kernel.feasiblePredictionScale(positions: x0[b], displacements: zip(x[b], x0[b]).map { $0 - $1 }) < 1.0 {
            return (.acceptTriangleInfeasible, nil)
        }
        return nil
    }

    /// Keyframe times of the prescribed external motion strictly inside (t0, t1). A segment is cut at them, so W(t) is
    /// linear on every piece and the chord W0 -> W1 used by the CCD, the seed and the work ledger is the prescribed path.
    /// A keyframe closer than `keyframeSnap` to a piece end (accumulated time rounding) is not a cut; the chord then
    /// deviates from W(t) by at most the velocity jump times that distance.
    func interiorKeyframeTimes(from t0: Double, to t1: Double) -> [Double] {
        let snap = World.keyframeSnap * (t1 - t0)
        let polylineTimes: [Double] = configuration.obstacles.flatMap { $0.keyframes.map(\.time) }
        let windowTimes: [Double] = configuration.windows.flatMap { $0.keyframes.map(\.time) }
        let times = (polylineTimes + windowTimes).filter { $0 > t0 + snap && $0 < t1 - snap }
        return Array(Set(times)).sorted()
    }

    static let keyframeSnap = 1e-9

    enum SegmentOutcome {
        case committed(WorldSegmentDiagnostic)
        case failed(WorldFrozenSegment)
    }

    /// One physical segment [time, time+h]: save the start state, predict y, find the feasible seed z (or x0 in the
    /// `.committedStart` baseline), solve Newton from z toward y with the external geometry at W1, check the end state,
    /// the space-time path and the triangles (the chord, or else the polyline through z and the Newton iterates), then
    /// commit positions, velocities, previous positions, references,
    /// World time and external-geometry time, offsets and window split together. Any failure leaves `self` untouched.
    /// A window whose keyframe interval changes at the piece start is re-split there (same polygon, new collinear nodes);
    /// the jump of its potential at x0 is booked as `resampleEnergy`.
    mutating func advanceSegment(h: Double, gravity: Vec2, splitDepth: Int,
                                 allowPartialCommit: Bool = true) -> SegmentOutcome {
        let cpuStarted = clock()
        var trial = self
        let t1 = time + h
        let gasAtStart = gas.cells
        trial.applySoftness(at: t1)
        // Gas bodies (phase 3 D1): prescribed input over the piece and the variable-mass update from the committed moles.
        let gasPiece = trial.prepareGasPiece(from: inputTime, to: t1, committedCells: gasAtStart)
        let gasMass = trial.applyGasMassUpdate()
        #if BALLOON_PRODUCT_LOCAL_FILL
        var localAllocationDissipation = 0.0
        var localAllocationRelease = 0.0
        var localTransportDissipation = 0.0
        func localFillFailure(_ detail: String) -> SegmentOutcome {
            let start = bodies.map(\.kernel.state.positions)
            var record = frozen(inertialTarget: start, initialIterate: start, h: h)
            record.reason = .localFillFailed
            record.localFillDetail = detail
            record.splitDepth = splitDepth
            return .failed(record)
        }
        #endif
        // Implicit Euler takes every input at the piece end t1 (design 0.3); the inflation reference follows the end fill.
        for b in trial.bodies.indices {
            let endFill = trial.gasPieceFill(body: b, input: gasPiece[b])
                ?? inputs.fill(body: b, start: bodies[b].kernel.fill, from: inputTime, to: t1)
            trial.bodies[b].kernel.setFill(endFill)
            #if BALLOON_PRODUCT_LOCAL_FILL
            if var regional = trial.localFills[b] {
                guard let cell = trial.gas.cell(b) else { return localFillFailure("missing gas cell body=\(b)") }
                let stages: [WorldLocalFillStage]
                do {
                    stages = try regional.stages(input: gasPiece[b], cell: cell,
                                                 settings: trial.gas.settings,
                                                 positions: trial.bodies[b].kernel.state.positions)
                } catch { return localFillFailure("stages body=\(b) error=\(error)") }
                var next = regional.state
                for stage in stages {
                    let stageTarget = trial.pieceMap(b).state(moles: stage.targetMoles).targetArea
                    let segment = P3LFSegment(targetArea: stageTarget, h: h, mode: stage.mode)
                    let allocationStarted = clock()
                    let allocationResult = regional.map.allocate(
                        next, segment, diagnostics: configuration.diagnostics.ledger)
                    guard case let .success((baseline, baselineAllocation)) = allocationResult else {
                        if case let .failure(error) = allocationResult {
                            return localFillFailure("allocation body=\(b) targetMoles=\(stage.targetMoles) error=\(error)")
                        }
                        return localFillFailure("allocation body=\(b) targetMoles=\(stage.targetMoles) unknown result")
                    }
                    var candidate = baseline
                    var allocation = baselineAllocation
                    if trial.configuration.q82BoundedMaterialFeedback,
                       regional.map.variant.q82ConservativeTransport,
                       case let .inflate(source) = stage.mode {
                        let baselineCPU = Kernel.cpuSeconds(since: allocationStarted)
                        let gradientStarted = clock()
                        let laws = regional.map.laws
                        let f = baseline.fill
                        let area = f.indices.map { laws[$0].area.area(at: f[$0]) }
                        let slack = f.indices.map { k in
                            min(area[k] - laws[k].area.area(at: 0), laws[k].area.area(at: 1) - area[k])
                        }
                        guard let anchor = f.indices.max(by: { slack[$0] < slack[$1] }), slack[anchor] > 0 else {
                            return localFillFailure("bounded material feedback has no area anchor body=\(b)")
                        }
                        let x0 = trial.bodies[b].kernel.state.positions
                        var pressure = [Double](repeating: 0, count: f.count)
                        do {
                            for k in f.indices where k != anchor {
                                let epsilon = min(1e-8, 0.1 * min(slack[k], slack[anchor]))
                                guard epsilon > 0 else { throw WorldLocalFillError.invalidLedgerReference }
                                func energy(_ amount: Double) throws -> Double {
                                    var changed = f
                                    changed[k] = laws[k].area.fill(forArea: area[k] + amount)
                                    changed[anchor] = laws[anchor].area.fill(forArea: area[anchor] - amount)
                                    return try trial.localFillReferenceDependentPotential(body: b,
                                        moles: stage.targetMoles, regions: changed, positions: x0)
                                }
                                pressure[k] = try (energy(epsilon) - energy(-epsilon)) / (2 * epsilon)
                            }
                        } catch { return localFillFailure("bounded material pressure body=\(b) error=\(error)") }
                        let gradientCPU = Kernel.cpuSeconds(since: gradientStarted)
                        let graphStarted = clock()
                        let radius = 0.025
                        let bounds = f.map { max(0, $0 - radius)...min(1, $0 + radius) }
                        let solver = P3LFTransportAllocation(map: regional.map,
                            referenceSlitScale: regional.map.variant.q82ReferenceSlitScale)
                        var warm = solver.solveOneInflationStep(from: next.fill, targetArea: stageTarget,
                            source: source, h: h, shellFrontStep: regional.map.parameters.bodyFrontStep)
                        guard warm != nil else { return localFillFailure("bounded material warm start body=\(b)") }
                        for factor in [0.005, 0.01, 0.015, 0.02, 0.025] {
                            guard let previous = warm,
                                  let solved = solver.solveOneInflationStep(from: next.fill, targetArea: stageTarget,
                                      source: source, h: h, shellFrontStep: regional.map.parameters.bodyFrontStep,
                                      diagnosticMaterialAreaPressure: pressure.map { factor * $0 },
                                      diagnosticFillBounds: bounds, diagnosticWarmStart: previous) else {
                                return localFillFailure("bounded material graph solve body=\(b) factor=\(factor)")
                            }
                            warm = solved
                        }
                        guard let bounded = warm else { return localFillFailure("bounded material missing result body=\(b)") }
                        if ProcessInfo.processInfo.environment["P3LF_Q82_TIMING"] == "1" {
                            print("Q82_FEEDBACK_TIMING baselineCPU=\(baselineCPU) gradientCPU=\(gradientCPU) graphCPU=\(Kernel.cpuSeconds(since: graphStarted))")
                        }
                        candidate.fill = bounded.fill
                        allocation.transportDissipation = bounded.transport.dissipation
                    }
                    if configuration.diagnostics.ledger {
                        localAllocationDissipation += allocation.dissipation
                        localAllocationRelease += allocation.release
                        localTransportDissipation += allocation.transportDissipation
                    }
                    next = candidate
                }
                let target = trial.pieceMap(b).state(moles: cell.moles + (gasPiece[b]?.total ?? 0.0)).targetArea
                let triangles = regional.map.materialTriangleFill(next.fill, target: target)
                guard triangles.bracketOK, triangles.residualRelative <= 1e-6,
                      triangles.fills.count == trial.bodies[b].kernel.reference.triangleConstraints.count else {
                    return localFillFailure("triangle map body=\(b) targetMoles=\(cell.moles + (gasPiece[b]?.total ?? 0.0)) bracketOK=\(triangles.bracketOK) residual=\(triangles.residualRelative) fillCount=\(triangles.fills.count) referenceCount=\(trial.bodies[b].kernel.reference.triangleConstraints.count)")
                }
                do {
                    try trial.bodies[b].kernel.setLocalInflationTriangleFills(
                        triangles.fills,
                        mode: configuration.inflationReferenceMode)
                } catch { return localFillFailure("triangle reference body=\(b) error=\(error)") }
                regional.state = next
                trial.localFills[b] = regional
            }
            #endif
            if let grab = trial.bodies[b].kernel.grab, let target = inputs.grabTarget(body: b, at: t1) {
                trial.bodies[b].kernel.setGrab(GrabConstraint(vertex: grab.vertex, target: target, compliance: grab.compliance))
            }
            let n1 = trial.gas.cell(b).map { $0.moles + (gasPiece[b]?.total ?? 0.0) }
            trial.configureSoftnessKernel(body: b, moles: n1)
        }
        let x0 = trial.bodies.map(\.kernel.state.positions)
        trial.joinReadyBindNodes(x0: x0)
        trial.prepareHandPiece(from: inputTime, to: t1, x0: x0, h: h)
        let w0 = obstacleOffsets
        let w1 = configuration.obstacles.map { $0.offset(at: t1) }
        let intervals = configuration.windows.map { $0.interval(at: time + 0.5 * h) }
        let frames0 = externalFrames(offsets: w0, time: time, intervals: intervals)
        let frames1 = externalFrames(offsets: w1, time: t1, intervals: intervals)
        if trial.configuration.productIslandCommit {
            let invalid = trial.invalidAdmittedWindows(positions: x0, frames: frames0)
            if !invalid.isEmpty {
                // Refuse a pre-existing illegal admission before any pair transition can book -E_pair(x0) = -infinity.
                var record = frozen(inertialTarget: x0, initialIterate: x0, h: h)
                record.reason = .infeasibleStart
                record.splitDepth = splitDepth
                record.obstacleOffsetsStart = w0
                record.obstacleOffsetsEnd = w1
                record.windowRectanglesStart = configuration.windows.map { $0.rectangle(at: time) }
                record.windowRectanglesEnd = configuration.windows.map { $0.rectangle(at: t1) }
                record.invalidAdmittedWindows = invalid
                return .failed(record)
            }
        }
        trial.prepareConnectionPiece(x0: x0, external: frames0, h: h)
        // A deferred pair is admitted at the piece start where it is strictly legal; from then on it takes part in the seed,
        // the Newton energy, the CCD and the acceptance of this piece. The potential it switches on at x0 is booked as an
        // input; the re-split jump below covers only pairs admitted before this piece.
        // Phase 3 C-a: the filter commands take effect here, every pair changes state (excluded, deferred, admitted) in the
        // fixed order of `advancePairStates`, and the switched and removed energies at x0 are booked with this piece.
        let transitions = trial.advancePairStates(x0: x0, frames: frames0)
        let admissions = transitions.externalAdmissions
        let diagnostics = configuration.diagnostics
        var resampleEnergy = diagnostics.ledger ? pendingWindowResamples.reduce(0.0, +) : .nan
        if diagnostics.ledger && intervals != windowIntervals {
            let old = committedExternal
            for k in configuration.windows.indices where old[quadratures.count + k].corners != frames0[quadratures.count + k].corners {
                resampleEnergy += externalEnergy(positions: x0, external: frames0, obstacle: quadratures.count + k)
                    - externalEnergy(positions: x0, external: old, obstacle: quadratures.count + k)
            }
        }
        // P3-E1: with the environment channels on, the inertial target (and everything below) uses g(t1) (target class,
        // taken at the piece end); per-particle bodies take m_w,i / m_i (`inertialTarget`).
        let gravity = environment?.gravity.value(at: t1) ?? gravity
        let jetTerms: [WorldGasJetTerm] = trial.bodies.indices.compactMap { b in
            guard let cell = trial.gas.cell(b) else { return nil }
            return WorldGasJetTerm(body: b, input: gasPiece[b], cell: cell, state: trial.bodies[b].kernel.state, h: h)
        }
        // Frozen 1.x cone field, same-layer targets only. Scale each source's field so its force on all targets at the
        // committed start stays within the source's momentum flux; the local relative-air drag remains a convex potential.
        var airByBody: [Int: [Vec2]] = [:]
        for jet in jetTerms {
            var candidate: [(body: Int, field: [Vec2])] = []
            for b in trial.bodies.indices where b != jet.body && trial.pairFilter.layers[b] == trial.pairFilter.layers[jet.body] {
                let field = x0[b].map { jet.airVelocity(at: $0) * h }
                if field.contains(where: { $0.lengthSquared > 0.0 }) { candidate.append((b, field)) }
            }
            if candidate.isEmpty { continue }
            func forceMagnitude(_ scale: Double) -> Double {
                candidate.reduce(0.0) { sum, entry in
                    var kernel = trial.bodies[entry.body].kernel
                    let field = entry.field.map { $0 * scale }
                    kernel.localAirDisplacement = field
                    let wind = kernel.formDragEvaluation(positions: x0[entry.body], substepStart: x0[entry.body], h: h).windGradient
                    return sum + field.indices.reduce(0.0) { partial, i in
                        let isotropic = QuadraticAirDrag.evaluate(displacement: -field[i], coefficient: kernel.airDragCoefficients[i], h: h).gradient
                        return partial + (isotropic + wind[i]).length
                    }
                }
            }
            var scale = 1.0
            if forceMagnitude(1.0) > jet.force.length {
                var low = 0.0, high = 1.0
                for _ in 0..<24 {
                    let mid = (low + high) * 0.5
                    if forceMagnitude(mid) <= jet.force.length { low = mid } else { high = mid }
                }
                scale = low
            }
            for (b, field) in candidate {
                if var combined = airByBody[b] {
                    for i in field.indices { combined[i] += field[i] * scale }
                    airByBody[b] = combined
                } else { airByBody[b] = field.map { $0 * scale } }
            }
        }
        for (b, field) in airByBody { trial.bodies[b].kernel.localAirDisplacement = field }
        var y = trial.bodies.indices.map { trial.inertialTarget(body: $0, h: h, gravity: gravity) }
        for jet in jetTerms {
            let shift = jet.force * (h * h / jet.mass)
            for entry in jet.shares { y[jet.body][entry.particle] += shift }
        }
        // Phase 3 H: the separation drive of every body pair still deferred after the transitions, frozen at x0 and y.
        if let drive = configuration.separationDrive { trial.pieceDrives = trial.separationDriveTerms(drive, x0: x0, y: y, h: h, gravity: gravity) }
        // P3-H follow-up: the rigid-mode holds of retreats whose switch takes effect at this piece, and the frozen terms.
        if let hold = configuration.retreat?.hold { trial.pieceHolds = trial.retreatHoldTerms(hold, x0: x0, h: h) }
        var sleepBlocked = Array(repeating: false, count: bodies.count)
        var sleepBlockedReasonMasks = configuration.balloonSleepEnabled
            ? Array(repeating: UInt64(0), count: bodies.count) : []
        let sleepPendingWakeApplied = configuration.balloonSleepEnabled
            && (trial.pendingSleepWake || trial.sleepGravity != gravity)
        if configuration.balloonSleepEnabled {
            let geometryChanged = frames0.count != frames1.count || zip(frames0, frames1).contains {
                $0.nodes != $1.nodes || $0.window?.rectangle != $1.window?.rectangle
            }
            let environmentChanged = environment.map { $0.value(at: inputTime) != $0.value(at: t1) } ?? false
            let globalInput = geometryChanged || environmentChanged || !transitions.transitions.isEmpty
                || !trial.pieceDrives.isEmpty || !trial.pieceHolds.isEmpty || !airByBody.isEmpty
                || trial.connections.bindNodes.contains(where: { !$0.joined })
            for b in bodies.indices {
                sleepBlocked[b] = globalInput || trial.bodies[b].kernel.grab != nil
                    || trial.hands.anchors.contains(where: { $0[b] != nil })
                    || trial.bodies[b].kernel.fill != bodies[b].kernel.fill
                    || trial.softness[b].value != softness[b].value
                    || trial.softness[b].responseRatio != softness[b].responseRatio
                    || trial.softness[b].frozenMix != softness[b].frozenMix
                    || Self.sleepGasInputActive(gasPiece[b])
                    || (trial.gas.cell(b).map { $0.autoInflating || $0.hold != nil || !$0.tied } ?? false)
                    || (trial.gas.channels.indices.contains(b) && trial.gas.channels[b].remaining(after: inputTime) != 0.0)
                    || trial.nozzlePinches[b].contains(where: { t1 < $0.startedAt + $0.duration })
                    || trial.nozzlePreforms[b].contains(where: { t1 < $0.startedAt + $0.duration })
                #if BALLOON_PRODUCT_LOCAL_FILL
                // Regional transport remains an active material history, even without a new gas command.
                if trial.localFills[b] != nil { sleepBlocked[b] = true }
                #endif
                let reasons = [geometryChanged, environmentChanged, !transitions.transitions.isEmpty,
                    !trial.pieceDrives.isEmpty, !trial.pieceHolds.isEmpty, !airByBody.isEmpty,
                    trial.connections.bindNodes.contains(where: { !$0.joined }),
                    trial.bodies[b].kernel.grab != nil,
                    trial.hands.anchors.contains(where: { $0[b] != nil }),
                    trial.bodies[b].kernel.fill != bodies[b].kernel.fill,
                    trial.softness[b].value != softness[b].value,
                    trial.softness[b].responseRatio != softness[b].responseRatio,
                    trial.softness[b].frozenMix != softness[b].frozenMix,
                    Self.sleepGasInputActive(gasPiece[b]),
                    trial.gas.cell(b).map { $0.autoInflating || $0.hold != nil || !$0.tied } ?? false,
                    trial.gas.channels.indices.contains(b) && trial.gas.channels[b].remaining(after: inputTime) != 0.0,
                    trial.nozzlePinches[b].contains(where: { t1 < $0.startedAt + $0.duration }),
                    trial.nozzlePreforms[b].contains(where: { t1 < $0.startedAt + $0.duration })]
                for bit in reasons.indices where reasons[bit] { sleepBlockedReasonMasks[b] |= UInt64(1) << bit }
                #if BALLOON_PRODUCT_LOCAL_FILL
                if trial.localFills[b] != nil { sleepBlockedReasonMasks[b] |= UInt64(1) << 18 }
                #endif
            }
            trial.prepareSleep(blocked: sleepBlocked, gravity: gravity, x0: x0, y: y)
            for b in bodies.indices where trial.sleepingBodies[b] { y[b] = x0[b] }
        }
        var seedRounds = 0
        var q82TriangleSeedRetriedFromCommittedStart = false
        var seedConstraints: [WorldSeedConstraint] = []
        var seedTriangleScale = 1.0
        var seedLimitingBody = -1
        var seedLimitingTriangle = -1
        var seedRetryBlock = ""
        var seedCertificate: WorldSeedInfeasibilityCertificate?
        func failure(_ reason: WorldStopReason, iterate: [[Vec2]], event: WorldSeedConstraint?) -> SegmentOutcome {
            var record = frozen(inertialTarget: y, initialIterate: iterate, h: h)
            record.reason = reason
            record.splitDepth = splitDepth
            record.obstacleOffsetsStart = w0
            record.obstacleOffsetsEnd = w1
            record.windowRectanglesStart = configuration.windows.map { $0.rectangle(at: time) }
            record.windowRectanglesEnd = configuration.windows.map { $0.rectangle(at: t1) }
            record.seedRounds = seedRounds
            record.seedConstraints = seedConstraints
            record.seedTriangleScale = seedTriangleScale
            record.seedLimitingBody = seedLimitingBody
            record.seedLimitingTriangle = seedLimitingTriangle
            record.seedRetryBlock = seedRetryBlock
            record.failingEvent = event
            record.seedCertificate = seedCertificate
            record.inputFills = trial.bodies.map(\.kernel.fill)
            record.inputGrabs = trial.bodies.map(\.kernel.grab)
            record.inputHands = trial.hands.anchors
            record.inputPairFilter = trial.pairFilter
            record.inputMoles = gasPiece.indices.map { b in gasPiece[b].flatMap { input in trial.gas.cell(b).map { $0.moles + input.total } } }
            record.inputOrientations = trial.hands.orientation
            return .failed(record)
        }
        let z: [[Vec2]]
        var failedSeedBodies: Set<Int> = []
        var failedSeed: World.SeedOutcome?
        var groupedSeed: World.IslandSeedOutcome?
        switch configuration.newtonStart {
        case .committedStart:
            if trial.endStateViolation(x0, external: frames1) != nil { return failure(.infeasibleStart, iterate: x0, event: nil) }
            z = x0
        case .feasibleSeed:
            let grouped = (trial.configuration.productIslandSeed
                || (trial.configuration.balloonSleepEnabled && trial.sleepingBodies.contains(true)))
                ? trial.feasibleIslandSeeds(x0: x0, y: y, from: frames0, to: frames1, bindingTargetTime: t1) : nil
            if configuration.balloonSleepEnabled, let grouped {
                let wake = grouped.groups.filter {
                    $0.contains(where: { trial.sleepingBodies[$0] }) && $0.contains(where: { !trial.sleepingBodies[$0] })
                }.flatMap { $0 }.filter { trial.sleepingBodies[$0] }
                if !wake.isEmpty {
                    return restartAwakeSleepSegment(wake, h: h, gravity: gravity, splitDepth: splitDepth,
                                                   allowPartialCommit: allowPartialCommit)
                }
            }
            groupedSeed = grouped
            let seed = grouped?.seed ?? trial.feasibleSeed(x0: x0, y: y, from: frames0, to: frames1,
                                                           bindingTargetTime: t1)
            seedRounds = seed.rounds
            seedConstraints = seed.constraints
            seedCertificate = seed.certificate
            seedTriangleScale = seed.triangleScale
            seedLimitingBody = seed.limitingBody
            seedLimitingTriangle = seed.limitingTriangle
            #if BALLOON_PRODUCT_LOCAL_FILL
            let q82CommittedSeedRetry = trial.configuration.q82TriangleSeedRetryFromCommittedStart
                && trial.localFills.contains(where: { $0 != nil })
                && grouped == nil
                && seed.reason == .seedTriangleInfeasible
                && seed.constraints.isEmpty
                && trial.endStateViolation(x0, external: frames1) == nil
            if seed.reason == .seedTriangleInfeasible && !q82CommittedSeedRetry {
                if !trial.configuration.q82TriangleSeedRetryFromCommittedStart {
                    seedRetryBlock = "disabled"
                } else if !trial.localFills.contains(where: { $0 != nil }) {
                    seedRetryBlock = "noLocalFill"
                } else if grouped != nil {
                    seedRetryBlock = "groupedSeed"
                } else if !seed.constraints.isEmpty {
                    seedRetryBlock = "constraints"
                } else {
                    seedRetryBlock = "committedStartIllegal"
                }
            }
            let selectedSeed = seed.z ?? (q82CommittedSeedRetry ? x0 : nil)
            if seed.z == nil && q82CommittedSeedRetry {
                q82TriangleSeedRetriedFromCommittedStart = true
            }
            #else
            if seed.reason == .seedTriangleInfeasible { seedRetryBlock = "disabled" }
            let selectedSeed = seed.z
            #endif
            if let found = selectedSeed {
                z = found
            } else if trial.configuration.productIslandCommit, let grouped {
                // An opt-in F2 piece can still solve the groups whose seed succeeded. Failed groups start and
                // remain at x0. Q79's priority is unaffected on the normal product path, where this switch is off.
                failedSeed = seed
                failedSeedBodies = Set(zip(grouped.groups, grouped.groupOutcomes)
                    .filter { $0.1.z == nil }.flatMap { $0.0 })
                z = grouped.candidate
            } else {
                return failure(seed.reason, iterate: x0, event: seed.failingEvent)
            }
        }
        // Friction frames frozen at x0 (design A.2) enter only the Newton objective; the seed above and the acceptance below
        // are geometric and do not see them.
        let friction = trial.frictionFrames(x0: x0, external: frames0)
        var solution = trial.solveSegment(initialIterate: z, inertialTarget: y, h: h, external: frames1,
                                          externalStart: frames0, friction: friction,
                                          forcedFailureBodies: failedSeedBodies)
        if configuration.balloonSleepEnabled {
            let wake = solution.islands.filter {
                $0.contains(where: { trial.sleepingBodies[$0] }) && $0.contains(where: { !trial.sleepingBodies[$0] })
            }.flatMap { $0 }.filter { trial.sleepingBodies[$0] }
            if !wake.isEmpty {
                // Newton-path merges discovered a previously isolated sleeper. Discard all speculative work and
                // restart from the committed state, with original masses and the true inertial/gravity prediction.
                return restartAwakeSleepSegment(wake, h: h, gravity: gravity, splitDepth: splitDepth,
                                               allowPartialCommit: allowPartialCommit)
            }
        }
        let outerSpent = solution.islandSolves.reduce(0) { $0 + $1.outerIterations }
        let partialCandidate = trial.configuration.productIslandCommit && allowPartialCommit
            && !solution.failedIslands.isEmpty
            && solution.frozenBoxOverlaps.isEmpty
        guard solution.stopReason.isSuccess || partialCandidate else {
            let reason = failedSeed?.reason ?? solution.stopReason
            guard case .failed(var record) = failure(reason, iterate: z, event: failedSeed?.failingEvent) else { preconditionFailure() }
            record.islandSolves = solution.islandSolves
            record.outerIterations = outerSpent
            record.exhaustedIsland = solution.exhaustedIsland
            record.partialPositions = solution.positions
            record.failedIslands = solution.failedIslands
            record.successfulIslands = solution.successfulIslands
            record.frozenBoxOverlaps = solution.frozenBoxOverlaps
            record.staticContactRechecks = solution.staticContactRechecks
            return .failed(record)
        }
        let x = x0.indices.map { b in
            x0[b].indices.map { trial.bodies[b].kernel.state.inverseMasses[$0] > 0.0 ? solution.positions[b][$0] : x0[b][$0] }
        }
        let islandDriveWork = partialCandidate ? Self.separationDriveWorkByIslands(
            trial.pieceDrives, groups: solution.islands, x0: x0, x1: x) : nil
        if partialCandidate && islandDriveWork == nil {
            return failure(.stalled, iterate: z, event: nil)
        }
        let islandPairSwitches = partialCandidate ? Self.pairSwitchesByIslands(
            pendingWallTransitions + transitions.transitions, groups: solution.islands) : nil
        if partialCandidate && islandPairSwitches == nil {
            return failure(.stalled, iterate: z, event: nil)
        }
        let polyline = partialCandidate ? [] : [z] + solution.path
        if trial.configuration.productIslandSeed {
            // Check each solved island against its own bodies and the external scene. This does not yet authorize a
            // partial commit: the global acceptance below remains the final gate until frozen-island box rechecks exist.
            for group in solution.islands {
                let islandAccepted = trial.acceptance(x0: x0, x: x, from: frames0, to: frames1,
                                                      via: polyline, bodyIndices: group)
                if let violation = islandAccepted.violation {
                    guard case .failed(var record) = failure(violation.reason, iterate: z, event: violation.event) else { preconditionFailure() }
                    record.solvedPositions = x
                    record.solverPolyline = polyline
                    record.islandSolves = solution.islandSolves
                    record.outerIterations = outerSpent
                    record.partialPositions = solution.positions
                    record.failedIslands = solution.failedIslands
                    record.successfulIslands = solution.successfulIslands
                    record.staticContactRechecks = solution.staticContactRechecks
                    return .failed(record)
                }
            }
        }
        let accepted = trial.acceptance(x0: x0, x: x, from: frames0, to: frames1, via: polyline)
        if let violation = accepted.violation {
            guard case .failed(var record) = failure(violation.reason, iterate: z, event: violation.event) else { preconditionFailure() }
            record.solvedPositions = x
            record.solverPolyline = polyline
            record.islandSolves = solution.islandSolves
            record.outerIterations = outerSpent
            record.partialPositions = solution.positions
            record.failedIslands = solution.failedIslands
            record.successfulIslands = solution.successfulIslands
            record.staticContactRechecks = solution.staticContactRechecks
            return .failed(record)
        }
        if partialCandidate { solution.stopReason = .completed }
        let unrecorded = trial.unrecordedGrabChange(grabs0: inputStartGrabs)
        precondition(unrecorded == nil, "a grab changes vertex or compliance only through a recorded event (body \(unrecorded ?? -1))")
        // Phase 3 H: the separation drive terms of the piece and their work E_d(x0) - E_d(x1) (exact for the linear E_d).
        let driveTerms = trial.pieceDrives
        let driveWork = diagnostics.ledger ? driveTerms.reduce(0.0) { $0 + $1.energy(x0[$1.a], x0[$1.b]) - $1.energy(x[$1.a], x[$1.b]) } : .nan
        // P3-H follow-up: the hold terms leave the trial before the ledger's assemblies (a dissipation potential, booked
        // only as its own row grad E_hold(x1).(x1 - x0)).
        let holdTerms = trial.pieceHolds
        trial.pieceHolds = []
        let holdDissipation = diagnostics.ledger ? Self.retreatHoldDissipation(holdTerms, positions: x) : .nan
        // P3-E1: the medium record (rho_env(t0), p_env(t1), g(t1), mediumChangeWork, gravity work) before the commit.
        let medium = trial.mediumRecord(x0: x0, x1: x, h: h, inputs: gasPiece, gravity: gravity, ledger: diagnostics.ledger)
        let ledgerStarted = clock()
        // The path rule integrates dE/dW . dW along the chord, or, for external geometry the chord meets when the
        // polyline certified the piece, along the polyline's only leg with external motion (x0, W0) -> (z, W1).
        let ledger = diagnostics.ledger
            ? trial.segmentLedger(x0: x0, x1: x, from: frames0, to: frames1, h: h, polylineSeed: accepted.polylineLegs > 0 ? z : nil)
            : (external: .nan, path: .nan, drag: .nan, material: .nan, jetAir: .nan)
        let inputWork = diagnostics.ledger
            ? trial.inputWork(x0: x0, x1: x, h: h, fills0: inputStartFills, grabs0: inputStartGrabs)
            : (gas: .nan, hand: .nan)
        var islandEnergy = partialCandidate && diagnostics.ledger
            ? trial.islandEnergyRows(groups: solution.islands, x0: x0, x1: x, from: frames0, to: frames1,
                                     h: h, polylineSeed: accepted.polylineLegs > 0 ? z : nil,
                                     fills0: inputStartFills, grabs0: inputStartGrabs) : []
        if let switches = islandPairSwitches, switches.count == islandEnergy.count {
            for row in islandEnergy.indices {
                islandEnergy[row].admissionEnergy = switches[row].admission
                islandEnergy[row].releaseEnergy = switches[row].release
                islandEnergy[row].separationAdmission = switches[row].separationAdmission
                islandEnergy[row].separationRelease = switches[row].separationRelease
            }
        }
        if !islandEnergy.isEmpty {
            let previousFrames = committedExternal
            for row in islandEnergy.indices {
                for body in islandEnergy[row].bodies {
                    islandEnergy[row].resampleEnergy += pendingWindowResampleByBody.reduce(0.0) { $0 + $1[body] }
                    islandEnergy[row].releaseEnergy += pendingWindowReleaseByBody[body]
                    islandEnergy[row].separationRelease += pendingWindowSeparationReleaseByBody[body]
                    if intervals != windowIntervals {
                        for k in configuration.windows.indices
                            where previousFrames[quadratures.count + k].corners != frames0[quadratures.count + k].corners {
                            let external = quadratures.count + k
                            islandEnergy[row].resampleEnergy += externalEnergy(
                                positions: x0, external: frames0, obstacle: external, bodyIndices: [body])
                                - externalEnergy(positions: x0, external: previousFrames,
                                                 obstacle: external, bodyIndices: [body])
                        }
                    }
                    if configuration.windowSeparation {
                        for k in pendingInsertedWindows where externalPairFilter(
                            body: body, external: k, pairFilter) {
                            islandEnergy[row].separationAdmission += windowSeparationEnergy(
                                body: body, external: k, positions: x0, frames: previousFrames)
                        }
                    }
                }
            }
        }
        for row in islandEnergy.indices {
            islandEnergy[row].separationDriveWork = islandDriveWork?[row] ?? 0.0
            islandEnergy[row].retreatHoldDissipation = Self.retreatHoldDissipation(
                holdTerms, positions: x, bodyIndices: islandEnergy[row].bodies)
        }
        let handRecord = trial.handRecord(x0: x0, x1: x)
        for row in islandEnergy.indices {
            if let portion = trial.handRecord(x0: x0, x1: x, bodyIndices: islandEnergy[row].bodies) {
                islandEnergy[row].handWork += portion.work
                islandEnergy[row].handDissipation = portion.dissipation
            }
        }
        let frictionDissipation = diagnostics.ledger ? trial.frictionDissipation(friction, x1: x, external: frames1, h: h) : .nan
        let frictionInputWork = diagnostics.ledger ? trial.frictionInputWork(friction, x1: x, external: frames1, h: h) : .nan
        let connectionLedger = diagnostics.ledger ? trial.connectionPieceLedger(x0: x0, x1: x, from: frames0, to: frames1,
                                                                                h: h, inertialTarget: y, frictionFrames: friction)
            : (work: Double.nan, bindTargetWork: Double.nan, dissipation: Double.nan, bodyDamping: Double.nan)
        let connectionSwitch = trial.connections.pendingSwitchEnergy
        let connectionBandJump = trial.connections.pendingBandWork
        for row in islandEnergy.indices {
            let group = islandEnergy[row].bodies
            islandEnergy[row].frictionDissipation = trial.frictionDissipation(
                friction, x1: x, external: frames1, h: h, bodyIndices: group)
            islandEnergy[row].frictionInputWork = trial.frictionInputWork(
                friction, x1: x, external: frames1, h: h, bodyIndices: group)
        }
        let ordinaryGasWork = diagnostics.ledger ? trial.gasInputWork(x1: x, h: h, inputs: gasPiece) : .nan
        #if BALLOON_PRODUCT_LOCAL_FILL
        var regionalWork = WorldLocalFillWork()
        if diagnostics.ledger {
            do { regionalWork = try trial.localFillInputWork(from: self, x1: x, h: h, inputs: gasPiece) }
            catch { return localFillFailure("material work error=\(error)") }
        }
        let gasWork = diagnostics.ledger
            ? (regionalWork.gas == 0.0 ? ordinaryGasWork : ordinaryGasWork + regionalWork.gas) : .nan
        #else
        let gasWork = ordinaryGasWork
        #endif
        for row in islandEnergy.indices {
            let group = islandEnergy[row].bodies
            islandEnergy[row].gasMoleWork = trial.gasInputWork(x1: x, h: h, inputs: gasPiece,
                                                                bodyIndices: group)
            #if BALLOON_PRODUCT_LOCAL_FILL
            do {
                let part = try trial.localFillInputWork(from: self, x1: x, h: h, inputs: gasPiece,
                                                       bodyIndices: group)
                if part.gas != 0.0 { islandEnergy[row].gasMoleWork += part.gas }
                islandEnergy[row].localFillEventWork = part.event
            } catch { return localFillFailure("island material work bodies=\(group) error=\(error)") }
            #endif
            islandEnergy[row].jetWork = islandEnergy[row].jetAirWork + jetTerms.reduce(0.0) {
                $0 + (group.contains($1.body) ? $1.work(start: x0[$1.body], end: x[$1.body]) : 0.0)
            }
            islandEnergy[row].massAccretionLoss = group.reduce(0.0) { $0 + gasMass.byBody[$1].loss }
            islandEnergy[row].massOutflowKinetic = group.reduce(0.0) { $0 + gasMass.byBody[$1].outflow }
            let portion = trial.mediumRecord(x0: x0, x1: x, h: h, inputs: gasPiece, gravity: gravity,
                                              ledger: true, bodyIndices: group)
            islandEnergy[row].mediumChangeWork = portion?.mediumChangeWork ?? 0.0
            islandEnergy[row].gravityWork = portion?.gravityWork ?? 0.0
        }
        var softnessWork = diagnostics.ledger ? 0.0 : .nan
        if diagnostics.ledger && trial.softness.indices.contains(where: {
            trial.softness[$0].value != softness[$0].value
                || trial.softness[$0].responseRatio != softness[$0].responseRatio
                || trial.softness[$0].frozenMix != softness[$0].frozenMix
        }) {
            var previous = trial
            previous.softness = softness
            for b in previous.bodies.indices {
                previous.bodies[b].softnessMaterialScale = previous.softness[b].materialScale
                let n1 = previous.gas.cell(b).map { $0.moles + (gasPiece[b]?.total ?? 0.0) }
                if var cell = previous.gas.cell(b), let oldCell = gas.cell(b) {
                    cell.map = oldCell.map
                    previous.gas.cells[b] = cell
                    if (oldCell.onMolePath || (gasPiece[b]?.total ?? 0.0) != 0.0), let n1 {
                        previous.bodies[b].kernel.setFill(cell.fill(moles: n1))
                    } else {
                        previous.bodies[b].kernel.setFill(bodies[b].kernel.fill)
                    }
                }
                previous.configureSoftnessKernel(body: b, moles: n1)
            }
            softnessWork = trial.storedEnergy(positions: x, external: frames1) - previous.storedEnergy(positions: x, external: frames1)
            var prefix: [Int] = []
            var previousPrefixChange = 0.0
            for row in islandEnergy.indices {
                prefix = (prefix + islandEnergy[row].bodies).sorted()
                let change = trial.storedEnergy(positions: x, external: frames1, bodyIndices: prefix)
                    - previous.storedEnergy(positions: x, external: frames1, bodyIndices: prefix)
                islandEnergy[row].softnessChangeWork = change - previousPrefixChange
                previousPrefixChange = change
            }
        }
        let jetWork = diagnostics.ledger ? jetTerms.reduce(ledger.jetAir) { $0 + $1.work(start: x0[$1.body], end: x[$1.body]) } : .nan
        let ledgerCPU = diagnostics.ledger ? Kernel.cpuSeconds(since: ledgerStarted) : 0.0
        let frozenBodies = Set(solution.failedIslands.flatMap { $0 })
        let islandKinetic: [WorldIslandKineticRow] = partialCandidate ? solution.islands.map { island in
            var before = 0.0
            var after = 0.0
            var heldCandidate = 0.0
            for b in island {
                let committed = bodies[b].kernel.state
                for p in committed.positions.indices where committed.inverseMasses[p] > 0.0 {
                    before += 0.5 / committed.inverseMasses[p]
                        * Vec2.dot(committed.velocities[p], committed.velocities[p])
                }
                let state = trial.bodies[b].kernel.state
                for p in state.positions.indices where state.inverseMasses[p] > 0.0 {
                    let mass = 1.0 / state.inverseMasses[p]
                    heldCandidate += 0.5 * mass * Vec2.dot(state.velocities[p], state.velocities[p])
                    let velocity = (x[b][p] - x0[b][p]) / h
                    after += 0.5 * mass * Vec2.dot(velocity, velocity)
                }
            }
            return WorldIslandKineticRow(bodies: island, before: before, after: after,
                                         heldLoss: island.allSatisfy { frozenBodies.contains($0) } ? heldCandidate : 0.0)
        } : []
        let freezeCountedBodies = partialCandidate
            ? Self.freezeAttribution(failedIslands: solution.failedIslands, groupedSeed: groupedSeed,
                                     exhaustedIslands: solution.exhaustedIslands) : []
        let countedSet = Set(freezeCountedBodies)
        for b in trial.bodies.indices {
            trial.consecutiveFreezeCounts[b] = countedSet.contains(b)
                ? trial.consecutiveFreezeCounts[b] + 1 : 0
        }
        for b in trial.bodies.indices {
            var state = trial.bodies[b].kernel.state
            for particle in state.positions.indices {
                state.positions[particle] = x[b][particle]
                state.velocities[particle] = state.inverseMasses[particle] > 0.0 ? (x[b][particle] - x0[b][particle]) / h : .zero
            }
            state.previousPositions = x0[b]
            trial.bodies[b].kernel.state = state
            trial.bodies[b].kernel.localAirDisplacement = nil
        }
        trial.time = t1
        trial.obstacleTime = t1
        for index in trial.connections.bands.indices where trial.connections.bands[index].isActive {
            if case .window(let window, let offset) = trial.connections.bands[index].endpoint {
                trial.connections.bands[index].lastVisibleEndpoint = trial.windowBandPoint(index: window, localOffset: offset, at: t1, anchor: trial.connections.bands[index].windowEdgeAnchor)
            }
        }
        trial.obstacleOffsets = w1
        trial.windowIntervals = intervals
        trial.pendingWindowResamples = Array(repeating: 0.0, count: trial.configuration.windows.count)
        trial.pendingWindowResampleByBody = Array(
            repeating: Array(repeating: 0.0, count: trial.bodies.count), count: trial.configuration.windows.count)
        trial.pendingWindowReleaseByBody = Array(repeating: 0.0, count: trial.bodies.count)
        trial.pendingWindowSeparationReleaseByBody = Array(repeating: 0.0, count: trial.bodies.count)
        trial.inputTime = t1
        trial.inputStartFills = trial.bodies.map(\.kernel.fill)
        trial.inputStartGrabs = trial.bodies.map(\.kernel.grab)
        for b in trial.softness.indices where trial.softness[b].frozenMix == 0.0
            && trial.inputs.softnessFrozenMixes[b].knots.last?.value == 0.0 {
            trial.softness[b].snapshot = nil
            trial.softness[b].snapshotArea = nil
            trial.softness[b].snapshotGasVolume = nil
            trial.softness[b].snapshotRegionVolume = nil
        }
        trial.inputs.clearGrabSwitches()
        trial.hands.commitPiece()
        trial.connections.pendingSwitchEnergy = 0.0
        trial.connections.pendingBandWork = 0.0
        trial.connections.bandPieces = [:]
        trial.connections.bindPieces = []
        trial.connections.pinStarts = Array(repeating: nil, count: trial.bodies.count)
        let gasEvents = trial.commitGasPiece(gasPiece, at: t1)
        trial.pieceDrives = []
        let retreatEvents = trial.commitRetreatFrame()
        let beforeRecovery = trial
        let recovery = partialCandidate ? trial.applyRecoveryIfNeeded() : nil
        if recovery != nil && !islandEnergy.isEmpty {
            let beforePositions = beforeRecovery.bodies.map(\.kernel.state.positions)
            let beforeExternal = beforeRecovery.committedExternal
            let recoveredPositions = trial.bodies.map(\.kernel.state.positions)
            let recoveredExternal = trial.committedExternal
            var prefix: [Int] = []
            var previousBefore = 0.0
            var previousAfter = 0.0
            for row in islandEnergy.indices {
                prefix = (prefix + islandEnergy[row].bodies).sorted()
                let prefixBefore = beforeRecovery.storedEnergy(positions: beforePositions,
                                                               external: beforeExternal, bodyIndices: prefix)
                let prefixAfter = trial.storedEnergy(positions: recoveredPositions,
                                                    external: recoveredExternal, bodyIndices: prefix)
                let jump = (prefixAfter - previousAfter) - (prefixBefore - previousBefore)
                islandEnergy[row].recoveryEnergy = jump
                islandEnergy[row].storedEnd += jump
                previousBefore = prefixBefore
                previousAfter = prefixAfter
            }
        }
        let sleepingIslands = configuration.balloonSleepEnabled
            ? solution.islands.filter { $0.allSatisfy { trial.sleepingBodies[$0] } } : []
        let sleepWoken = configuration.balloonSleepEnabled
            ? bodies.indices.filter { sleepingBodies[$0] && !trial.sleepingBodies[$0] } : []
        let sleepCommit = trial.commitSleep(h: h, x0: x0, blocked: sleepBlocked,
                                           converged: solution.stopReason == .converged && !partialCandidate,
                                           reasonMasks: sleepBlockedReasonMasks, pendingWakeApplied: sleepPendingWakeApplied)
        self = trial
        var diagnostic = segmentDiagnostic(solution: solution, reason: solution.stopReason,
                                           positions: bodies.map(\.kernel.state.positions), h: h, cpuStarted: cpuStarted)
        diagnostic.sleepingIslands = sleepingIslands
        diagnostic.sleepWokenBodies = sleepWoken
        diagnostic.sleepEnteredBodies = sleepCommit.entered
        diagnostic.sleepKineticLoss = sleepCommit.loss
        diagnostic.frozenIslands = solution.failedIslands
        diagnostic.islandKinetic = islandKinetic
        diagnostic.islandEnergy = islandEnergy
        diagnostic.heldKineticLoss = islandKinetic.reduce(0.0) { $0 + $1.heldLoss }
        diagnostic.freezeCountedBodies = freezeCountedBodies
        diagnostic.consecutiveFreezeCounts = consecutiveFreezeCounts
        diagnostic.recoveredBody = recovery?.body
        diagnostic.recoveryEnergy = recovery?.energy ?? 0.0
        diagnostic.recoveryDeferredPairs = recovery?.deferredPairs ?? []
        diagnostic.recoveryCount = recoveryCount
        diagnostic.splitDepth = splitDepth
        diagnostic.islandSolves = solution.islandSolves
        diagnostic.maximumOuterIterations = solution.islandSolves.map(\.outerIterations).max() ?? 0
        diagnostic.extendedOuterIterations = solution.islandSolves.reduce(0) { $0 + max(0, $1.outerIterations - configuration.outerIterationBudget) }
        diagnostic.nominalBudgetFilledSolves = solution.islandSolves.filter { $0.outerIterations >= configuration.outerIterationBudget }.count
        diagnostic.seedRounds = seedRounds
        diagnostic.seedConstraints = seedConstraints.count
        diagnostic.q82TriangleSeedRetriedFromCommittedStart = q82TriangleSeedRetriedFromCommittedStart
        diagnostic.externalWork = ledger.external
        diagnostic.pathExternalWork = ledger.path
        diagnostic.ledgerCPUSeconds = ledgerCPU
        diagnostic.dragDissipation = ledger.drag
        diagnostic.materialDissipation = ledger.material - connectionLedger.bodyDamping
        diagnostic.connectionDissipation = connectionLedger.dissipation
        diagnostic.bandWork = connectionLedger.work + connectionBandJump
        diagnostic.bindTargetWork = connectionLedger.bindTargetWork
        diagnostic.connectionSwitchEnergy = connectionSwitch
        diagnostic.resampleEnergy = resampleEnergy
        diagnostic.obstacleOffsets = w1
        diagnostic.windowRectangles = configuration.windows.map { $0.rectangle(at: t1) }
        diagnostic.windowIntervals = intervals
        diagnostic.pairAdmissions = admissions
        diagnostic.admissionEnergy = admissions.reduce(0.0) { $0 + ($1.energy ?? 0.0) } + transitions.admissionEnergy
        diagnostic.deferredPairs = deferredExternalPairs
        transitions.apply(to: &diagnostic, world: self)
        diagnostic.pairTransitions = pendingWallTransitions + diagnostic.pairTransitions
        diagnostic.releaseEnergy += pendingWindowReleaseEnergy + pendingWallReleaseEnergy
        diagnostic.separationRelease += pendingWindowSeparationRelease
        pendingWindowReleaseEnergy = 0.0
        pendingWallReleaseEnergy = 0.0
        pendingWallTransitions = []
        pendingWindowSeparationRelease = 0.0
        diagnostic.polylineLegs = accepted.polylineLegs
        diagnostic.chordEvent = accepted.polylineLegs > 0 ? accepted.chord?.event : nil
        diagnostic.inputTime = inputTime
        diagnostic.fills = inputStartFills
        diagnostic.grabTargets = inputStartGrabs.map { $0?.target }
        diagnostic.gasInputWork = inputWork.gas
        #if BALLOON_PRODUCT_LOCAL_FILL
        if diagnostics.ledger {
            diagnostic.localFillEventWork = regionalWork.event
            diagnostic.localAllocationDissipation = localAllocationDissipation
            diagnostic.localAllocationRelease = localAllocationRelease
            diagnostic.localTransportDissipation = localTransportDissipation
        }
        #endif
        diagnostic.softnessChangeWork = softnessWork
        diagnostic.handWork = inputWork.hand
        if let handRecord { handRecord.apply(to: &diagnostic) }
        diagnostic.frictionFrames = friction.count
        diagnostic.frictionDissipation = frictionDissipation
        diagnostic.separationDrives = driveTerms.count
        diagnostic.separationDriveWork = driveTerms.isEmpty ? 0.0 : driveWork
        diagnostic.retreatEvents = retreatEvents
        diagnostic.retreatHolds = holdTerms.count
        diagnostic.retreatHoldDissipation = holdTerms.isEmpty ? 0.0 : holdDissipation
        diagnostic.frictionInputWork = frictionInputWork
        diagnostic.medium = medium
        // P3-E1: the environment pressure's input work is a part of gasInputWork (like the gas bodies' part below), only
        // when the pressure moved (every other piece bitwise unchanged).
        if let work = medium?.mediumChangeWork, work != 0.0 { diagnostic.gasInputWork += work }
        if !gas.isEmpty {
            diagnostic.gasInputWork += gasWork
            diagnostic.jetWork = jetWork
            diagnostic.gas = WorldGasRecord(massAccretionLoss: gasMass.loss, massOutflowKinetic: gasMass.outflow, gasInputWork: gasWork,
                                            readings: diagnostics.segmentState ? gasReadings(inputs: gasPiece) : [], events: gasEvents)
        }
        if diagnostics.segmentState {
            diagnostic.grabForces = bodies.indices.map { b in
                inputStartGrabs[b].flatMap { grab in
                    bodies[b].kernel.state.inverseMasses[grab.vertex] > 0.0 ? (grab.target - x[b][grab.vertex]) / grab.compliance : nil
                }
            }
            diagnostic.areaResiduals = bodies.indices.map { Geometry.netArea(positions: x[$0], rings: bodies[$0].kernel.reference.rings) - bodies[$0].kernel.areaGoal }
        }
        return .committed(diagnostic)
    }

    /// Advances [time, time+h], first cut at the interior keyframes of the external motion (pieces keep their local h).
    private mutating func advance(h: Double, gravity: Vec2, until: Double,
                                  onSeedInfeasible: ((WorldFrozenSegment) -> (body: Int, window: Int)?)?,
                                  segments: inout [WorldSegmentDiagnostic], splits: inout [WorldStopReason],
                                  failed: inout [WorldFailedPiece], seedDeferralRetries: inout Int,
                                  extraSegmentsRemaining: inout Int) -> WorldFrozenSegment? {
        let cuts = interiorKeyframeTimes(from: time, to: time + h)
        if cuts.isEmpty {
            return advancePiece(h: h, gravity: gravity, splitDepth: 0, until: until,
                                onSeedInfeasible: onSeedInfeasible, segments: &segments, splits: &splits, failed: &failed,
                                seedDeferralRetries: &seedDeferralRetries, extraSegmentsRemaining: &extraSegmentsRemaining)
        }
        let end = time + h
        for cut in cuts {
            if let record = advancePiece(h: cut - time, gravity: gravity, splitDepth: 0, until: until,
                                         onSeedInfeasible: onSeedInfeasible, segments: &segments, splits: &splits, failed: &failed,
                                         seedDeferralRetries: &seedDeferralRetries,
                                         extraSegmentsRemaining: &extraSegmentsRemaining) { return record }
        }
        return advancePiece(h: end - time, gravity: gravity, splitDepth: 0, until: until,
                            onSeedInfeasible: onSeedInfeasible, segments: &segments, splits: &splits, failed: &failed,
                            seedDeferralRetries: &seedDeferralRetries, extraSegmentsRemaining: &extraSegmentsRemaining)
    }

    private func totalKineticEnergy() -> Double {
        bodies.reduce(0.0) { total, body in
            let state = body.kernel.state
            return total + state.velocities.indices.reduce(0.0) { sum, particle in
                let inverseMass = state.inverseMasses[particle]
                return inverseMass > 0.0
                    ? sum + 0.5 / inverseMass * state.velocities[particle].lengthSquared : sum
            }
        }
    }

    /// The product fallback is deliberately a replay from the exact leaf start. `commitAtCap` never escapes this copy;
    /// a failed geometry check or energy certificate leaves the caller's committed World untouched for F2. For now the
    /// certificate covers a whole single island, so another island cannot hide its positive residual by dissipating.
    private mutating func boundedLeafCommit(_ record: WorldFrozenSegment, h: Double, gravity: Vec2,
                                            splitDepth: Int) -> WorldSegmentDiagnostic? {
        guard configuration.productIslandCommit, !configuration.commitAtCap,
              let policy = configuration.productBoundedCommit, record.reason == .outerBudgetExhausted,
              record.failedIslands == [Array(bodies.indices)],
              let exhausted = record.exhaustedIsland, exhausted.bodies == Array(bodies.indices),
              let last = exhausted.maximumCorrectionByBody.last,
              let maximumCorrection = last.max(), maximumCorrection.isFinite,
              maximumCorrection <= policy.maximumCorrection else { return nil }
        let beforeKinetic = totalKineticEnergy()
        let beforeStored = storedEnergy(positions: bodies.map(\.kernel.state.positions), external: committedExternal)
        guard beforeKinetic.isFinite, beforeStored.isFinite else { return nil }
        var replay = self
        replay.configuration.commitAtCap = true
        replay.configuration.diagnostics = .all
        guard case .committed(var diagnostic) = replay.advanceSegment(h: h, gravity: gravity,
                                                                       splitDepth: splitDepth,
                                                                       allowPartialCommit: false),
              diagnostic.stopReason == .completed,
              diagnostic.islandSolves.filter({ !$0.superseded }).count == 1,
              diagnostic.islandSolves.contains(where: {
                  !$0.superseded && $0.stopReason == .completed
                      && $0.outerIterations == configuration.outerIterationCap
              }) else { return nil }
        let afterKinetic = replay.totalKineticEnergy()
        let afterStored = replay.storedEnergy(positions: replay.bodies.map(\.kernel.state.positions),
                                              external: replay.committedExternal)
        let effectiveGravity = environment?.gravity.value(at: time + h) ?? gravity
        let gravityWork = replay.bodies.indices.reduce(0.0) { sum, body in
            let masses = replay.weightMasses(body: body)
            let x0 = bodies[body].kernel.state.positions
            let x1 = replay.bodies[body].kernel.state.positions
            return sum + masses.indices.reduce(0.0) { part, particle in
                part + masses[particle] * Vec2.dot(effectiveGravity, x1[particle] - x0[particle])
            }
        }
        let residual = afterKinetic - beforeKinetic + afterStored - beforeStored - gravityWork
            + diagnostic.ledgerDissipation - diagnostic.ledgerInput
        let allowance = min(policy.maximumPositiveEnergyResidual,
                            policy.energyFloor + policy.kineticEnergyFraction * beforeKinetic)
        guard residual.isFinite, allowance.isFinite, residual <= allowance else { return nil }
        replay.configuration.commitAtCap = configuration.commitAtCap
        replay.configuration.diagnostics = configuration.diagnostics
        self = replay
        diagnostic.boundedUnconvergedCommit = true
        diagnostic.boundedMaximumCorrection = maximumCorrection
        diagnostic.boundedEnergyResidual = residual
        diagnostic.boundedEnergyAllowance = allowance
        return diagnostic
    }

    /// Advances one keyframe-free piece; a failed piece is replaced by two halves of the same physical time (local h/2 in
    /// inertia, dissipation, drag and W(t)) down to `maxSplitDepth`, after which the shortest failing segment is returned.
    private mutating func advancePiece(h: Double, gravity: Vec2, splitDepth: Int, until: Double,
                                       onSeedInfeasible: ((WorldFrozenSegment) -> (body: Int, window: Int)?)?,
                                       segments: inout [WorldSegmentDiagnostic], splits: inout [WorldStopReason],
                                       failed: inout [WorldFailedPiece], seedDeferralRetries: inout Int,
                                       extraSegmentsRemaining: inout Int) -> WorldFrozenSegment? {
        let ordinarySplit = splitDepth < configuration.maxSplitDepth
        let productSplit = configuration.maxSplitDepth == 3 && splitDepth >= 3 && splitDepth < 6
            && extraSegmentsRemaining >= 2
        // F2 is the leaf fallback. A failed island must first receive the ordinary three levels and any budgeted F1
        // levels, even when its independent neighbors could already commit at the coarser segment.
        let boundedFallbackEnabled = configuration.productIslandCommit && configuration.productBoundedCommit != nil
        let allowPartialCommit = !ordinarySplit && !productSplit && !boundedFallbackEnabled
        switch advanceSegment(h: h, gravity: gravity, splitDepth: splitDepth,
                              allowPartialCommit: allowPartialCommit) {
        case .committed(let diagnostic):
            segments.append(diagnostic)
            return nil
        case .failed(let record):
            // Q79 precedes any future F1 extension from depth three to six.
            if splitDepth == min(configuration.maxSplitDepth, 3), record.reason == .seedInfeasible,
               let pair = onSeedInfeasible?(record) {
                // The failed segment left self at its exact committed start. The selector sees the frozen certificate
                // there, and only this one segment is retried with the selected pair deferred. A failed retry restores
                // the queue, input, random and event state before the ordinary failure path runs.
                let before = self
                if queueWindowDeferral(body: pair.body, window: pair.window, until: until) {
                    seedDeferralRetries += 1
                    switch advanceSegment(h: h, gravity: gravity, splitDepth: splitDepth,
                                          allowPartialCommit: allowPartialCommit) {
                    case .committed(let diagnostic):
                        segments.append(diagnostic)
                        return nil
                    case .failed:
                        self = before
                    }
                }
            }
            failed.append(WorldFailedPiece(
                time: record.time, h: record.h, splitDepth: record.splitDepth, reason: record.reason,
                outerIterations: record.outerIterations, islandSolves: record.islandSolves
            ))
            if !ordinarySplit && !productSplit {
                var leafRecord = record
                if boundedFallbackEnabled && !record.failedIslands.isEmpty {
                    if let diagnostic = boundedLeafCommit(record, h: h, gravity: gravity, splitDepth: splitDepth) {
                        segments.append(diagnostic)
                        return nil
                    }
                    // F2 remains the next rung. A failed bounded replay cannot keep any of its trial state.
                    switch advanceSegment(h: h, gravity: gravity, splitDepth: splitDepth,
                                          allowPartialCommit: true) {
                    case .committed(let diagnostic):
                        segments.append(diagnostic)
                        return nil
                    case .failed(let next):
                        leafRecord = next
                    }
                }
                // Q83: an admitted moving window can make a held island's end or swept path illegal. Waiting until
                // the next piece for F3 is impossible because this piece cannot commit its contact energy. Retry only
                // the implicated real window pair from this exact committed start; a failed retry rolls back the queue.
                let before = self
                var retryRecord = leafRecord
                var deferredCount = 0
                // Each retry removes one distinct admitted pair. More than one window can enter the same held island
                // in a piece; retain all provisional deferrals only if a recomputed piece actually commits.
                while deferredCount < bodies.count * configuration.windows.count,
                      let pair = frozenWindowIngressPair(retryRecord, h: h),
                      queueWindowDeferral(body: pair.body, window: pair.window, until: until) {
                    deferredCount += 1
                    switch advanceSegment(h: h, gravity: gravity, splitDepth: splitDepth) {
                    case .committed(let diagnostic):
                        segments.append(diagnostic)
                        return nil
                    case .failed(let next):
                        retryRecord = next
                    }
                }
                if deferredCount > 0 { self = before }
                return leafRecord
            }
            // Each additional split creates exactly two child segment attempts. Reserve them before either child runs,
            // so a later sibling cannot silently exceed the per-frame budget after earlier pieces have committed.
            if productSplit { extraSegmentsRemaining -= 2 }
            splits.append(record.reason)
            if let record = advancePiece(h: 0.5 * h, gravity: gravity, splitDepth: splitDepth + 1,
                                         until: until, onSeedInfeasible: onSeedInfeasible,
                                         segments: &segments, splits: &splits, failed: &failed,
                                         seedDeferralRetries: &seedDeferralRetries,
                                         extraSegmentsRemaining: &extraSegmentsRemaining) { return record }
            return advancePiece(h: 0.5 * h, gravity: gravity, splitDepth: splitDepth + 1,
                                until: until, onSeedInfeasible: onSeedInfeasible,
                                segments: &segments, splits: &splits, failed: &failed,
                                seedDeferralRetries: &seedDeferralRetries, extraSegmentsRemaining: &extraSegmentsRemaining)
        }
    }

    mutating func step(dt: Double = PrototypeDefaults.timeStep, substeps: Int = PrototypeDefaults.substeps,
                       gravity: Vec2,
                       onSeedInfeasible: ((WorldFrozenSegment) -> (body: Int, window: Int)?)? = nil,
                       productExtraSegmentBudget: Int = 0) -> WorldStepResult {
        precondition(dt > 0.0 && dt.isFinite && substeps > 0 && gravity.isFinite
                     && (0...64).contains(productExtraSegmentBudget))
        var segments: [WorldSegmentDiagnostic] = []
        if let violation = endStateViolation(bodies.map(\.kernel.state.positions)) {
            var record = frozen(inertialTarget: [], initialIterate: [], h: 0.0)
            record.reason = violation
            return WorldStepResult(stopReason: violation, segments: segments, failure: record)
        }
        if !bodies.allSatisfy({ $0.kernel.state.velocities.allSatisfy(\.isFinite) }) {
            var record = frozen(inertialTarget: [], initialIterate: [], h: 0.0)
            record.reason = .nonFiniteState
            return WorldStepResult(stopReason: .nonFiniteState, segments: segments, failure: record)
        }
        // Phase 3 H: the retreat controller reads the committed state of the last frame; its layer commands take effect at
        // the first piece start of this frame and its state is committed with that piece.
        if configuration.retreat != nil { prepareRetreatFrame(dt: dt) }
        inputs.layOut(at: inputTime, frame: dt, fills: bodies.map(\.kernel.fill))
        hands.layOut(at: inputTime, frame: dt)
        layOutGas(at: inputTime, frame: dt)
        let h = dt / Double(substeps)
        var splits: [WorldStopReason] = []
        var failed: [WorldFailedPiece] = []
        var seedDeferralRetries = 0
        var extraSegmentsRemaining = productExtraSegmentBudget
        let until = time + dt
        for _ in 0..<substeps {
            if let record = advance(h: h, gravity: gravity, until: until,
                                    onSeedInfeasible: onSeedInfeasible,
                                    segments: &segments, splits: &splits, failed: &failed,
                                    seedDeferralRetries: &seedDeferralRetries,
                                    extraSegmentsRemaining: &extraSegmentsRemaining) {
                return WorldStepResult(stopReason: record.reason, segments: segments, failure: record, splits: splits.count, splitCauses: splits,
                                       failedPieces: failed, failedOuterIterations: failed.reduce(0) { $0 + $1.outerIterations },
                                       seedDeferralRetries: seedDeferralRetries,
                                       productExtraSegments: productExtraSegmentBudget - extraSegmentsRemaining)
            }
        }
        // A bounded Q77 product fallback also reports `completed`; otherwise, without the diagnostic cap switch,
        // every committed piece is converged (design 4.1).
        let stopReason: WorldStopReason = segments.contains { $0.stopReason == .completed } ? .completed : .converged
        return WorldStepResult(stopReason: stopReason, segments: segments, failure: nil, splits: splits.count, splitCauses: splits,
                               failedPieces: failed, failedOuterIterations: failed.reduce(0) { $0 + $1.outerIterations },
                               seedDeferralRetries: seedDeferralRetries,
                               productExtraSegments: productExtraSegmentBudget - extraSegmentsRemaining)
    }

    private func frozen(inertialTarget: [[Vec2]], initialIterate: [[Vec2]], h: Double) -> WorldFrozenSegment {
        WorldFrozenSegment(
            time: time, h: h,
            positions: bodies.map(\.kernel.state.positions),
            velocities: bodies.map(\.kernel.state.velocities),
            inverseMasses: bodies.map(\.kernel.state.inverseMasses),
            inertialTarget: inertialTarget, initialIterate: initialIterate,
            fills: bodies.map(\.kernel.fill), grabs: bodies.map(\.kernel.grab),
            obstacleTime: obstacleTime, inputTime: inputTime
        )
    }

    // MARK: Diagnostics

    static func pointSegmentDistance(_ p: Vec2, _ a: Vec2, _ b: Vec2) -> Double {
        let edge = b - a
        let lengthSquared = edge.lengthSquared
        let t = lengthSquared > 0.0 ? min(max(Vec2.dot(p - a, edge) / lengthSquared, 0.0), 1.0) : 0.0
        return (p - (a + edge * t)).length
    }

    static func minimumGap(points: [Vec2], rings: [Ring], positions: [Vec2]) -> Double {
        var minimum = Double.infinity
        for ring in rings {
            for edge in ring.indices.indices {
                let a = positions[ring.indices[edge]]
                let b = positions[ring.indices[(edge + 1) % ring.indices.count]]
                for p in points { minimum = min(minimum, pointSegmentDistance(p, a, b)) }
            }
        }
        return minimum
    }

    /// The product Frame only publishes cross-body row counts. Keep the same global layout, pair order and contact
    /// evaluation as contactState while avoiding its unused self/external/ground derivatives and minimum-gap scans.
    func crossContactRowCount(positions bodyPositions: [[Vec2]], external: [ExternalFrame]? = nil) -> Int {
        guard bodies.count > 1 else { return 0 }
        let external = external ?? committedExternal
        let layout = makeLayout(bodyIndices: Array(bodies.indices), external: external)
        let positions = islandPositions(layout: layout, bodyPositions: bodyPositions, external: external)
        let boxes = layout.bodySources.map { Self.bounds($0, positions: positions) }
        var count = 0
        for a in bodies.indices {
            for b in bodies.indices where b > a && pairFilter.bodyAdmitted[a][b] {
                if Self.boxesOverlap(boxes[a], boxes[b], margin: SelfContactBarrier.activationDistance) {
                    count += crossContact(layout: layout, positions: positions, first: a, second: b).rows.count
                }
            }
        }
        return count
    }

    /// End-state contact rows (all bodies in one layout), minimum gaps, total momentum and angular momentum.
    func contactState(positions bodyPositions: [[Vec2]], external: [ExternalFrame]? = nil) -> (counts: WorldContactCounts, cross: Double?, external: Double?, ground: Double?) {
        let external = external ?? committedExternal
        let layout = makeLayout(bodyIndices: Array(bodies.indices), external: external)
        let positions = islandPositions(layout: layout, bodyPositions: bodyPositions, external: external)
        var counts = WorldContactCounts()
        let h0 = SelfContactBarrier.activationDistance
        if configuration.selfContact == .boundaryIntegratedBarrier {
            for b in bodies.indices {
                let kernel = bodies[b].kernel
                counts.selfRows += BoundaryIntegratedContact.evaluate(
                    positions: bodyPositions[b], restPositions: kernel.reference.restPositions, rings: kernel.reference.rings,
                    shearModulusMu2D: bodies[b].effectiveShearModulusMu2D, dofByParticle: layout.bodyDOFMaps[b], dofCount: layout.dofCount
                ).rows.count
            }
        }
        var crossGap: Double?
        let boxes = layout.bodySources.map { Self.bounds($0, positions: positions) }
        for a in bodies.indices {
            for b in bodies.indices where b > a && pairFilter.bodyAdmitted[a][b] {
                let gap = min(
                    Self.minimumGap(points: bodies[a].boundaryVertices.map { bodyPositions[a][$0] }, rings: bodies[b].kernel.reference.rings, positions: bodyPositions[b]),
                    Self.minimumGap(points: bodies[b].boundaryVertices.map { bodyPositions[b][$0] }, rings: bodies[a].kernel.reference.rings, positions: bodyPositions[a])
                )
                crossGap = min(crossGap ?? gap, gap)
                if Self.boxesOverlap(boxes[a], boxes[b], margin: h0) {
                    counts.crossRows += crossContact(layout: layout, positions: positions, first: a, second: b).rows.count
                }
            }
        }
        var externalGap: Double?
        for (k, frame) in external.enumerated() {
            let vertices = frame.corners.map { frame.nodes[$0] }
            let ring = [Ring(indices: Array(vertices.indices), role: .outer)]
            for b in bodies.indices where pairAdmitted[b][k] {
                let gap = min(
                    Self.minimumGap(points: bodies[b].boundaryVertices.map { bodyPositions[b][$0] }, rings: ring, positions: vertices),
                    Self.minimumGap(points: vertices, rings: bodies[b].kernel.reference.rings, positions: bodyPositions[b])
                )
                externalGap = min(externalGap ?? gap, gap)
                counts.externalRows += externalContact(layout: layout, positions: positions, body: b, obstacle: k, external: external).rows.count
            }
        }
        var groundGap: Double?
        if let ground = configuration.ground {
            for b in bodies.indices where pairFilter.groundAdmitted[b] {
                let gap = bodies[b].boundaryVertices.map { bodyPositions[b][$0].y - ground.y }.min() ?? .infinity
                groundGap = min(groundGap ?? gap, gap)
                counts.groundRows += groundContact(layout: layout, positions: positions, body: b, ground: ground).rows.count
            }
        }
        for b in bodies.indices {
            for (wall, plane) in wallPlanes[b].enumerated() where pairFilter.wallAdmitted[b][wall] {
                let gap = bodies[b].boundaryVertices.map { Vec2.dot(plane.normal, bodyPositions[b][$0]) - plane.offset }.min() ?? .infinity
                groundGap = min(groundGap ?? gap, gap)
                counts.groundRows += halfPlaneContact(layout: layout, positions: positions, body: b, plane: plane).rows.count
            }
        }
        return (counts, crossGap, externalGap, groundGap)
    }

    func momentum() -> (linear: Vec2, angular: Double) {
        var linear = Vec2.zero
        var angular = 0.0
        for body in bodies {
            let state = body.kernel.state
            for particle in state.positions.indices where state.inverseMasses[particle] > 0.0 {
                let mass = 1.0 / state.inverseMasses[particle]
                linear += state.velocities[particle] * mass
                angular += mass * Vec2.cross(state.positions[particle], state.velocities[particle])
            }
        }
        return (linear, angular)
    }

    private func segmentDiagnostic(
        solution: WorldSegmentSolution, reason: WorldStopReason, positions: [[Vec2]], h: Double, cpuStarted: clock_t
    ) -> WorldSegmentDiagnostic {
        let on = configuration.diagnostics.segmentState
        let contact = on ? contactState(positions: positions) : (counts: WorldContactCounts(), cross: nil, external: nil, ground: nil)
        let momentum = on ? momentum() : (linear: Vec2(x: .nan, y: .nan), angular: .nan)
        return WorldSegmentDiagnostic(
            time: time, h: h, stopReason: reason, islands: solution.islands, islandMerges: solution.islandMerges,
            outer: solution.outer, crossRows: contact.counts.crossRows, externalRows: contact.counts.externalRows,
            groundRows: contact.counts.groundRows, selfRows: contact.counts.selfRows,
            minimumCrossGap: contact.cross, minimumExternalGap: contact.external, minimumGroundGap: contact.ground,
            linearMomentum: momentum.linear, angularMomentum: momentum.angular,
            cpuSeconds: Kernel.cpuSeconds(since: cpuStarted)
        )
    }
}

// MARK: Phase 3 B grab, move and hand-force reading (design B.2, B.3)

/// The two hand inputs of a body: `grab` holds a Gaussian arc-length anchor near the cursor, `move` the mass-weighted
/// centroid (a uniform acceleration field, no particular point is pulled).
enum HandKind: Int, CaseIterable, Sendable {
    case grab
    case move
}

/// One hand input on one body: anchor a(x) = sum_i w_i x_i over body-local `particles` with weights frozen at creation,
/// the Huber spring E = H_{k,F}(|a(x) - target|) and the relative Huber damping D_hand = H_{c/h,F_d}(|a(x) - a(x0) -
/// (g1 - g0)|) of a piece (P3ContactMath `HuberAnchor`). Only the target changes after creation; anything else is a new
/// anchor (a discrete event).
struct HandAnchor: Equatable, Sendable {
    let particles: [Int]
    let weights: [Double]
    var target: Vec2
    /// k = omega_g^2 M (N/m), c = 2 zeta omega_g M (N s/m), F = F_d = max(2 N, M |g|) by default.
    let stiffness: Double
    let damping: Double
    let forceCap: Double
    let dampingCap: Double

    static let angularFrequency = 26.0  // rad/s, 1.x grabAngularFrequency
    static let dampingRatio = 0.9       // 1.x grabDampingRatio
    static let minimumForceCap = 2.0    // N, 1.x grabMaxForce
    static let weightForceMultiple = 1.0 // 1.x grabMaxForceWeightMultiple

    /// 1.x coefficients for inertial mass M = sum of the body's free particle masses (the Kernel masses are the inertial
    /// masses, added mass included) and gravity magnitude g: k, c and the common cap F = F_d = max(2 N, 1 x M g).
    static func defaultCoefficients(mass: Double, gravity: Double) -> (stiffness: Double, damping: Double, cap: Double) {
        let omega = angularFrequency
        return (omega * omega * mass, 2.0 * dampingRatio * omega * mass, max(minimumForceCap, weightForceMultiple * mass * gravity))
    }

    static func inertialMass(_ kernel: Kernel) -> Double {
        kernel.state.inverseMasses.reduce(0.0) { $0 + ($1 > 0.0 ? 1.0 / $1 : 0.0) }
    }

    /// Grab at `point` (design B.2): normalized Gaussian weights in the arc-length distance along the ring that holds the
    /// boundary point closest to `point`, measured from that point, sigma = 0.3 sqrt(A/pi) with A the body's current net
    /// area; target = `point`, default coefficients.
    static func grab(kernel: Kernel, point: Vec2, gravity: Double) -> HandAnchor {
        let positions = kernel.state.positions
        var best = (distance: Double.infinity, ring: 0)
        for (index, ring) in kernel.reference.rings.enumerated() {
            let n = ring.indices.count
            for k in 0..<n {
                let distance = World.pointSegmentDistance(point, positions[ring.indices[k]], positions[ring.indices[(k + 1) % n]])
                if distance < best.distance { best = (distance, index) }
            }
        }
        let sigma = GrabWeights.sigma(area: Geometry.netArea(positions: positions, rings: kernel.reference.rings))
        let anchor = GrabWeights.gaussianArcLength(positions: positions, ring: kernel.reference.rings[best.ring].indices, point: point, sigma: sigma)
        let coefficients = defaultCoefficients(mass: inertialMass(kernel), gravity: gravity)
        return HandAnchor(
            particles: anchor.particles, weights: anchor.weights, target: point, stiffness: coefficients.stiffness,
            damping: coefficients.damping, forceCap: coefficients.cap, dampingCap: coefficients.cap
        )
    }

    /// Move (design B.2): weights m_i/M over the free particles, target the current mass-weighted centroid (the caller
    /// moves it as cursor minus the press offset), default coefficients.
    static func move(kernel: Kernel, gravity: Double) -> HandAnchor {
        let particles = kernel.state.inverseMasses.indices.filter { kernel.state.inverseMasses[$0] > 0.0 }
        let masses = particles.map { 1.0 / kernel.state.inverseMasses[$0] }
        let spring = HuberAnchor.move(particles: particles, masses: masses, target: .zero, stiffness: 1.0, forceCap: 1.0)
        let coefficients = defaultCoefficients(mass: masses.reduce(0.0, +), gravity: gravity)
        return HandAnchor(
            particles: particles, weights: spring.weights, target: spring.anchor(positions: kernel.state.positions),
            stiffness: coefficients.stiffness, damping: coefficients.damping, forceCap: coefficients.cap, dampingCap: coefficients.cap
        )
    }

    /// E_hand in body-local particle indices.
    var spring: HuberAnchor {
        HuberAnchor.grab(particles: particles, weights: weights, target: target, stiffness: stiffness, forceCap: forceCap)
    }

    func anchor(positions: [Vec2]) -> Vec2 { spring.anchor(positions: positions) }

    /// E_hand at body-local `positions`.
    func energy(positions: [Vec2]) -> Double {
        Huber.value((anchor(positions: positions) - target).length, stiffness: stiffness, cap: forceCap)
    }
}

extension HuberAnchor {
    /// The same term with its particles shifted into an island index space.
    func shifted(by offset: Int) -> HuberAnchor {
        HuberAnchor(particles: particles.map { $0 + offset }, weights: weights, target: target, stiffness: stiffness, forceCap: forceCap)
    }
}

/// Hand force on one body at the committed end state x1 of a piece: the spring force f(a(x1) - g1) and the relative
/// damping force, both acting on the anchor (the force implicit Euler applied to the body).
struct WorldHandReading: Sendable {
    var body: Int
    var kind: HandKind
    var target: Vec2
    var anchor: Vec2
    var spring: Vec2
    var damping: Vec2
    var total: Vec2 { spring + damping }
}

/// Hand ledger and readings of one committed piece, filled into its `WorldSegmentDiagnostic`.
struct WorldHandRecord {
    /// Switched energies of the hand events since the last piece plus F_hand(x1) . (g1 - g0); NaN with the ledger off.
    var work: Double
    var dissipation: Double
    var readings: [WorldHandReading]
    var orientationReadings: [WorldOrientationReading] = []

    func apply(to diagnostic: inout WorldSegmentDiagnostic) {
        diagnostic.handWork += work
        diagnostic.handDissipation = dissipation
        diagnostic.handReadings = readings
        diagnostic.orientationReadings = orientationReadings
    }
}

/// Hand inputs of the World (design B.3 with the design 0.3 input schedule). Every (kind, body) holds an optional
/// `HandAnchor`; its target is a target channel: `move(_:to:body:at:)` is laid out over the next frame by `layOut`
/// (held at once in hold mode) and every piece takes it at its end. Creating an anchor, ending it and pinning or
/// unpinning a grabbed body are discrete events that take effect at once; they are recorded (as P3-0 does for the
/// single-vertex grab) and booked by the next piece with the switched energy at its start, like `admissionEnergy`.
/// A pinned body keeps its grab selection but has no E_grab (1.x `applyGrabSpring` returns for a pinned body); pinning
/// itself belongs to P3-G, only the switch is here. `committed` are the effective anchors of the last committed piece
/// (u0), `pieceDamping` the relative damping terms of the piece being solved (set by `World.prepareHandPiece` on the
/// trial, empty in every committed World, so the stored energy never contains D_hand).
struct HandInputs {
    let holdMode: Bool
    private(set) var anchors: [[HandAnchor?]]
    private(set) var channels: [[PiecewiseLinearInput<Vec2>?]]
    private(set) var pending: [[Vec2?]]
    private(set) var pinned: [Bool]
    private(set) var switched: [[Bool]]
    private(set) var switchedAnchors: [[HandAnchor?]]
    private(set) var committed: [[HandAnchor?]]
    private(set) var pieceDamping: [[HuberAnchor?]]
    /// Addendum A.2: rotation settings, the orientation hold of every body (at most one), its target theta_g (0; a
    /// test-only rate channel moves it), the committed hold and target of the last piece, the switch flag and the frozen
    /// damping data of the piece being solved.
    private(set) var rotation: HandRotationSettings
    private(set) var orientation: [OrientationHold?]
    private(set) var orientationTarget: [Double]
    private(set) var orientationTargetRate: [Double]
    private(set) var committedOrientation: [OrientationHold?]
    private(set) var committedOrientationTarget: [Double]
    private(set) var orientationSwitched: [Bool]
    private(set) var pieceOrientation: [OrientationPiece?]

    init(holdMode: Bool, bodyCount: Int, rotation: HandRotationSettings = .allowed) {
        self.holdMode = holdMode
        self.rotation = rotation
        orientation = Array(repeating: nil, count: bodyCount)
        orientationTarget = Array(repeating: 0.0, count: bodyCount)
        orientationTargetRate = Array(repeating: 0.0, count: bodyCount)
        committedOrientation = Array(repeating: nil, count: bodyCount)
        committedOrientationTarget = Array(repeating: 0.0, count: bodyCount)
        orientationSwitched = Array(repeating: false, count: bodyCount)
        pieceOrientation = Array(repeating: nil, count: bodyCount)
        let none = Array(repeating: [HandAnchor?](repeating: nil, count: bodyCount), count: HandKind.allCases.count)
        anchors = none
        channels = Array(repeating: Array(repeating: nil, count: bodyCount), count: HandKind.allCases.count)
        pending = Array(repeating: Array(repeating: nil, count: bodyCount), count: HandKind.allCases.count)
        pinned = Array(repeating: false, count: bodyCount)
        switched = Array(repeating: Array(repeating: false, count: bodyCount), count: HandKind.allCases.count)
        switchedAnchors = none
        committed = none
        pieceDamping = Array(repeating: Array(repeating: nil, count: bodyCount), count: HandKind.allCases.count)
    }

    mutating func appendBody() {
        orientation.append(nil)
        orientationTarget.append(0.0)
        orientationTargetRate.append(0.0)
        committedOrientation.append(nil)
        committedOrientationTarget.append(0.0)
        orientationSwitched.append(false)
        pieceOrientation.append(nil)
        pinned.append(false)
        for kind in HandKind.allCases.indices {
            anchors[kind].append(nil)
            channels[kind].append(nil)
            pending[kind].append(nil)
            switched[kind].append(false)
            switchedAnchors[kind].append(nil)
            committed[kind].append(nil)
            pieceDamping[kind].append(nil)
        }
    }

    mutating func removeBody(at body: Int) {
        orientation.remove(at: body)
        orientationTarget.remove(at: body)
        orientationTargetRate.remove(at: body)
        committedOrientation.remove(at: body)
        committedOrientationTarget.remove(at: body)
        orientationSwitched.remove(at: body)
        pieceOrientation.remove(at: body)
        pinned.remove(at: body)
        for kind in HandKind.allCases.indices {
            anchors[kind].remove(at: body)
            channels[kind].remove(at: body)
            pending[kind].remove(at: body)
            switched[kind].remove(at: body)
            switchedAnchors[kind].remove(at: body)
            committed[kind].remove(at: body)
            pieceDamping[kind].remove(at: body)
        }
    }

    /// The anchor that enters the energy: none for the grab of a pinned body.
    func effective(_ kind: HandKind, body: Int) -> HandAnchor? {
        kind == .grab && pinned[body] ? nil : anchors[kind.rawValue][body]
    }

    /// Anything to evaluate or book: an effective anchor, a committed one or a recorded event.
    var isIdle: Bool {
        HandKind.allCases.allSatisfy { kind in
            anchors[kind.rawValue].indices.allSatisfy { b in
                effective(kind, body: b) == nil && committed[kind.rawValue][b] == nil && !switched[kind.rawValue][b]
            }
        } && orientationIsIdle
    }

    /// The start g0 of this piece's target move: the anchor the last event left, or the committed one.
    func moveStart(_ kind: HandKind, body: Int) -> HandAnchor? {
        switched[kind.rawValue][body] ? switchedAnchors[kind.rawValue][body] : committed[kind.rawValue][body]
    }

    private mutating func record(_ kind: HandKind, body: Int) {
        switched[kind.rawValue][body] = true
        switchedAnchors[kind.rawValue][body] = effective(kind, body: body)
    }

    mutating func begin(_ kind: HandKind, _ anchor: HandAnchor, body: Int, at time: Double) {
        precondition(anchor.target.isFinite && anchor.stiffness > 0.0 && anchor.damping > 0.0 && anchor.forceCap > 0.0 && anchor.dampingCap > 0.0,
                     "hand anchor is invalid")
        precondition(!anchor.particles.isEmpty && anchor.particles.count == anchor.weights.count, "hand anchor has no support")
        anchors[kind.rawValue][body] = anchor
        channels[kind.rawValue][body] = PiecewiseLinearInput(anchor.target, at: time)
        pending[kind.rawValue][body] = nil
        record(kind, body: body)
    }

    mutating func move(_ kind: HandKind, to target: Vec2, body: Int, at time: Double) {
        precondition(anchors[kind.rawValue][body] != nil && target.isFinite, "hand move without an anchor")
        if holdMode {
            anchors[kind.rawValue][body]!.target = target
            channels[kind.rawValue][body] = PiecewiseLinearInput(target, at: time)
        } else {
            pending[kind.rawValue][body] = target
        }
    }

    mutating func end(_ kind: HandKind, body: Int) {
        anchors[kind.rawValue][body] = nil
        channels[kind.rawValue][body] = nil
        pending[kind.rawValue][body] = nil
        record(kind, body: body)
    }

    mutating func setPinned(_ value: Bool, body: Int) {
        guard pinned[body] != value else { return }
        pinned[body] = value
        record(.grab, body: body)
    }

    /// Frame start: every pending target becomes a linear ramp over [time, time + dt].
    mutating func layOut(at time: Double, frame dt: Double) {
        for kind in HandKind.allCases {
            for b in pending[kind.rawValue].indices {
                if let target = pending[kind.rawValue][b] { channels[kind.rawValue][b]?.ramp(to: target, from: time, duration: dt) }
                pending[kind.rawValue][b] = nil
            }
        }
    }

    /// Piece [t0, t1] from the committed state `x0`: every anchor takes its target u(t1) (hold mode keeps the commanded
    /// value), and every effective anchor gets the relative damping D_hand with g1 - g0 its target move on this piece.
    mutating func preparePiece(from t0: Double, to t1: Double, x0: [[Vec2]], inverseMasses: [[Double]], h: Double) {
        for kind in HandKind.allCases {
            for b in anchors[kind.rawValue].indices {
                if !holdMode, let channel = channels[kind.rawValue][b] { anchors[kind.rawValue][b]?.target = channel.value(at: t1) }
                guard let anchor = effective(kind, body: b) else { continue }
                let start = moveStart(kind, body: b) ?? anchor
                pieceDamping[kind.rawValue][b] = HuberAnchor.handDamping(
                    particles: anchor.particles, weights: anchor.weights, startPositions: x0[b], handStart: start.target,
                    handEnd: anchor.target, damping: anchor.damping, forceCap: anchor.dampingCap, h: h
                )
            }
        }
        prepareOrientation(from: t0, to: t1, x0: x0, inverseMasses: inverseMasses, h: h)
    }

    /// A piece committed: its effective anchors are u0 of the next piece and the recorded events are booked.
    mutating func commitPiece() {
        for kind in HandKind.allCases {
            for b in anchors[kind.rawValue].indices {
                committed[kind.rawValue][b] = effective(kind, body: b)
                switched[kind.rawValue][b] = false
                switchedAnchors[kind.rawValue][b] = nil
                pieceDamping[kind.rawValue][b] = nil
            }
        }
        commitOrientation()
    }
}

extension World {
    /// Grab or move command: a new anchor takes effect at once (a discrete event, booked at the next piece start).
    mutating func beginHand(_ kind: HandKind, _ anchor: HandAnchor, body: Int) {
        precondition(anchor.particles.allSatisfy { bodies[body].kernel.state.positions.indices.contains($0) }, "hand anchor particle out of range")
        hands.begin(kind, anchor, body: body, at: inputTime)
        refreshOrientation(body: body, renewed: kind)
        requestSleepWake()
    }

    /// Target command of an existing anchor: laid out over the next frame (at once in hold mode).
    mutating func moveHand(_ kind: HandKind, to target: Vec2, body: Int) {
        hands.move(kind, to: target, body: body, at: inputTime)
        requestSleepWake()
    }

    /// Release (grabEnd, dragEnd): both terms leave at once; positions and velocities stay continuous.
    mutating func endHand(_ kind: HandKind, body: Int) {
        hands.end(kind, body: body)
        refreshOrientation(body: body, renewed: nil)
        requestSleepWake()
    }

    /// P3-G interface only: a pinned body keeps its grab selection without E_grab.
    mutating func setPinned(_ pinned: Bool, body: Int) {
        hands.setPinned(pinned, body: body)
        refreshOrientation(body: body, renewed: nil)
        requestSleepWake()
    }

    /// Hand terms of a piece on the trial (called by `advanceSegment` after the other end-point inputs).
    mutating func prepareHandPiece(from t0: Double, to t1: Double, x0: [[Vec2]], h: Double) {
        if hands.isIdle { return }
        hands.preparePiece(from: t0, to: t1, x0: x0, inverseMasses: bodies.map(\.kernel.state.inverseMasses), h: h)
    }

    /// E_grab, E_move and, on a trial piece, D_hand of every island body, in the island index space: the spring rows (two
    /// in the quadratic segment, one across n beyond the kink) and the damping rows go to the Schur side, the
    /// zero-curvature gradients to baseGradient (P3ContactMath `P3Contribution`).
    func handContributions(layout: IslandLayout) -> [HuberAnchor] {
        if hands.isIdle { return [] }
        var terms: [HuberAnchor] = []
        for (k, body) in layout.bodyIndices.enumerated() {
            let offset = layout.particleOffsets[k]
            for kind in HandKind.allCases {
                guard let anchor = hands.effective(kind, body: body) else { continue }
                terms.append(anchor.spring.shifted(by: offset))
                if let damping = hands.pieceDamping[kind.rawValue][body] { terms.append(damping.shifted(by: offset)) }
            }
        }
        return terms
    }

    func addHandTerms(layout: IslandLayout, positions: [Vec2], to system: inout GlobalEnergySystem) {
        for term in handContributions(layout: layout) {
            let contribution = term.evaluate(positions: positions, dofByParticle: layout.dofByParticle)
            system.energy += contribution.energy
            for entry in contribution.baseGradient {
                system.gradient[entry.dof] += entry.value
                system.baseGradient[entry.dof] += entry.value
            }
            for row in contribution.rows {
                for entry in row.jacobian { system.gradient[entry.dof] += row.firstDerivative * entry.value }
                system.lowRankRows.append(row)
            }
        }
        addOrientationTerms(layout: layout, positions: positions, to: &system)
    }

    /// Hand ledger and readings of a solved piece on the trial (before commit), or nil without any hand input. Work: for a
    /// recorded event the switched spring energy E(x0; gs) - E(x0; g0) (the `admissionEnergy` rule), then for every
    /// effective anchor F_hand(x1) . (g1 - gs) with F_hand = spring + damping force on the anchor, the end-point rule of
    /// `externalWork` (implicit Euler: Delta KE + Delta Pi + grad_x D_hand . dx = F_hand . dg + ..., and grad_x D_hand . dx
    /// = -F_damp . dg + D_diss). Dissipation D_diss = -F_damp . (a(x1) - a(x0) - (g1 - gs)) >= 0.
    func handRecord(x0: [[Vec2]], x1: [[Vec2]], bodyIndices: [Int]? = nil) -> WorldHandRecord? {
        if hands.isIdle { return nil }
        let diagnostics = configuration.diagnostics
        let selected = bodyIndices ?? Array(bodies.indices)
        var work = 0.0
        var dissipation = 0.0
        var readings: [WorldHandReading] = []
        for kind in HandKind.allCases {
            for b in selected {
                if hands.switched[kind.rawValue][b] {
                    let after = hands.switchedAnchors[kind.rawValue][b]?.energy(positions: x0[b]) ?? 0.0
                    let before = hands.committed[kind.rawValue][b]?.energy(positions: x0[b]) ?? 0.0
                    work += after - before
                }
                guard let anchor = hands.effective(kind, body: b), let damping = hands.pieceDamping[kind.rawValue][b] else { continue }
                let start = hands.moveStart(kind, body: b) ?? anchor
                let springForce = anchor.spring.force(positions: x1[b])
                let dampingForce = damping.force(positions: x1[b])
                let position = anchor.anchor(positions: x1[b])
                work += Vec2.dot(springForce + dampingForce, anchor.target - start.target)
                dissipation -= Vec2.dot(dampingForce, position - damping.target)
                if diagnostics.segmentState {
                    readings.append(WorldHandReading(body: b, kind: kind, target: anchor.target, anchor: position, spring: springForce, damping: dampingForce))
                }
            }
        }
        let orientationReadings = orientationRecord(x0: x0, x1: x1, work: &work, dissipation: &dissipation,
                                                    bodyIndices: selected)
        return WorldHandRecord(
            work: diagnostics.ledger ? work : .nan, dissipation: diagnostics.ledger ? dissipation : .nan, readings: readings,
            orientationReadings: orientationReadings
        )
    }
}

// MARK: Addendum A.2 rotation settings and orientation hold (docs/handoff/v2-boundary-drag-design-2026-09-24.md)

/// The two rotation settings (addendum A.2.1, Q62): allowed (the default) creates no term and leaves every result bitwise
/// unchanged; not allowed holds the body's orientation while that hand input is active.
struct HandRotationSettings: Equatable, Sendable {
    /// 「拖移过程中允许气球旋转」: the move input (`HandKind.move`).
    var allowRotationWhileMoving = true
    /// 「抓取时允许气球自转」: the grab input (`HandKind.grab`).
    var allowSpinWhileGrabbed = true

    func allows(_ kind: HandKind) -> Bool { kind == .move ? allowRotationWhileMoving : allowSpinWhileGrabbed }

    static let allowed = HandRotationSettings()
}

/// Rotational coefficients of one locking hand input (addendum A.2.4): k_theta = omega_g^2 I_a, c_theta = 2 zeta omega_g
/// I_a, tau_max = F max(l_p, l_a), tau_d = F_d max(l_p, l_a) with I_a = I_p + M l_a^2, l_p = sqrt(I_p/M) and l_a the
/// anchor lever arm about the mass centroid (0 for a move).
struct OrientationCoefficients: Equatable, Sendable {
    var stiffness: Double
    var damping: Double
    var torqueCap: Double
    var dampingCap: Double

    /// Element-wise maximum (one hold per body shared by its locking inputs, A.2.1).
    func merged(with other: OrientationCoefficients) -> OrientationCoefficients {
        OrientationCoefficients(
            stiffness: max(stiffness, other.stiffness), damping: max(damping, other.damping),
            torqueCap: max(torqueCap, other.torqueCap), dampingCap: max(dampingCap, other.dampingCap)
        )
    }
}

/// Frozen damping data of one piece: z(x0) of the hold's reference, the target step Delta theta_g of the piece, and the
/// piece-end target theta_g1.
struct OrientationPiece: Equatable, Sendable {
    let startZ: Vec2
    let targetStep: Double
    let target: Double
    let h: Double
}

/// Orientation hold OH of one body (addendum A.2.2 to A.2.6). The reference r_i0 over the body's free particles is
/// frozen at creation (relative to the mass centroid, sum m r0 = 0); z(x) = sum m_i conj(r_i0) x_i with C = Re z and
/// S = Im z linear in x, theta = arg z (the mass-weighted Procrustes angle). Spring E = H_{k,tau_max}(rho) with the chord
/// rho = 2 |sin(delta/2)|, delta = theta - theta_g; relative damping D = H_{c/h,tau_d}(|u|) with u = arg(z(x) conj(z(x0)))
/// - Delta theta_g. Every force is -E'(theta) grad theta: zero net force, torque -E' about the centroid.
struct OrientationHold: Equatable, Sendable {
    let particles: [Int]
    let masses: [Double]
    let reference: [Vec2]
    let polarInertia: Double
    /// Coefficients of the locking inputs indexed by `HandKind.rawValue` (nil: that input does not lock).
    var kindCoefficients: [OrientationCoefficients?] = Array(repeating: nil, count: HandKind.allCases.count)

    static let correlationThreshold = 0.98
    static let trialCollapseFraction = 0.5

    var locking: [HandKind] { HandKind.allCases.filter { kindCoefficients[$0.rawValue] != nil } }

    var coefficients: OrientationCoefficients {
        let present = kindCoefficients.compactMap { $0 }
        precondition(!present.isEmpty, "orientation hold without a locking input")
        return present.dropFirst().reduce(present[0]) { $0.merged(with: $1) }
    }

    var totalMass: Double { masses.reduce(0.0, +) }

    /// Reference at body-local `positions`: every free particle, r_i0 = x_i - c(x) with the mass centroid c.
    static func reference(positions: [Vec2], inverseMasses: [Double]) -> OrientationHold {
        let particles = inverseMasses.indices.filter { inverseMasses[$0] > 0.0 }
        let masses = particles.map { 1.0 / inverseMasses[$0] }
        let total = masses.reduce(0.0, +)
        var centroid = Vec2.zero
        for (k, p) in particles.enumerated() { centroid += positions[p] * masses[k] }
        centroid = centroid / total
        let reference = particles.map { positions[$0] - centroid }
        let inertia = zip(reference, masses).reduce(0.0) { $0 + $1.1 * $1.0.lengthSquared }
        return OrientationHold(particles: particles, masses: masses, reference: reference, polarInertia: inertia)
    }

    func centroid(_ positions: [Vec2]) -> Vec2 {
        var c = Vec2.zero
        for (k, p) in particles.enumerated() { c += positions[p] * masses[k] }
        return c / totalMass
    }

    /// z(x) as (C, S).
    func z(_ positions: [Vec2]) -> Vec2 {
        var c = 0.0, s = 0.0
        for (k, p) in particles.enumerated() {
            let r = reference[k], x = positions[p]
            c += masses[k] * (r.x * x.x + r.y * x.y)
            s += masses[k] * (r.x * x.y - r.y * x.x)
        }
        return Vec2(x: c, y: s)
    }

    func angle(_ positions: [Vec2]) -> Double {
        let value = z(positions)
        return atan2(value.y, value.x)
    }

    /// I(x) about the current mass centroid.
    func inertia(_ positions: [Vec2]) -> Double {
        let c = centroid(positions)
        var total = 0.0
        for (k, p) in particles.enumerated() { total += masses[k] * (positions[p] - c).lengthSquared }
        return total
    }

    /// kappa = |z| / sqrt(I_p I(x)), the correlation of x with the reference (1 for a rigid motion and scaling).
    func correlation(_ positions: [Vec2]) -> Double {
        z(positions).length / sqrt(polarInertia * inertia(positions))
    }

    /// grad theta per entry of `particles`: m_i (C perp(r0_i) - S r0_i) / |z|^2.
    func angleGradient(_ positions: [Vec2]) -> [Vec2] {
        let value = z(positions)
        let scale = 1.0 / value.lengthSquared
        return particles.indices.map { k in
            let r = reference[k]
            return Vec2(x: value.x * -r.y - value.y * r.x, y: value.x * r.x - value.y * r.y) * (masses[k] * scale)
        }
    }

    /// Wrapped delta = arg(z e^{-i theta_g}) in (-pi, pi].
    static func wrappedDifference(_ value: Vec2, _ angle: Double) -> Double {
        let (s, c) = (sin(angle), cos(angle))
        return atan2(value.y * c - value.x * s, value.x * c + value.y * s)
    }

    /// Spring at delta: energy H(rho), slope dE/d theta and the Gauss-Newton curvature H''(rho) cos^2(delta/2).
    func spring(delta: Double) -> (energy: Double, slope: Double, curvature: Double) {
        let k = coefficients
        let half = 0.5 * delta
        let rho = 2.0 * abs(sin(half))
        let cosHalf = cos(half)
        let sign: Double = delta > 0.0 ? 1.0 : (delta < 0.0 ? -1.0 : 0.0)
        let energy = Huber.value(rho, stiffness: k.stiffness, cap: k.torqueCap)
        let slope = Huber.slope(rho, stiffness: k.stiffness, cap: k.torqueCap) * sign * cosHalf
        let curvature = rho <= k.torqueCap / k.stiffness ? k.stiffness * cosHalf * cosHalf : 0.0
        return (energy, slope, curvature)
    }

    /// Damping at u: energy, slope dD/du and curvature (c/h in the quadratic segment).
    func damping(u: Double, h: Double) -> (energy: Double, slope: Double, curvature: Double) {
        let k = coefficients
        let stiffness = k.damping / h
        let r = abs(u)
        let sign: Double = u > 0.0 ? 1.0 : (u < 0.0 ? -1.0 : 0.0)
        let energy = Huber.value(r, stiffness: stiffness, cap: k.dampingCap)
        let slope = Huber.slope(r, stiffness: stiffness, cap: k.dampingCap) * sign
        return (energy, slope, r <= k.dampingCap / stiffness ? stiffness : 0.0)
    }

    /// u of a piece at x.
    func pieceIncrement(_ positions: [Vec2], piece: OrientationPiece) -> Double {
        let value = z(positions)
        let s = piece.startZ
        return atan2(value.y * s.x - value.x * s.y, value.x * s.x + value.y * s.y) - piece.targetStep
    }

    /// E_OH at x with target theta_g (the stored part).
    func energy(_ positions: [Vec2], target: Double) -> Double {
        spring(delta: Self.wrappedDifference(z(positions), target)).energy
    }

    /// Spring and damping torques about the centroid at x (-dE/d theta, -dD/du).
    func torques(_ positions: [Vec2], target: Double, piece: OrientationPiece?) -> (spring: Double, damping: Double) {
        let spring = -spring(delta: Self.wrappedDifference(z(positions), target)).slope
        guard let piece else { return (spring, 0.0) }
        return (spring, -damping(u: pieceIncrement(positions, piece: piece), h: piece.h).slope)
    }

    /// E_OH (and D_OH on a trial piece) in an island DOF space; `offset` shifts the body-local particles. Rows along
    /// grad theta carry the Gauss-Newton curvature; a zero-curvature term goes to baseGradient (A.2.6). A trial whose |z|
    /// fell below half of |z(x0)| is infeasible (energy +infinity, A.2.5).
    func contribution(positions: [Vec2], offset: Int, dofByParticle: [Int], target: Double, piece: OrientationPiece?) -> P3Contribution {
        let local = particles.map { offset + $0 }
        var islandPositions = positions
        if offset != 0 {
            islandPositions = Array(repeating: .zero, count: (particles.last ?? 0) + 1)
            for p in particles { islandPositions[p] = positions[offset + p] }
        }
        let value = z(islandPositions)
        if let piece, value.length < Self.trialCollapseFraction * piece.startZ.length {
            return P3Contribution(energy: .infinity, baseGradient: [], rows: [])
        }
        let gradient = angleGradient(islandPositions)
        var jacobian: [GlobalEnergyJacobianEntry] = []
        jacobian.reserveCapacity(2 * particles.count)
        for (k, particle) in local.enumerated() {
            let base = dofByParticle[particle]
            if base < 0 { continue }
            jacobian.append(GlobalEnergyJacobianEntry(dof: base, value: gradient[k].x))
            jacobian.append(GlobalEnergyJacobianEntry(dof: base + 1, value: gradient[k].y))
        }
        var result = P3Contribution(energy: 0.0, baseGradient: [], rows: [])
        func add(energy: Double, slope: Double, curvature: Double) {
            result.energy += energy
            if jacobian.isEmpty || slope == 0.0 && curvature == 0.0 { return }
            if curvature > 0.0 {
                result.rows.append(GlobalLowRankRow(firstDerivative: slope, secondDerivative: curvature, jacobian: jacobian))
            } else {
                result.baseGradient.append(contentsOf: jacobian.map { GlobalEnergyJacobianEntry(dof: $0.dof, value: slope * $0.value) })
            }
        }
        let spring = spring(delta: Self.wrappedDifference(value, target))
        add(energy: spring.energy, slope: spring.slope, curvature: spring.curvature)
        if let piece {
            let d = damping(u: pieceIncrement(islandPositions, piece: piece), h: piece.h)
            add(energy: d.energy, slope: d.slope, curvature: d.curvature)
        }
        return result
    }

    /// Coefficients of a hand input locking this hold at body-local `positions` (A.2.4).
    func coefficients(for kind: HandKind, anchor: HandAnchor, positions: [Vec2]) -> OrientationCoefficients {
        let mass = totalMass
        let lp = sqrt(polarInertia / mass)
        let la = kind == .move ? 0.0 : (anchor.anchor(positions: positions) - centroid(positions)).length
        let ia = polarInertia + mass * la * la
        let omega = HandAnchor.angularFrequency
        let arm = max(lp, la)
        return OrientationCoefficients(
            stiffness: omega * omega * ia, damping: 2.0 * HandAnchor.dampingRatio * omega * ia,
            torqueCap: anchor.forceCap * arm, dampingCap: anchor.dampingCap * arm
        )
    }

    /// Rebased hold (A.2.5): reference R_{-theta(x0)}(x0 - c(x0)), so theta(x0), delta and the target stay; coefficients of
    /// every locking input recomputed on the current configuration by `anchors`. With `masses` (the gas variable-mass
    /// update, orchestrator ruling 19) the weights of z, the centroid c(x0) and I_p take the new masses; theta(x0) is that
    /// of the old weights, so the angle and the target stay continuous as well.
    func rebased(at positions: [Vec2], anchors: [HandAnchor?], masses newMasses: [Double]? = nil) -> OrientationHold {
        let theta = angle(positions)
        let (s, c) = (sin(-theta), cos(-theta))
        let weights = newMasses ?? masses
        let centroid = OrientationHold(particles: particles, masses: weights, reference: reference, polarInertia: polarInertia).centroid(positions)
        let reference = particles.map { p -> Vec2 in
            let d = positions[p] - centroid
            return Vec2(x: c * d.x - s * d.y, y: s * d.x + c * d.y)
        }
        let inertia = zip(reference, weights).reduce(0.0) { $0 + $1.1 * $1.0.lengthSquared }
        var hold = OrientationHold(particles: particles, masses: weights, reference: reference, polarInertia: inertia)
        for kind in locking {
            guard let anchor = anchors[kind.rawValue] else { continue }
            hold.kindCoefficients[kind.rawValue] = hold.coefficients(for: kind, anchor: anchor, positions: positions)
        }
        return hold
    }
}

/// Orientation reading of one committed piece at x1 (addendum A.2.7).
struct WorldOrientationReading: Sendable {
    var body: Int
    var locking: [HandKind]
    var angle: Double
    var target: Double
    var delta: Double
    var correlation: Double
    var springTorque: Double
    var dampingTorque: Double
}

extension HandInputs {
    var orientationIsIdle: Bool {
        orientation.indices.allSatisfy { orientation[$0] == nil && committedOrientation[$0] == nil && !orientationSwitched[$0] }
    }

    mutating func setRotation(_ settings: HandRotationSettings) { rotation = settings }

    /// Test-only target channel of the hold angle (rad/s): theta_g moves linearly in time, so a piece has Delta theta_g =
    /// rate (t1 - t0). The product inputs never move it.
    mutating func setOrientationTargetRate(_ rate: Double, body: Int) {
        precondition(rate.isFinite)
        orientationTargetRate[body] = rate
    }

    /// Creates, merges or removes the body's hold after a hand event or a settings change (addendum A.2.1): the locking
    /// inputs are the effective hand inputs whose rotation is not allowed (a pinned grab is not effective). A new hold takes
    /// the committed `positions` as reference and theta_g = 0; an input joining an existing hold, or `renewed` (a new press),
    /// gets its coefficients at `positions`. Any change is a recorded event booked by the next piece at its start.
    mutating func refreshOrientation(body b: Int, positions: [Vec2], inverseMasses: [Double], renewed: HandKind?) {
        let locking = HandKind.allCases.filter { effective($0, body: b) != nil && !rotation.allows($0) }
        var hold = orientation[b]
        if locking.isEmpty {
            hold = nil
        } else {
            var updated = hold ?? OrientationHold.reference(positions: positions, inverseMasses: inverseMasses)
            if hold == nil { orientationTarget[b] = 0.0 }
            for kind in HandKind.allCases {
                if let anchor = effective(kind, body: b), locking.contains(kind) {
                    if updated.kindCoefficients[kind.rawValue] == nil || kind == renewed {
                        updated.kindCoefficients[kind.rawValue] = updated.coefficients(for: kind, anchor: anchor, positions: positions)
                    }
                } else {
                    updated.kindCoefficients[kind.rawValue] = nil
                }
            }
            hold = updated
        }
        if hold != orientation[b] {
            orientation[b] = hold
            orientationSwitched[b] = true
        }
        if hold == nil { orientationTarget[b] = 0.0 }
    }

    /// Piece start x0 (A.2.5): a hold whose particle masses differ from `inverseMasses` (the gas variable-mass update at
    /// this piece start, orchestrator ruling 19) is rebased with the new masses, so the weights of z, I_p and k_theta,
    /// c_theta, tau_max follow I(x0) as D_w does; a hold whose correlation kappa(x0) fell below 0.98 is rebased. Each
    /// rebase is recorded as a switch (booked E_OH(x0; new) - E_OH(x0; committed) as `admissionEnergy` is), then the
    /// piece freezes z(x0) and the target step.
    mutating func prepareOrientation(from t0: Double, to t1: Double, x0: [[Vec2]], inverseMasses: [[Double]], h: Double) {
        for b in orientation.indices {
            guard var hold = orientation[b] else { continue }
            let masses = hold.particles.map { p -> Double in
                precondition(inverseMasses[b][p] > 0.0, "a particle of an orientation hold became kinematic")
                return 1.0 / inverseMasses[b][p]
            }
            if masses != hold.masses {
                hold = hold.rebased(at: x0[b], anchors: HandKind.allCases.map { effective($0, body: b) }, masses: masses)
                orientation[b] = hold
                orientationSwitched[b] = true
            }
            if hold.correlation(x0[b]) < OrientationHold.correlationThreshold {
                hold = hold.rebased(at: x0[b], anchors: HandKind.allCases.map { effective($0, body: b) })
                orientation[b] = hold
                orientationSwitched[b] = true
            }
            let step = orientationTargetRate[b] * (t1 - t0)
            pieceOrientation[b] = OrientationPiece(startZ: hold.z(x0[b]), targetStep: step, target: orientationTarget[b] + step, h: h)
        }
    }

    mutating func commitOrientation() {
        for b in orientation.indices {
            if let piece = pieceOrientation[b] { orientationTarget[b] = piece.target }
            committedOrientation[b] = orientation[b]
            committedOrientationTarget[b] = orientationTarget[b]
            orientationSwitched[b] = false
            pieceOrientation[b] = nil
        }
    }
}

extension World {
    /// Settings change (addendum A.2.9): a discrete event; every body's hold is created, merged or removed at once from the
    /// committed state (the next piece start) and booked by that piece.
    mutating func setHandRotation(_ settings: HandRotationSettings) {
        hands.setRotation(settings)
        for b in bodies.indices { refreshOrientation(body: b, renewed: nil) }
        requestSleepWake()
    }

    /// Boundary drag change while running (integration of the boundary drag with P3-A, P3-C1 and P3-D1): the parameters of
    /// `configuration` go to the Kernel of `body` (every body when nil) at once, so the next piece start freezes its BFD
    /// frame and D_w with them (the command order within a frame does not matter, gate W72). The drag is a dissipation
    /// potential that stores nothing (design 5.4), so the change books no switched energy. Invalid values throw
    /// `KernelInputError.invalidParameters` and leave every body unchanged; nil keeps each Kernel's own parameters (no-op).
    mutating func setBoundaryDrag(_ configuration: BoundaryDragConfiguration?, body: Int? = nil) throws {
        guard let configuration else { return }
        var kernels = bodies.map(\.kernel)
        for b in bodies.indices where body == nil || body == b { try configuration.apply(to: &kernels[b]) }
        for b in bodies.indices { bodies[b].kernel = kernels[b] }
        requestSleepWake()
    }

    /// Test-only rotating target of the hold (BM19).
    mutating func setOrientationTargetRate(_ rate: Double, body: Int) {
        hands.setOrientationTargetRate(rate, body: body)
        requestSleepWake()
    }

    mutating func refreshOrientation(body: Int, renewed: HandKind?) {
        let state = bodies[body].kernel.state
        hands.refreshOrientation(body: body, positions: state.positions, inverseMasses: state.inverseMasses, renewed: renewed)
    }

    /// E_OH and, on a trial piece, D_OH of every island body (A.2.6): at most two dense rows along grad theta per body.
    func addOrientationTerms(layout: IslandLayout, positions: [Vec2], to system: inout GlobalEnergySystem) {
        for (k, body) in layout.bodyIndices.enumerated() {
            guard let hold = hands.orientation[body] else { continue }
            let piece = hands.pieceOrientation[body]
            let contribution = hold.contribution(
                positions: positions, offset: layout.particleOffsets[k], dofByParticle: layout.dofByParticle,
                target: piece?.target ?? hands.orientationTarget[body], piece: piece
            )
            system.energy += contribution.energy
            for entry in contribution.baseGradient {
                system.gradient[entry.dof] += entry.value
                system.baseGradient[entry.dof] += entry.value
            }
            for row in contribution.rows {
                for entry in row.jacobian { system.gradient[entry.dof] += row.firstDerivative * entry.value }
                system.lowRankRows.append(row)
            }
        }
    }

    /// Orientation ledger of a solved piece (A.2.7) added to the hand rows: the switched energy E_OH(x0; after) -
    /// E_OH(x0; committed) of a recorded change (creation, merge, removal, rebase), the target work (tau_spring +
    /// tau_damp)(x1) Delta theta_g and the dissipation -tau_damp(x1) (grad theta(x1) . (x1 - x0) - Delta theta_g), which
    /// make grad_x D_OH(x1) . dx = -tau_damp Delta theta_g + D_diss exact. Returns the readings.
    func orientationRecord(x0: [[Vec2]], x1: [[Vec2]], work: inout Double, dissipation: inout Double,
                           bodyIndices: [Int]? = nil) -> [WorldOrientationReading] {
        var readings: [WorldOrientationReading] = []
        for b in bodyIndices ?? Array(bodies.indices) {
            if hands.orientationSwitched[b] {
                let after = hands.orientation[b]?.energy(x0[b], target: hands.orientationTarget[b]) ?? 0.0
                let before = hands.committedOrientation[b]?.energy(x0[b], target: hands.committedOrientationTarget[b]) ?? 0.0
                work += after - before
            }
            guard let hold = hands.orientation[b], let piece = hands.pieceOrientation[b] else { continue }
            let torque = hold.torques(x1[b], target: piece.target, piece: piece)
            let gradient = hold.angleGradient(x1[b])
            var turn = 0.0
            for (k, p) in hold.particles.enumerated() { turn += Vec2.dot(gradient[k], x1[b][p] - x0[b][p]) }
            work += (torque.spring + torque.damping) * piece.targetStep
            dissipation -= torque.damping * (turn - piece.targetStep)
            if configuration.diagnostics.segmentState {
                let angle = hold.angle(x1[b])
                readings.append(WorldOrientationReading(
                    body: b, locking: hold.locking, angle: angle, target: piece.target,
                    delta: OrientationHold.wrappedDifference(hold.z(x1[b]), piece.target), correlation: hold.correlation(x1[b]),
                    springTorque: torque.spring, dampingTorque: torque.damping
                ))
            }
        }
        return readings
    }
}

// MARK: Friction (phase 3 A)

/// One smooth-Coulomb friction frame frozen at a piece start x0 (design A.2), in world identity so that every island of
/// the piece can map it into its own index space: particle k is `indices[k]` of body `owners[k]` (owner >= 0) or node
/// `indices[k]` of external geometry -1-owner. Particle 0 is the source q (coefficient 1), the others the target points
/// (coefficients -beta); s(x) = tangent . Sum_k coefficients[k] (x_k - startPositions[k]). External nodes are prescribed:
/// their start positions are those of W0 and the Newton positions those of W1, so W1 - W0 lands in the constant part.
struct WorldFrictionFrame {
    enum Kind: Equatable {
        case cross
        case external
        case ground
    }

    let kind: Kind
    let owners: [Int]
    let indices: [Int]
    let coefficients: [Double]
    let startPositions: [Vec2]
    let normal: Vec2
    let tangent: Vec2
    let normalForce: Double
    let mu: Double
    /// (source owner, source index, target) with body owners 0..<B, external k as B + k and the ground as B + E; the
    /// frames of a piece are in ascending key order.
    let key: [Int]
}

extension World {
    /// Friction frames of the admitted contacts at the piece start x0 with the external geometry at `frames0` (design A.2):
    /// for every contact direction with an active target within h, lambda_q, n_q and t_q from the net gradient of that
    /// direction's integral at the source q (PP correction included, `FrictionFrame.pointTarget`), beta from the closest
    /// active target edge; the ground frames from the ground barrier. Directions: A -> B and B -> A of body pairs
    /// (`balloonFriction`, kappa_q = mu_AB w_q / (2h)), I(A -> W) and I(W -> A) of every admitted body-external pair and the
    /// ground (`windowFriction`, kappa_q = mu_A w_q / (2h) and mu_A w_q / h). Only admitted pairs have frames: a deferred or
    /// excluded body-external, body-body or ground pair has none (phase 3 C-a states, taken after the piece-start
    /// transitions `advancePairStates`, so a pair admitted at this piece start has frames in this piece). Ordered by
    /// (source owner, source index, target). Empty when both coefficients are 0.
    func frictionFrames(x0: [[Vec2]], external frames0: [ExternalFrame]) -> [WorldFrictionFrame] {
        let muBall = configuration.balloonFriction
        let muWindow = configuration.windowFriction
        if muBall == 0.0 && muWindow == 0.0 { return [] }
        let layout = makeLayout(bodyIndices: Array(bodies.indices), external: frames0)
        let positions = islandPositions(layout: layout, bodyPositions: x0, external: frames0)
        let h0 = SelfContactBarrier.activationDistance
        let bodyCount = bodies.count
        let externalCount = frames0.count
        func identity(_ particle: Int) -> (owner: Int, index: Int) {
            if particle < layout.obstacleNodeOffsets.first ?? layout.particleCount {
                let k = layout.particleOffsets.lastIndex { $0 <= particle }!
                return (layout.bodyIndices[k], particle - layout.particleOffsets[k])
            }
            let k = layout.obstacleNodeOffsets.lastIndex { $0 <= particle }!
            return (-1 - k, particle - layout.obstacleNodeOffsets[k])
        }
        var frames: [WorldFrictionFrame] = []
        func add(_ frame: FrictionFrame?, kind: WorldFrictionFrame.Kind, mu: Double, target: Int) {
            guard let frame else { return }
            let ids = frame.particles.map(identity)
            let source = ids[0]
            frames.append(WorldFrictionFrame(
                kind: kind, owners: ids.map(\.owner), indices: ids.map(\.index), coefficients: frame.coefficients,
                startPositions: frame.startPositions, normal: frame.normal, tangent: frame.tangent,
                normalForce: frame.normalForce, mu: mu,
                key: [source.owner >= 0 ? source.owner : bodyCount - 1 - source.owner, source.index, target]
            ))
        }
        func inside(_ p: Vec2, _ box: (lower: Vec2, upper: Vec2)) -> Bool {
            p.x >= box.lower.x - h0 && p.x <= box.upper.x + h0 && p.y >= box.lower.y - h0 && p.y <= box.upper.y + h0
        }
        let boxes = layout.bodySources.map { Self.bounds($0, positions: positions) }
        if muBall > 0.0 {
            for a in layout.bodyIndices.indices {
                // Only admitted body pairs (phase 3 C-a): an excluded pair is in no energy and not in one island, a deferred
                // pair carries E_sep instead of the barrier (design A.3; the frame layout indexes bodies as the World does).
                for b in layout.bodyIndices.indices where b != a && pairFilter.bodyAdmitted[a][b] && Self.boxesOverlap(boxes[a], boxes[b], margin: h0) {
                    let mu = Self.pairShearModulus(bodies[a].effectiveShearModulusMu2D, bodies[b].effectiveShearModulusMu2D)
                    let shared = sharedNozzlePair(a, b)
                    let reduced: BoundaryIntegratedContact.TargetGraph? = shared ? .init(
                        subsetOf: layout.bodyTargets[b],
                        keeping: layout.bodyTargets[b].edges.indices.filter { !nozzleExclusions[b]!.edges.contains($0) },
                        particleCount: layout.particleCount
                    ) : nil
                    let targetMask = shared ? nozzleExclusions[b]! : nil
                    let sourceMask = shared ? nozzleExclusions[a]! : nil
                    let strict = shared && configuration.sharedNozzleContainment == .knotProtectedCap
                    let withoutKnot: BoundaryIntegratedContact.TargetGraph? = strict ? .init(
                        subsetOf: layout.bodyTargets[b],
                        keeping: layout.bodyTargets[b].edges.indices.filter { !targetMask!.knotEdges.contains($0) },
                        particleCount: layout.particleCount
                    ) : nil
                    let withoutNeck: BoundaryIntegratedContact.TargetGraph? = strict ? .init(
                        subsetOf: layout.bodyTargets[b],
                        keeping: layout.bodyTargets[b].edges.indices.filter {
                            !targetMask!.edges.contains($0) || targetMask!.knotEdges.contains($0)
                        }, particleCount: layout.particleCount
                    ) : nil
                    for (local, q) in layout.bodySources[a].enumerated() where inside(positions[q], boxes[b]) {
                        let vertex = q - layout.particleOffsets[a]
                        let target: BoundaryIntegratedContact.TargetGraph
                        if strict && sourceMask!.knotVertices.contains(vertex)
                            && !sourceMask!.knotRootVertices.contains(vertex) { target = withoutKnot! }
                        else if strict && sourceMask!.vertices.contains(vertex) { target = withoutNeck! }
                        else if shared && sourceMask!.vertices.contains(vertex) { target = reduced! }
                        else { target = layout.bodyTargets[b] }
                        add(FrictionFrame.pointTarget(
                            positions: positions, source: q, kappa: mu * layout.bodySourceWeights[a][local] / (2.0 * h0),
                            target: target
                        ), kind: .cross, mu: muBall, target: b)
                    }
                }
            }
        }
        if muWindow > 0.0 {
            for k in 0..<externalCount {
                let box = Self.bounds(layout.obstacleSources[k], positions: positions)
                for a in layout.bodyIndices.indices where layout.admitted[a][k] && Self.boxesOverlap(boxes[a], box, margin: h0) {
                    guard let sides = externalSides(layout: layout, positions: positions, body: a, obstacle: k, frame: frames0[k]) else { continue }
                    let mu = bodies[a].effectiveShearModulusMu2D
                    if !sides.externalTarget.edges.isEmpty {
                        for (i, q) in sides.sources.enumerated() {
                            add(FrictionFrame.pointTarget(
                                positions: positions, source: q, kappa: mu * sides.weights[i] / (2.0 * h0), target: sides.externalTarget
                            ), kind: .external, mu: muWindow, target: bodyCount + k)
                        }
                    }
                    if !sides.target.edges.isEmpty {
                        let targetBox = Self.bounds(sides.target.edges.flatMap { [$0.a, $0.b] }, positions: positions)
                        for (j, node) in layout.obstacleSources[k].enumerated() where inside(positions[node], targetBox) {
                            add(FrictionFrame.pointTarget(
                                positions: positions, source: node, kappa: mu * frames0[k].weights[j] / (2.0 * h0), target: sides.target
                            ), kind: .external, mu: muWindow, target: a)
                        }
                    }
                }
            }
            if let ground = configuration.ground {
                for a in layout.bodyIndices.indices where pairFilter.groundAdmitted[a] && boxes[a].lower.y - ground.y < h0 {
                    let mu = bodies[a].effectiveShearModulusMu2D
                    for (local, q) in layout.bodySources[a].enumerated() {
                        add(FrictionFrame.ground(
                            positions: positions, source: q, kappa: mu * layout.bodySourceWeights[a][local] / h0, ground: ground
                        ), kind: .ground, mu: muWindow, target: bodyCount + externalCount)
                    }
                }
            }
            for a in layout.bodyIndices.indices {
                for (wall, plane) in wallPlanes[layout.bodyIndices[a]].enumerated() where pairFilter.wallAdmitted[layout.bodyIndices[a]][wall] {
                    let mu = bodies[layout.bodyIndices[a]].effectiveShearModulusMu2D
                    for (local, q) in layout.bodySources[a].enumerated() {
                        add(FrictionFrame.halfPlane(
                            positions: positions, source: q, kappa: mu * layout.bodySourceWeights[a][local] / h0,
                            normal: plane.normal, offset: plane.offset
                        ), kind: .ground, mu: muWindow, target: bodyCount + externalCount + 1 + wall)
                    }
                }
            }
        }
        return frames.sorted { $0.key.lexicographicallyPrecedes($1.key) }
    }

    /// The frames whose bodies belong to `layout`, as friction rows in its index space (a frame joins bodies that are within
    /// h at x0, so they share the piece's island).
    func islandFrictionRows(_ frames: [WorldFrictionFrame], layout: IslandLayout, h: Double) -> [FrictionRow] {
        var rows: [FrictionRow] = []
        for frame in frames {
            var particles: [Int] = []
            var present = 0
            var absent = 0
            for (owner, index) in zip(frame.owners, frame.indices) {
                if owner < 0 {
                    particles.append(layout.obstacleNodeOffsets[-1 - owner] + index)
                } else if let k = layout.bodyIndices.firstIndex(of: owner) {
                    particles.append(layout.particleOffsets[k] + index)
                    present += 1
                } else {
                    absent += 1
                }
            }
            if present == 0 { continue }
            precondition(absent == 0, "a friction frame joins bodies of different islands")
            rows.append(FrictionRow(
                frame: FrictionFrame(
                    particles: particles, coefficients: frame.coefficients, startPositions: frame.startPositions,
                    normal: frame.normal, tangent: frame.tangent, normalForce: frame.normalForce
                ),
                mu: frame.mu, creepSpeed: configuration.frictionCreepSpeed, h: h
            ))
        }
        return rows
    }

    /// Newton tolerance of the slip correction J_q d of every friction row, as a fraction of eps = v_eps h.
    static let frictionCorrectionFraction = 1e-3

    /// Passes of the slip-state prediction in `frictionDirection`.
    static let frictionPredictionPasses = 4

    /// Newton direction with the slip state predicted (a primal active-set step). On the sliding branch (|s| >= eps) the
    /// friction curvature is 0, so the exact Newton step `exact` carries a sliding frame straight through its sticking
    /// well (width eps = v_eps h, curvature 2 mu lambda/eps), and the line search then only accepts steps of order eps:
    /// one well per outer iteration. Here every sliding frame whose predicted slip s + J d enters |s| < eps or changes
    /// sign is modelled on its sticking branch for this step: its term is replaced by the quadratic
    /// Q(s) = mu lambda (eps/3 + s^2/eps) (the stick branch of f0 without its cubic term, Q >= mu lambda f0(|s|), equal at
    /// s = 0), i.e. slope 2 mu lambda s/eps and curvature 2 mu lambda/eps, and the system is solved again; the prediction
    /// is repeated with the new direction (a frame once predicted stays predicted) for at most
    /// `frictionPredictionPasses` passes. Only the direction changes: energy, gradient, line search and acceptance use
    /// the exact potential, and `solveIsland` declares convergence only on an exact direction (`predicted == 0`).
    /// Falls back to `exact` when no frame is predicted or a solve fails.
    func frictionDirection(
        system: GlobalEnergySystem, friction: [FrictionRow], positions: [Vec2], layout: IslandLayout,
        pattern: inout GlobalSparsePattern, exact: [Double], numericSession: SparseNumericFactorSession? = nil
    ) -> (solution: [Double], predicted: Int) {
        struct Sliding {
            let row: Int
            let slip: Double
            let slope: Double
            let jacobian: [GlobalEnergyJacobianEntry]
        }
        var sliding: [Sliding] = []
        for (index, row) in friction.enumerated() {
            let s = row.slip(positions: positions)
            if abs(s) < row.epsilon { continue }
            var jacobian: [GlobalEnergyJacobianEntry] = []
            for (k, particle) in row.frame.particles.enumerated() {
                let base = layout.dofByParticle[particle]
                if base < 0 { continue }
                let value = row.frame.tangent * row.frame.coefficients[k]
                if value.x != 0.0 { jacobian.append(GlobalEnergyJacobianEntry(dof: base, value: value.x)) }
                if value.y != 0.0 { jacobian.append(GlobalEnergyJacobianEntry(dof: base + 1, value: value.y)) }
            }
            if jacobian.isEmpty { continue }
            sliding.append(Sliding(row: index, slip: s, slope: row.mu * row.frame.normalForce * (s > 0.0 ? 1.0 : -1.0), jacobian: jacobian))
        }
        var predicted = Array(repeating: false, count: sliding.count)
        var solution = exact
        var count = 0
        for _ in 0..<World.frictionPredictionPasses {
            var changed = false
            for (k, frame) in sliding.enumerated() where !predicted[k] {
                let next = frame.slip + frame.jacobian.reduce(0.0) { $0 + $1.value * solution[$1.dof] }
                if next * frame.slip <= 0.0 || abs(next) < friction[frame.row].epsilon {
                    predicted[k] = true
                    changed = true
                    count += 1
                }
            }
            if !changed { break }
            var model = system
            for (k, frame) in sliding.enumerated() where predicted[k] {
                let row = friction[frame.row]
                let scale = row.mu * row.frame.normalForce
                let predictedSlope = 2.0 * scale * frame.slip / row.epsilon
                for entry in frame.jacobian {
                    model.baseGradient[entry.dof] -= frame.slope * entry.value
                    model.gradient[entry.dof] += (predictedSlope - frame.slope) * entry.value
                }
                model.lowRankRows.append(GlobalLowRankRow(
                    firstDerivative: predictedSlope, secondDerivative: 2.0 * scale / row.epsilon, jacobian: frame.jacobian
                ))
            }
            guard let linear = Kernel.solveSparsePositiveDefinite(system: model, pattern: &pattern, residualCheck: false,
                bufferedBaseValues: configuration.sparseBaseValuesBuffered,
                baseValuesObserver: configuration.sparseBaseValuesObserver,
                numericSession: numericSession, numericObserver: configuration.sparseNumericObserver, numericSource: .worldFriction) else {
                return (exact, 0)
            }
            solution = linear.solution
        }
        return (solution, count)
    }

    /// Adds D_fric = Sum mu*lambda*f0(|s|) to an island system: energy, the full gradient, the sliding-branch gradient as
    /// base gradient and one Schur row per sticking frame (P3-M: no row where f1' = 0). Returns the row count.
    static func addFriction(_ friction: [FrictionRow], positions: [Vec2], layout: IslandLayout, to system: inout GlobalEnergySystem) -> Int {
        var count = 0
        for row in friction {
            let contribution = row.evaluate(positions: positions, dofByParticle: layout.dofByParticle)
            system.energy += contribution.energy
            for entry in contribution.baseGradient {
                system.gradient[entry.dof] += entry.value
                system.baseGradient[entry.dof] += entry.value
            }
            for lowRank in contribution.rows {
                for entry in lowRank.jacobian { system.gradient[entry.dof] += lowRank.firstDerivative * entry.value }
                system.lowRankRows.append(lowRank)
            }
            count += contribution.rows.count
        }
        return count
    }

    /// frictionDissipation of a piece: Sum mu*lambda*f1(|s(x1)|)*|s(x1)| over its frames at the committed end state with
    /// the external geometry at W1 (the friction force implicit Euler applies times the slip, >= 0).
    func frictionDissipation(_ frames: [WorldFrictionFrame], x1: [[Vec2]], external frames1: [ExternalFrame],
                             h: Double, bodyIndices: [Int]? = nil) -> Double {
        if frames.isEmpty { return 0.0 }
        let selected = bodyIndices ?? Array(bodies.indices)
        let layout = makeLayout(bodyIndices: selected, external: frames1)
        let positions = islandPositions(layout: layout, bodyPositions: selected.map { x1[$0] }, external: frames1)
        return islandFrictionRows(frames, layout: layout, h: h).reduce(0.0) { $0 + $1.dissipation(positions: positions) }
    }

    /// frictionInputWork of a piece: s_q(x1) = J dx_free + c_q with c_q = t . Sum_k coefficients[k] (W1_k - W0_k) over the
    /// prescribed particles (no DOF), so the friction force implicit Euler applies does -frictionDissipation +
    /// Sum_q mu*lambda_q*f1(|s_q|)*sgn(s_q)*c_q on the free DOFs; the second sum is the input of the moving geometry.
    func frictionInputWork(_ frames: [WorldFrictionFrame], x1: [[Vec2]], external frames1: [ExternalFrame],
                           h: Double, bodyIndices: [Int]? = nil) -> Double {
        if frames.isEmpty { return 0.0 }
        let selected = bodyIndices ?? Array(bodies.indices)
        let layout = makeLayout(bodyIndices: selected, external: frames1)
        let positions = islandPositions(layout: layout, bodyPositions: selected.map { x1[$0] }, external: frames1)
        return islandFrictionRows(frames, layout: layout, h: h).reduce(0.0) { total, row in
            var prescribed = Vec2.zero
            for (k, particle) in row.frame.particles.enumerated() where layout.dofByParticle[particle] < 0 {
                prescribed += (positions[particle] - row.frame.startPositions[k]) * row.frame.coefficients[k]
            }
            let c = Vec2.dot(row.frame.tangent, prescribed)
            if c == 0.0 { return total }
            let s = row.slip(positions: positions)
            let sign: Double = s > 0.0 ? 1.0 : (s < 0.0 ? -1.0 : 0.0)
            return total + row.mu * row.frame.normalForce * SmoothCoulomb.f1(abs(s), epsilon: row.epsilon) * sign * c
        }
    }
}

// MARK: Phase 3 C-a layer filter, pair states and the separation potential (design C.2, C.3)

/// Layer of a body (1.x `BalloonLayer`): behind the windows, the window layer, in front of the windows.
enum WorldLayer: Int, Sendable {
    case back
    case normal
    case front
}

/// State of one object pair (design C.2): `excluded` while its filter fails, `deferred` while the filter holds but the
/// pair has not been strictly legal at a piece start, `admitted` in the energy, the CCD and the acceptance check.
enum WorldPairState: String, Sendable {
    case excluded
    case deferred
    case admitted
}

/// A pair of the World: two bodies (a < b), a body and an external geometry (polyline or window), a body and the ground.
enum WorldPairKey: Equatable, Sendable {
    case bodies(Int, Int)
    case external(body: Int, external: Int)
    case ground(body: Int)
    case wall(body: Int, wall: Int)
}

/// One pair transition at a piece start, booked with that piece. `switchedEnergy` is the contact potential the transition
/// switches on (+E_pair(x0) on admission) or removes (-E_pair(x0) when an admitted pair is excluded), 0 otherwise;
/// `separationSwitched` is the separation potential of a body pair switched on when it enters the deferred state
/// (+E_sep(x0)) or removed when it leaves it (-E_sep(x0), 0 at admission, where the domains are disjoint). `block` tells
/// why a pair entering the deferred state is not strictly legal at x0.
struct WorldPairTransition: Equatable, Sendable {
    var time: Double
    var pair: WorldPairKey
    var from: WorldPairState
    var to: WorldPairState
    var block: WorldPairBlock?
    var switchedEnergy: Double
    var separationSwitched: Double
}

/// Filter inputs and pair admissions of the World (design C.3). Filters: two bodies interact while they share a layer and
/// neither is being removed; a body and a window while the body is in the window's layer (a removing body keeps its
/// windows, as in 1.x); a body and a polyline or the ground (the screen-boundary class) while the body is not being
/// removed, whatever its layer. The admissions of body-external pairs stay in `World.pairAdmitted`.
struct WorldPairFilter {
    var layers: [WorldLayer]
    var removing: [Bool]
    /// [a][b], symmetric; the diagonal is unused.
    var bodyAdmitted: [[Bool]]
    var groundAdmitted: [Bool]
    var wallAdmitted: [[Bool]]
    /// Layer and removal commands waiting for the next piece start (a failed piece leaves them waiting).
    var pendingLayers: [WorldLayer?]
    var pendingRemoving: [Bool?]
    /// Every transition in order (body pairs, then body-external pairs, then ground pairs at each piece start).
    var transitions: [WorldPairTransition] = []
    /// Phase 3 H (`windowSeparation`): E_sep that windows inserted since the last committed piece switched on at the
    /// committed state, booked as `separationAdmission` by the next piece start.
    var insertedSeparation = 0.0

    init(layers: [WorldLayer], wallCount: Int = 0) {
        self.layers = layers
        removing = Array(repeating: false, count: layers.count)
        bodyAdmitted = layers.indices.map { a in layers.indices.map { b in layers[a] == layers[b] } }
        groundAdmitted = Array(repeating: true, count: layers.count)
        wallAdmitted = Array(repeating: Array(repeating: true, count: wallCount), count: layers.count)
        pendingLayers = Array(repeating: nil, count: layers.count)
        pendingRemoving = Array(repeating: nil, count: layers.count)
    }
}

/// Pair transitions of one piece start (`World.advancePairStates`), filled into its diagnostic.
struct WorldPairTransitionRecord {
    var transitions: [WorldPairTransition] = []
    /// Body-external admissions in the phase-2 event form (`WorldSegmentDiagnostic.pairAdmissions`).
    var externalAdmissions: [WorldPairEvent] = []
    /// Admission energy of body-body and ground pairs (the body-external ones are in `externalAdmissions`).
    var admissionEnergy = 0.0
    var releaseEnergy = 0.0
    var separationAdmission = 0.0
    var separationRelease = 0.0

    func apply(to diagnostic: inout WorldSegmentDiagnostic, world: World) {
        diagnostic.pairTransitions = transitions
        diagnostic.releaseEnergy = releaseEnergy
        diagnostic.separationAdmission = separationAdmission
        diagnostic.separationRelease = separationRelease
        diagnostic.layers = world.pairFilter.layers
        diagnostic.deferredBodyPairs = world.deferredBodyPairs.count
        diagnostic.separationEnergy = world.configuration.diagnostics.segmentState
            ? world.separationEnergy(positions: world.bodies.map(\.kernel.state.positions)) : .nan
    }
}

struct WorldIslandPairSwitchRow {
    var admission = 0.0
    var release = 0.0
    var separationAdmission = 0.0
    var separationRelease = 0.0
}

extension World {
    // MARK: Filters and states

    /// Piece-start pair switches assigned once to N4 islands. A body pair crossing island boundaries is attributed to
    /// the later island in the deterministic ascending group order, as with stored-potential prefix differences.
    static func pairSwitchesByIslands(_ transitions: [WorldPairTransition], groups: [[Int]]) -> [WorldIslandPairSwitchRow]? {
        var rows = Array(repeating: WorldIslandPairSwitchRow(), count: groups.count)
        for event in transitions {
            let bodies: [Int]
            switch event.pair {
            case let .bodies(a, b): bodies = [a, b]
            case let .external(body, _), let .ground(body), let .wall(body, _): bodies = [body]
            }
            let owners = bodies.compactMap { body in groups.firstIndex(where: { $0.contains(body) }) }
            guard owners.count == bodies.count, let row = owners.max() else { return nil }
            if event.switchedEnergy >= 0.0 { rows[row].admission += event.switchedEnergy }
            else { rows[row].release += event.switchedEnergy }
            if event.separationSwitched >= 0.0 { rows[row].separationAdmission += event.separationSwitched }
            else { rows[row].separationRelease += event.separationSwitched }
        }
        return rows
    }

    /// Queue one Q79 body-window deferral for a retry ending at `until`. Only a currently admitted real window can be
    /// selected; static polylines, screen walls and already deferred pairs are rejected. No state changes before commit.
    @discardableResult
    mutating func queueWindowDeferral(body: Int, window: Int, until: Double) -> Bool {
        guard bodies.indices.contains(body), configuration.windows.indices.contains(window),
              until.isFinite, until > time else { return false }
        let external = configuration.obstacles.count + window
        guard pairAdmitted[body][external], externalPairFilter(body: body, external: external, pairFilter),
              !windowDeferrals.contains(where: { $0.body == body && $0.external == external && $0.until > time })
        else { return false }
        windowDeferrals.append(WorldWindowDeferral(body: body, external: external, until: until))
        requestSleepWake()
        return true
    }

    /// Q83 F3 selector for the final F2 piece only. Every returned pair was admitted and strictly legal at this
    /// piece's start, belongs to a frozen island, and becomes illegal at the frozen end or on the frozen swept path.
    func frozenWindowIngressPair(_ record: WorldFrozenSegment, h: Double) -> (body: Int, window: Int)? {
        guard configuration.productIslandCommit, !record.failedIslands.isEmpty else { return nil }
        let frozenBodies = Set(record.failedIslands.flatMap { $0 })
        let positions = bodies.map(\.kernel.state.positions)
        let intervals = configuration.windows.map { $0.interval(at: time + 0.5 * h) }
        let start = externalFrames(offsets: obstacleOffsets, time: time, intervals: intervals)
        let end = externalFrames(offsets: configuration.obstacles.map { $0.offset(at: time + h) },
                                 time: time + h, intervals: intervals)
        // A queued deferral takes effect only in the retried segment. Until then pairAdmitted still describes the
        // committed start. Exclude those provisional pairs in this selector's CCD copy, or the earliest swept event
        // can repeatedly name the first queued window and hide a second window with legal endpoints.
        var sweep = self
        for queued in windowDeferrals where queued.until > time && bodies.indices.contains(queued.body)
            && sweep.pairAdmitted[queued.body].indices.contains(queued.external) {
            sweep.pairAdmitted[queued.body][queued.external] = false
        }
        for b in frozenBodies.sorted() {
            let crossing = sweep.pathViolation(x0: positions, x: positions, from: start, to: end,
                                               bodyIndices: [b])?.event
            let crossedPair = crossing.flatMap { event -> (body: Int, external: Int)? in
                if event.pointOwner == b && event.edgeOwner < 0 && event.edgeOwner != Int.min {
                    return (b, -1 - event.edgeOwner)
                }
                if event.edgeOwner == b && event.pointOwner < 0 && event.pointOwner != Int.min {
                    return (b, -1 - event.pointOwner)
                }
                return nil
            }
            for window in configuration.windows.indices {
                let external = configuration.obstacles.count + window
                guard pairAdmitted[b][external], externalPairFilter(body: b, external: external, pairFilter),
                      !windowDeferrals.contains(where: { $0.body == b && $0.external == external && $0.until > time }),
                      pairBlock(body: b, external: external, positions: positions, frames: start).block == nil else { continue }
                if pairBlock(body: b, external: external, positions: positions, frames: end).block != nil
                    || crossedPair?.external == external {
                    return (b, window)
                }
            }
        }
        return nil
    }

    func bodyPairFilter(_ a: Int, _ b: Int, _ filter: WorldPairFilter) -> Bool {
        filter.layers[a] == filter.layers[b] && !filter.removing[a] && !filter.removing[b]
    }

    func externalPairFilter(body b: Int, external k: Int, _ filter: WorldPairFilter) -> Bool {
        if k < configuration.obstacles.count { return !filter.removing[b] }
        let window = configuration.windows[k - configuration.obstacles.count]
        return window.blocksAllBalloonLayers || filter.layers[b] == window.layer
    }

    func groundPairFilter(body b: Int, _ filter: WorldPairFilter) -> Bool { !filter.removing[b] }

    func wallPairFilter(body b: Int, _ filter: WorldPairFilter) -> Bool { !filter.removing[b] }

    private static func state(filter: Bool, admitted: Bool) -> WorldPairState {
        admitted ? .admitted : (filter ? .deferred : .excluded)
    }

    func pairState(_ a: Int, _ b: Int) -> WorldPairState {
        Self.state(filter: bodyPairFilter(a, b, pairFilter), admitted: pairFilter.bodyAdmitted[a][b])
    }

    func pairState(body b: Int, external k: Int) -> WorldPairState {
        Self.state(filter: externalPairFilter(body: b, external: k, pairFilter), admitted: pairAdmitted[b][k])
    }

    func groundPairState(body b: Int) -> WorldPairState {
        Self.state(filter: groundPairFilter(body: b, pairFilter), admitted: pairFilter.groundAdmitted[b])
    }

    func wallPairState(body b: Int, wall: Int) -> WorldPairState {
        Self.state(filter: wallPairFilter(body: b, pairFilter), admitted: pairFilter.wallAdmitted[b][wall])
    }

    var layers: [WorldLayer] { pairFilter.layers }

    /// Deferred body pairs (a < b) in ascending order.
    var deferredBodyPairs: [(Int, Int)] {
        var pairs: [(Int, Int)] = []
        for a in bodies.indices {
            for b in bodies.indices where b > a && !pairFilter.bodyAdmitted[a][b] && bodyPairFilter(a, b, pairFilter) { pairs.append((a, b)) }
        }
        return pairs
    }

    var deferredExternalPairs: Int {
        bodies.indices.reduce(0) { total, b in
            total + (0..<externalCount).filter { !pairAdmitted[b][$0] && externalPairFilter(body: b, external: $0, pairFilter) }.count
        }
    }

    // MARK: Commands (the one transition interface; P3-H retreat and P3-G connections issue the same commands)

    /// Layer command: takes effect at the next piece start together with the pair transitions it causes, and is committed
    /// with that piece (a failed piece leaves it waiting), so a snapshot never shows a layer with the other layer's pairs.
    mutating func setLayer(_ layer: WorldLayer, body: Int) {
        pairFilter.pendingLayers[body] = layer
        requestSleepWake()
    }

    /// Temporary grab-layer promotion keeps existing retreat causes, including queued zero-time commands.
    /// It changes only their layer arguments; pair admission still commits through the normal piece-start path.
    mutating func setGrabPromotedLayer(_ layer: WorldLayer, body: Int) {
        setLayer(layer, body: body)
        retreat.commands[body] = retreat.commands[body].map { command in
            switch command {
            case .reset: return .reset(layer: P3RetreatLayer(layer))
            case .registerSpawnedBehind: return .registerSpawnedBehind(layer: P3RetreatLayer(layer))
            case .registerManualOnce: return .registerManualOnce(layer: P3RetreatLayer(layer))
            case .disable: return .disable
            }
        }
    }

    /// Removal command (1.x `isRemoving`), taking effect like `setLayer`.
    mutating func setRemoving(_ removing: Bool, body: Int) {
        pairFilter.pendingRemoving[body] = removing
        requestSleepWake()
    }

    // MARK: Strict legality of a body pair

    /// First reason the body pair (a, b) is not strictly legal at `positions` (boundary intersection, a boundary vertex of
    /// one in the other's material: containment; a body inside the other's hole is legal), or nil with E_AB there
    /// (infinite: touching).
    func bodyPairBlock(_ a: Int, _ b: Int, positions: [[Vec2]]) -> (block: WorldPairBlock?, energy: Double?) {
        if bodyPairIntersects(a, b, positions: positions) { return (.boundariesIntersect, nil) }
        if bodyContainsNonexemptVertex(source: a, target: b, positions: positions)
            || bodyContainsNonexemptVertex(source: b, target: a, positions: positions) {
            return (.materialContainment, nil)
        }
        let energy = bodyPairEnergy(a, b, positions: positions)
        return energy.isFinite ? (nil, energy) : (.touching, nil)
    }

    /// E_AB of bodies a and b at `positions` (whether or not the pair is admitted).
    func bodyPairEnergy(_ a: Int, _ b: Int, positions: [[Vec2]]) -> Double {
        let layout = makeLayout(bodyIndices: [a, b], external: [])
        let island = islandPositions(layout: layout, bodyPositions: [positions[a], positions[b]], external: [])
        return crossContact(layout: layout, positions: island, first: 0, second: 1).energy
    }

    /// E_ground of body b at `positions` (whether or not the pair is admitted); infinite at or below the ground.
    func groundPairEnergy(_ b: Int, positions: [[Vec2]]) -> Double {
        guard let ground = configuration.ground else { return 0.0 }
        let layout = makeLayout(bodyIndices: [b], external: [])
        let island = islandPositions(layout: layout, bodyPositions: [positions[b]], external: [])
        return groundContact(layout: layout, positions: island, body: 0, ground: ground).energy
    }

    func wallPairEnergy(_ b: Int, wall: Int, positions: [[Vec2]]) -> Double {
        let layout = makeLayout(bodyIndices: [b], external: [])
        let island = islandPositions(layout: layout, bodyPositions: [positions[b]], external: [])
        return halfPlaneContact(layout: layout, positions: island, body: 0, plane: wallPlanes[b][wall]).energy
    }

    // MARK: Separation potential of deferred body pairs

    /// E_sep = P_sep Hub(A_ov; A_c) of the pair (a, b): P_sep = F_sep / l_ref with l_ref = 2 sqrt(A_normal / pi) of the
    /// smaller body (A_normal: its normal reference area), F_sep = 0.1 N, A_c = 1 cm^2 (P3ContactMath defaults).
    func separationPotential(_ a: Int, _ b: Int) -> SeparationPotential {
        SeparationPotential(
            pressure: SeparationPotential.pressure(normalAreas: [bodies[a].kernel.reference.fillCurve.normalArea, bodies[b].kernel.reference.fillCurve.normalArea]),
            saturationArea: SeparationPotential.defaultSaturationArea
        )
    }

    /// E_sep of every deferred body pair of the island, in the island index space (local pairs ascending): A_ov is the
    /// overlap of the two material domains (outer rings minus holes) with its exact vertex Jacobian (P3ContactMath
    /// `PolygonOverlapMath`); the quadratic segment gives one Schur row on grad A_ov, the linear segment only the gradient
    /// (design C.2 drops the Hessian of A_ov itself). It enters no CCD and no acceptance check.
    func separationContributions(layout: IslandLayout, positions: [Vec2]) -> [P3Contribution] {
        var terms: [P3Contribution] = []
        for first in layout.bodyIndices.indices {
            for second in layout.bodyIndices.indices where second > first {
                let a = layout.bodyIndices[first], b = layout.bodyIndices[second]
                guard !pairFilter.bodyAdmitted[a][b] && bodyPairFilter(a, b, pairFilter) else { continue }
                let overlap = PolygonOverlapMath.overlap(positions: positions, first: layout.bodyRings[first], second: layout.bodyRings[second])
                if overlap.area <= 0.0 { continue }
                terms.append(separationPotential(a, b).evaluate(overlap: overlap, dofByParticle: layout.dofByParticle))
            }
        }
        // Phase 3 H: deferred body-window pairs (`windowSeparation`) and the separation drive of the piece being solved.
        if configuration.windowSeparation {
            for local in layout.bodyIndices.indices {
                for k in windowSeparationPairs(body: layout.bodyIndices[local]) {
                    let overlap = PolygonOverlapMath.overlap(positions: positions, first: layout.bodyRings[local], second: [Ring(indices: layout.obstacleCornerNodes[k], role: .outer)])
                    if overlap.area <= 0.0 { continue }
                    terms.append(windowSeparationPotential(body: layout.bodyIndices[local]).evaluate(overlap: overlap, dofByParticle: layout.dofByParticle))
                }
            }
        }
        for term in pieceDrives {
            guard let first = layout.bodyIndices.firstIndex(of: term.a), let second = layout.bodyIndices.firstIndex(of: term.b) else { continue }
            terms.append(term.evaluate(positions: positions, offsetA: layout.particleOffsets[first], offsetB: layout.particleOffsets[second], dofByParticle: layout.dofByParticle))
        }
        return terms
    }

    func addSeparationTerms(layout: IslandLayout, positions: [Vec2], to system: inout GlobalEnergySystem) {
        for contribution in separationContributions(layout: layout, positions: positions) {
            system.energy += contribution.energy
            for entry in contribution.baseGradient {
                system.gradient[entry.dof] += entry.value
                system.baseGradient[entry.dof] += entry.value
            }
            for row in contribution.rows {
                for entry in row.jacobian { system.gradient[entry.dof] += row.firstDerivative * entry.value }
                system.lowRankRows.append(row)
            }
        }
    }

    /// E_sep of the deferred pair (a, b) at `positions` (0 when the material domains do not overlap).
    func separationEnergy(_ a: Int, _ b: Int, positions: [[Vec2]]) -> Double {
        let layout = makeLayout(bodyIndices: [a, b], external: [])
        let island = islandPositions(layout: layout, bodyPositions: [positions[a], positions[b]], external: [])
        let overlap = PolygonOverlapMath.overlap(positions: island, first: layout.bodyRings[0], second: layout.bodyRings[1])
        return overlap.area > 0.0 ? separationPotential(a, b).energy(area: overlap.area) : 0.0
    }

    /// Sum of E_sep over the deferred body pairs at `positions` (with `windowSeparation`, also the deferred body-window
    /// pairs at the committed frames).
    func separationEnergy(positions: [[Vec2]]) -> Double {
        let bodyPairs = deferredBodyPairs.reduce(0.0) { $0 + separationEnergy($1.0, $1.1, positions: positions) }
        guard configuration.windowSeparation else { return bodyPairs }
        let frames = committedExternal
        return bodies.indices.reduce(bodyPairs) { total, b in
            windowSeparationPairs(body: b).reduce(total) { $0 + windowSeparationEnergy(body: b, external: $1, positions: positions, frames: frames) }
        }
    }

    // MARK: CCD pair filter

    /// Owner-pair filter of the CCD edge list of `layout` (owners: local body index, or -1-k for polyline k): only admitted
    /// body pairs and admitted body-polyline pairs are tested. Nil when every such pair of the island is admitted, so the
    /// CCD is then the unfiltered one (bitwise the phase-2 path). Window CCD lists filter their own pairs.
    func ccdOwnerFilter(layout: IslandLayout) -> ((Int, Int) -> Bool)? {
        let bodyIndices = layout.bodyIndices
        let polylines = configuration.obstacles.count
        let allAdmitted = bodyIndices.allSatisfy { a in
            bodyIndices.allSatisfy { b in a == b || pairFilter.bodyAdmitted[a][b] } && (0..<polylines).allSatisfy { pairAdmitted[a][$0] }
        }
        if allAdmitted { return nil }
        let bodyAdmitted = pairFilter.bodyAdmitted
        let externalAdmitted = pairAdmitted
        return { first, second in
            if first >= 0 && second >= 0 { return bodyAdmitted[bodyIndices[first]][bodyIndices[second]] }
            let (owner, external) = first >= 0 ? (first, second) : (second, first)
            return externalAdmitted[bodyIndices[owner]][-1 - external]
        }
    }

    func ccdNozzleFilter(layout: IslandLayout) -> ((Int, Int) -> Bool)? {
        guard layout.bodyIndices.contains(where: { sharedNozzleGroup[$0] != nil }) else { return nil }
        let owners = layout.ccdOwners
        let excluded = layout.ccdNozzleExcluded
        let knot = layout.ccdNozzleKnot
        let groups = layout.bodyIndices.map { sharedNozzleGroup[$0] }
        let strict = configuration.sharedNozzleContainment == .knotProtectedCap
        return { first, second in
            let a = owners[first], b = owners[second]
            let sharedExcluded = a >= 0 && b >= 0 && a != b && groups[a] != nil && groups[a] == groups[b]
                && excluded[first] && excluded[second]
            return !sharedExcluded || (strict && knot[first] != knot[second])
        }
    }

    // MARK: Transitions at a piece start

    /// Applies the waiting filter commands on the trial and moves every pair to its new state at the piece start x0, in
    /// the fixed order body pairs (a < b ascending), body-external pairs (body, then external ascending), ground pairs
    /// (body ascending):
    /// - admitted -> excluded: the pair's potential leaves at once, -E_pair(x0) is booked as `releaseEnergy`;
    /// - deferred -> excluded: a body pair's E_sep(x0) leaves, booked as `separationRelease`;
    /// - excluded -> deferred: recorded with the reason it is not strictly legal at x0, if so; a body pair's E_sep(x0) is
    ///   switched on and booked as `separationAdmission` (the same switch rule as `admissionEnergy`);
    /// - deferred -> admitted when strictly legal at x0 (boundaries apart, no material containment, finite E_pair): the
    ///   potential switched on is booked as `admissionEnergy`, a body pair's E_sep(x0) (0 there) as `separationRelease`.
    /// Positions and velocities are not touched: only forces jump.
    mutating func advancePairStates(x0: [[Vec2]], frames: [ExternalFrame]) -> WorldPairTransitionRecord {
        windowDeferrals.removeAll { $0.until <= time }
        let before = pairFilter
        for b in bodies.indices {
            if let layer = pairFilter.pendingLayers[b] { pairFilter.layers[b] = layer }
            if let removing = pairFilter.pendingRemoving[b] { pairFilter.removing[b] = removing }
            pairFilter.pendingLayers[b] = nil
            pairFilter.pendingRemoving[b] = nil
        }
        var record = WorldPairTransitionRecord()
        func add(_ pair: WorldPairKey, _ from: WorldPairState, _ to: WorldPairState, block: WorldPairBlock? = nil, switched: Double = 0.0, separation: Double = 0.0) {
            record.transitions.append(WorldPairTransition(time: time, pair: pair, from: from, to: to, block: block, switchedEnergy: switched, separationSwitched: separation))
        }
        for a in bodies.indices {
            for b in bodies.indices where b > a {
                let old = Self.state(filter: bodyPairFilter(a, b, before), admitted: before.bodyAdmitted[a][b])
                if !bodyPairFilter(a, b, pairFilter) {
                    switch old {
                    case .admitted:
                        let energy = bodyPairEnergy(a, b, positions: x0)
                        record.releaseEnergy -= energy
                        add(.bodies(a, b), old, .excluded, switched: -energy)
                    case .deferred:
                        let energy = separationEnergy(a, b, positions: x0)
                        record.separationRelease -= energy
                        add(.bodies(a, b), old, .excluded, separation: -energy)
                    case .excluded:
                        break
                    }
                    pairFilter.bodyAdmitted[a][b] = false
                    pairFilter.bodyAdmitted[b][a] = false
                    continue
                }
                if old == .admitted { continue }
                let check = bodyPairBlock(a, b, positions: x0)
                let separation = separationEnergy(a, b, positions: x0)
                if old == .excluded {
                    record.separationAdmission += separation
                    add(.bodies(a, b), .excluded, .deferred, block: check.block, separation: separation)
                }
                guard check.block == nil, let energy = check.energy else { continue }
                record.admissionEnergy += energy
                record.separationRelease -= separation
                pairFilter.bodyAdmitted[a][b] = true
                pairFilter.bodyAdmitted[b][a] = true
                add(.bodies(a, b), .deferred, .admitted, switched: energy, separation: -separation)
            }
        }
        for b in bodies.indices {
            for k in 0..<externalCount {
                let old = Self.state(filter: externalPairFilter(body: b, external: k, before), admitted: pairAdmitted[b][k])
                // Phase 3 H: with `windowSeparation` a window pair carries E_sep while deferred, booked like a body pair's.
                let separates = configuration.windowSeparation && k >= configuration.obstacles.count
                if !externalPairFilter(body: b, external: k, pairFilter) {
                    if old == .admitted {
                        let layout = makeLayout(bodyIndices: [b], external: frames)
                        let island = islandPositions(layout: layout, bodyPositions: [x0[b]], external: frames)
                        let energy = externalContact(layout: layout, positions: island, body: 0, obstacle: k, external: frames).energy
                        record.releaseEnergy -= energy
                        add(.external(body: b, external: k), old, .excluded, switched: -energy)
                    } else if old == .deferred {
                        let separation = separates ? windowSeparationEnergy(body: b, external: k, positions: x0, frames: frames) : 0.0
                        record.separationRelease -= separation
                        add(.external(body: b, external: k), old, .excluded, separation: -separation)
                    }
                    pairAdmitted[b][k] = false
                    continue
                }
                if windowDeferrals.contains(where: { $0.body == b && $0.external == k && $0.until > time }) {
                    let separation = separates ? windowSeparationEnergy(body: b, external: k, positions: x0, frames: frames) : 0.0
                    if old == .admitted {
                        let layout = makeLayout(bodyIndices: [b], external: frames)
                        let island = islandPositions(layout: layout, bodyPositions: [x0[b]], external: frames)
                        let energy = externalContact(layout: layout, positions: island, body: 0, obstacle: k, external: frames).energy
                        record.releaseEnergy -= energy
                        record.separationAdmission += separation
                        pairAdmitted[b][k] = false
                        add(.external(body: b, external: k), .admitted, .deferred,
                            switched: -energy, separation: separation)
                        pairEvents.append(WorldPairEvent(time: time, body: b, external: k,
                                                         admitted: false, block: nil, energy: energy))
                    } else if old == .excluded {
                        let check = pairBlock(body: b, external: k, positions: x0, frames: frames)
                        record.separationAdmission += separation
                        add(.external(body: b, external: k), .excluded, .deferred,
                            block: check.block, separation: separation)
                        pairEvents.append(WorldPairEvent(time: time, body: b, external: k,
                                                         admitted: false, block: check.block, energy: check.energy))
                    }
                    continue
                }
                if old == .admitted { continue }
                let check = pairBlock(body: b, external: k, positions: x0, frames: frames)
                let separation = separates ? windowSeparationEnergy(body: b, external: k, positions: x0, frames: frames) : 0.0
                if old == .excluded {
                    record.separationAdmission += separation
                    add(.external(body: b, external: k), .excluded, .deferred, block: check.block, separation: separation)
                    pairEvents.append(WorldPairEvent(time: time, body: b, external: k, admitted: false, block: check.block, energy: check.energy))
                }
                guard check.block == nil else { continue }
                pairAdmitted[b][k] = true
                let event = WorldPairEvent(time: time, body: b, external: k, admitted: true, block: nil, energy: check.energy)
                record.externalAdmissions.append(event)
                pairEvents.append(event)
                if separates { record.separationRelease -= separation }
                add(.external(body: b, external: k), .deferred, .admitted, switched: check.energy ?? 0.0, separation: separates ? -separation : 0.0)
            }
        }
        if configuration.ground != nil {
            for b in bodies.indices {
                let old = Self.state(filter: groundPairFilter(body: b, before), admitted: before.groundAdmitted[b])
                if !groundPairFilter(body: b, pairFilter) {
                    if old == .admitted {
                        let energy = groundPairEnergy(b, positions: x0)
                        record.releaseEnergy -= energy
                        add(.ground(body: b), old, .excluded, switched: -energy)
                    } else if old == .deferred {
                        add(.ground(body: b), old, .excluded)
                    }
                    pairFilter.groundAdmitted[b] = false
                    continue
                }
                if old == .admitted { continue }
                let below = x0[b].contains { $0.y <= configuration.ground!.y }
                let energy = below ? Double.infinity : groundPairEnergy(b, positions: x0)
                let block: WorldPairBlock? = below ? .bodyInsideObstacle : (energy.isFinite ? nil : .touching)
                if old == .excluded { add(.ground(body: b), .excluded, .deferred, block: block) }
                guard block == nil else { continue }
                record.admissionEnergy += energy
                pairFilter.groundAdmitted[b] = true
                add(.ground(body: b), .deferred, .admitted, switched: energy)
            }
        }
        for b in bodies.indices {
            for (wall, plane) in wallPlanes[b].enumerated() {
                let old = Self.state(filter: wallPairFilter(body: b, before), admitted: before.wallAdmitted[b][wall])
                if !wallPairFilter(body: b, pairFilter) {
                    if old == .admitted {
                        let energy = wallPairEnergy(b, wall: wall, positions: x0)
                        record.releaseEnergy -= energy
                        add(.wall(body: b, wall: wall), old, .excluded, switched: -energy)
                    } else if old == .deferred {
                        add(.wall(body: b, wall: wall), old, .excluded)
                    }
                    pairFilter.wallAdmitted[b][wall] = false
                    continue
                }
                if old == .admitted { continue }
                let outside = x0[b].contains { Vec2.dot(plane.normal, $0) <= plane.offset }
                let energy = outside ? Double.infinity : wallPairEnergy(b, wall: wall, positions: x0)
                let block: WorldPairBlock? = outside ? .bodyInsideObstacle : (energy.isFinite ? nil : .touching)
                if old == .excluded { add(.wall(body: b, wall: wall), .excluded, .deferred, block: block) }
                guard block == nil else { continue }
                record.admissionEnergy += energy
                pairFilter.wallAdmitted[b][wall] = true
                add(.wall(body: b, wall: wall), .deferred, .admitted, switched: energy)
            }
        }
        // Phase 3 H: E_sep switched on by windows inserted since the last committed piece (`insertWindow`).
        if pairFilter.insertedSeparation != 0.0 {
            record.separationAdmission += pairFilter.insertedSeparation
            pairFilter.insertedSeparation = 0.0
        }
        pendingInsertedWindows = []
        pairFilter.transitions.append(contentsOf: record.transitions)
        return record
    }
}

// MARK: Phase 3 D1 single-cell gas (design D.2, D.3; data and pure functions in WorldGas.swift)

extension World {
    /// Gas settings (1.x `PhysicsSettings` gas fields). The ambient enters the fill maps, so it changes only before the
    /// first registration (environment channels are P3-E1).
    mutating func setGasSettings(_ settings: WorldGasSettings) {
        precondition(gas.isEmpty || (settings.ambientPressure == gas.settings.ambientPressure && settings.ambientDensity == gas.settings.ambientDensity),
                     "the ambient of the gas maps is fixed once a body is registered")
        precondition(environment == nil || (settings.ambientPressure == gas.settings.ambientPressure && settings.ambientDensity == gas.settings.ambientDensity),
                     "change an enabled environment through setEnvironment")
        gas.settings = settings
        requestSleepWake()
    }

    /// Registers `body` as a gas body with the committed moles n = N(fill; V_L) of its committed fill (softness 50, the
    /// settings' ambient, the liquid volume V_L that the gas does not fill). Until its first gas input the body keeps its
    /// committed fill and masses (bypass, GS1a); `molePath` switches the n and Phi path on at once (GS1b). The Q24 untie
    /// arm starts armed only at or above 1% of the standard amounts (a body registered empty does not untie at once).
    /// `standardRatio` is the archive restore (design D.2 `restoreBalloon(fill:)`, 1.x `spawn(restore:)`): the snapshot
    /// `fillRatio` gives n = fillRatio n_std of the fixed standard, the Kernel fill becomes Phi(n) and the body is on the
    /// mole path at once (its masses follow M(n) from the first piece; placing the restored body is P3-C1). A body with a
    /// fill command still pending or laid out cannot be registered (its fill would leave Phi(n) on the bypass), and a wet
    /// body must start at or above the liquid fill f_L.
    /// P3-E1: `knotThickness` is kappa_knot of the per-particle latex distribution (design E.2); a value other than 1 puts
    /// the body on the per-particle mass path at once and sets its Kernel masses to the per-particle M(n) of the
    /// registration (an initialization: velocities kept, nothing booked). `perParticle` takes the per-particle path with
    /// kappa_knot = 1 (gate E1: the same masses as the uniform 270 scaling up to rounding). The content species is
    /// `WorldGas.nextSpecies` (air unless `setNextGas`).
    mutating func registerGas(body: Int, registration: WorldGasRegistration, tied: Bool = true, molePath: Bool = false, liquidVolume: Double = 0.0,
                              standardRatio: Double? = nil, knotThickness: Double = 1.0, perParticle: Bool = false) {
        precondition(liquidVolume >= 0.0 && liquidVolume.isFinite, "liquid volume must be finite and nonnegative")
        precondition(inputs.pendingFills[body] == nil && !inputs.fillRates[body].pieces.contains { $0.end > inputTime && $0.rate != 0.0 },
                     "register a gas body only without a pending or scheduled fill command (body \(body))")
        if gas.cells.isEmpty {
            gas.cells = Array(repeating: nil, count: bodies.count)
            gas.channels = Array(repeating: GasRateChannel(), count: bodies.count)
        }
        let map = P3FillMap(response: registration.response, softness: 50.0, ambientPressure: gas.settings.ambientPressure, liquidVolume: liquidVolume)
        let moles: Double
        if let standardRatio {
            precondition(standardRatio.isFinite && standardRatio > 0.0, "a restored gas body has a positive finite fillRatio")
            moles = standardRatio * registration.standardMoles
            bodies[body].kernel.setFill(map.fill(forMoles: moles))
            bodies[body].kernel.updateActiveInflationReference(mode: configuration.inflationReferenceMode)
            inputStartFills[body] = bodies[body].kernel.fill
        } else {
            precondition(bodies[body].kernel.fill >= map.liquidFill, "a wet gas body registers at or above the liquid fill f_L = \(map.liquidFill) (body \(body))")
            moles = map.moles(atFill: bodies[body].kernel.fill)
        }
        precondition(moles.isFinite && moles > 0.0, "a gas body starts with positive finite moles")
        let kernel = bodies[body].kernel
        gas.cells[body] = WorldGasCell(
            registration: registration, map: map, moles: moles, liquidVolume: liquidVolume, tied: tied,
            untieArmed: moles >= WorldGasSettings.untieFraction * registration.standardMoles
                || liquidVolume >= WorldGasSettings.untieFraction * registration.standardVolume, onMolePath: molePath || standardRatio != nil,
            inertialMass: HandAnchor.inertialMass(kernel), weightRatio: bodies[body].weightRatio, initialMoles: moles
        )
        gas.cells[body]!.baseAirDrag = kernel.parameters.airDragCoefficient
        // Kernel's 270 coefficient is constructed for standard air. Registration may occur after the environment has
        // already changed (including water or vacuum), so the current ambient is not the coefficient's reference density.
        gas.cells[body]!.referenceDensity = WorldGasConstants.standardAirDensity
        gas.cells[body]!.mixture = WorldGasMixture(species: gas.nextSpecies, moles: moles)
        if gas.nextSpecies != .air {
            gas.cells[body]!.onMolePath = true
        }
        if knotThickness != 1.0 || perParticle {
            var cell = gas.cells[body]!
            let distribution = WorldMassDistribution(kernel: kernel, nozzleVertices: registration.nozzleVertices, knotThickness: knotThickness)
            cell.distribution = distribution
            cell.onMolePath = true
            if knotThickness != 1.0 {
                let parts = cell.massParts(moles: moles, ambientDensity: gas.settings.ambientDensity,
                                           frozenMix: softness[body].frozenMix, snapshotRegionVolume: softness[body].snapshotRegionVolume)
                let masses = distribution.masses(latex: parts.latex, content: parts.content, displaced: parts.displaced, added: parts.added)
                var state = bodies[body].kernel.state
                for i in state.inverseMasses.indices where state.inverseMasses[i] > 0.0 { state.inverseMasses[i] = 1.0 / masses.inertial[i] }
                bodies[body].kernel.state = state
                cell.inertialMass = HandAnchor.inertialMass(bodies[body].kernel)
                cell.weightRatios = zip(masses.weight, masses.inertial).map { $0 / $1 }
                cell.weightRatio = masses.weight.reduce(0.0, +) / masses.inertial.reduce(0.0, +)
            }
            gas.cells[body] = cell
        }
        populateSoftnessGasSnapshot(body: body)
        requestSleepWake()
    }

    // MARK: Gas commands (1.x GasNetwork and PhysicsWorld.inflate, design D.2 table; every command arrives at inputTime)

    private mutating func gasCommandCell(_ body: Int) -> WorldGasCell {
        guard let cell = gas.cell(body) else { preconditionFailure("body \(body) has no gas registration") }
        return cell
    }

    /// 1.x `PhysicsWorld.inflate`: an inflating command ties an open nozzle first when `autoTieOnInflate` is on and disarms
    /// the untie (the moles are still below 1%, or the same piece would untie it again).
    private mutating func autoTie(body: Int) {
        guard var cell = gas.cell(body), gas.settings.autoTieOnInflate, !cell.tied else { return }
        cell.tied = true
        cell.untieArmed = false
        gas.cells[body] = cell
        gas.events.append(WorldGasEvent(time: inputTime, body: body, kind: .autoTie, moles: cell.moles))
    }

    /// Scheduled removals not yet applied (1.x `pendingRemoval`).
    private func pendingRemoval(body: Int) -> Double {
        let channel = gas.channels[body]
        var sum = 0.0
        for p in channel.pieces where p.rate < 0 { sum -= p.rate * max(0.0, p.end - max(p.start, inputTime)) }
        for i in channel.impulses where i.amount < 0 && i.time >= inputTime { sum -= i.amount }
        return sum
    }

    /// `inflate(.once)` (1.x `addPuff`): p V / RT over the single-puff smoothing; with over-inflation forbidden it is cut to the
    /// room left to the standard gas goal (committed plus scheduled moles; the liquid takes its share of the capacity). A
    /// zero smoothing is an impulse into the first piece.
    mutating func gasInflateOnce(body: Int) {
        let cell = gasCommandCell(body)
        autoTie(body: body)
        let settings = gas.settings
        guard settings.ambientPressure > 0 else { return }
        var n = settings.ambientPressure * settings.singleInflateVolume / settings.rt
        if !settings.allowOverInflation {
            n = min(n, max(cell.standardGasGoal - (cell.moles + gas.channels[body].remaining(after: inputTime)), 0.0))
            if n <= 0 { return }
        }
        gas.channels[body].add(amount: n, from: inputTime, duration: max(settings.singlePuffSmoothingDuration, 0.0), species: gas.nextSpecies)
        requestSleepWake()
    }

    /// `deflateOnce` (1.x `removePuff`, single chamber): p V / RT, at most the moles not yet scheduled for removal.
    mutating func gasDeflateOnce(body: Int) {
        let cell = gasCommandCell(body)
        let settings = gas.settings
        guard settings.ambientPressure > 0, settings.singleDeflateVolume > 0 else { return }
        let n = min(settings.ambientPressure * settings.singleDeflateVolume / settings.rt, max(cell.moles - pendingRemoval(body: body), 0.0))
        if n <= 0 { return }
        gas.channels[body].add(amount: -n, from: inputTime, duration: max(settings.singlePuffSmoothingDuration, 0.0))
        requestSleepWake()
    }

    /// `toStandard`, `toMax`, `toEmpty` (1.x `rampTotal`): linear to the gas goal (1 - V_L/V_goal) n_goal of the fixed
    /// n_std or n_max = N(1) (exactly n_std and n_max without liquid; with liquid the gas completes one capacity, the 1.x
    /// occupancy pricing; the proportional liquid drain of an over-full 1.x body needs the liquid channel, P3-E), or 0,
    /// over the effective transition duration, from the committed plus scheduled moles. As in 1.x `PhysicsWorld.inflate`,
    /// `toStandard` and `toMax` first tie an open nozzle; then `toMax` does nothing with over-inflation forbidden and
    /// `toEmpty` nothing while inflating automatically.
    mutating func gasRamp(body: Int, to target: WorldGasTarget, increasingOnly: Bool = false) {
        let cell = gasCommandCell(body)
        if increasingOnly {
            let occupied = cell.moles + gas.channels[body].remaining(after: inputTime)
            guard cell.moles < cell.standardGasGoal, occupied < cell.standardGasGoal else { return }
        }
        let settings = gas.settings
        if target != .empty { autoTie(body: body) }
        switch target {
        case .maximum where !settings.allowOverInflation || softness[body].value == 0.0
            || inputs.softnessValues[body].knots.last?.value == 0.0: return
        case .empty where cell.autoInflating: return
        default: break
        }
        let goal: Double
        switch target {
        case .standard: goal = cell.standardGasGoal
        case .maximum: goal = cell.limitGasGoal
        case .empty: goal = 0.0
        }
        let delta = goal - (cell.moles + gas.channels[body].remaining(after: inputTime))
        if abs(delta) < 1e-12 { return }
        gas.channels[body].add(amount: delta, from: inputTime, duration: settings.effectiveTransitionDuration,
                               species: delta > 0 ? gas.nextSpecies : nil)
        requestSleepWake()
    }

    /// `autoInflate` (1.x): p * autoInflateRate / RT until the standard gas goal; it switches itself off there.
    mutating func gasAutoInflate(_ on: Bool, body: Int) {
        var cell = gasCommandCell(body)
        cell.autoInflating = on
        if on { cell.autoInflateSpecies = gas.nextSpecies }
        gas.cells[body] = cell
        requestSleepWake()
    }

    /// `inflateHoldBegin/Set/End` (1.x IF-3): +1 inflates, -1 deflates one single volume per 0.5 s while held, nil ends.
    mutating func gasHold(_ direction: Int?, body: Int) {
        precondition(direction == nil || direction == 1 || direction == -1, "hold direction is +1, -1 or nil")
        _ = gasCommandCell(body)
        if direction == 1 { autoTie(body: body) }
        gas.cells[body]!.hold = direction
        requestSleepWake()
    }

    /// `tieNozzle` / `openNozzle`: discrete, at once; they do not touch the untie arm (1.x).
    mutating func setNozzleTied(_ tied: Bool, body: Int) {
        var cell = gasCommandCell(body)
        guard cell.tied != tied else { return }
        cell.tied = tied
        gas.cells[body] = cell
        gas.events.append(WorldGasEvent(time: inputTime, body: body, kind: tied ? .tie : .open, moles: cell.moles))
        requestSleepWake()
    }

    // MARK: Gas pieces

    /// Frame start: the zero-order hold (`inputHoldMode`) books a frame's scheduled channel in the piece holding the frame start.
    mutating func layOutGas(at time: Double, frame dt: Double) {
        if gas.isEmpty { return }
        gas.holdFrame = inputs.holdMode ? (time, time + dt) : nil
    }

    /// Prescribed input of every gas body over [t0, t1] from its committed state (nil for a non-gas body and for a bypassed
    /// body without input); the first nonzero input switches a body onto the mole path. Called on the trial.
    mutating func prepareGasPiece(from t0: Double, to t1: Double, committedCells: [WorldGasCell?]) -> [WorldGasPieceInput?] {
        if gas.isEmpty { return Array(repeating: nil, count: bodies.count) }
        var out: [WorldGasPieceInput?] = []
        // P3-E1: the settings carry the committed p_env(t0) and rho_env(t0) (`commitEnvironment`), so the rates use p_env(t0);
        // the end fill uses the map of p_env(t1); any environment switches a body onto the mole path (its masses must follow
        // M(n; rho_env)).
        let endPressure = environment?.pressure.value(at: t1)
        gasPieceMaps = Array(repeating: nil, count: bodies.count)
        for b in bodies.indices {
            guard var cell = gas.cell(b) else { out.append(nil); continue }
            let startCell = committedCells[b] ?? cell
            let nozzleFlow = startCell.registration.nozzle?.flow(cell: startCell, settings: gas.settings,
                                                            positions: bodies[b].kernel.state.positions, h: t1 - t0)
            var input = WorldGasPieceInput.make(cell: startCell, channel: gas.channels[b], pendingAfter: gas.channels[b].remaining(after: t1),
                                                settings: gas.settings, from: t0, to: t1, holdFrame: gas.holdFrame,
                                                nozzleFlow: nozzleFlow)
            if let frame = gas.holdFrame {
                input.scheduledTransfers = frame.start >= t0 && frame.start < t1
                    ? gas.channels[b].transfers(from: frame.start, to: frame.end) : []
            } else {
                input.scheduledTransfers = gas.channels[b].transfers(from: t0, to: t1)
            }
            let positive = input.scheduledTransfers.filter { $0.moles > 0 }.reduce(0.0) { $0 + $1.moles }
            let negative = input.scheduledTransfers.filter { $0.moles < 0 }.reduce(0.0) { $0 + $1.moles }
            if negative < 0 {
                let scale = (input.scheduled - positive) / negative
                for index in input.scheduledTransfers.indices where input.scheduledTransfers[index].moles < 0 {
                    input.scheduledTransfers[index].moles *= scale
                }
            }
            if let p1 = endPressure, p1 != cell.map.ambientPressure {
                gasPieceMaps[b] = P3FillMap(response: cell.registration.response, tensionRatio: cell.map.tensionRatio, ambientPressure: p1, liquidVolume: cell.liquidVolume)
            }
            if environment != nil { cell.onMolePath = true }
            if !cell.onMolePath && input.total == 0 { out.append(nil); continue }
            cell.onMolePath = true
            gas.cells[b] = cell
            out.append(input)
        }
        return out
    }

    /// End fill of a mole-path body: Phi(n0 + input) (nil otherwise, the fill channel applies).
    func gasPieceFill(body: Int, input: WorldGasPieceInput?) -> Double? {
        guard let input, let cell = gas.cell(body) else { return nil }
        if body < gasPieceMaps.count, let map = gasPieceMaps[body] { return map.fill(forMoles: cell.moles + input.total) } // P3-E1: p_env(t1)
        return cell.fill(moles: cell.moles + input.total)
    }

    /// Gravity factor of `body`: weight / inertia from the committed moles on the mole path, the body's constant otherwise.
    func weightRatio(body: Int) -> Double {
        if let cell = gas.cell(body), cell.onMolePath { return cell.weightRatio }
        return bodies[body].weightRatio
    }

    /// Design D.2 variable mass at the piece start, from the committed moles n0 and before the inertial target (on the trial,
    /// so a failed piece leaves it). Masses scale uniformly by r = M(n0)/M (the shares of the 270 construction stay); when
    /// the mass grows the added mass comes from rest (pump, ambient), momentum is conserved, v' = v/r, and the lost kinetic
    /// energy KE (1 - 1/r) >= 0 is `massAccretionLoss`; when it shrinks the velocities stay and the outflow carries
    /// KE (1 - r), booked as the input row `massOutflowKinetic` = -KE (1 - r) <= 0.
    mutating func applyGasMassUpdate() -> (loss: Double, outflow: Double,
                                          byBody: [(loss: Double, outflow: Double)]) {
        var byBody = Array(repeating: (loss: 0.0, outflow: 0.0), count: bodies.count)
        if gas.isEmpty { return (0.0, 0.0, byBody) }
        var loss = 0.0, outflow = 0.0
        for b in bodies.indices {
            guard var cell = gas.cell(b), cell.onMolePath else { continue }
            // P3-E1: rho_env(t0) is the settings' committed density; a per-particle body takes its own path; both then move
            // an active hold's target and scale the drag (`finishMassUpdate`).
            let before = bodies[b].kernel.state
            if cell.distribution != nil {
                var bodyLoss = 0.0, bodyOutflow = 0.0
                applyParticleMassUpdate(body: b, loss: &bodyLoss, outflow: &bodyOutflow)
                byBody[b] = (bodyLoss, bodyOutflow)
                loss += byBody[b].loss
                outflow += byBody[b].outflow
                finishMassUpdate(body: b, before: before)
                continue
            }
            let target = cell.masses(moles: cell.moles, ambientDensity: gas.settings.ambientDensity,
                                     frozenMix: softness[b].frozenMix, snapshotRegionVolume: softness[b].snapshotRegionVolume)
            if target.inertial != cell.inertialMass {
                let r = target.inertial / cell.inertialMass
                var state = bodies[b].kernel.state
                var kinetic = 0.0
                for i in state.positions.indices where state.inverseMasses[i] > 0.0 {
                    kinetic += 0.5 * state.velocities[i].lengthSquared / state.inverseMasses[i]
                    state.inverseMasses[i] /= r
                    if r > 1.0 { state.velocities[i] = state.velocities[i] / r }
                }
                if r > 1.0 { byBody[b].loss += kinetic * (1.0 - 1.0 / r) }
                else { byBody[b].outflow -= kinetic * (1.0 - r) }
                bodies[b].kernel.state = state
                cell.inertialMass = target.inertial
            }
            cell.weightRatio = target.weight / target.inertial
            gas.cells[b] = cell
            finishMassUpdate(body: b, before: before)
            loss += byBody[b].loss
            outflow += byBody[b].outflow
        }
        return (loss, outflow, byBody)
    }

    /// P3-E1 per-particle path (design E.2, Q58 item 20 per particle) of `applyGasMassUpdate`: m_i and m_w,i of the
    /// distribution at the committed moles and rho_env(t0); a particle whose mass grows keeps its momentum, v' = m0 v / m1,
    /// and loses 1/2 m0 v^2 (1 - m0/m1) >= 0; one whose mass shrinks keeps its velocity and the outflow carries
    /// 1/2 (m0 - m1) v^2.
    private mutating func applyParticleMassUpdate(body b: Int, loss: inout Double, outflow: inout Double) {
        guard var cell = gas.cell(b), let distribution = cell.distribution else { return }
        let parts = cell.massParts(moles: cell.moles, ambientDensity: gas.settings.ambientDensity,
                                   frozenMix: softness[b].frozenMix, snapshotRegionVolume: softness[b].snapshotRegionVolume)
        let target = distribution.masses(latex: parts.latex, content: parts.content, displaced: parts.displaced, added: parts.added)
        var state = bodies[b].kernel.state
        for i in state.positions.indices where state.inverseMasses[i] > 0.0 {
            // Unchanged when the target's inverse mass is the committed one (1/(1/m) need not be m).
            if 1.0 / target.inertial[i] == state.inverseMasses[i] { continue }
            let m0 = 1.0 / state.inverseMasses[i], m1 = target.inertial[i]
            let kinetic = 0.5 * m0 * state.velocities[i].lengthSquared
            if m1 > m0 {
                state.velocities[i] = state.velocities[i] * (m0 / m1)
                loss += kinetic * (1.0 - m0 / m1)
            } else {
                outflow -= kinetic * (1.0 - m1 / m0)
            }
            state.inverseMasses[i] = 1.0 / m1
        }
        bodies[b].kernel.state = state
        cell.inertialMass = HandAnchor.inertialMass(bodies[b].kernel)
        cell.weightRatios = zip(target.weight, target.inertial).map { $0 / $1 }
        cell.weightRatio = target.weight.reduce(0.0, +) / target.inertial.reduce(0.0, +)
        gas.cells[b] = cell
    }

    /// P3-E1 after a body's mass update: an active rigid-mode hold's target moves with the same rule (`heldTarget`), and
    /// with the environment channels on the whole-body drag C follows rho_env(t0) (the 270 coefficients and the BFD beta;
    /// D_w follows I(x0) through the masses).
    private mutating func finishMassUpdate(body b: Int, before: ParticleState) {
        if b < retreat.holds.count, let hold = retreat.holds[b], before.inverseMasses != bodies[b].kernel.state.inverseMasses {
            retreat.holds[b] = World.heldTarget(hold, before: before, after: bodies[b].kernel.state)
        }
        guard environment != nil, let cell = gas.cell(b), cell.referenceDensity > 0.0 else { return }
        let c = cell.baseAirDrag * (gas.settings.ambientDensity / cell.referenceDensity)
        if c != bodies[b].kernel.parameters.airDragCoefficient { try? bodies[b].kernel.setAirDragCoefficient(c) }
    }

    /// Target (V*, w*) of a rigid-mode hold after a variable-mass update at the piece start (P3-E1): the rigid velocity field
    /// u_i = V* + w* perp(r_i) of the old masses gets the per-particle rule of `applyGasMassUpdate` (growing particles keep
    /// their momentum, shrinking ones their velocity) and is refitted with the new masses; so a uniform growth by r gives
    /// (V*/r, w*/r), a shrink leaves the target, and the hold never pulls the ball back to the speed it had before it got
    /// heavier (that would inject the momentum the accretion rule just conserved).
    static func heldTarget(_ hold: WorldRetreatHoldState, before: ParticleState, after: ParticleState) -> WorldRetreatHoldState {
        let free = before.inverseMasses.indices.filter { before.inverseMasses[$0] > 0.0 }
        let mass = free.reduce(0.0) { $0 + 1.0 / before.inverseMasses[$1] }
        guard mass > 0.0 else { return hold }
        let centroid = free.reduce(Vec2.zero) { $0 + before.positions[$1] / before.inverseMasses[$1] } / mass
        var field = after
        for i in free {
            let u = hold.velocity + (before.positions[i] - centroid).perpendicularCCW * hold.angularVelocity
            let m0 = 1.0 / before.inverseMasses[i], m1 = 1.0 / after.inverseMasses[i]
            field.velocities[i] = m1 > m0 ? u * (m0 / m1) : u
        }
        let rigid = WorldRetreatHoldTerm.rigidVelocities(field)
        var moved = hold
        moved.velocity = rigid.velocity
        moved.angularVelocity = rigid.angular
        return moved
    }

    /// Inertial target of `body` (design E.2): y_i = x0_i + v0_i h + (m_w,i / m_i) g h^2 on the per-particle path, the
    /// Kernel's target with the body ratio otherwise (bitwise the earlier path).
    func inertialTarget(body b: Int, h: Double, gravity: Vec2) -> [Vec2] {
        guard let cell = gas.cell(b), cell.onMolePath, let ratios = cell.weightRatios else {
            return bodies[b].kernel.globalInertialTarget(h: h, gravity: gravity * weightRatio(body: b))
        }
        let kernel = bodies[b].kernel
        let damping = exp(-kernel.parameters.dampingRate * h)
        var y = kernel.state.positions
        for i in y.indices where kernel.state.inverseMasses[i] > 0.0 {
            y[i] = kernel.state.positions[i] + kernel.state.velocities[i] * damping * h + gravity * ratios[i] * (h * h)
        }
        return y
    }

    /// Weight mass m_w,i of every particle of `body` at its committed masses (m_i times the per-particle or body ratio).
    func weightMasses(body b: Int) -> [Double] {
        let state = bodies[b].kernel.state
        let ratios = gas.cell(b).flatMap { $0.onMolePath ? $0.weightRatios : nil }
        return state.inverseMasses.indices.map { i in
            state.inverseMasses[i] > 0.0 ? (ratios?[i] ?? weightRatio(body: b)) / state.inverseMasses[i] : 0.0
        }
    }

    /// Fill map of the piece end for `body` (the committed map unless the pressure channel moved).
    func pieceMap(_ body: Int) -> P3FillMap {
        (body < gasPieceMaps.count ? gasPieceMaps[body] : nil) ?? gas.cell(body)!.map
    }

    #if BALLOON_PRODUCT_LOCAL_FILL
    /// The local-fill opt-in installs its start reference at the registration boundary before any ledger step.
    mutating func setLocalFillInitialKernel(_ kernel: Kernel, body: Int) {
        bodies[body].kernel = kernel
        requestSleepWake()
    }
    #endif

    /// Stored energy of one body at `positions` with the Kernel fill `fill` (the storedEnergy terms that move with the
    /// fill: shared-cavity row and material energy; start = target = positions, so inertia, drag and D_mat vanish).
    func storedBodyPotential(body b: Int, fill: Double, positions: [Vec2], h: Double, gasMoles: Double? = nil) -> Double {
        var probe = bodies[b].kernel
        probe.setGrab(nil)
        probe.setFill(fill)
        if let n = gasMoles, gas.cell(b) != nil, softness[b].value != 50.0 || softness[b].frozenMix > 0.0 {
            let goal = pieceMap(b).state(moles: n).targetArea
            probe.configureSoftness(materialScale: softness[b].materialScale, frozenMix: softness[b].frozenMix,
                                    snapshot: softness[b].snapshot, gasAreaGoal: goal)
        }
        probe.updateActiveInflationReference(mode: configuration.inflationReferenceMode)
        var dofByParticle = Array(repeating: -1, count: probe.state.positions.count)
        var dofCount = 0
        for particle in dofByParticle.indices where probe.state.inverseMasses[particle] > 0.0 {
            dofByParticle[particle] = dofCount
            dofCount += 2
        }
        // includeDrag: false as in the three conservative assemblies of the boundary drag design 5.4 (with start = positions
        // every drag term is 0 anyway, so the value is bitwise the same).
        return probe.makeGlobalEnergySystem(
            positions: positions, inertialTarget: positions, substepStart: positions, h: h, dofByParticle: dofByParticle, dofCount: dofCount,
            areaCoupling: configuration.areaCoupling, selfContact: .disabled, selfContactKappas: nil, shapeEnergy: configuration.shapeEnergy,
            includeDrag: false
        ).energy
    }

    /// Step of the one-sided mole stencil of the gas input work, relative to n_std.
    static let moleDerivativeStep = 1e-6

    /// Gas input work of the mole-path bodies (decision 277 end-point rule with u = n): (dE/dn)(x1; n1) (n1 - n0), E the
    /// stored energy at x1 with the fill Phi(n), differentiated by the one-sided second-order stencil
    /// (3 (E(n1) - E(n1 - d)) - (E(n1 - d) - E(n1 - 2d))) / (2d) (differences first, so a flat branch books 0 exactly),
    /// |d| = min(1e-6 n_std, |n1 - n0| / 2) on the side of n0 (a branch or
    /// keyframe kink at n1 is approached from the piece's own side). The cell potential G_k does not enter (README: it does
    /// not depend on x, so for one cell with prescribed n it closes on its own and only matters for transfer, P3-D2).
    func gasInputWork(x1: [[Vec2]], h: Double, inputs: [WorldGasPieceInput?],
                      bodyIndices: [Int]? = nil) -> Double {
        var work = 0.0
        for b in bodyIndices ?? Array(bodies.indices) {
            guard let input = inputs[b], input.total != 0, let cell = gas.cell(b) else { continue }
            #if BALLOON_PRODUCT_LOCAL_FILL
            if localFills[b] != nil { continue }
            #endif
            let n0 = cell.moles, n1 = n0 + input.total
            let d = (n1 > n0 ? 1.0 : -1.0) * min(World.moleDerivativeStep * cell.standardMoles, 0.5 * abs(n1 - n0))
            let map = pieceMap(b)
            func energy(_ n: Double) -> Double { storedBodyPotential(body: b, fill: map.fill(forMoles: n), positions: x1[b], h: h, gasMoles: n) }
            let e1 = energy(n1), e2 = energy(n1 - d), e3 = energy(n1 - 2.0 * d)
            work += (3.0 * (e1 - e2) - (e2 - e3)) / (2.0 * d) * (n1 - n0)
        }
        return work
    }

    /// A piece committed at t1 (on the trial): n1 = n0 + input (design D.3 acceptance: finite and positive, which the 95%
    /// cap guarantees), the input totals, the automatic inflation stop (1.x switches it off at the first substep at or
    /// above the standard gas goal), the Q24 untie (exactly once per descent below 1%) and the pruned channels. Returns the
    /// piece's events (also appended to the committed log).
    mutating func commitGasPiece(_ inputs: [WorldGasPieceInput?], at t1: Double) -> [WorldGasEvent] {
        commitEnvironment(at: t1) // P3-E1: the settings' ambient becomes p_env(t1), rho_env(t1)
        if gas.isEmpty { return [] }
        var events: [WorldGasEvent] = []
        for b in bodies.indices {
            // A bypassed body (no input) still gets the stop and untie checks at its unchanged moles.
            guard var cell = gas.cell(b) else { continue }
            let input = inputs[b] ?? WorldGasPieceInput()
            let n1 = cell.moles + input.total
            precondition(n1.isFinite && n1 > 0.0, "gas moles must stay finite and positive (body \(b))")
            for transfer in input.scheduledTransfers { cell.mixture.apply(transfer) }
            cell.mixture.apply(.init(species: cell.autoInflateSpecies, moles: input.automatic))
            cell.mixture.apply(.init(species: gas.nextSpecies, moles: input.hold))
            for removal in [input.skinLeak, input.nozzleLeak, input.recovery, input.openOutflow] {
                cell.mixture.apply(.init(species: nil, moles: removal))
            }
            // Keep the composition's sum equal to the scalar state used by the pressure solve, including roundoff.
            cell.mixture.scale(to: n1)
            cell.moles = n1
            if b < gasPieceMaps.count, let map = gasPieceMaps[b] { cell.map = map } // P3-E1: the map of p_env(t1)
            cell.totalInput += max(input.total, 0.0)
            cell.totalOutput += max(-input.total, 0.0)
            cell.totalVented += input.vented
            if cell.autoInflating && n1 >= cell.standardGasGoal { cell.autoInflating = false }
            let empty = n1 < WorldGasSettings.untieFraction * cell.standardMoles
                && cell.liquidVolume < WorldGasSettings.untieFraction * cell.registration.standardVolume
            if empty {
                if cell.untieArmed {
                    if cell.tied {
                        cell.tied = false
                        events.append(WorldGasEvent(time: t1, body: b, kind: .autoUntie, moles: n1))
                    }
                    cell.untieArmed = false
                }
            } else {
                cell.untieArmed = true
            }
            gas.cells[b] = cell
            gas.channels[b].prune(before: t1)
        }
        gas.events.append(contentsOf: events)
        gasPieceMaps = []
        return events
    }

    /// Readings of every gas body at its committed moles (after `commitGasPiece`).
    func gasReadings(inputs: [WorldGasPieceInput?]) -> [WorldGasReading] {
        var readings: [WorldGasReading] = []
        for b in bodies.indices {
            guard let cell = gas.cell(b) else { continue }
            let state = cell.state(moles: cell.moles, frozenMix: softness[b].frozenMix,
                                   snapshotGasVolume: softness[b].snapshotGasVolume, snapshotArea: softness[b].snapshotArea)
            readings.append(WorldGasReading(
                body: b, moles: cell.moles, input: inputs[b] ?? WorldGasPieceInput(), branch: state.branch, fill: state.fill,
                pressure: state.pressure, pressureDelta: state.pressure - gas.settings.ambientPressure,
                chemicalPotential: state.chemicalPotential, occupancy: cell.occupancy(moles: cell.moles),
                standardRatio: cell.moles / cell.standardMoles, limitRatio: cell.moles / cell.limitMoles, tied: cell.tied,
                inertialMass: cell.inertialMass, weightRatio: weightRatio(body: b)
            ))
        }
        return readings
    }
}

// MARK: Phase 3 E1 environment medium, species and per-particle masses (design E.2, E.3; WorldGas.swift)

/// Medium readings and rows of one committed piece (P3-E1).
struct WorldMediumRecord: Sendable {
    /// rho_env(t0) of the masses and the drag, p_env(t1) of the fill maps, g(t1) of the inertial target.
    var density: Double
    var pressure: Double
    var gravity: Vec2
    /// Input work of the environment pressure (decision 277 end-point rule with u = p_env): (dE/dp)(x1; n1, p1) (p1 - p0)
    /// over the mole-path gas bodies (booked as a part of the piece's `gasInputWork`, like `WorldGasRecord.gasInputWork`), E the stored energy at x1 with the fill Phi(n1; p). NaN with the ledger off; 0 when
    /// p_env does not move. rho_env enters no stored energy (it acts through the masses, i.e. the accretion and outflow rows
    /// and the gravity work), g neither (gravity is the work row below, not a potential of Pi).
    var mediumChangeWork: Double
    /// Gravity work sum_i m_w,i g(t1) . (x1 - x0) with the piece's masses (the ledger's external gravity row; with
    /// per-particle weights the body ratio times the inertial masses no longer gives it). NaN with the ledger off.
    var gravityWork: Double
}

extension World {
    /// A piece committed at t1 (on the trial): with the environment channels on, the gas settings' ambient pressure and
    /// density become p_env(t1) and rho_env(t1), so every reader of the settings (registration, commands, the rates of the
    /// next piece, its masses and drag at rho_env(t0), the readings) sees the committed environment; without channels the
    /// settings stay as set.
    mutating func commitEnvironment(at t1: Double) {
        guard let environment else { return }
        gas.settings.ambientPressure = environment.pressure.value(at: t1)
        gas.settings.ambientDensity = environment.density.value(at: t1)
    }

    /// Switches the environment channels on with the gas settings' ambient and the gravity the steps have used so far
    /// (from here on the step's `gravity` argument is not read: g is the channel's value at the piece end, and
    /// `setGasSettings` must keep the committed ambient, which only `setEnvironment` changes).
    mutating func enableEnvironment(gravity: Vec2) {
        precondition(environment == nil, "the environment channels are on already")
        precondition(gravity.x.isFinite && gravity.y.isFinite, "gravity must be finite")
        environment = WorldEnvironment(WorldEnvironmentValue(density: gas.settings.ambientDensity, pressure: gas.settings.ambientPressure, gravity: gravity), at: inputTime)
        requestSleepWake()
    }

    /// `applySettings` pressure, medium and gravity (design E.2, Q20, Q21): every named channel ramps from its value at the
    /// committed input time to the new value over the effective transition duration max(0.5 s, setting), all in this one
    /// command. rho_env >= 0 and p_env >= 0 finite, g finite; an invalid value throws and changes nothing.
    mutating func setEnvironment(density: Double? = nil, pressure: Double? = nil, gravity: Vec2? = nil) throws {
        guard var channels = environment else { preconditionFailure("enableEnvironment first") }
        if let density, !(density >= 0.0 && density.isFinite) { throw WorldGasCommandError.invalidEnvironment }
        if let pressure, !(pressure >= 0.0 && pressure.isFinite) { throw WorldGasCommandError.invalidEnvironment }
        if let gravity, !(gravity.x.isFinite && gravity.y.isFinite) { throw WorldGasCommandError.invalidEnvironment }
        let duration = gas.settings.effectiveTransitionDuration
        if let density { channels.density.ramp(to: density, from: inputTime, duration: duration) }
        if let pressure { channels.pressure.ramp(to: pressure, from: inputTime, duration: duration) }
        if let gravity { channels.gravity.ramp(to: gravity, from: inputTime, duration: duration) }
        environment = channels
        requestSleepWake()
    }

    /// Environment medium by species (1.x `GasEnvironment.make`): rho_env of the species at `pressure` (water for the
    /// liquid medium, which stays in 2.x; Q77 removes only the liquid content).
    mutating func setEnvironment(medium: WorldGasSpecies, pressure: Double, gravity: Vec2? = nil) throws {
        try setEnvironment(density: medium.environmentDensity(pressure: pressure), pressure: pressure, gravity: gravity)
        requestSleepWake()
    }

    /// `setGas` (1.x `GasNetwork.replaceGas`, design E.2): the equal-mole replacement of the full gas mixture (the fill
    /// map depends on p_env and the membrane, not on the molar mass, so the form stays); like 1.x the scheduled ramps of the
    /// body are dropped. The body goes onto the mole path; its masses change at the next piece start by the variable-mass
    /// rule. Liquid water throws `liquidContentUnsupported` and changes nothing (Q77); so does a molar mass that is not
    /// positive and finite (`invalidMolarMass`).
    mutating func setGas(_ species: WorldGasSpecies, body: Int) throws {
        guard !species.isLiquid else { throw WorldGasCommandError.liquidContentUnsupported }
        guard species.molarMass > 0.0 && species.molarMass.isFinite else { throw WorldGasCommandError.invalidMolarMass }
        guard var cell = gas.cell(body) else { preconditionFailure("body \(body) has no gas registration") }
        cell.mixture.replace(with: species, moles: cell.moles)
        cell.onMolePath = true
        gas.cells[body] = cell
        gas.channels[body] = GasRateChannel()
        requestSleepWake()
    }

    /// Archive restoration at registration time. Fractions are independent of asset volume; the restored fill ratio
    /// fixes the total moles, and the mixture divides that exact total among the saved species. No gas transfer is booked.
    mutating func restoreGasMixture(_ fractions: [(species: WorldGasSpecies, fraction: Double)], body: Int) throws {
        guard var cell = gas.cell(body), !fractions.isEmpty,
              Set(fractions.map { $0.species.id }).count == fractions.count,
              fractions.allSatisfy({ !$0.species.isLiquid && $0.species.molarMass.isFinite && $0.species.molarMass > 0
                  && $0.fraction.isFinite && $0.fraction >= 0 }),
              abs(fractions.reduce(0.0) { $0 + $1.fraction } - 1) <= 1e-10 else {
            throw WorldGasCommandError.invalidRestoredMixture
        }
        let positive = fractions.filter { $0.fraction > 0 }
        guard let first = positive.first else { throw WorldGasCommandError.invalidRestoredMixture }
        var mixture = WorldGasMixture(species: first.species, moles: cell.moles * first.fraction)
        for entry in positive.dropFirst() { mixture.add(entry.species, moles: cell.moles * entry.fraction) }
        mixture.scale(to: cell.moles)
        cell.mixture = mixture
        cell.onMolePath = true
        gas.cells[body] = cell
        requestSleepWake()
    }

    /// Test hook (gate EM2): places a committed rigid-mode hold state on `body` without a retreat event.
    mutating func injectRetreatHold(_ hold: WorldRetreatHoldState?, body: Int) {
        if retreat.holds.count < bodies.count { retreat.holds = Array(repeating: nil, count: bodies.count) }
        retreat.holds[body] = hold
        requestSleepWake()
    }

    /// `setNextGas`: the species of later registrations and later manual or held inflation, including existing bodies.
    /// Queued positive ramps retain the species selected when they were issued; automatic inflation retains its own
    /// selection from the autoInflate command. The same liquid-content rejection as `setGas` applies.
    mutating func setNextGas(_ species: WorldGasSpecies) throws {
        guard !species.isLiquid else { throw WorldGasCommandError.liquidContentUnsupported }
        guard species.molarMass > 0.0 && species.molarMass.isFinite else { throw WorldGasCommandError.invalidMolarMass }
        gas.nextSpecies = species
        requestSleepWake()
    }

    /// Step of the one-sided pressure stencil of `mediumChangeWork`, relative to max(p0, p1, 1 Pa).
    static let pressureDerivativeStep = 1e-6

    /// Medium record of a committed piece (nil unless the environment channels are on or a body has per-particle masses);
    /// called on the trial after the solve, before the commit (x0, x1 of the piece, masses of the piece).
    func mediumRecord(x0: [[Vec2]], x1: [[Vec2]], h: Double, inputs: [WorldGasPieceInput?],
                      gravity: Vec2, ledger: Bool, bodyIndices: [Int]? = nil) -> WorldMediumRecord? {
        let perParticle = gas.cells.contains { $0?.distribution != nil }
        guard environment != nil || perParticle else { return nil }
        let t1 = inputTime + h
        let p0 = gas.settings.ambientPressure
        let p1 = environment?.pressure.value(at: t1) ?? p0
        var work = ledger ? 0.0 : Double.nan
        var gravityWork = ledger ? 0.0 : Double.nan
        if ledger {
            for b in bodyIndices ?? Array(bodies.indices) {
                let weights = weightMasses(body: b)
                for i in weights.indices where weights[i] != 0.0 { gravityWork += weights[i] * Vec2.dot(gravity, x1[b][i] - x0[b][i]) }
                guard p1 != p0, let cell = gas.cell(b), cell.onMolePath else { continue }
                let n1 = cell.moles + (inputs[b]?.total ?? 0.0)
                let d = (p1 > p0 ? 1.0 : -1.0) * min(World.pressureDerivativeStep * max(p0, p1, 1.0), 0.5 * abs(p1 - p0))
                func energy(_ p: Double) -> Double {
                    let map = p == p1 ? pieceMap(b) : P3FillMap(response: cell.registration.response, tensionRatio: cell.map.tensionRatio, ambientPressure: p, liquidVolume: cell.liquidVolume)
                    return storedBodyPotential(body: b, fill: map.fill(forMoles: n1), positions: x1[b], h: h)
                }
                let e1 = energy(p1), e2 = energy(p1 - d), e3 = energy(p1 - 2.0 * d)
                work += (3.0 * (e1 - e2) - (e2 - e3)) / (2.0 * d) * (p1 - p0)
            }
        }
        let value = environment?.value(at: t1)
        return WorldMediumRecord(density: gas.settings.ambientDensity, pressure: p1, gravity: value?.gravity ?? gravity,
                                 mediumChangeWork: work, gravityWork: gravityWork)
    }
}

// MARK: One energy ledger over the phase 3 rows (integration of P3-A, P3-B, P3-C1, P3-D1)

extension WorldSegmentDiagnostic {
    /// Every input row of the piece (J, positive when done on the bodies; design 0.4 with decision 277): the external
    /// geometry through the stored energy (`externalWork`) and through friction (`frictionInputWork`), the window re-split
    /// jump, the switched pair potentials (`admissionEnergy`, `releaseEnergy`), the separation potential switched on and
    /// removed (`separationAdmission`, `separationRelease`), the fill and gas input (`gasInputWork`), the hands
    /// (`handWork`: grab and move springs and, from the boundary drag addendum A.2.7, the orientation hold's switched energy
    /// E_OH(x0; after) - E_OH(x0; before) and its target work) and the kinetic energy the gas outflow carries away
    /// (`massOutflowKinetic`, <= 0), plus the F4 boundary reconstruction's entire stored-potential jump when one occurs.
    /// NaN with the ledger off.
    var ledgerInput: Double {
        let input = externalWork + frictionInputWork + resampleEnergy + admissionEnergy + releaseEnergy + separationAdmission + separationRelease
            + gasInputWork + softnessChangeWork + handWork + jetWork + (gas?.massOutflowKinetic ?? 0.0)
        // Phase 3 H: the separation drive's work (only when a drive term acted, so every earlier piece is bitwise unchanged).
        let driven = separationDrives > 0 ? input + separationDriveWork : input
        let recovered = recoveredBody != nil ? driven + recoveryEnergy : driven
        let ordinary = connectionSwitchEnergy == 0.0 && bandWork == 0.0 && bindTargetWork == 0.0
            ? recovered : recovered + connectionSwitchEnergy + bandWork + bindTargetWork
        return localFillEventWork == 0.0 ? ordinary : ordinary + localFillEventWork
    }

    /// Every dissipation row of the piece (J, >= 0): air drag (`dragDissipation`: the decision 270 part and, from the
    /// boundary drag, the BFD cubic and linear terms and D_w, each once as grad D(x1; x0) . (x1 - x0)), the 271 material
    /// viscosity, friction, the relative hand damping (`handDissipation`, with the orientation hold's damping of addendum
    /// A.2.7), momentum-conserving gas accretion loss and F2's kinetic energy removed by freezing. The energy residual of pieces p is
    /// Delta KE + Delta Pi - gravity work + Sum_p ledgerDissipation - Sum_p ledgerInput (Pi = `World.storedEnergy`, which
    /// holds E_grab, E_OH and E_sep but no dissipation potential); it contains only the implicit Euler numerical dissipation.
    var ledgerDissipation: Double {
        let base = dragDissipation + materialDissipation + frictionDissipation + handDissipation + (gas?.massAccretionLoss ?? 0.0)
            + (retreatHolds > 0 ? retreatHoldDissipation : 0.0) // P3-H follow-up: the rigid-mode hold (x + 0 is x otherwise)
        let held = frozenIslands.isEmpty ? base : base + heldKineticLoss
        let connected = connectionDissipation == 0.0 ? held : held + connectionDissipation
        // Q65's explicit policy dissipation, once at entry; zero keeps the historical summation bitwise unchanged.
        return sleepKineticLoss == 0.0 ? connected : connected + sleepKineticLoss
    }
}

// MARK: Phase 3 H retreat controller, window separation and the separation drive (design H.2, H.3; C4, C5 of P3-C1)

/// Settings of the retreat controller in the World: the P3-M slider mapping and the seed of its RNG (1.x RandomSource,
/// one per World, drawn in body order).
struct WorldRetreatConfiguration: Sendable {
    var settings = P3RetreatSettings()
    var seed: UInt64 = 0x5EED_2026
    /// P3-H follow-up (Q77): the rigid-mode hold after a squeeze, crush or cover retreat; nil switches it off (the P3-H
    /// release, kept as the control of HD7).
    var hold: WorldRetreatHold? = .standard
}

/// P3-H follow-up (requirement Q77, replacing Q58 item 18): for `duration` after the piece where a squeeze, crush or cover
/// retreat's layer switch takes effect, the ball's rigid modes (mass-centroid translation velocity and overall angular
/// velocity) are damped strongly toward their values at the retreat, so the stored elastic energy released when the
/// window barrier goes away restores the shape without moving the ball; the deformation modes are not constrained.
/// Per piece, frozen at its start x0 with the current free masses: c0 = sum m x0 / M, r0 = x0 - c0, I0 = sum m |r0|^2,
/// p(x) = sum (m/M)(x - x0), q(x) = sum (m perp(r0)/I0).(x - x0) (the linearized rotation of D_w) and
/// E_hold = w k / (2h) [M |p - V* h|^2 + I0 (q - w* h)^2], with V*, w* the rigid velocities of the committed state at the
/// retreat (V*.y clipped to >= 0 when the ball touches the ground), k = `rate` and w the weight at the piece start (1, then 1 - smoothstep to 0 over the last `fadeShare` of the
/// window; the default fades over the whole window). E_hold has a radial translational dead zone around V* and a quadratic
/// rotation term (at most three dense rows with exact PSD Hessian), a dissipation potential like D_w: it is not stored,
/// enters no seed, CCD or acceptance check, and grad E_hold(x1).(x1 - x0) is booked as `retreatHoldDissipation`.
struct WorldRetreatHold: Equatable, Sendable {
    var duration = 1.0 // s, T_hold (phase3-p3h-hold-2026-09-25/README.md)
    var fadeShare = 1.0
    var rate = 250.0 // 1/s, k (k h = 1.04 at the product piece h = 1/240 s)
    /// F2: no translational hold force while the centroid velocity is within this distance of V* (m/s).
    var deadzoneSpeed = 0.04
    var reasons: Set<P3RetreatReason> = [.squeeze, .crush, .cover]

    static let standard = WorldRetreatHold()

    /// Weight w at `elapsed` seconds after the switch piece start: 1, then 1 - smoothstep over the last fadeShare.
    func weight(elapsed: Double) -> Double {
        guard elapsed < duration else { return 0.0 }
        let fadeStart = duration * (1.0 - fadeShare)
        guard elapsed > fadeStart, fadeShare > 0.0 else { return 1.0 }
        let u = (elapsed - fadeStart) / (duration - fadeStart)
        return 1.0 - u * u * (3.0 - 2.0 * u)
    }
}

/// Committed hold of one ball: start time of the switch piece, the rigid velocities there and the retreat reason.
struct WorldRetreatHoldState: Equatable, Sendable {
    var start: Double
    var velocity: Vec2
    var angularVelocity: Double
    var reason: P3RetreatReason
}

/// One piece's frozen hold term of one ball (see `WorldRetreatHold`); particle indices are the ball's own.
struct WorldRetreatHoldTerm {
    var body: Int
    var weight: Double
    var mass: Double
    var inertia: Double
    /// Free particles with m_i / M and g_i = m_i perp(r0_i) / I0.
    var shares: [(particle: Int, share: Double, rotation: Vec2)]
    var start: [Vec2]
    var targetDisplacement: Vec2
    var targetRotation: Double
    var translationCoefficient: Double
    var rotationCoefficient: Double
    var deadzoneDisplacement: Double

    init?(body: Int, state: ParticleState, x0: [Vec2], hold: WorldRetreatHoldState, weight: Double, rate: Double, h: Double, deadzoneSpeed: Double = 0.0) {
        let free = state.inverseMasses.indices.filter { state.inverseMasses[$0] > 0.0 }
        let mass = free.reduce(0.0) { $0 + 1.0 / state.inverseMasses[$1] }
        guard weight > 0.0, mass > 0.0 else { return nil }
        let centroid = free.reduce(Vec2.zero) { $0 + x0[$1] / state.inverseMasses[$1] } / mass
        let inertia = free.reduce(0.0) { $0 + (x0[$1] - centroid).lengthSquared / state.inverseMasses[$1] }
        guard inertia > 0.0 else { return nil }
        self.body = body
        self.weight = weight
        self.mass = mass
        self.inertia = inertia
        shares = free.map { p in (p, 1.0 / state.inverseMasses[p] / mass, (x0[p] - centroid).perpendicularCCW * (1.0 / (state.inverseMasses[p] * inertia))) }
        start = x0
        targetDisplacement = hold.velocity * h
        targetRotation = hold.angularVelocity * h
        translationCoefficient = weight * rate * mass / h
        rotationCoefficient = weight * rate * inertia / h
        deadzoneDisplacement = max(0.0, deadzoneSpeed) * h
    }

    /// Rigid velocities (V, w) of a ball's free particles: V = sum m v / M, w = sum m r x v / I about the mass centroid.
    static func rigidVelocities(_ state: ParticleState) -> (velocity: Vec2, angular: Double) {
        let free = state.inverseMasses.indices.filter { state.inverseMasses[$0] > 0.0 }
        let mass = free.reduce(0.0) { $0 + 1.0 / state.inverseMasses[$1] }
        guard mass > 0.0 else { return (.zero, 0.0) }
        let centroid = free.reduce(Vec2.zero) { $0 + state.positions[$1] / state.inverseMasses[$1] } / mass
        let velocity = free.reduce(Vec2.zero) { $0 + state.velocities[$1] / state.inverseMasses[$1] } / mass
        var inertia = 0.0, momentum = 0.0
        for p in free {
            let r = state.positions[p] - centroid
            inertia += r.lengthSquared / state.inverseMasses[p]
            momentum += Vec2.cross(r, state.velocities[p] - velocity) / state.inverseMasses[p]
        }
        return (velocity, inertia > 0.0 ? momentum / inertia : 0.0)
    }

    /// A free particle within the contact activation distance h of the ground (the ground contact is active).
    static func touchesGround(_ state: ParticleState, ground: Ground) -> Bool {
        state.inverseMasses.indices.contains { state.inverseMasses[$0] > 0.0 && state.positions[$0].y - ground.y < SelfContactBarrier.activationDistance }
    }

    /// (p(x), q(x)) of the ball's positions `x` read through `index` (identity for the ball's own array).
    func modes(_ x: (Int) -> Vec2) -> (p: Vec2, q: Double) {
        var p = Vec2.zero, q = 0.0
        for entry in shares {
            let d = x(entry.particle) - start[entry.particle]
            p += d * entry.share
            q += Vec2.dot(entry.rotation, d)
        }
        return (p, q)
    }

    func energy(_ x: [Vec2]) -> Double {
        let m = modes { x[$0] }
        let dp = m.p - targetDisplacement, dq = m.q - targetRotation
        let excess = max(0.0, dp.length - deadzoneDisplacement)
        return 0.5 * translationCoefficient * excess * excess + 0.5 * rotationCoefficient * dq * dq
    }

    /// grad E_hold(x1) . (x1 - x0), including the radial dead zone (J; the booked dissipation).
    func dissipation(_ x1: [Vec2]) -> Double {
        let m = modes { x1[$0] }
        let dp = m.p - targetDisplacement
        let radialForce = dp.length > deadzoneDisplacement ? translationCoefficient * (1.0 - deadzoneDisplacement / dp.length) : 0.0
        return radialForce * Vec2.dot(dp, m.p) + rotationCoefficient * (m.q - targetRotation) * m.q
    }

    /// E_hold in island coordinates. Outside the velocity dead zone, the exact PSD Hessian has radial and tangential
    /// translation rows; inside it, only the rotation row remains. Zero dead zone retains the original quadratic rows.
    func evaluate(positions: [Vec2], offset: Int, dofByParticle: [Int]) -> P3Contribution {
        let m = modes { positions[offset + $0] }
        let dp = m.p - targetDisplacement, dq = m.q - targetRotation
        var tx: [GlobalEnergyJacobianEntry] = [], ty: [GlobalEnergyJacobianEntry] = [], tr: [GlobalEnergyJacobianEntry] = []
        for entry in shares {
            let base = dofByParticle[offset + entry.particle]
            if base < 0 { continue }
            tx.append(GlobalEnergyJacobianEntry(dof: base, value: entry.share))
            ty.append(GlobalEnergyJacobianEntry(dof: base + 1, value: entry.share))
            tr.append(GlobalEnergyJacobianEntry(dof: base, value: entry.rotation.x))
            tr.append(GlobalEnergyJacobianEntry(dof: base + 1, value: entry.rotation.y))
        }
        guard !tx.isEmpty else { return .zero }
        let excess = max(0.0, dp.length - deadzoneDisplacement)
        var rows: [GlobalLowRankRow] = []
        if deadzoneDisplacement == 0.0 {
            rows.append(GlobalLowRankRow(firstDerivative: translationCoefficient * dp.x, secondDerivative: translationCoefficient, jacobian: tx))
            rows.append(GlobalLowRankRow(firstDerivative: translationCoefficient * dp.y, secondDerivative: translationCoefficient, jacobian: ty))
        } else if excess > 0.0 {
            let radial = dp / dp.length
            let tangent = radial.perpendicularCCW
            var jr: [GlobalEnergyJacobianEntry] = [], jt: [GlobalEnergyJacobianEntry] = []
            for entry in shares {
                let base = dofByParticle[offset + entry.particle]
                if base < 0 { continue }
                jr.append(GlobalEnergyJacobianEntry(dof: base, value: entry.share * radial.x))
                jr.append(GlobalEnergyJacobianEntry(dof: base + 1, value: entry.share * radial.y))
                jt.append(GlobalEnergyJacobianEntry(dof: base, value: entry.share * tangent.x))
                jt.append(GlobalEnergyJacobianEntry(dof: base + 1, value: entry.share * tangent.y))
            }
            rows.append(GlobalLowRankRow(firstDerivative: translationCoefficient * excess, secondDerivative: translationCoefficient, jacobian: jr))
            rows.append(GlobalLowRankRow(firstDerivative: 0.0, secondDerivative: translationCoefficient * excess / dp.length, jacobian: jt))
        }
        rows.append(GlobalLowRankRow(firstDerivative: rotationCoefficient * dq, secondDerivative: rotationCoefficient, jacobian: tr))
        return P3Contribution(
            energy: 0.5 * translationCoefficient * excess * excess + 0.5 * rotationCoefficient * dq * dq, baseGradient: [], rows: rows
        )
    }
}

extension P3RetreatLayer {
    init(_ layer: WorldLayer) {
        switch layer {
        case .back: self = .behind
        case .normal: self = .normal
        case .front: self = .front
        }
    }
}

extension WorldLayer {
    init(_ layer: P3RetreatLayer) {
        switch layer {
        case .behind: self = .back
        case .normal: self = .normal
        case .front: self = .front
        }
    }
}

/// One controller event of one body, at the start time of the frame whose first piece committed it.
struct WorldRetreatEvent: Sendable, Equatable {
    var time: Double
    var body: Int
    var event: P3RetreatEvent
}

/// The controller step of one frame, computed at the frame start from the committed state and committed with the first
/// piece of the frame (so a failed piece leaves the controller state, the flags and the commands as they were).
struct WorldRetreatFrame {
    var time: Double
    var states: [P3RetreatState]
    var random: P3RetreatRandom
    var events: [WorldRetreatEvent]
    var readings: [P3RetreatReadings]
    var disabled: [Bool]
    /// Layer commands this controller step wrote into `pairFilter.pendingLayers`, with the value each replaced: while the
    /// frame is uncommitted they are its own, and the next attempt withdraws them before it recomputes (review H1).
    var issuedLayers: [WorldRetreatIssuedLayer] = []
}

struct WorldRetreatIssuedLayer: Equatable {
    var body: Int
    var prior: WorldLayer?
    var layer: WorldLayer
}

/// Committed controller state of the World (design H.3: timers, cause and the RNG are committed state).
struct WorldRetreat {
    var states: [P3RetreatState]
    var crowded = false
    var random: P3RetreatRandom
    /// `setRetreatDisabled` flags as of the last committed frame (the reading of the next frame).
    var disabled: [Bool]
    /// Commands for the next controller step (World `commandLayer`, `registerSpawnedBehind`, `setRetreatDisabled`) and the
    /// disabled flags they set.
    var commands: [[P3RetreatCommand]]
    var pendingDisabled: [Bool?]
    var pending: WorldRetreatFrame?
    /// Every committed event in order, and the readings of the last committed controller step (diagnostic).
    var events: [WorldRetreatEvent] = []
    var lastReadings: [P3RetreatReadings] = []
    /// Frame starts the controller ran at and was committed (diagnostic).
    var frames = 0
    /// Active rigid-mode holds (`WorldRetreatHold`), committed with the pieces.
    var holds: [WorldRetreatHoldState?] = []

    init(bodyCount: Int, seed: UInt64) {
        states = Array(repeating: P3RetreatState(), count: bodyCount)
        random = P3RetreatRandom(seed: seed)
        disabled = Array(repeating: false, count: bodyCount)
        commands = Array(repeating: [], count: bodyCount)
        pendingDisabled = Array(repeating: nil, count: bodyCount)
        holds = Array(repeating: nil, count: bodyCount)
    }

    mutating func removeWindow(at index: Int) {
        for body in states.indices {
            states[body].blockers = states[body].blockers.compactMap {
                $0 == index ? nil : ($0 > index ? $0 - 1 : $0)
            }
            states[body].compressionBlockers = states[body].compressionBlockers.compactMap {
                $0 == index ? nil : ($0 > index ? $0 - 1 : $0)
            }
        }
    }
}

/// Phase 3 H separation drive (C4 and C5 of P3-C1): a one-sided minimum-progress push on every body pair still deferred
/// after the piece-start transitions. Frozen at the piece start: the unit direction n0 from the mass centroid of the lower
/// index body a to that of b (+y when they coincide within `coincidence`), the separation s(x) = n0.(c_b(x) - c_a(x)) of
/// the mass centroids of the free particles, and the force F = clamp(M_red (v_d h - (s(y) - s(x0))) / h^2, 0, F_d) with y
/// the inertial target, M_red = M_a M_b / (M_a + M_b) and F_d = baseForce + weightFactor (|W_a| + |W_b|): when the pair's
/// inertial prediction already separates at v_d or faster there is no term (it never brakes); otherwise the linear
/// potential E_d = -F (s(x) - s(x0)) pushes b along n0 and a against it with a mass-weighted uniform force of at most F_d
/// (equal and opposite, so linear momentum is conserved and no local deformation is driven). E_d is linear in x, so
/// implicit Euler books it without error: it is an input whose work F (s(x1) - s(x0)) is `separationDriveWork`, it is not
/// stored (not in `storedEnergy`) and it enters no seed, CCD or acceptance check.
struct WorldSeparationDrive: Equatable, Sendable {
    var speed = 0.2 // m/s
    var baseForce = SeparationPotential.defaultForce // N
    var weightFactor = 1.0
    var coincidence = 1e-9 // m

    static let standard = WorldSeparationDrive()
}

struct WorldSeparationDriveTerm {
    var a: Int
    var b: Int
    var direction: Vec2
    /// s(x0) and the frozen push F (N, > 0).
    var start: Double
    var force: Double
    var cap: Double
    /// Free particles and their mass shares m_i / M of the free mass, bodies a and b (local particle indices).
    var sharesA: [(particle: Int, share: Double)]
    var sharesB: [(particle: Int, share: Double)]

    static func shares(_ state: ParticleState) -> [(particle: Int, share: Double)] {
        let free = state.inverseMasses.indices.filter { state.inverseMasses[$0] > 0.0 }
        let total = free.reduce(0.0) { $0 + 1.0 / state.inverseMasses[$1] }
        return free.map { ($0, 1.0 / state.inverseMasses[$0] / total) }
    }

    static func freeMass(_ state: ParticleState) -> Double {
        state.inverseMasses.reduce(0.0) { $0 + ($1 > 0.0 ? 1.0 / $1 : 0.0) }
    }

    static func centroid(_ x: [Vec2], _ shares: [(particle: Int, share: Double)]) -> Vec2 {
        shares.reduce(Vec2.zero) { $0 + x[$1.particle] * $1.share }
    }

    func separation(_ xa: [Vec2], _ xb: [Vec2]) -> Double {
        Vec2.dot(direction, Self.centroid(xb, sharesB) - Self.centroid(xa, sharesA))
    }

    /// E_d(x) = -F (s(x) - s(x0)).
    func energy(_ xa: [Vec2], _ xb: [Vec2]) -> Double { -force * (separation(xa, xb) - start) }

    /// E_d in an island index space: the gradient -F ds/dx (ds/dx = n0 m_i/M_b on b's free particles, -n0 m_i/M_a on a's)
    /// in baseGradient, no row (E_d is linear).
    func evaluate(positions: [Vec2], offsetA: Int, offsetB: Int, dofByParticle: [Int]) -> P3Contribution {
        let s = Vec2.dot(direction, sharesB.reduce(Vec2.zero) { $0 + positions[offsetB + $1.particle] * $1.share }
                             - sharesA.reduce(Vec2.zero) { $0 + positions[offsetA + $1.particle] * $1.share })
        var gradient: [GlobalEnergyJacobianEntry] = []
        for (shares, offset, sign) in [(sharesA, offsetA, 1.0), (sharesB, offsetB, -1.0)] {
            for entry in shares {
                let base = dofByParticle[offset + entry.particle]
                if base < 0 { continue }
                let value = direction * (sign * force * entry.share)
                if value.x != 0.0 { gradient.append(GlobalEnergyJacobianEntry(dof: base, value: value.x)) }
                if value.y != 0.0 { gradient.append(GlobalEnergyJacobianEntry(dof: base + 1, value: value.y)) }
            }
        }
        return P3Contribution(energy: -force * (s - start), baseGradient: gradient, rows: [])
    }
}

extension World {
    // MARK: Window separation (deferred body-window pairs, `windowSeparation`)

    /// External indices of the windows whose pair with body b is deferred (filter holds, not admitted), ascending.
    func windowSeparationPairs(body b: Int) -> [Int] {
        guard configuration.windowSeparation else { return [] }
        let first = configuration.obstacles.count
        return (first..<externalCount).filter { !pairAdmitted[b][$0] && externalPairFilter(body: b, external: $0, pairFilter) }
    }

    /// E_sep of a body-window pair: P_sep = F_sep / l_ref of the ball alone (P3ContactMath `pressure`, design C.2).
    func windowSeparationPotential(body b: Int) -> SeparationPotential {
        SeparationPotential(
            pressure: SeparationPotential.pressure(normalAreas: [bodies[b].kernel.reference.fillCurve.normalArea]),
            saturationArea: SeparationPotential.defaultSaturationArea
        )
    }

    /// Overlap of body b's material domain with the polygon of external geometry k (its corner nodes) at `frames`.
    func windowOverlap(body b: Int, external k: Int, positions: [[Vec2]], frames: [ExternalFrame]) -> PolygonOverlap {
        let n = positions[b].count
        let corners = frames[k].corners.map { frames[k].nodes[$0] }
        let ring = Ring(indices: Array(n..<(n + corners.count)), role: .outer)
        return PolygonOverlapMath.overlap(positions: positions[b] + corners, first: bodies[b].kernel.reference.rings, second: [ring])
    }

    func windowSeparationEnergy(body b: Int, external k: Int, positions: [[Vec2]], frames: [ExternalFrame]) -> Double {
        let area = windowOverlap(body: b, external: k, positions: positions, frames: frames).area
        return area > 0.0 ? windowSeparationPotential(body: b).energy(area: area) : 0.0
    }

    /// dE_sep/dW . (W1 - W0) of window k through its polygon corners (the end-point and path rules of `externalRate`).
    func windowSeparationRate(layout: IslandLayout, positions: [Vec2], obstacle k: Int, frame: ExternalFrame, nodeChange: [Vec2]) -> Double {
        var rate = 0.0
        for local in layout.bodyIndices.indices {
            let b = layout.bodyIndices[local]
            guard windowSeparationPairs(body: b).contains(k) else { continue }
            let corners = layout.obstacleCornerNodes[k]
            let overlap = PolygonOverlapMath.overlap(positions: positions, first: layout.bodyRings[local], second: [Ring(indices: corners, role: .outer)])
            if overlap.area <= 0.0 { continue }
            let potential = windowSeparationPotential(body: b)
            let slope = potential.pressure * Huber.slope(overlap.area, stiffness: 1.0 / potential.saturationArea, cap: 1.0)
            for (c, node) in corners.enumerated() { rate += slope * Vec2.dot(overlap.gradient[node], nodeChange[frame.corners[c]]) }
        }
        return rate
    }

    // MARK: Separation drive

    /// Each equal-and-opposite drive belongs to exactly one coupled island. Nil rejects a proposed partial piece that
    /// split a driven pair; neither its force nor its work can be silently omitted from an independently committed island.
    static func separationDriveWorkByIslands(_ terms: [WorldSeparationDriveTerm], groups: [[Int]],
                                             x0: [[Vec2]], x1: [[Vec2]]) -> [Double]? {
        var work = Array(repeating: 0.0, count: groups.count)
        for term in terms {
            guard let island = groups.firstIndex(where: { $0.contains(term.a) && $0.contains(term.b) }) else { return nil }
            work[island] += term.energy(x0[term.a], x0[term.b]) - term.energy(x1[term.a], x1[term.b])
        }
        return work
    }

    /// Drive terms of the body pairs deferred after the piece-start transitions (a < b ascending) whose inertial prediction
    /// lags the minimum progress, frozen at x0 and y.
    func separationDriveTerms(_ drive: WorldSeparationDrive, x0: [[Vec2]], y: [[Vec2]], h: Double, gravity: Vec2) -> [WorldSeparationDriveTerm] {
        deferredBodyPairs.compactMap { a, b in
            let sharesA = WorldSeparationDriveTerm.shares(bodies[a].kernel.state), sharesB = WorldSeparationDriveTerm.shares(bodies[b].kernel.state)
            let delta = WorldSeparationDriveTerm.centroid(x0[b], sharesB) - WorldSeparationDriveTerm.centroid(x0[a], sharesA)
            let direction = delta.length > drive.coincidence ? delta / delta.length : Vec2(x: 0.0, y: 1.0)
            let massA = WorldSeparationDriveTerm.freeMass(bodies[a].kernel.state), massB = WorldSeparationDriveTerm.freeMass(bodies[b].kernel.state)
            let cap = drive.baseForce + drive.weightFactor * (abs(massA * gravity.length * weightRatio(body: a)) + abs(massB * gravity.length * weightRatio(body: b)))
            var term = WorldSeparationDriveTerm(a: a, b: b, direction: direction, start: 0.0, force: 0.0, cap: cap, sharesA: sharesA, sharesB: sharesB)
            term.start = term.separation(x0[a], x0[b])
            let lag = drive.speed * h - (term.separation(y[a], y[b]) - term.start)
            let reduced = massA * massB / (massA + massB)
            term.force = min(max(reduced * lag / (h * h), 0.0), cap)
            return term.force > 0.0 ? term : nil
        }
    }

    // MARK: Rigid-mode hold after a retreat (P3-H follow-up, Q77)

    /// The same frozen per-body hold terms used by the whole-piece ledger, optionally restricted to one N4 island.
    static func retreatHoldDissipation(_ terms: [WorldRetreatHoldTerm], positions: [[Vec2]],
                                       bodyIndices: [Int]? = nil) -> Double {
        terms.reduce(0.0) { total, term in
            guard bodyIndices?.contains(term.body) ?? true else { return total }
            return total + term.dissipation(positions[term.body])
        }
    }

    /// Starts (or restarts) the holds at the first piece of a frame whose controller step is still pending (the switch
    /// piece: its layer commands take effect at this piece start) for every ball whose last event of the frame is a squeeze,
    /// crush or cover retreat, then builds the frozen terms of every active hold; a hold whose window has run out is
    /// dropped. A return or another event does not end a hold (the release it damps goes on whatever the layer). Runs on
    /// the trial, so a failed piece commits none of it.
    mutating func retreatHoldTerms(_ hold: WorldRetreatHold, x0: [[Vec2]], h: Double) -> [WorldRetreatHoldTerm] {
        if let frame = retreat.pending {
            for b in bodies.indices {
                guard let last = frame.events.last(where: { $0.body == b }),
                      case let .retreat(_, reason, _) = last.event, hold.reasons.contains(reason) else { continue }
                var rigid = WorldRetreatHoldTerm.rigidVelocities(bodies[b].kernel.state)
                // Review F3: a ball touching the ground keeps no velocity into it (a window still descending at the
                // retreat compresses the ball there; that is not a motion state to hold).
                if let ground = configuration.ground, rigid.velocity.y < 0.0,
                   WorldRetreatHoldTerm.touchesGround(bodies[b].kernel.state, ground: ground) { rigid.velocity.y = 0.0 }
                retreat.holds[b] = WorldRetreatHoldState(start: time, velocity: rigid.velocity, angularVelocity: rigid.angular, reason: reason)
            }
        }
        var terms: [WorldRetreatHoldTerm] = []
        for b in bodies.indices {
            guard let state = retreat.holds[b] else { continue }
            let weight = hold.weight(elapsed: time - state.start)
            if weight <= 0.0 { retreat.holds[b] = nil; continue }
            if let term = WorldRetreatHoldTerm(body: b, state: bodies[b].kernel.state, x0: x0[b], hold: state, weight: weight, rate: hold.rate, h: h, deadzoneSpeed: hold.deadzoneSpeed) { terms.append(term) }
        }
        return terms
    }

    func addRetreatHoldTerms(layout: IslandLayout, positions: [Vec2], to system: inout GlobalEnergySystem) {
        for term in pieceHolds {
            guard let local = layout.bodyIndices.firstIndex(of: term.body) else { continue }
            let contribution = term.evaluate(positions: positions, offset: layout.particleOffsets[local], dofByParticle: layout.dofByParticle)
            system.energy += contribution.energy
            for row in contribution.rows {
                for entry in row.jacobian { system.gradient[entry.dof] += row.firstDerivative * entry.value }
                system.lowRankRows.append(row)
            }
        }
    }

    /// Diagnostic switches only (they feed back into no committed state, W49): e.g. the ledger for a stretch of a run.
    mutating func setDiagnostics(_ diagnostics: WorldDiagnostics) { configuration.diagnostics = diagnostics }

    // MARK: Retreat commands (design H.2 other layer sources)

    mutating func setRetreatSettings(_ settings: P3RetreatSettings) {
        discardPendingRetreatFrame()
        configuration.retreat?.settings = settings
        requestSleepWake()
    }

    /// Explicit layer command: `sticky` (1.x `setLayer(sticky: true)`, pin, unpin) resets every retreat cause; otherwise
    /// the ball was moved once and returns like a retreat (1.x `setLayer(sticky: false)`, `isManualOnce`; to the normal
    /// layer it only resets). Takes effect at the next piece start like `setLayer`.
    mutating func commandLayer(_ layer: WorldLayer, body: Int, sticky: Bool) {
        setLayer(layer, body: body)
        retreat.commands[body].append(sticky ? .reset(layer: P3RetreatLayer(layer)) : .registerManualOnce(layer: P3RetreatLayer(layer)))
        requestSleepWake()
    }

    /// The ball was placed behind at spawn or restored there (`isSpawnedBehind`): it returns when the normal windows leave it.
    mutating func registerSpawnedBehind(body: Int) {
        let layer = pairFilter.pendingLayers[body] ?? pairFilter.layers[body]
        retreat.commands[body].append(.registerSpawnedBehind(layer: P3RetreatLayer(layer)))
        requestSleepWake()
    }

    /// 1.x IF-9 `setRetreatDisabled`: a retreated ball returns to the normal layer at once (through the deferred state).
    mutating func setRetreatDisabled(_ disabled: Bool, body: Int) {
        retreat.pendingDisabled[body] = disabled
        if disabled { retreat.commands[body].append(.disable) }
        requestSleepWake()
    }

    // MARK: Retreat readings (design H.2, from the committed state)

    /// Outer-ring boundary vertices of body b (the 1.x outline).
    func outerBoundary(body b: Int) -> [Int] {
        bodies[b].kernel.reference.rings.filter { $0.role == .outer }.flatMap(\.indices)
    }

    /// The free reference form of body b at its current fill, posed on the committed outline: the inflation reference at
    /// the fill (or the rest shape scaled to the area goal), rotated by the 1.x `restFrameRotation` fit (unit weights on
    /// the outline) and moved to the outline's centroid; w_free is its projected width.
    func retreatFreeShape(body b: Int) -> [Vec2] {
        let kernel = bodies[b].kernel
        let outer = outerBoundary(body: b)
        let rest: [Vec2]
        if let geometry = kernel.reference.inflationReferenceGeometry {
            rest = geometry.positions(at: kernel.fill)
        } else {
            let restArea = Geometry.netArea(positions: kernel.reference.restPositions, rings: kernel.reference.rings)
            let scale = restArea > 0.0 ? sqrt(kernel.areaGoal / restArea) : 1.0
            rest = kernel.reference.restPositions.map { $0 * scale }
        }
        let now = outer.map { kernel.state.positions[$0] }, free = outer.map { rest[$0] }
        let cNow = now.reduce(Vec2.zero, +) / Double(now.count), cRest = free.reduce(Vec2.zero, +) / Double(free.count)
        var dot = 0.0, cross = 0.0
        for (r, p) in zip(free, now) {
            let u = r - cRest, v = p - cNow
            dot += u.x * v.x + u.y * v.y
            cross += u.x * v.y - u.y * v.x
        }
        let length = (dot * dot + cross * cross).squareRoot()
        let (c, s) = length > 1e-18 && length.isFinite ? (dot / length, cross / length) : (1.0, 0.0)
        return free.map { r in
            let u = r - cRest
            return cNow + Vec2(x: c * u.x - s * u.y, y: s * u.x + c * u.y)
        }
    }

    /// A_std of body b: the net area of the normal inflation reference (the fill curve's normal area without one).
    func standardArea(body b: Int) -> Double {
        let reference = bodies[b].kernel.reference
        if let geometry = reference.inflationReferenceGeometry { return Geometry.netArea(positions: geometry.normalPositions, rings: reference.rings) }
        return reference.fillCurve.normalArea
    }

    /// Contact force of every admitted pair on body b at the committed state, summed per object (design H.2): -dE_pair/dx
    /// over b's free particles; windows by window index, other balls as `.balloon`, polylines and the ground as `.wall`.
    func retreatContacts(layout: IslandLayout, positions: [Vec2], external: [ExternalFrame], body b: Int) -> [P3RetreatContact] {
        func force(_ gradient: [Double]) -> Vec2 {
            var total = Vec2.zero
            for particle in 0..<layout.particleCounts[b] {
                let base = layout.dofByParticle[layout.particleOffsets[b] + particle]
                if base >= 0 { total = total - Vec2(x: gradient[base], y: gradient[base + 1]) }
            }
            return total
        }
        var contacts: [P3RetreatContact] = []
        // Pairs whose boxes are farther apart than h carry no barrier energy and are skipped.
        let h0 = SelfContactBarrier.activationDistance
        let box = Self.bounds(layout.bodySources[b], positions: positions)
        for other in bodies.indices where other != b && pairFilter.bodyAdmitted[b][other] {
            if !Self.boxesOverlap(box, Self.bounds(layout.bodySources[other], positions: positions), margin: h0) { continue }
            let contribution = crossContact(layout: layout, positions: positions, first: b, second: other)
            if contribution.energy > 0.0 { contacts.append(P3RetreatContact(source: .balloon, force: force(contribution.gradient))) }
        }
        for k in external.indices where pairAdmitted[b][k] {
            if !Self.boxesOverlap(box, Self.bounds(layout.obstacleSources[k], positions: positions), margin: h0) { continue }
            let contribution = externalContact(layout: layout, positions: positions, body: b, obstacle: k, external: external)
            if contribution.energy > 0.0 {
                let source: P3RetreatContactSource = k >= configuration.obstacles.count ? .window(k - configuration.obstacles.count) : .wall
                contacts.append(P3RetreatContact(source: source, force: force(contribution.gradient)))
            }
        }
        if let ground = configuration.ground, pairFilter.groundAdmitted[b] {
            let contact = groundContact(layout: layout, positions: positions, body: b, ground: ground)
            if contact.energy > 0.0 {
                var total = Vec2.zero
                for (dof, value) in contact.gradient where dof % 2 == 1 { total = total - Vec2(x: 0.0, y: value) }
                contacts.append(P3RetreatContact(source: .wall, force: total))
            }
        }
        for (wall, plane) in wallPlanes[b].enumerated() where pairFilter.wallAdmitted[b][wall] {
            let contact = halfPlaneContact(layout: layout, positions: positions, body: b, plane: plane)
            if contact.energy > 0.0 {
                var total = Vec2.zero
                for (dof, value) in contact.gradient {
                    if dof % 2 == 0 { total.x -= value } else { total.y -= value }
                }
                contacts.append(P3RetreatContact(source: .wall, force: total))
            }
        }
        return contacts
    }

    /// Readings of body b on the committed state (design H.2): contact forces, outline, posed free shape, delta_A = 1 -
    /// A/A_std, the largest single-window coverage of the outline's bounding box by a normal-layer window whose pair with
    /// the ball is not admitted (deferred, or excluded while the ball is retreated; 1.x `windowCoverage`), every window
    /// rectangle, and the layer, pin, removal, disabled and held flags. The product scene supplies the screen-area
    /// crowding result; direct data World callers retain the default false value.
    func retreatReadings(body b: Int, layout: IslandLayout, positions: [Vec2], external: [ExternalFrame]) -> P3RetreatReadings {
        let kernel = bodies[b].kernel
        let boundary = outerBoundary(body: b).map { kernel.state.positions[$0] }
        var readings = P3RetreatReadings(layer: P3RetreatLayer(pairFilter.layers[b]), boundary: boundary, freeShape: retreatFreeShape(body: b))
        readings.crowded = retreat.crowded
        readings.isPinned = hands.pinned[b]
        readings.isRemoving = pairFilter.removing[b]
        readings.retreatDisabled = retreat.disabled[b]
        readings.isHeld = hands.effective(.grab, body: b) != nil || hands.effective(.move, body: b) != nil
        readings.contacts = retreatContacts(layout: layout, positions: positions, external: external, body: b)
        readings.areaDeficit = 1.0 - Geometry.netArea(positions: kernel.state.positions, rings: kernel.reference.rings) / standardArea(body: b)
        readings.windows = configuration.windows.enumerated().map { k, window in
            let r = window.rectangle(at: obstacleTime)
            return P3RetreatWindow(id: k, frame: P3RetreatRect(x: r.left, y: r.bottom, width: r.right - r.left, height: r.top - r.bottom),
                                   blocksNormalLayer: window.layer == .normal)
        }
        let box = P3RetreatRect.bounding(boundary)
        let area = box.width * box.height
        if area > 1e-12 {
            for w in readings.windows where w.blocksNormalLayer && !pairAdmitted[b][configuration.obstacles.count + w.id] {
                let x0 = max(w.frame.minX, box.minX), x1 = min(w.frame.maxX, box.maxX)
                let y0 = max(w.frame.minY, box.minY), y1 = min(w.frame.maxY, box.maxY)
                guard x1 > x0, y1 > y0 else { continue }
                let ratio = (x1 - x0) * (y1 - y0) / area
                if ratio > readings.coverage { readings.coverage = ratio; readings.coveringWindowID = w.id }
            }
        }
        return readings
    }

    // MARK: Retreat frame (design H.3: frame start, before the first piece)

    /// Runs the controller for every body in index order (one RNG) on the committed state and issues the layer commands of
    /// its events; the result waits in `retreat.pending` and is committed with the first piece of the frame.
    private mutating func discardPendingRetreatFrame() {
        // Review H1: an earlier attempt of this frame failed before its first piece committed; its layer commands are still
        // waiting in `pendingLayers`. Withdraw those it wrote (unless another command replaced them since), so that the
        // recomputed step, which may decide differently (new commands, another dt), issues the only layer command.
        if let stale = retreat.pending {
            for issued in stale.issuedLayers.reversed() where pairFilter.pendingLayers[issued.body] == issued.layer {
                pairFilter.pendingLayers[issued.body] = issued.prior
            }
            retreat.pending = nil
        }
    }

    mutating func prepareRetreatFrame(dt: Double) {
        guard let settings = configuration.retreat?.settings else { return }
        discardPendingRetreatFrame()
        let external = committedExternal
        let layout = makeLayout(bodyIndices: Array(bodies.indices), external: external)
        let positions = islandPositions(layout: layout, bodyPositions: bodies.map(\.kernel.state.positions), external: external)
        var frame = WorldRetreatFrame(time: time, states: retreat.states, random: retreat.random, events: [], readings: [], disabled: retreat.disabled)
        for b in bodies.indices {
            let readings = retreatReadings(body: b, layout: layout, positions: positions, external: external)
            let result = P3RetreatController.step(state: frame.states[b], random: frame.random, readings: readings,
                                                  commands: retreat.commands[b], settings: settings, dt: dt)
            frame.states[b] = result.state
            frame.random = result.random
            frame.readings.append(readings)
            frame.events.append(contentsOf: result.events.map { WorldRetreatEvent(time: time, body: b, event: $0) })
            if let disabled = retreat.pendingDisabled[b] { frame.disabled[b] = disabled }
            let prior = pairFilter.pendingLayers[b]
            if result.layer != readings.layer { setLayer(WorldLayer(result.layer), body: b) }
            if let layer = pairFilter.pendingLayers[b], layer != prior { frame.issuedLayers.append(WorldRetreatIssuedLayer(body: b, prior: prior, layer: layer)) }
        }
        retreat.pending = frame
    }

    /// Commits the pending controller frame (called on the trial of the first committed piece of the frame).
    mutating func commitRetreatFrame() -> [WorldRetreatEvent] {
        guard let frame = retreat.pending else { return [] }
        retreat.states = frame.states
        retreat.random = frame.random
        retreat.disabled = frame.disabled
        retreat.commands = Array(repeating: [], count: bodies.count)
        retreat.pendingDisabled = Array(repeating: nil, count: bodies.count)
        retreat.events.append(contentsOf: frame.events)
        retreat.lastReadings = frame.readings
        retreat.frames += 1
        retreat.pending = nil
        return frame.events
    }
}

// MARK: Phase 3 G connections

extension World {
    func connectionPotential() -> Double {
        let positions = bodies.map(\.kernel.state.positions)
        var energy = 0.0
        for band in connections.bands where band.isActive {
            let a = nozzlePosition(band.source, positions: positions)
            let b: Vec2
            switch band.endpoint {
            case .body(let anchor): b = nozzlePosition(anchor, positions: positions)
            case .window(let index, let offset): b = windowBandPoint(index: index, localOffset: offset, at: time, anchor: band.windowEdgeAnchor)
            }
            let extensionLength = max(0.0, (a - b).length - band.restLength)
            energy += 0.5 * band.stiffness * extensionLength * extensionLength
        }
        for pin in connections.pins.compactMap({ $0 }) {
            let a = zip(pin.particles, pin.weights).reduce(Vec2.zero) { $0 + positions[pin.body][$1.0] * $1.1 }
            let delta = a - pin.target
            energy += 0.5 * pin.stiffness * Vec2.dot(delta, delta)
        }
        for node in connections.bindNodes where !node.joined {
            let mass = node.members.map { HandAnchor.inertialMass(bodies[$0.body].kernel) }
            let total = mass.reduce(0.0, +)
            guard total > 0.0 else { continue }
            let mean = zip(node.members, mass).reduce(Vec2.zero) {
                $0 + nozzlePosition($1.0, positions: positions) * ($1.1 / total)
            }
            for i in node.members.indices {
                let distance = (nozzlePosition(node.members[i], positions: positions) - mean).length
                let stretch = max(0.0, distance - node.rest(i, at: time))
                let reduced = mass[i] * (total - mass[i]) / total
                let cap = mass.map { HandAnchor.defaultCoefficients(mass: $0, gravity: 9.81).cap }.max() ?? 2.0
                let stiffness = max(60.0 * 60.0 * reduced, cap / 0.0005)
                energy += 0.5 * stiffness * stretch * stretch
            }
        }
        for node in connections.bindNodes where node.members.count >= 3 {
            for member in node.members {
                for pinch in nozzlePinches[member.body] {
                    let width = (positions[member.body][pinch.first] - positions[member.body][pinch.second]).length
                    let stretch = max(0.0, width - pinch.rest(at: time))
                    energy += 0.5 * pinch.stiffness * stretch * stretch
                }
                for preform in nozzlePreforms[member.body] {
                    energy += preform.energy(positions: positions[member.body], at: time)
                }
            }
        }
        return energy
    }

    func validNozzleAnchor(_ anchor: WorldNozzleAnchor) -> Bool {
        guard bodies.indices.contains(anchor.body) else { return false }
        let count = bodies[anchor.body].kernel.state.positions.count
        let boundary = Set(bodies[anchor.body].boundaryVertices)
        return anchor.knot.0 != anchor.knot.1 && (0..<count).contains(anchor.knot.0)
            && (0..<count).contains(anchor.knot.1) && boundary.contains(anchor.knot.0) && boundary.contains(anchor.knot.1)
    }

    func nozzlePosition(_ anchor: WorldNozzleAnchor, positions: [[Vec2]]) -> Vec2 {
        (positions[anchor.body][anchor.knot.0] + positions[anchor.body][anchor.knot.1]) * 0.5
    }

    func windowBandPoint(index: Int, localOffset: Vec2, at time: Double, anchor: WorldWindowEdgeAnchor? = nil) -> Vec2 {
        let rectangle = configuration.windows[index].rectangle(at: time)
        return windowBandPoint(rectangle: rectangle, localOffset: localOffset, anchor: anchor)
    }

    func windowBandPoint(rectangle: WindowRectangle, localOffset: Vec2, anchor: WorldWindowEdgeAnchor?) -> Vec2 {
        if let anchor, let point = anchor.point(in: rectangle) { return point }
        return Vec2(x: rectangle.left + localOffset.x, y: rectangle.bottom + localOffset.y)
    }

    /// A newly made band starts at its natural length, so the command changes no force or position.
    @discardableResult
    mutating func connectBalloons(_ a: WorldNozzleAnchor, _ b: WorldNozzleAnchor, stiffness: Double,
                                  dampingRatio: Double, activationLength: Double) throws -> Int {
        guard validNozzleAnchor(a), validNozzleAnchor(b), a.body != b.body,
              stiffness > 0.0, stiffness.isFinite, dampingRatio >= 0.0, dampingRatio.isFinite,
              activationLength > 0.0, activationLength.isFinite else { throw WorldInputError.invalidConnection }
        let positions = bodies.map(\.kernel.state.positions)
        let length = (nozzlePosition(a, positions: positions) - nozzlePosition(b, positions: positions)).length
        let before = connectionPotential()
        let id = connections.nextBandID
        connections.nextBandID += 1
        connections.bands.append(WorldRubberBand(id: id, source: a, endpoint: .body(b), restLength: length,
                                                stiffness: stiffness, dampingRatio: dampingRatio,
                                                activationLength: activationLength, isActive: true))
        connections.pendingSwitchEnergy += connectionPotential() - before
        requestSleepWake()
        return id
    }

    /// 1.x segment-to-rectangle entry: an outside knot connects to the first rectangle boundary along the click ray.
    static func windowEntry(from a: Vec2, to b: Vec2, rectangle: WindowRectangle) -> Vec2? {
        if a.x >= rectangle.left && a.x <= rectangle.right && a.y >= rectangle.bottom && a.y <= rectangle.top { return a }
        let d = b - a
        var enter = 0.0, leave = 1.0
        for axis in 0..<2 {
            let start = axis == 0 ? a.x : a.y
            let change = axis == 0 ? d.x : d.y
            let lo = axis == 0 ? rectangle.left : rectangle.bottom
            let hi = axis == 0 ? rectangle.right : rectangle.top
            if abs(change) < 1e-12 {
                if start < lo || start > hi { return nil }
                continue
            }
            var t0 = (lo - start) / change, t1 = (hi - start) / change
            if t0 > t1 { swap(&t0, &t1) }
            enter = max(enter, t0)
            leave = min(leave, t1)
            if enter > leave { return nil }
        }
        return a + d * enter
    }

    @discardableResult
    mutating func connectToWindow(_ a: WorldNozzleAnchor, window: Int, clickLocal: Vec2, stiffness: Double,
                                  dampingRatio: Double, activationLength: Double,
                                  stableWindowID: Int? = nil) throws -> Int {
        guard validNozzleAnchor(a), configuration.windows.indices.contains(window), clickLocal.isFinite,
              stiffness > 0.0, stiffness.isFinite, dampingRatio >= 0.0, dampingRatio.isFinite,
              activationLength > 0.0, activationLength.isFinite else { throw WorldInputError.invalidConnection }
        let rectangle = configuration.windows[window].rectangle(at: time)
        let origin = Vec2(x: rectangle.left, y: rectangle.bottom)
        let click = origin + clickLocal
        let knot = nozzlePosition(a, positions: bodies.map(\.kernel.state.positions))
        let hit = Self.windowEntry(from: knot, to: click, rectangle: rectangle) ?? click
        let before = connectionPotential()
        let id = connections.nextBandID
        connections.nextBandID += 1
        connections.bands.append(WorldRubberBand(id: id, source: a, endpoint: .window(index: window, localOffset: hit - origin),
                                                restLength: (knot - hit).length, stiffness: stiffness,
                                                dampingRatio: dampingRatio, activationLength: activationLength,
                                                isActive: true, stableWindowID: stableWindowID,
                                                lastVisibleEndpoint: hit))
        connections.pendingSwitchEnergy += connectionPotential() - before
        requestSleepWake()
        return id
    }

    /// Uses the requested edge directly, even when the knot is inside the window.
    @discardableResult
    mutating func connectToWindowEdge(_ a: WorldNozzleAnchor, window: Int, anchor: WorldWindowEdgeAnchor,
                                      stiffness: Double, dampingRatio: Double, activationLength: Double,
                                      stableWindowID: Int? = nil) throws -> Int {
        guard validNozzleAnchor(a), configuration.windows.indices.contains(window),
              stiffness > 0, stiffness.isFinite, dampingRatio >= 0, dampingRatio.isFinite,
              activationLength > 0, activationLength.isFinite,
              let hit = anchor.point(in: configuration.windows[window].rectangle(at: time)) else {
            throw WorldInputError.invalidConnection
        }
        let rectangle = configuration.windows[window].rectangle(at: time)
        let knot = nozzlePosition(a, positions: bodies.map(\.kernel.state.positions))
        let before = connectionPotential()
        let id = connections.nextBandID
        connections.nextBandID += 1
        connections.bands.append(WorldRubberBand(id: id, source: a,
                                                endpoint: .window(index: window, localOffset: hit - Vec2(x: rectangle.left, y: rectangle.bottom)),
                                                restLength: (knot - hit).length, stiffness: stiffness,
                                                dampingRatio: dampingRatio, activationLength: activationLength,
                                                isActive: true, stableWindowID: stableWindowID,
                                                lastVisibleEndpoint: hit, windowEdgeAnchor: anchor))
        connections.pendingSwitchEnergy += connectionPotential() - before
        requestSleepWake()
        return id
    }

    /// Atomic endpoint replacement is a discrete connection event, using the existing creation energy contract.
    @discardableResult
    mutating func reconnectConnectionToWindowEdge(id: Int, window: Int, anchor: WorldWindowEdgeAnchor,
                                                  stableWindowID: Int) -> Bool {
        guard let index = connections.bands.firstIndex(where: { $0.id == id }),
              connections.bands[index].isActive, case let .window(oldWindow, _) = connections.bands[index].endpoint,
              configuration.windows.indices.contains(oldWindow),
              validNozzleAnchor(connections.bands[index].source), configuration.windows.indices.contains(window),
              let hit = anchor.point(in: configuration.windows[window].rectangle(at: time)) else { return false }
        let previous = connections.bands[index]
        let knot = nozzlePosition(previous.source, positions: bodies.map(\.kernel.state.positions))
        let restLength = (knot - hit).length
        guard knot.isFinite, hit.isFinite, restLength.isFinite else { return false }
        let rectangle = configuration.windows[window].rectangle(at: time)
        let before = connectionPotential()
        connections.bands[index] = WorldRubberBand(id: previous.id, source: previous.source,
            endpoint: .window(index: window, localOffset: hit - Vec2(x: rectangle.left, y: rectangle.bottom)),
            restLength: restLength, stiffness: previous.stiffness, dampingRatio: previous.dampingRatio,
            activationLength: previous.activationLength, isActive: true, stableWindowID: stableWindowID,
            lastVisibleEndpoint: hit, windowEdgeAnchor: anchor)
        connections.pendingSwitchEnergy += connectionPotential() - before
        connections.bandPieces.removeValue(forKey: id)
        requestSleepWake()
        return true
    }

    /// I2a will call this when a window leaves or re-enters the tracking snapshot. The band remains in the table.
    mutating func setConnectionWindowPresent(_ present: Bool, window: Int) {
        guard configuration.windows.indices.contains(window) else { return }
        let positions = bodies.map(\.kernel.state.positions)
        for bandIndex in connections.bands.indices {
            if case .window(let windowIndex, _) = connections.bands[bandIndex].endpoint, windowIndex == window {
                let band = connections.bands[bandIndex]
                guard band.isActive != present else { continue }
                requestSleepWake()
                guard case .window(_, let offset) = band.endpoint else { continue }
                let current = windowBandPoint(index: window, localOffset: offset, at: time, anchor: band.windowEdgeAnchor)
                let anchor = nozzlePosition(band.source, positions: positions)
                func energy(at endpoint: Vec2) -> Double {
                    let stretch = max(0.0, (anchor - endpoint).length - band.restLength)
                    return 0.5 * band.stiffness * stretch * stretch
                }
                if present {
                    let old = band.lastVisibleEndpoint ?? current
                    connections.pendingSwitchEnergy += energy(at: old)
                    connections.pendingBandWork += energy(at: current) - energy(at: old)
                    connections.bands[bandIndex].isActive = true
                    connections.bands[bandIndex].lastVisibleEndpoint = current
                } else {
                    connections.pendingSwitchEnergy -= energy(at: current)
                    connections.bands[bandIndex].isActive = false
                    connections.bands[bandIndex].lastVisibleEndpoint = current
                }
            }
        }
    }

    /// Reactivate only bands whose stable product window reappeared after an N2 removal.
    mutating func restoreConnectionWindow(stableID: Int, at index: Int) {
        guard configuration.windows.indices.contains(index) else { return }
        for bandIndex in connections.bands.indices where connections.bands[bandIndex].stableWindowID == stableID {
            guard case .window(let oldIndex, let offset) = connections.bands[bandIndex].endpoint,
                  oldIndex == -1, !connections.bands[bandIndex].isActive else { continue }
            connections.bands[bandIndex].endpoint = .window(index: index, localOffset: offset)
        }
        setConnectionWindowPresent(true, window: index)
        requestSleepWake()
    }

    /// A CG window ID confirmed absent from the full window list has ended its product connection.
    /// Temporary absence from the onscreen list is handled by removeWindow(at:) instead.
    mutating func disconnectWindow(stableID: Int) {
        let before = connectionPotential()
        connections.bands.removeAll { band in
            guard case .window = band.endpoint else { return false }
            return band.stableWindowID == stableID
        }
        connections.pendingSwitchEnergy += connectionPotential() - before
        connections.bandPieces = connections.bandPieces.filter { id, _ in connections.bands.contains { $0.id == id } }
        requestSleepWake()
    }

    /// The pin uses the same single Gaussian arc-length anchor as a grab, but its spring is unbounded and harder.
    mutating func pin(body: Int, at point: Vec2, dampingRatio: Double) throws {
        guard bodies.indices.contains(body), point.isFinite, dampingRatio >= 0.0, dampingRatio.isFinite else {
            throw WorldInputError.invalidConnection
        }
        let anchor = HandAnchor.grab(kernel: bodies[body].kernel, point: point, gravity: 9.81)
        let before = connectionPotential()
        let mass = HandAnchor.inertialMass(bodies[body].kernel)
        let omega = 40.0
        connections.pins[body] = WorldPin(body: body, particles: anchor.particles, weights: anchor.weights,
                                          target: point, stiffness: omega * omega * mass,
                                          damping: 2.0 * dampingRatio * omega * mass)
        connections.pendingSwitchEnergy += connectionPotential() - before
        setPinned(true, body: body)
        let settings = configuration.retreat?.settings
        let layer: WorldLayer
        if let settings, settings.canRetreat {
            layer = retreat.random.nextUnitDouble() < settings.behindChance ? .back : .front
        } else { layer = .normal }
        commandLayer(layer, body: body, sticky: true)
        requestSleepWake()
    }

    mutating func unpin(body: Int) {
        guard bodies.indices.contains(body), connections.pins[body] != nil else { return }
        let before = connectionPotential()
        connections.pins[body] = nil
        connections.pendingSwitchEnergy += connectionPotential() - before
        setPinned(false, body: body)
        commandLayer(.normal, body: body, sticky: true)
        requestSleepWake()
    }

    /// Exact ordinary-band removal, with the same discrete energy event as bulk disconnect.
    mutating func disconnectConnection(id: Int) {
        guard connections.bands.contains(where: { $0.id == id }) else { return }
        let before = connectionPotential()
        connections.bands.removeAll { $0.id == id }
        connections.pendingSwitchEnergy += connectionPotential() - before
        connections.bandPieces.removeValue(forKey: id)
        requestSleepWake()
    }

    /// A selected body removes only its own shared-node membership and every selected rubber band endpoint.
    /// Pinning survives even .all, matching 1.x ConnectionKinds.
    mutating func disconnect(_ selected: [Int], kinds: WorldConnectionKinds) {
        let ids = Set(selected)
        guard !ids.isEmpty, !kinds.isEmpty else { return }
        let before = connectionPotential()
        connections.bands.removeAll { band in
            switch band.endpoint {
            case .body(let other):
                return kinds.contains(.rubberBandBalloon) && (ids.contains(band.source.body) || ids.contains(other.body))
            case .window:
                return kinds.contains(.rubberBandWindow) && ids.contains(band.source.body)
            }
        }
        if kinds.contains(.sharedNozzle) {
            connections.bindNodes = connections.bindNodes.compactMap { node in
                var remaining = node
                remaining.members = node.members.filter { !ids.contains($0.body) }
                remaining.initialRests = node.members.indices.filter { !ids.contains(node.members[$0].body) }.map { node.initialRests[$0] }
                remaining.equalities = node.equalities.filter { !ids.contains($0.a.body) && !ids.contains($0.b.body) }
                if remaining.joined { completeBindTree(&remaining, at: time, positions: bodies.map(\.kernel.state.positions)) }
                return remaining.members.count > 1 ? remaining : nil
            }
        }
        connections.pendingSwitchEnergy += connectionPotential() - before
        connections.bandPieces = connections.bandPieces.filter { id, _ in connections.bands.contains { $0.id == id } }
        reconcileDynamicSharedNozzles()
        requestSleepWake()
    }

    private mutating func reconcileDynamicSharedNozzles() {
        let active = Set(connections.bindNodes.flatMap { $0.members.map(\.body) })
        for body in sharedNozzleGroup.indices {
            guard let group = sharedNozzleGroup[body], dynamicSharedNozzleGroupIDs.contains(group) else { continue }
            let survivors = sharedNozzleGroup.indices.filter { sharedNozzleGroup[$0] == group && active.contains($0) }
            if !active.contains(body) || survivors.count < 2 {
                sharedNozzleGroup[body] = nil
                nozzleExclusions[body] = nil
                nozzlePinches[body] = []
                nozzlePreforms[body] = []
            }
        }
    }

    /// Begin or merge a shared-nozzle node. Existing exact joins remain active during the new approach stage.
    mutating func bindForever(_ requested: [WorldNozzleAnchor], duration: Double) throws {
        guard duration > 0.0, duration.isFinite, requested.count >= 2,
              requested.allSatisfy(validNozzleAnchor), Set(requested.map(\.body)).count == requested.count else {
            throw WorldInputError.invalidConnection
        }
        var members = requested
        var absorbed: [Int] = []
        var changed = true
        while changed {
            changed = false
            for i in connections.bindNodes.indices where !absorbed.contains(i) {
                let node = connections.bindNodes[i]
                if node.members.contains(where: { member in members.contains(where: { $0.body == member.body }) }) {
                    for member in node.members {
                        if let existing = members.first(where: { $0.body == member.body }) {
                            guard existing == member else { throw WorldInputError.invalidConnection }
                        } else { members.append(member) }
                    }
                    absorbed.append(i)
                    changed = true
                }
            }
        }
        let before = connectionPotential()
        let positions = bodies.map(\.kernel.state.positions)
        let mass = members.map { HandAnchor.inertialMass(bodies[$0.body].kernel) }
        let total = mass.reduce(0.0, +)
        let mean = zip(members, mass).reduce(Vec2.zero) { $0 + nozzlePosition($1.0, positions: positions) * ($1.1 / total) }
        let rests = members.map { (nozzlePosition($0, positions: positions) - mean).length }
        let preserved = absorbed.flatMap { connections.bindNodes[$0].equalities }
        for i in absorbed.sorted().reversed() { connections.bindNodes.remove(at: i) }
        connections.bindNodes.append(WorldBindNode(members: members, initialRests: rests, startedAt: time,
                                                   duration: duration, equalities: preserved))
        connections.pendingSwitchEnergy += connectionPotential() - before
        requestSleepWake()
    }

    /// Bind with the asset's ordered nozzle paths, so the C2 material and CCD exception follows this dynamic G node.
    /// A caller supplies geometry for each requested member; an absorbed existing member keeps its validated mask.
    mutating func bindForever(_ requested: [WorldNozzleAnchor], nozzleMembers: [WorldSharedNozzleMember],
                              duration: Double) throws {
        let requestedIDs = Set(requested.map(\.body))
        guard nozzleMembers.count == requested.count, Set(nozzleMembers.map(\.body)) == requestedIDs else {
            throw WorldInputError.invalidSharedNozzle
        }
        var masks: [Int: WorldNozzleExclusion] = [:]
        for member in nozzleMembers {
            guard bodies.indices.contains(member.body),
                  let anchor = requested.first(where: { $0.body == member.body }),
                  Set([anchor.knot.0, anchor.knot.1]).isSubset(of: Set(member.nozzleVertices)),
                  let mask = Self.nozzleExclusion(member, rings: bodies[member.body].kernel.reference.rings,
                                                  reference: bodies[member.body].kernel.reference.restPositions,
                                                  triangles: bodies[member.body].kernel.reference.triangleConstraints) else {
                throw WorldInputError.invalidSharedNozzle
            }
            masks[member.body] = mask
        }
        var trial = self
        try trial.bindForever(requested, duration: duration)
        guard let node = trial.connections.bindNodes.first(where: { requestedIDs.isSubset(of: Set($0.members.map(\.body))) }),
              node.members.allSatisfy({ masks[$0.body] != nil || trial.nozzleExclusions[$0.body] != nil }) else {
            throw WorldInputError.invalidSharedNozzle
        }
        let group = trial.nextSharedNozzleGroupID
        trial.nextSharedNozzleGroupID += 1
        trial.dynamicSharedNozzleGroupIDs.insert(group)
        for anchor in node.members {
            trial.sharedNozzleGroup[anchor.body] = group
            if let mask = masks[anchor.body] { trial.nozzleExclusions[anchor.body] = mask }
        }
        let positions = trial.bodies.map(\.kernel.state.positions)
        for anchor in node.members {
            let body = anchor.body
            let path = trial.nozzleExclusions[body].map { mask in
                mask.cap.filter(mask.knotVertices.contains)
            }
            let pairs: [(Int, Int)]
            if let path {
                guard path.count >= 4 && path.count.isMultiple(of: 2) else { throw WorldInputError.invalidSharedNozzle }
                pairs = (0..<(path.count / 2)).map { (path[$0], path[path.count - 1 - $0]) }
            } else {
                pairs = trial.nozzlePinches[body].map { ($0.first, $0.second) }
            }
            guard node.members.count < 3 || !pairs.isEmpty else { throw WorldInputError.invalidSharedNozzle }
            let mass = HandAnchor.inertialMass(trial.bodies[body].kernel)
            let cap = HandAnchor.defaultCoefficients(mass: mass, gravity: 9.81).cap
            let stiffness = max(60.0 * 60.0 * mass, cap / 0.00005)
            trial.nozzlePinches[body] = pairs.map { first, second in
                WorldNozzlePinch(first: first, second: second,
                                 initialWidth: (positions[body][first] - positions[body][second]).length,
                                 startedAt: trial.time, duration: duration * 0.5, stiffness: stiffness)
            }
            if node.members.count >= 3, let path,
               let ring = trial.bodies[body].kernel.reference.rings.first(where: { $0.role == .outer })?.indices,
               let first = ring.firstIndex(of: path[0]), let last = ring.firstIndex(of: path[path.count - 1]) {
                let knot = anchor.knot
                let origin = (positions[body][knot.0] + positions[body][knot.1]) * 0.5
                var shoulder = pairs[0]
                for step in 1...ring.count / 4 {
                    let a = ring[(first - step + ring.count) % ring.count]
                    let b = ring[(last + step) % ring.count]
                    if path.contains(a) || path.contains(b) || a == b { break }
                    shoulder = (a, b)
                    if ((positions[body][a] + positions[body][b]) * 0.5 - origin).length >= 0.03 { break }
                }
                let shoulderCenter = (positions[body][shoulder.0] + positions[body][shoulder.1]) * 0.5
                let axis = shoulderCenter - origin
                let axisSquared = axis.lengthSquared
                guard axisSquared > 1e-8 else { throw WorldInputError.invalidSharedNozzle }
                let shoulderDistance = sqrt(axisSquared)
                trial.nozzlePreforms[body] = positions[body].indices.compactMap { particle -> WorldNozzlePreform? in
                    let relative = positions[body][particle] - origin
                    let along = Vec2.dot(relative, axis) / axisSquared
                    guard along >= -0.1 && along <= 1.05 && relative.length <= shoulderDistance + 0.01 else { return nil }
                    let transverse = Vec2.dot(relative, axis.perpendicularCCW) / axisSquared
                    let u = min(1.0, max(0.0, along))
                    let finalScale = 0.3 + 0.7 * u * u * (3.0 - 2.0 * u)
                    return WorldNozzlePreform(particle: particle, knot: knot, shoulder: shoulder,
                                              along: along, transverse: transverse, finalScale: finalScale,
                                              startedAt: trial.time, duration: duration * 0.5,
                                              stiffness: stiffness * 0.25)
                }
            }
        }
        self = trial
        requestSleepWake()
    }

    func completeBindTree(_ node: inout WorldBindNode, at time: Double, positions: [[Vec2]]) {
        guard let first = node.members.first else { return }
        var parent = Dictionary(uniqueKeysWithValues: node.members.map { ($0.body, $0.body) })
        func root(_ body: Int) -> Int {
            var index = body
            while parent[index] != index { index = parent[index]! }
            return index
        }
        for edge in node.equalities { parent[root(edge.b.body)] = root(edge.a.body) }
        for member in node.members.dropFirst() where root(member.body) != root(first.body) {
            node.equalities.append(WorldBindEquality(a: member, b: first,
                                                     initialOffset: nozzlePosition(member, positions: positions)
                                                         - nozzlePosition(first, positions: positions), startedAt: time))
            parent[root(member.body)] = root(first.body)
        }
    }

    /// The penalty is retired only at a piece boundary where every member is within 1 mm and the rest target is zero.
    mutating func joinReadyBindNodes(x0: [[Vec2]]) {
        for index in connections.bindNodes.indices {
            var node = connections.bindNodes[index]
            guard !node.joined, time >= node.startedAt + node.duration else { continue }
            let mass = node.members.map { HandAnchor.inertialMass(bodies[$0.body].kernel) }
            let total = mass.reduce(0.0, +)
            guard total > 0.0 else { continue }
            let mean = zip(node.members, mass).reduce(Vec2.zero) {
                $0 + nozzlePosition($1.0, positions: x0) * ($1.1 / total)
            }
            guard node.members.allSatisfy({ (nozzlePosition($0, positions: x0) - mean).length <= 0.001 }) else { continue }
            let before = connectionPotential()
            node.joined = true
            completeBindTree(&node, at: time, positions: x0)
            connections.bindNodes[index] = node
            connections.pendingSwitchEnergy += connectionPotential() - before
        }
    }

    func bandGeometry(_ band: WorldRubberBand, layout: IslandLayout, external: [ExternalFrame])
        -> (terms: [WorldConnectionMath.Coefficient], fixed: Vec2)? {
        guard let source = layout.bodyIndices.firstIndex(of: band.source.body) else { return nil }
        let offset = layout.particleOffsets[source]
        var terms: [WorldConnectionMath.Coefficient] = [
            (offset + band.source.knot.0, 0.5), (offset + band.source.knot.1, 0.5)
        ]
        switch band.endpoint {
        case .body(let other):
            guard let target = layout.bodyIndices.firstIndex(of: other.body) else { return nil }
            let targetOffset = layout.particleOffsets[target]
            terms += [(targetOffset + other.knot.0, -0.5), (targetOffset + other.knot.1, -0.5)]
            return (terms, .zero)
        case .window(let index, let localOffset):
            guard band.isActive, configuration.windows.indices.contains(index) else { return nil }
            let frame = external[configuration.obstacles.count + index]
            guard let rectangle = frame.window?.rectangle else { return nil }
            return (terms, windowBandPoint(rectangle: rectangle, localOffset: localOffset, anchor: band.windowEdgeAnchor))
        }
    }

    mutating func prepareConnectionPiece(x0: [[Vec2]], external: [ExternalFrame], h: Double) {
        connections.bandPieces = [:]
        connections.bindPieces = []
        connections.pinStarts = Array(repeating: nil, count: bodies.count)
        let layout = makeLayout(bodyIndices: Array(bodies.indices), external: external)
        let positions = islandPositions(layout: layout, bodyPositions: x0, external: external)
        for band in connections.bands {
            guard let geometry = bandGeometry(band, layout: layout, external: external) else { continue }
            let length = (WorldConnectionMath.point(geometry.terms, positions: positions) - geometry.fixed).length
            let taut = min(1.0, max(0.0, (length - band.restLength) / band.activationLength))
            let firstMass = HandAnchor.inertialMass(bodies[band.source.body].kernel)
            let reducedMass: Double
            if case .body(let other) = band.endpoint {
                let secondMass = HandAnchor.inertialMass(bodies[other.body].kernel)
                reducedMass = firstMass * secondMass / (firstMass + secondMass)
            } else { reducedMass = firstMass }
            let damping = 2.0 * band.dampingRatio * sqrt(band.stiffness * reducedMass)
            connections.bandPieces[band.id] = WorldBandPiece(startLength: length, taut: taut, damping: damping)
        }
        for pin in connections.pins.compactMap({ $0 }) {
            let offset = layout.particleOffsets[pin.body]
            let terms = zip(pin.particles, pin.weights).map { (offset + $0.0, $0.1) }
            connections.pinStarts[pin.body] = WorldConnectionMath.point(terms, positions: positions)
        }
        for node in connections.bindNodes {
            guard !node.joined else { connections.bindPieces.append([]); continue }
            let mass = node.members.map { HandAnchor.inertialMass(bodies[$0.body].kernel) }
            let total = mass.reduce(0.0, +)
            let mean = zip(node.members, mass).reduce(Vec2.zero) {
                $0 + nozzlePosition($1.0, positions: x0) * ($1.1 / total)
            }
            let cap = mass.map { HandAnchor.defaultCoefficients(mass: $0, gravity: 9.81).cap }.max() ?? 2.0
            connections.bindPieces.append(node.members.indices.map { i in
                let distance = (nozzlePosition(node.members[i], positions: x0) - mean).length
                let reduced = mass[i] * (total - mass[i]) / total
                let stiffness = max(60.0 * 60.0 * reduced, cap / 0.0005)
                return WorldBandPiece(startLength: distance, taut: 1.0,
                                      damping: 2.0 * sqrt(stiffness * reduced))
            })
        }
    }

    func addConnectionTerms(layout: IslandLayout, positions: [Vec2], external: [ExternalFrame], h: Double,
                            targetTime: Double, includeDamping: Bool,
                            to system: inout GlobalEnergySystem) {
        for band in connections.bands {
            guard let geometry = bandGeometry(band, layout: layout, external: external) else { continue }
            WorldConnectionMath.addBand(geometry.terms, fixed: geometry.fixed, rest: band.restLength,
                                        stiffness: band.stiffness, piece: includeDamping ? connections.bandPieces[band.id] : nil, h: h,
                                        positions: positions, dofByParticle: layout.dofByParticle, to: &system)
        }
        for (local, body) in layout.bodyIndices.enumerated() {
            guard let pin = connections.pins[body] else { continue }
            let offset = layout.particleOffsets[local]
            let terms = zip(pin.particles, pin.weights).map { (offset + $0.0, $0.1) }
            WorldConnectionMath.addPin(terms, target: pin.target, stiffness: pin.stiffness, damping: pin.damping,
                                       start: includeDamping ? connections.pinStarts[body] : nil, h: h, positions: positions,
                                       dofByParticle: layout.dofByParticle, to: &system)
        }
        for (nodeIndex, node) in connections.bindNodes.enumerated() where !node.joined {
            guard node.members.allSatisfy({ layout.bodyIndices.contains($0.body) }) else { continue }
            let mass = node.members.map { HandAnchor.inertialMass(bodies[$0.body].kernel) }
            let total = mass.reduce(0.0, +)
            guard total > 0.0 else { continue }
            let cap = mass.map { HandAnchor.defaultCoefficients(mass: $0, gravity: 9.81).cap }.max() ?? 2.0
            for i in node.members.indices {
                var terms: [WorldConnectionMath.Coefficient] = []
                for j in node.members.indices {
                    let local = layout.bodyIndices.firstIndex(of: node.members[j].body)!
                    let weight = (i == j ? 1.0 : 0.0) - mass[j] / total
                    let offset = layout.particleOffsets[local]
                    terms.append((offset + node.members[j].knot.0, 0.5 * weight))
                    terms.append((offset + node.members[j].knot.1, 0.5 * weight))
                }
                let reduced = mass[i] * (total - mass[i]) / total
                let stiffness = max(60.0 * 60.0 * reduced, cap / 0.0005)
                let piece = includeDamping && connections.bindPieces.indices.contains(nodeIndex)
                    ? connections.bindPieces[nodeIndex][i] : nil
                WorldConnectionMath.addBand(terms, fixed: .zero, rest: node.rest(i, at: targetTime),
                                             stiffness: stiffness, piece: piece, h: h, positions: positions,
                                             dofByParticle: layout.dofByParticle, to: &system)
            }
        }
        for node in connections.bindNodes where node.members.count >= 3 {
            for member in node.members {
                guard let local = layout.bodyIndices.firstIndex(of: member.body) else { continue }
                let offset = layout.particleOffsets[local]
                for pinch in nozzlePinches[member.body] {
                    WorldConnectionMath.addBand([(offset + pinch.first, 1.0), (offset + pinch.second, -1.0)],
                                                 fixed: .zero, rest: pinch.rest(at: targetTime),
                                                 stiffness: pinch.stiffness, piece: nil, h: h, positions: positions,
                                                 dofByParticle: layout.dofByParticle, to: &system)
                }
                if !nozzlePreforms[member.body].isEmpty {
                    let bodyPositions = bodySlice(positions, layout: layout, body: local)
                    for preform in nozzlePreforms[member.body] {
                        preform.add(to: &system, positions: bodyPositions, at: targetTime,
                                    offset: offset, dofByParticle: layout.dofByParticle)
                    }
                }
            }
        }
    }

    func bindEqualities(layout: IslandLayout, positions: [Vec2], at targetTime: Double) -> [WorldConnectionMath.Equality] {
        var rows: [WorldConnectionMath.Equality] = []
        for node in connections.bindNodes {
            for equality in node.equalities {
                guard let a = layout.bodyIndices.firstIndex(of: equality.a.body),
                      let b = layout.bodyIndices.firstIndex(of: equality.b.body) else { continue }
                let a0 = layout.particleOffsets[a], b0 = layout.particleOffsets[b]
                let terms: [WorldConnectionMath.Coefficient] = [
                    (a0 + equality.a.knot.0, 0.5), (a0 + equality.a.knot.1, 0.5),
                    (b0 + equality.b.knot.0, -0.5), (b0 + equality.b.knot.1, -0.5)
                ]
                let residual = WorldConnectionMath.point(terms, positions: positions) - equality.target(at: targetTime)
                for axis in 0..<2 {
                    let entries = terms.compactMap { term -> GlobalEnergyJacobianEntry? in
                        let dof = layout.dofByParticle[term.particle]
                        return dof >= 0 ? GlobalEnergyJacobianEntry(dof: dof + axis, value: term.weight) : nil
                    }
                    rows.append(WorldConnectionMath.Equality(jacobian: entries, residual: axis == 0 ? residual.x : residual.y))
                }
            }
        }
        return rows
    }

    func connectionPieceLedger(x0: [[Vec2]], x1: [[Vec2]], from w0: [ExternalFrame], to w1: [ExternalFrame], h: Double,
                               inertialTarget: [[Vec2]]? = nil, frictionFrames: [WorldFrictionFrame] = [])
        -> (work: Double, bindTargetWork: Double, dissipation: Double, bodyDamping: Double) {
        var work = 0.0, dissipation = 0.0, bodyDamping = 0.0
        var bindTargetWork = 0.0
        let layout = makeLayout(bodyIndices: Array(bodies.indices), external: w1)
        let startPositions = islandPositions(layout: layout, bodyPositions: x0, external: w0)
        let positions = islandPositions(layout: layout, bodyPositions: x1, external: w1)
        for band in connections.bands {
            guard let geometry = bandGeometry(band, layout: layout, external: w1) else { continue }
            let q = WorldConnectionMath.point(geometry.terms, positions: positions) - geometry.fixed
            let length = q.length
            let n = length > 1e-12 ? q / length : Vec2(x: 1.0, y: 0.0)
            let piece = connections.bandPieces[band.id]
            let rate = piece.map { $0.damping * $0.taut * $0.taut / h } ?? 0.0
            let change = piece.map { length - $0.startLength } ?? 0.0
            dissipation += rate * change * change
            let bodyChange = WorldConnectionMath.point(geometry.terms, positions: positions)
                - WorldConnectionMath.point(geometry.terms, positions: startPositions)
            bodyDamping += rate * change * Vec2.dot(n, bodyChange)
            if case .window(let index, let offset) = band.endpoint {
                let old = w0[configuration.obstacles.count + index].window!.rectangle
                let new = w1[configuration.obstacles.count + index].window!.rectangle
                let delta: Vec2
                if let anchor = band.windowEdgeAnchor {
                    delta = windowBandPoint(rectangle: new, localOffset: offset, anchor: anchor)
                        - windowBandPoint(rectangle: old, localOffset: offset, anchor: anchor)
                } else {
                    delta = Vec2(x: new.left - old.left, y: new.bottom - old.bottom)
                }
                let spring = band.stiffness * max(0.0, length - band.restLength)
                work -= (spring + rate * change) * Vec2.dot(n, delta)
            }
        }
        for (body, maybePin) in connections.pins.enumerated() {
            guard let pin = maybePin, let start = connections.pinStarts[body] else { continue }
            let anchor = zip(pin.particles, pin.weights).reduce(Vec2.zero) { $0 + x1[body][$1.0] * $1.1 }
            let delta = anchor - start
            dissipation += pin.damping / h * Vec2.dot(delta, delta)
            bodyDamping += pin.damping / h * Vec2.dot(delta, delta)
        }
        for (nodeIndex, node) in connections.bindNodes.enumerated() where !node.joined {
            let mass = node.members.map { HandAnchor.inertialMass(bodies[$0.body].kernel) }
            let total = mass.reduce(0.0, +)
            guard total > 0.0 else { continue }
            let mean = zip(node.members, mass).reduce(Vec2.zero) {
                $0 + nozzlePosition($1.0, positions: x1) * ($1.1 / total)
            }
            let cap = mass.map { HandAnchor.defaultCoefficients(mass: $0, gravity: 9.81).cap }.max() ?? 2.0
            for i in node.members.indices {
                let distance = (nozzlePosition(node.members[i], positions: x1) - mean).length
                if connections.bindPieces.indices.contains(nodeIndex) {
                    let piece = connections.bindPieces[nodeIndex][i]
                    let change = distance - piece.startLength
                    let rate = piece.damping / h
                    dissipation += rate * change * change
                    bodyDamping += rate * change * change
                }
                let reduced = mass[i] * (total - mass[i]) / total
                let stiffness = max(60.0 * 60.0 * reduced, cap / 0.0005)
                let oldStretch = max(0.0, distance - node.rest(i, at: time))
                let newStretch = max(0.0, distance - node.rest(i, at: time + h))
                bindTargetWork += 0.5 * stiffness * (newStretch * newStretch - oldStretch * oldStretch)
            }
        }
        for node in connections.bindNodes where node.members.count >= 3 {
            for member in node.members {
                for pinch in nozzlePinches[member.body] {
                    let width = (x1[member.body][pinch.first] - x1[member.body][pinch.second]).length
                    let oldStretch = max(0.0, width - pinch.rest(at: time))
                    let newStretch = max(0.0, width - pinch.rest(at: time + h))
                    bindTargetWork += 0.5 * pinch.stiffness * (newStretch * newStretch - oldStretch * oldStretch)
                }
                for preform in nozzlePreforms[member.body] {
                    bindTargetWork += preform.energy(positions: x1[member.body], at: time + h)
                        - preform.energy(positions: x1[member.body], at: time)
                }
            }
        }
        let equalities = bindEqualities(layout: layout, positions: positions, at: time + h)
        if !equalities.isEmpty {
            let friction = islandFrictionRows(frictionFrames, layout: layout, h: h)
            let gradient = assemble(layout: layout, positions: positions, substepStart: x0,
                                    inertialTarget: inertialTarget ?? x1, h: h, external: w1,
                                    friction: friction).system.gradient
            if let lambda = WorldConnectionMath.constraintMultipliers(gradient: gradient, equalities: equalities) {
                let targets = connections.bindNodes.flatMap { $0.equalities }.flatMap { edge -> [Double] in
                    let delta = edge.target(at: time + h) - edge.target(at: time)
                    return [delta.x, delta.y]
                }
                bindTargetWork -= zip(lambda, targets).reduce(0.0) { $0 + $1.0 * $1.1 }
            }
        }
        return (work, bindTargetWork, dissipation, bodyDamping)
    }
}
