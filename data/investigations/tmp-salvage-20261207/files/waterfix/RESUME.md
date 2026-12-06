# Thread K resume (2026-12-06, session 10 closed)
Worktree data/worktrees/waterfix, branch claude/2d-waterfix: clean at f53c3e71 (on f5c31572), not pushed.
f53c3e71 = option SoftBalloon.gasAreaMouthRigid (off; roots-in form, gasAreaMouthRigidRoots = true), knobs
areamouthrigid / areamouthroots. All gates measured (see NOTES.md session 10); timing not run (ask coordinator first).
Earlier: 02fb4393 gasAreaFoldClip (merged, off). Ring-0 whole-ring clip: not adoptable (turns the neck flap's hidden
crossing into a visible floor fold, RC air press ~f370; png k10/png/rc-air-{tip,ring0}-370.png).
Open defect behind RC air press needles: the A-side neck wall rolls 16-19 mm past the knot along the floor (from f320).
Not addressed by the rigid mouth option (RC press unchanged). Possible next: limit that roll (neck wall vs knot), or
on-screen look at RC air press near frame 370, neck at the floor.
Tools kept: k10/final-probe (sha f5e6e1c6, = f53c3e71 code), k10/finalon-probe wrapper, k10/buildprobe.sh, k9/press.sh
(needs k9/WaterfixDiagnosticTests.k9.swift copied into Tests/BalloonCoreTests/WaterfixDiagnosticTests.swift; remove before
commit), diag/WaterfixRabbitNotchDiagTests.swift (drop its k10Range/k10Log lines before reuse), k8/presssum.sh, k10/fam.py.
No build caches left (tests2, build deleted).
