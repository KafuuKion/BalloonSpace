import Foundation

public enum RopeMidpointMechanicsError: Error, Equatable {
    case invalidInitialPoints
    case invalidParameter(String)
    case invalidEndpointConfiguration
    case nonFiniteState(String)
    case provenanceFailure(String)
}

/// Impulses are signed impulses on the named receiver, in mass * distance / time.
/// A fixed endpoint reports the impulse it absorbs without moving the window.
public struct RopeMidpointReaction {
    public let endpointAImpulse: Vector2
    public let endpointBImpulse: Vector2
    public let pointerImpulse: Vector2
    public let windowImpulse: Vector2
    public let maximumWindowPenetration: Double
    public let routedLength: Double
    /// Sum of the magnitudes of the chain's second differences (distance units).
    public let bend: Double
}

/// A material rope chain projected during an existing PhysicsWorld substep.
/// Endpoints use live SoftAnchor corrections; only intermediate nodes predict.
public final class RopeMidpointChain {
    public static let intermediateNodeCount = 8
    public static let solverIterations = 12
    public private(set) var positions: [Vector2]
    public let materialLabels: [Double]
    public private(set) var intermediateVelocities: [Vector2]
    public var velocities: [Vector2] { intermediateVelocities }

    private static let nodeInverseMass = 100.0
    private static let bendStiffness = 0.35
    private static let coordinateLimit = 1.0e9

    public init(points: [Vector2]) throws {
        guard points.count == Self.intermediateNodeCount + 2,
              points.allSatisfy(Self.validPosition) else {
            throw RopeMidpointMechanicsError.invalidInitialPoints
        }
        positions = points
        materialLabels = points.indices.map { Double($0) / Double(points.count - 1) }
        intermediateVelocities = Array(repeating: .zero, count: Self.intermediateNodeCount)
    }

    public struct SavedState: Codable {
        public let positions: [Vector2]
        public let velocities: [Vector2]
    }
    public var savedState: SavedState {.init(positions:positions,velocities:intermediateVelocities)}
    public convenience init(saved: SavedState) throws {
        try self.init(points:saved.positions)
        guard saved.velocities.count==Self.intermediateNodeCount,saved.velocities.allSatisfy(Self.finite) else {
            throw RopeMidpointMechanicsError.nonFiniteState("saved velocities")
        }
        intermediateVelocities=saved.velocities
    }

#if BALLOON_SHARED_WET_REFERENCE_FUTURE
    func translateAfterDisplayRemoval(by delta: Vector2) {
        for i in positions.indices { positions[i] += delta }
    }
#endif

    /// Rebase the retained shape to the live endpoints without changing its node velocities.
    func moveEndpointsAfterAbsence(to a: Vector2, and b: Vector2) {
        let startDelta = a - positions[0]
        let endDelta = b - positions[positions.count - 1]
        for index in 1..<(positions.count - 1) {
            let t = materialLabels[index]
            positions[index] += startDelta * (1 - t) + endDelta * t
        }
        positions[0] = a
        positions[positions.count - 1] = b
    }

