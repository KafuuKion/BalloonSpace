# final_patch.py <worktree>: apply the final storedVelocityExcludesTransport option to a clean checkout (git checkout first)
import sys, os
W = sys.argv[1]
def edit(path, pairs):
    p = os.path.join(W, path); s = open(p).read()
    for old, new in pairs:
        assert s.count(old) == 1, (path, old[:90], s.count(old))
        s = s.replace(old, new)
    open(p, 'w').write(s)

edit("Sources/BalloonCore/GasEnvironment.swift", [(
"""    public var membraneTransport: Double = 0.25
""",
"""    public var membraneTransport: Double = 0.25
    /// The stored velocity reads the real motion: the history transport of each substep is kept apart from it
    /// (option, default false; see `SoftBalloon.velocityCarry`). The motion is the same either way.
    public var storedVelocityExcludesTransport: Bool = false
""")])

edit("Sources/BalloonCore/PhysicsWorld.swift", [(
"""    static var membraneTransport: Double = 0.25
""",
"""    static var membraneTransport: Double = 0.25
    /// `SolverOptions.storedVelocityExcludesTransport` for every body (option, default false): each body's
    /// `velocities` read its real motion instead of the solver velocity, which carries the history transport.
    public static var storedVelocityExcludesTransport = false
"""), (
"""        o.membraneTransport = PhysicsWorld.membraneTransport
        return o""",
"""        o.membraneTransport = PhysicsWorld.membraneTransport
        o.storedVelocityExcludesTransport = PhysicsWorld.storedVelocityExcludesTransport
        return o"""), (
"""        for i in 0..<body.vertexCount {
            body.setVertex(i, velocity: oldBody.solverVelocities[i])
        }
        body.isTied = oldBody.isTied""",
"""        for i in 0..<body.vertexCount {
            body.setVertex(i, velocity: oldBody.solverVelocities[i])
        }
        body.velocityCarry = oldBody.velocityCarry
        body.isTied = oldBody.isTied""")])

edit("scripts/dev/sidepress-probe/main.swift", [(
"""    case "lss": PhysicsWorld.liquidSurfaceSleepsSettled""",
"""    case "vxt": PhysicsWorld.storedVelocityExcludesTransport = value != 0   // body velocities read the real motion (history transport kept apart; motion unchanged)
    case "lss": PhysicsWorld.liquidSurfaceSleepsSettled""")])

