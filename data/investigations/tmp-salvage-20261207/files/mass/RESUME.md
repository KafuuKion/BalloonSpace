# Thread M (mass distribution / landing) — resume notes (stopped 2026-12-06)

Worktree: ~/Documents/Dev/BalloonSpace/data/worktrees/mass, branch claude/2d-mass (not pushed), base 66686b04.
Commits:
- 176d95f6 probe: feel-mode stage diagnostic (BS_FEELSTAGE=<f0>-<f1>, BS_FEELSTAGE_KE=1, BS_FEELSTAGE_VERT=<frame>:<stage>)
- f85048f8 SoftBalloon.membraneRetardationTime (knob kvtau, ms) — REJECTED by the main thread, keep on branch only, do not merge
- 82621870 SoftBalloon.gasMassBlend (knob gmblend, beta; only with gasmass=5; default 1 = old gasmass=5 byte for byte)
ident-g with every switch off: ALL IDENTICAL (m3 and m4 builds).

Frozen probes ($TMPDIR/balloonspace-claude/mass/frozen): base-probe (= wgx-frozen copy), m0 (66686b04),
m1/m2/m3 (diagnostic builds), m4 (= 82621870, use this one).
Tools ($TMPDIR/balloonspace-claude/mass/tools): feel.sh, tip.sh, run-set.sh (press), table.py, pileab.sh, kesum.py, m20.sh.
r0/ and tools/ are read-only for thread O (pile sleep).

## State of the question
No beta passes landing, tip and spikes together (table in the final report; raw in r2/):
- r2/feel.txt, r2/tip.txt, r2/com/*.txt, r2/press.txt, r2/vcmp-<beta>.txt, r2/vcmp-g1only.txt
The trade-off goes to the user (product decision). Pile sleep belongs to thread O; timing was deferred (machine overloaded).

## If resumed (only after the user decides)
Build (about 4-9 min under load):
  cd ~/Documents/Dev/BalloonSpace/data/worktrees/mass
  SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk swift build -c release --product sidepress-probe \
    --scratch-path $TMPDIR/balloonspace-claude/mass/build -j 3
  cp $TMPDIR/balloonspace-claude/mass/build/release/sidepress-probe $TMPDIR/balloonspace-claude/mass/frozen/m5-probe
Measure one beta B (C=gasmass=5,rubber=1,grabhold=1,gmblend=B):
  M=$TMPDIR/balloonspace-claude/mass; P=$M/frozen/m4-probe
  $M/tools/feel.sh $P $M/rX/feel "b=$C"                     # landing, rebounds, drag lag
  $M/tools/tip.sh  $P $M/rX/tip  "b=$C"                     # min h/w at 220/260/300/360 drop frames
  BS_KNOBS=$C $M/tools/run-set.sh $P $M/rX/press press; python3 $M/tools/table.py $M/r0/press-def $M/rX/press
  bash $TMPDIR/balloonspace-claude/emptynotch/bin/runset.sh $P $M/rX/rs "$C"
  python3 $TMPDIR/balloonspace-claude/emptynotch/bin/vcmp.py base:$M/r1/rs/def/vsp new:$M/rX/rs/vsp
  Mass centre: BS_KNOBS=$C BS_GRABJUMP=1 BS_GRABJUMP_MODES=1 BS_DROP_FRAMES=220 $P ~/Documents/Dev/BalloonSpace $M/rX/x 0.6 0.4 3 0 feel | grep 'grabjump: mass'
  Identity (switches off): bash $TMPDIR/balloonspace-claude/perf20b/tools/ident-g.sh <label> $TMPDIR/balloonspace-claude/wgx-frozen/sidepress-probe <probe>
Not yet done: many20 timing (deferred), pile sleep per beta (thread O), spike source split per family
(compare r2/vcmp-g1only.txt with r2/vcmp-<beta>.txt to see which spikes come from grabhold vs mass).
Delete $M/build after any build. Do not run the App.

## Findings to keep
- Landing bounce = knot-first landing pushes the neck protrusion (part of the single chamber outline; chamber
  area constant) into the body; outline-shape restoration (membrane rows + shape matching) returns it through
  the floor. Softness slider controls it strongly (candidate hop 77/58/46 mm at softness 25/50/75).
  Default hides it because the heavy neck stops inelastically.
- Membrane viscosity (kvtau) saturates at hop 52 mm and moves default drag lag 19.2 -> 22-24 mm: rejected.
- 1.2.2 (869ad59b) used the same per-vertex equal split as today's default; its ~28 mm offset came from its
  mesh (uniform circle + 6-vertex mouth), not a different rule.