    /// Pass nil for both grip arguments on release. Node velocity is retained.
    /// The caller completes the balloon substep to reconstruct endpoint velocity.
    /// On failure the chain is uncommitted; live body corrections already applied
    /// remain the caller's responsibility because SoftBalloon has no rollback API.
    public func project(
        bodyA: SoftBalloon,
        bodyB: SoftBalloon?,
        fixedB: Vector2?,
        restLength: Double,
        stiffness: Double,
        dt: Double,
        materialS: Double?,
        target: Vector2?,
        gravity: Vector2 = .zero,
        retentionPerSecond: Double = 0.05,
        wallsAtPosition: ((Vector2) -> [HalfPlaneWall])? = nil,
        windows: [WindowObstacle] = []
    ) throws -> RopeMidpointReaction {
        guard dt.isFinite, dt > 0 else {
            throw RopeMidpointMechanicsError.invalidParameter("dt must be positive and finite")
        }
        guard restLength.isFinite, restLength >= 0 else {
            throw RopeMidpointMechanicsError.invalidParameter("restLength must be nonnegative and finite")
        }
        guard stiffness.isFinite, stiffness >= 0 else {
            throw RopeMidpointMechanicsError.invalidParameter("stiffness must be nonnegative and finite")
        }
        guard (bodyB != nil) != (fixedB != nil) else {
            throw RopeMidpointMechanicsError.invalidEndpointConfiguration
        }
        if let fixedB, !Self.validPosition(fixedB) {
            throw RopeMidpointMechanicsError.invalidParameter("fixedB must be finite and bounded")
        }
        guard (materialS == nil) == (target == nil) else {
            throw RopeMidpointMechanicsError.invalidParameter("materialS and target must be supplied together")
        }
        if let materialS {
            guard materialS.isFinite, materialS >= 0, materialS <= 1 else {
                throw RopeMidpointMechanicsError.invalidParameter("materialS must be in 0...1")
            }
        }
        if let target, !Self.validPosition(target) {
            throw RopeMidpointMechanicsError.invalidParameter("target must be finite and bounded")
        }
        guard Self.finite(gravity),retentionPerSecond.isFinite,retentionPerSecond>=0 else {
            throw RopeMidpointMechanicsError.invalidParameter("gravity/retention must be finite and retention nonnegative")
        }
        try Self.validateBody(bodyA)
        if let bodyB { try Self.validateBody(bodyB) }
        guard positions.allSatisfy(Self.validPosition),
              intermediateVelocities.allSatisfy(Self.finite) else {
            throw RopeMidpointMechanicsError.nonFiniteState("stored chain")
        }

        let anchorA = SoftAnchor.knotMidpoint(balloon: bodyA)
        let anchorB = bodyB.map { SoftAnchor.knotMidpoint(balloon: $0) }
        let last = positions.count - 1
        var weights = Array(repeating: Self.nodeInverseMass, count: positions.count)
        weights[0] = Self.bodyMobility(bodyA, at:anchorA.position(in:bodyA))
        if let bodyB, let anchorB {
            weights[last] = Self.bodyMobility(bodyB, at:anchorB.position(in:bodyB))
        } else {
            weights[last] = 0
        }
        guard weights.allSatisfy({ $0.isFinite && $0 >= 0 }) else {
            throw RopeMidpointMechanicsError.nonFiniteState("anchor inverse mass")
        }

        let oldPositions = positions
        var q = positions
        let retained = pow(retentionPerSecond, dt)
        for i in 1..<last {
            q[i] += intermediateVelocities[i - 1] * (dt * retained) + gravity * (dt * dt)
        }
        var impulseA = Vector2.zero
        var impulseB = Vector2.zero
        var impulsePointer = Vector2.zero
        var impulseWindow = Vector2.zero

        func refreshEndpoints() throws {
            q[0] = anchorA.position(in: bodyA)
            if let bodyB, let anchorB {
                q[last] = anchorB.position(in: bodyB)
            } else if let fixedB {
                q[last] = fixedB
            }
            guard q.allSatisfy(Self.validPosition) else {
                throw RopeMidpointMechanicsError.nonFiniteState("predicted positions")
            }
        }

        // p is the vector Lagrange multiplier increment times the node gradient.
        // Fixed B still receives p/dt as its constraint reaction.
        func apply(_ p: Vector2, at index: Int) throws {
            guard Self.finite(p), Self.finite(p / dt) else {
                throw RopeMidpointMechanicsError.nonFiniteState("constraint impulse")
            }
            let correction = p * weights[index]
            guard Self.finite(correction), Self.validPosition(q[index] + correction) else {
                throw RopeMidpointMechanicsError.nonFiniteState("constraint correction")
            }
            if index == 0 || index == last {
                let magnitude = p.length
                guard magnitude.isFinite else {
                    throw RopeMidpointMechanicsError.nonFiniteState("anchor multiplier")
                }
                if index == 0 {
                    if magnitude > 0 {
                        Self.applyBodyImpulseMultiplier(p, at:anchorA.position(in:bodyA), to:bodyA)
                    }
                    try Self.validateBody(bodyA)
                    impulseA += p * (1 / dt)
                } else {
                    if let bodyB, let anchorB {
                        if magnitude > 0 {
                            Self.applyBodyImpulseMultiplier(p, at:anchorB.position(in:bodyB), to:bodyB)
                        }
                        try Self.validateBody(bodyB)
                    }
                    impulseB += p * (1 / dt)
                }
                try refreshEndpoints()
            } else {
                q[index] += correction
            }
        }

        try refreshEndpoints()
        let segmentCount = last
        let segmentRest = restLength / Double(segmentCount)
        // N identical springs in series need k_segment = N * k_total.
        let distanceAlpha = stiffness > 0 ? (1 / stiffness) / Double(segmentCount) / (dt * dt) : 0
        guard distanceAlpha.isFinite else {
            throw RopeMidpointMechanicsError.invalidParameter("stiffness is too small for dt")
        }
        var distanceLambda = Array(repeating: 0.0, count: segmentCount)
        // 0.35 of a second-difference correction per 1/120s substep, spread
        // over all iterations. This soft regularizer adds no external force.
        let bendRelaxation = 1 - pow(1 - Self.bendStiffness, dt * 120 / Double(Self.solverIterations))

        func solveDistance(_ i: Int) throws {
            try refreshEndpoints()
            let delta = q[i + 1] - q[i]
            let length = delta.length
            guard length.isFinite else {
                throw RopeMidpointMechanicsError.nonFiniteState("segment length")
            }
            if length <= 1.0e-12 { return }
            let c = length - segmentRest
            if c <= 0 && distanceLambda[i] == 0 { return }
            let denominator = weights[i] + weights[i + 1] + distanceAlpha
            guard denominator.isFinite, denominator > 0 else {
                throw RopeMidpointMechanicsError.nonFiniteState("distance denominator")
            }
            let increment = (-c - distanceAlpha * distanceLambda[i]) / denominator
            let updated = min(0, distanceLambda[i] + increment)
            let applied = updated - distanceLambda[i]
            guard applied.isFinite else {
                throw RopeMidpointMechanicsError.nonFiniteState("distance multiplier")
            }
            distanceLambda[i] = updated
            let p = delta * (applied / length)
            try apply(p * -1, at: i)
            try apply(p, at: i + 1)
        }

        func solveBend(_ i: Int) throws {
            try refreshEndpoints()
            let secondDifference = q[i - 1] - q[i] * 2 + q[i + 1]
            let denominator = weights[i - 1] + 4 * weights[i] + weights[i + 1]
            guard denominator.isFinite, denominator > 0 else {
                throw RopeMidpointMechanicsError.nonFiniteState("bend denominator")
            }
            let p = secondDifference * (-bendRelaxation / denominator)
            try apply(p, at: i - 1)
            try apply(p * -2, at: i)
            try apply(p, at: i + 1)
        }

        func solveGrip() throws {
            guard let materialS, let target else { return }
            try refreshEndpoints()
            let coordinate = materialS * Double(last)
            let i = min(last - 1, Int(floor(coordinate)))
            let t = coordinate - Double(i)
            let a = 1 - t
            let denominator = a * a * weights[i] + t * t * weights[i + 1]
            // A grip exactly at fixed B cannot move the window.
            if denominator == 0 { return }
            guard denominator.isFinite, denominator > 0 else {
                throw RopeMidpointMechanicsError.nonFiniteState("grip denominator")
            }
            let p = (q[i] * a + q[i + 1] * t - target) * (-1 / denominator)
            try apply(p * a, at: i)
            try apply(p * t, at: i + 1)
            impulsePointer -= p * (1 / dt)
        }

        // The rounded-window SDF is convex along a segment. Find its deepest
        // point rather than testing beads only (which misses through-crossings).
        func segmentContact(_ i:Int,_ window:WindowObstacle) -> (Double,Double,Vector2) {
            let sdf=window.sdf,delta=q[i+1]-q[i]
            var lo=0.0,hi=1.0
            for _ in 0..<24 {
                let a=lo+(hi-lo)/3,b=hi-(hi-lo)/3
                if sdf.evaluate(q[i]+delta*a).distance < sdf.evaluate(q[i]+delta*b).distance {hi=b} else {lo=a}
            }
            var t=(lo+hi)*0.5, e=sdf.evaluate(q[i]+delta*((lo+hi)*0.5))
            for end in [0.0,1.0] {
                let v=sdf.evaluate(q[i]+delta*end)
                if v.distance<e.distance {t=end;e=v}
            }
            return (t,e.distance,e.normal)
        }
        func solveWindows() throws {
            for window in windows {
                guard window.frame.x.isFinite,window.frame.y.isFinite,window.frame.width.isFinite,
                      window.frame.height.isFinite,window.frame.width>0,window.frame.height>0,
                      window.cornerRadius.isFinite else {throw RopeMidpointMechanicsError.invalidParameter("window geometry")}
                for i in 0..<last {
                    try refreshEndpoints()
                    let (t,d,normal)=segmentContact(i,window)
                    guard d.isFinite,Self.finite(normal) else {throw RopeMidpointMechanicsError.nonFiniteState("window contact")}
                    if d>=0 {continue}
                    let a=1-t,denominator=a*a*weights[i]+t*t*weights[i+1]
                    if denominator<=0 {continue}
                    let p=normal*(-d/denominator)
                    try apply(p*a,at:i);try apply(p*t,at:i+1)
                    impulseWindow -= p/dt
                }
            }
        }

        // Reuse the world's actual display boundary policy, including open
        // connected-display seams. Only free material nodes need projection;
        // balloon endpoints retain their existing body contact owner.
        func solveDisplayWalls() throws {
            guard let wallsAtPosition else { return }
            for i in 1..<last {
                for wall in wallsAtPosition(q[i]) {
                    let n2 = wall.normal.dot(wall.normal)
                    guard Self.finite(wall.normal), wall.offset.isFinite, n2.isFinite, n2 > 0 else {
                        throw RopeMidpointMechanicsError.invalidParameter("display wall")
                    }
                    let distance = q[i].dot(wall.normal) - wall.offset
                    if distance < 0 {
                        try apply(wall.normal * (-distance / (n2 * weights[i])), at: i)
                    }
                }
            }
        }

        for iteration in 0..<Self.solverIterations {
            if iteration.isMultiple(of: 2) {
                for i in 1..<last { try solveBend(i) }
                for i in 0..<last { try solveDistance(i) }
            } else {
                for i in (1..<last).reversed() { try solveBend(i) }
                for i in (0..<last).reversed() { try solveDistance(i) }
            }
            try solveGrip()
            try solveWindows()
            try solveDisplayWalls()
        }
        try refreshEndpoints()
        var maximumPenetration=0.0
        for window in windows {for i in 0..<last {maximumPenetration=max(maximumPenetration,-segmentContact(i,window).1)}}
        let nextVelocities = (1..<last).map { (q[$0] - oldPositions[$0]) * (1 / dt) }
        var routedLength = 0.0
        var bend = 0.0
        for i in 0..<last { routedLength += (q[i + 1] - q[i]).length }
        for i in 1..<last { bend += (q[i - 1] - q[i] * 2 + q[i + 1]).length }
        guard q.allSatisfy(Self.validPosition), nextVelocities.allSatisfy(Self.finite),
              Self.finite(impulseA), Self.finite(impulseB), Self.finite(impulsePointer),
              routedLength.isFinite, bend.isFinite else {
            throw RopeMidpointMechanicsError.nonFiniteState("solved chain")
        }
        positions = q
        intermediateVelocities = nextVelocities
        return RopeMidpointReaction(endpointAImpulse: impulseA, endpointBImpulse: impulseB,
                                    pointerImpulse: impulsePointer, windowImpulse:impulseWindow, maximumWindowPenetration:maximumPenetration, routedLength: routedLength, bend: bend)
    }

