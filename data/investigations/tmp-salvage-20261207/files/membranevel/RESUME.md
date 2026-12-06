# Thread T (membrane stored velocity) resume point
Worktree data/worktrees/membranevel, branch claude/2d-membranevel from main 9fe1d1a0. Not pushed.
Started 2026-12-06 07:49. Status: audit in progress.
- diag-src/MembraneVelDiagTests.swift: untracked diag test (copied into Tests/BalloonCoreTests while running; never commit).
- testbuild/, probebuild/: own SwiftPM scratch (delete at the end).

## Findings so far (08:10)
- App path: iterative membrane pass (projectMembraneBending, transport 0.25), numerical response off.
- Audit (round/treble at rest): strict period-1 fixed point (per-stage mean field = RMS). Ghost = history transport:
  membrane t*D (D ~136 um/substep round dry3, 227 um treble) + stage 6.5 (knot/nozzle-tip projection) ~22 um.
  Stored 9.65 mm/s vs real 0.38 (round dry3, ratio 25), treble 14.4 vs 0.28 (ratio 51, vmax 149 mm/s).
- membraneTransportMode=1 (transport only the change): feel 43.5/21.9/19.3/18.1, drag line missing -> REJECTED.
  The sustained transport is the dissipation that sets feel; the resting ghost is the same term.
- old mode 2 (carry into next prediction, consumers see real): feel 37.7/18.8/16.0/13.3 lag 19.8 -> consumers matter.
- New option velocityExcludesTransport (vxt): 1 readout only (public velocities = solver v + carry), 2 wall/window
  friction on real motion, 3 also approach. Probe t2.
- ident-g defaults on t1: ALL IDENTICAL.

## 08:20
- dry3 audit all families (out/a1-base): ratio stored/real 25-239; ghost mostly on mouth vertices (knot pair + lips 50-150 mm/s).
  Source split per family: membrane transport 7-14 mm/s RMS, attach stage (knot/nozzle tip, 6.5) 0.1-5.3 mm/s.
- t2 feel: vxt=1 identical; vxt=2 40.2/22.8/20.1/18.7 lag 6.4; vxt=3 39.9/22.7/20.1/18.7 lag 6.2 -> friction must keep solver velocity.
- ident t2 defaults ALL IDENTICAL; vxt=1 all vertex hashes + files identical, stdout differs only by "knobs: vxt=1".
- Running: bin/audits.sh (a2-base, a2-vxt1, a2-mtm1, s2-base, s2-vxt1), runset rs-base vs rs-vxt1.
- Plan: drop membraneTransportMode (rejected) and vxt 2/3 (rejected) before commit; keep vxt as Bool readout option.

## PAUSED 2026-12-06 ~08:55 (usage limit). Nothing committed.
Worktree has UNCOMMITTED prototype (membraneTransportMode=1 wrapper + velocityExcludesTransport 0-3) and the untracked
diag test Tests/BalloonCoreTests/MembraneVelDiagTests.swift (never commit). bin/audits.sh may still be running (s2-* sleep traces).
Results: feel t1/t2 (logs/feel-t*.txt), ident (logs/ident-t*.txt), audits out/a2-base, a2-vxt1, a2-mtm1 (if finished), runset rs-*.
Next steps:
1. When audits.sh is done: cd worktree; git checkout -- Sources scripts; rm Tests/BalloonCoreTests/MembraneVelDiagTests.swift
2. python3 bin/final_patch.py <worktree>  (Bool option PhysicsWorld.storedVelocityExcludesTransport, knob vxt)
3. cp diag-src/StoredVelocityTests.swift Tests/BalloonCoreTests/ ; bin/probebuild.sh t3 ; ident-g defaults and vxt=1; feel "" vxt=1
4. run_filter final 'StoredVelocityTests|ContactTests|AttachmentTests|SizeMultiplierTests|WorldTests'
5. commit (option off), delete probebuild/ testbuild/.

## FINISHED 2026-12-06 (continued after the pause): commit a4cb8abf on claude/2d-membranevel (not pushed, worktree clean)
Option PhysicsWorld.storedVelocityExcludesTransport (knob vxt, default false). Rejected variants (mode 1, friction on
real motion) are not in the commit; numbers in the commit message and out/a2-mtm1, logs/feel-t1/t2.
Final gates on frozen/t3: ident defaults ALL IDENTICAL; vxt=1 identical except knob echo; feel identical; regression
StoredVelocityTests pass; AttachmentTests, SizeMultiplierTests, SurfaceForceTests pass (ContactTests is XCTest: not run by CLT).
Sleep traces out/s2-*: identical sleep frames; asleep stored 8.4-14.4 -> 0.02-0.58 mm/s.
Kept: diag-src/ (MembraneVelDiagTests.swift never commit; StoredVelocityTests.swift copy), bin/, out/, logs/, frozen/t3.
Build caches deleted. Delete this folder after the merge.
