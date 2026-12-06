import sys
p = sys.argv[1]
s = open(p).read()
def rep(old, new):
    global s
    assert s.count(old) == 1, (s.count(old), old[:80])
    s = s.replace(old, new)

rep('''        noteAngular("接触")
        if PhysicsWorld.parallelBodyStages && balloons.count >= PhysicsWorld.parallelBodyStagesMinBalloons {
            let empty = balloons.map { presetEmptyIDs.contains($0.id) }
''', '''        noteAngular("接触")
        // With no command hold, pin, band, shared node, stage hook or angular budget, every step
        // from the internal constraints to the shared endpoint preparation reads and writes only
        // its own body, so each body runs them all in one parallel stage (see
        // `prepareInternalToEndpointConcurrently`).
        let fusedToEndpoint = PhysicsWorld.parallelBodyStages
            && balloons.count >= PhysicsWorld.parallelBodyStagesMinBalloons
            && runtimeBackend == .ownedProduction && surfaceForce == nil && pins.isEmpty && rubberBands.isEmpty
            && sharedNodes.isEmpty && SoftBalloon.diagnosticAnyStageHook == nil && !PhysicsWorld.debugAngularBudget
        if fusedToEndpoint {
            try prepareInternalToEndpointConcurrently(dt: dt, env: env, options: opts,
                presetEmpty: balloons.map { presetEmptyIDs.contains($0.id) },
                walls: balloons.map { substepWalls[$0.id] ?? [] })
        } else {
        if PhysicsWorld.parallelBodyStages && balloons.count >= PhysicsWorld.parallelBodyStagesMinBalloons {
            let empty = balloons.map { presetEmptyIDs.contains($0.id) }
''')
rep('''        try checkProvenanceBodyFailures(phase: "late_internal_projection")
        if let hook = SoftBalloon.diagnosticAnyStageHook { for b in balloons { hook("6.5附着", b.body) } }
''', '''        try checkProvenanceBodyFailures(phase: "late_internal_projection")
        if let hook = SoftBalloon.diagnosticAnyStageHook { for b in balloons { hook("6.5附着", b.body) } }
        } // !fusedToEndpoint
''')
rep('''            if PhysicsWorld.parallelBodyStages && balloons.count >= PhysicsWorld.parallelBodyStagesMinBalloons {
                // Walls and the static material order stay serial (world methods); the per-body
''', '''            if fusedToEndpoint {
                // Prepared in the per-body stage after the internal constraints.
            } else if PhysicsWorld.parallelBodyStages && balloons.count >= PhysicsWorld.parallelBodyStagesMinBalloons {
                // Walls and the static material order stay serial (world methods); the per-body
''')
rep('''                do { try stage(body, k) } catch { errs[k] = error }
            }
        }
        return errors
    }
}
''', '''                do { try stage(body, k) } catch { errs[k] = error }
            }
        }
        return errors
    }

    /// The internal constraints, the knot, edge-clamp and unfold projections, the static walls with
    /// the static material order, and the shared endpoint preparation, one body per worker. Used by
    /// `substep` only without command hold, pins, bands, shared nodes, stage hook or angular budget,
    /// where every one of these steps reads and writes only its own body (the walls and the
    /// material order were a serial loop before the endpoint stage, the attachment steps serial
    /// loops). A failure is reported as the serial order reported it: the earliest step at which a
    /// body failed, then the first such body in balloon order; a provenance failure of the first
    /// four steps under the name of the check that followed that step, a thrown error as thrown.
    /// Without a failure the world's provenance phase and body end as the endpoint loop left them.
    private func prepareInternalToEndpointConcurrently(dt: Double, env: GasEnvironment, options opts: SolverOptions,
                                                       presetEmpty: [Bool], walls: [[HalfPlaneWall]]) throws {
        let instances = balloons
        let clampStretch = opts.maxEdgeStretch.isFinite, maxStretch = opts.maxEdgeStretch
        let unfoldRate = PhysicsWorld.unfoldRate, unfoldFloor = PhysicsWorld.unfoldFloor
        // Per body: the step at which it stopped with a failure (Int.max: none).
        var failedStep = [Int](repeating: Int.max, count: instances.count)
        let errors = failedStep.withUnsafeMutableBufferPointer { buffer in
            let steps = buffer
            return forEachBodyConcurrently { body, k in
                body.projectInternalConstraints(dt: dt, env: env, options: opts, presetEmpty: presetEmpty[k])
                if body.provenanceFailureReason != nil { steps[k] = 0; return }
                body.projectKnot(dt: dt)
                if body.provenanceFailureReason != nil { steps[k] = 1; return }
                if clampStretch {
                    body.clampEdgeStretch(maxStretch)
                    if body.provenanceFailureReason != nil { steps[k] = 2; return }
                }
                if unfoldRate > 0 {
                    body.unfoldInvertedRegions(rate: unfoldRate, floor: unfoldFloor)
                    if body.provenanceFailureReason != nil { steps[k] = 3; return }
                }
                body.currentNumericalEndpointWallPlanes = walls[k].filter { $0.velocity.lengthSquared == 0 }
                    .map { ($0.normal, $0.offset) }
                for wall in walls[k] { self.projectWallRecording(wall, on: instances[k], dt: dt, normalOnly: true) }
                // As in the serial loops, a provenance failure from here on is left to the next check;
                // only a thrown error stops the body.
                steps[k] = 4
                try body.projectStaticWallMaterialOrder()
                steps[k] = 5
                try body.prepareEndpointForSharedFinalContact()
                body.noteReferenceBendingStage("6.25.prepared-endpoint")
                steps[k] = Int.max
            }
        }
        var first: (step: Int, body: Int)?
        for k in instances.indices where failedStep[k] != Int.max {
            if first == nil || failedStep[k] < first!.step { first = (failedStep[k], k) }
        }
        if let (step, k) = first {
            let b = instances[k]
            if step < 4 {
                // What `checkProvenanceBodyFailures` would have thrown at that check.
                if let failure = provenanceReentryFailure { throw failure }
                let phase = ["internal_constraints", "knot_projection", "edge_clamp", "unfold_projection"][step]
                provenancePhase = phase; provenanceBodyID = b.id; provenanceBody = b.body
                throw ContactLifecycleFailure(reason: b.body.provenanceFailureReason ?? "")
            }
            provenancePhase = "shared_endpoint_prepare"; provenanceBodyID = b.id; provenanceBody = b.body
            if let error = errors[k] { throw error }
        }
        if let last = instances.last {
            provenancePhase = "shared_endpoint_prepare"; provenanceBodyID = last.id; provenanceBody = last.body
        }
    }
}
''')
open(p, "w").write(s)
