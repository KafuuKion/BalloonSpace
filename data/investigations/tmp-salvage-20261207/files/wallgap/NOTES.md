wallgap thread notes (2026-12-05), worktree data/worktrees/wallgap, branch claude/2d-wallgap
Committed: 6b88e0c2 test-only repro (WallGapCertificateReproTests, BALLOON_WALLGAP_REPRO=1).
Uncommitted prototype: wallgap-certificate-gate.patch (SoftBalloon.keepFreeWallGap commit gate).

Logs:
- repro1/2/3: traces before the fix (repro3 = with crossing/certificate before/after checks; WGMOVE/WGCHECK lines in repro3.log stdout)
- fix1: crossing-only gate (UV ok, ear terminal_nonlinear_budget_exhausted)
- fix2/final: certificate gate (UV ok, ear rank_unresolved), floor-0 traces byte-identical to repro2
- phase-*.log: ear floor by phase (settle on/impact off throws; settle off/impact on passes), fix and no fix
- sweep-*.log: settle-length base rates (ear 294..306, uv 114..126); sweep2-*.log: ear 280..320
- prod-*: App construction (no throws anywhere); prod-nofix shows the pass correcting ~210x/frame through frame 1200