    // A knot load moves the balloon's translational/rotational modes, rather
    // than displacing two neck vertices after their membrane solve. This is a
    // generalized rigid-response approximation, not a new material calibration.
    private static func bodyProperties(_ body:SoftBalloon) -> (Double,Vector2,Double) {
        let m=body.solverMasses.reduce(0,+)
        var c=Vector2.zero
        for i in body.solverPositions.indices {c += body.solverPositions[i]*body.solverMasses[i]}
        c *= 1/m
        var inertia=0.0
        for i in body.solverPositions.indices {inertia += body.solverMasses[i]*(body.solverPositions[i]-c).lengthSquared}
        return (m,c,inertia)
    }
    private static func bodyMobility(_ body:SoftBalloon,at p:Vector2)->Double {
        let (m,c,inertia)=bodyProperties(body)
        return 1/m + (inertia>0 ? (p-c).lengthSquared/inertia:0)
    }
    private static func applyBodyImpulseMultiplier(_ p:Vector2,at point:Vector2,to body:SoftBalloon) {
        let (m,c,inertia)=bodyProperties(body)
        let translation=p/m,angle=inertia>0 ? (point-c).cross(p)/inertia:0
        let cosine=cos(angle),sine=sin(angle)
        for i in body.solverPositions.indices {
            let r=body.solverPositions[i]-c
            let spun=Vector2(x:r.x*cosine-r.y*sine,y:r.x*sine+r.y*cosine)
            body.displace(vertex:i,by:translation+spun-r)
        }
    }

    private static func finite(_ p: Vector2) -> Bool {
        p.x.isFinite && p.y.isFinite
    }

    private static func validPosition(_ p: Vector2) -> Bool {
        finite(p)
    }

    private static func validateBody(_ body: SoftBalloon) throws {
        if let reason = body.provenanceFailureReason {
            throw RopeMidpointMechanicsError.provenanceFailure(String(describing: reason))
        }
        guard !body.solverPositions.isEmpty, body.solverPositions.count == body.solverMasses.count,
              body.solverPositions.allSatisfy(validPosition),
              body.solverMasses.allSatisfy({ $0.isFinite && $0 > 0 }) else {
            throw RopeMidpointMechanicsError.nonFiniteState("balloon positions or masses")
        }
    }
    // BEGIN transactional capture (generated by wf5/core/gen.py; Workflow 5 rollback, see eval-txn/README.md)
    /// Copies every stored member; the returned function assigns them back into THIS object.
    func transactionalCapture() -> () -> Void {
        let tx_positions=positions;let tx_intermediateVelocities=intermediateVelocities
        func transactionalRestore() {
            positions=tx_positions;intermediateVelocities=tx_intermediateVelocities
        }
        return transactionalRestore
    }
    // END transactional capture
}