F = "Sources/BalloonCore/SoftBalloon.swift"
edit(F, [(
"""    public var velocities: [Vector2] { workingVelocities }
""",
"""    /// The stored velocity. With `SolverOptions.storedVelocityExcludesTransport` it is the real motion of the
    /// last substep: the solver velocity plus the history transport it carries (`velocityCarry`).
    public var velocities: [Vector2] {
        guard velocityCarry.count == vertexCount else { return workingVelocities }
        return (0..<vertexCount).map { workingVelocities[$0] + velocityCarry[$0] }
    }
"""), (
"""    public static var transportOnlyNewPenetration = true
    /// 上一子步各顶点的穿透深度""",
"""    public static var transportOnlyNewPenetration = true
    /// The history transport of the last substep as a velocity (`SolverOptions.storedVelocityExcludesTransport`,
    /// option, default off; empty while it is off).
    ///
    /// Several passes move a vertex together with its history, so that part of the move stays out of the
    /// velocity reconstruction: the membrane pass by `membraneTransport` of its correction, the knot and
    /// nozzle-tip projections, new contact penetration, window sweeps. At rest the membrane correction is the
    /// same every substep (to well under a micrometre) and the area, edge, shape and contact passes take it back,
    /// so the body stays where it is while the history stays moved: the reconstructed velocity reads
    /// -transport x correction / dt with no motion behind it. On the App's World a resting dry body stores 25 to
    /// 240 times its real displacement rate (Round 9.7 against 0.38 mm/s, Treble 14.4 against 0.27 mm/s, up to
    /// 150 mm/s on single vertices where the outline is pressed out of its goal shape), a body holding water 4 to
    /// 33 times. That velocity is solver state, not something the solver can drop: the next prediction uses it,
    /// and the same sustained transport is what lets the membrane dissipate an impact (moving the history only by
    /// the change of the membrane transport removes the resting part and raises the free-fall rebounds from 37.1
    /// to 43.5 mm; giving wall friction the real motion moves the drag lag from 19.2 to 6.4 mm).
    /// With the option the solver keeps its velocity and this array holds `(history - substep start) * k / dt`
    /// (k the velocity retention of the substep); `velocities`, `momentum` and `centerVelocity` read the solver
    /// velocity plus it, the real displacement rate of the substep under the same filters. The motion is
    /// bit-identical with the option on or off.
    var velocityCarry: [Vector2] = []
    /// The open substep's start pose (only while the option is on).
    var velocityCarryStart: [Vector2] = []
    /// A velocity reset drops the carried transport with the velocity it belongs to.
    func clearVelocityCarry() { if !velocityCarry.isEmpty { velocityCarry = [] } }
    /// 上一子步各顶点的穿透深度"""), (
"""        restartSelfCCDReference()
        workingPreviousPositions = workingPositions
        recordAuthoredDBirthStage("0种子")""",
"""        restartSelfCCDReference()
        workingPreviousPositions = workingPositions
        if options.storedVelocityExcludesTransport { velocityCarryStart = workingPositions }
        else if !velocityCarry.isEmpty || !velocityCarryStart.isEmpty { velocityCarry = []; velocityCarryStart = [] }
        recordAuthoredDBirthStage("0种子")"""), (
"""        for i in 0..<vertexCount { workingVelocities[i] = (workingPositions[i] - workingPreviousPositions[i]) * invDt }
        let acceptedConstraintVelocity = constrainedRigidVelocity(workingVelocities)""",
"""        for i in 0..<vertexCount { workingVelocities[i] = (workingPositions[i] - workingPreviousPositions[i]) * invDt }
        if options.storedVelocityExcludesTransport && velocityCarryStart.count == vertexCount {
            // This substep's history transport, kept apart so the stored velocity reads the real motion.
            let k = options.velocityRetentionPerSecond < 1.0 ? pow(options.velocityRetentionPerSecond, dt) : 1.0
            if velocityCarry.count != vertexCount { velocityCarry = Array(repeating: .zero, count: vertexCount) }
            for i in 0..<vertexCount { velocityCarry[i] = (workingPreviousPositions[i] - velocityCarryStart[i]) * (k * invDt) }
        }
        let acceptedConstraintVelocity = constrainedRigidVelocity(workingVelocities)"""), (
"""            workingVelocities[i] = .zero
        }
        restartSelfCCDReference()
        updateRegionGeometry()
    }
""",
"""            workingVelocities[i] = .zero
        }
        clearVelocityCarry()
        restartSelfCCDReference()
        updateRegionGeometry()
    }
"""), (
"""        if resetVelocity {
            workingVelocities = Array(repeating: .zero, count: vertexCount)
            workingPreviousPositions = workingPositions
        }""",
"""        if resetVelocity {
            workingVelocities = Array(repeating: .zero, count: vertexCount)
            workingPreviousPositions = workingPositions
            clearVelocityCarry()
        }"""), (
"""        workingVelocities = Array(repeating: v, count: vertexCount)
    }""",
"""        workingVelocities = Array(repeating: v, count: vertexCount)
        clearVelocityCarry()
    }"""), (
"""        restartSelfCCDReference()
        workingVelocities = Array(repeating: .zero, count: vertexCount)
        updateRegionGeometry()
        updateVirialPressure(options: options)""",
"""        restartSelfCCDReference()
        workingVelocities = Array(repeating: .zero, count: vertexCount)
        clearVelocityCarry()
        updateRegionGeometry()
        updateVirialPressure(options: options)"""), (
"""        workingPositions=candidate;workingPreviousPositions=candidate
        workingVelocities=Array(repeating:.zero,count:vertexCount)
        restartSelfCCDReference();updateRegionGeometry()""",
"""        workingPositions=candidate;workingPreviousPositions=candidate
        workingVelocities=Array(repeating:.zero,count:vertexCount);clearVelocityCarry()
        restartSelfCCDReference();updateRegionGeometry()"""), (
"""        workingVelocities=saved.velocities
        workingPreviousPositions=saved.previous;workingMasses=saved.masses""",
"""        workingVelocities=saved.velocities;clearVelocityCarry()
        workingPreviousPositions=saved.previous;workingMasses=saved.masses"""), (
"""            let v = workingVelocities[i]
            workingVelocities[i] = Vector2(x: v.x * ca - v.y * sa, y: v.x * sa + v.y * ca)
        }""",
"""            let v = workingVelocities[i]
            workingVelocities[i] = Vector2(x: v.x * ca - v.y * sa, y: v.x * sa + v.y * ca)
            if velocityCarry.count == vertexCount {
                let c = velocityCarry[i]
                velocityCarry[i] = Vector2(x: c.x * ca - c.y * sa, y: c.x * sa + c.y * ca)
            }
        }"""), (
"let tx_lastPenetration=lastPenetration;",
"let tx_lastPenetration=lastPenetration;let tx_velocityCarry=velocityCarry;let tx_velocityCarryStart=velocityCarryStart;"), (
";lastPenetration=tx_lastPenetration;",
";lastPenetration=tx_lastPenetration;velocityCarry=tx_velocityCarry;velocityCarryStart=tx_velocityCarryStart;"),
])
print("final patch applied")
