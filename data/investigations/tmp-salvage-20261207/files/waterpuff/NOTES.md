# waterpuff investigation (2026-12-05)
Worktree data/worktrees/waterpuff, branch claude/2d-waterpuff; commit 93ca4ea6 = Tests/BalloonCoreTests/WaterPuffReproTests.swift (test-only).
Uncommitted in worktree: prototype Sources diff (= prototype-sources.diff here) and Tests/BalloonCoreTests/WaterPuffDiagnosticTests.swift
(diagnostic/prototype tests; needs the prototype diff to compile).
Logs: run1.log (baseline 2 repro tests), diag1.log (per-frame diagnosis, HEAD), diag2.log (dry vs wet crossings, B1),
diag3.log (B1/B2 first try, admission A whole-puff, App recovery sim), diag4.log (stack traces of the refused wet evaluation,
reopen after air), diag5.log (A narrowed, B2 incl. lipDischarge), diag6.log (B1+B2), repro-head*.log (committed test at HEAD).
Prototype toggles (all default off = HEAD): FixedDepthCavity.prototypeLocalCrossingRing (B1), SoftBalloon.prototypeHoldWetOnGeometryRefusal (B2),
PhysicsWorld.prototypeAdmissionChecksPuffRoom (A), SelectedWetEvaluationRequest.prototypeTraceRefusals (trace only).
