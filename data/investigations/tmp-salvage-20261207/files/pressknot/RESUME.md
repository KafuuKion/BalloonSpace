# Thread AV pressknot RESUME (2026-12-06)

Worktree data/worktrees/pressknot, branch claude/2d-pressknot (base 16275c2a).
Task: prove/disprove the held-press knot-fold mechanism; prototype default-off fix.

## Mechanism (from code)
- App press = grabBegin + surfaceForceBegin. surfaceForceBegin replaces the grab anchor with a
  mass-weighted whole-body anchor (PhysicsWorld ~1787). applySurfaceForce's constrained branch
  (grab && !pin) does NOT self-balance: net F goes into the patch (patch carries 0.3 kg hand mass).
- Attachment stage (PhysicsWorld ~5645, "Command holds the body frame"): each substep removes the
  best-fit rotation and translates EVERY vertex so the balloon-mass COM returns to target.
  translate() moves positions only -> velocity impulse -> uniform accel field a ~ F/(M_body+m_hand)
  on every vertex. Knot/neck are not reached by F -> must be dragged by the neck skin -> fold.
- Side effect: hand mass soaks ~m_h/(M+m_h) of the hold reaction -> dent is much stiffer than Q44's
  free-branch calibration.

## Prototype
- PhysicsWorld.commandHoldReactsOnChamber (default off), probe knob holdchamber=1:
  in the constrained branch subtract net force+torque of `applied` from vertices outside
  SoftBalloon.nozzleRegionMask() (nozzle region minus roots, plus knot/lips), by solverMasses.
- Diagnostic PhysicsWorld.diagnosticCommandHoldTranslation (write-only).
- Probe: BS_PRESSTRACE=1 with reqj press<N>/pull<N> writes reqjtrace-<family>-<scen>.csv.

## Status
(see below)

## Results so far (21:50, p-opt1 = mask = nozzle region only)
off (= base physics): hold translation per frame 41 mm at Round press270 -> mean hold accel
  Round 228 m/s2 @100 N, 595 @270 N; Heart 262 / 698 (F/a = 0.44 / 0.39 kg ~ body 35 g + hand 300 g).
  Folds: Round press270 3.65 mm (v32, ~19 mm from knot, forms at press frame 4 when dent ~5 mm),
  Round pull270 4.80, Heart press100 1.95, press270 5.80, pull100 1.70, pull270 5.11.
on (p-opt1, holdchamber=1, spared only 4 nozzle vertices): hold accel ~0 (field moved to force space)
  but folds unchanged at 270 N (Round 3.62/5.05, Heart 4.43/5.21); Heart press100 1.95 -> 0;
  pull100 new transient folds near knot (Round 2.0, Heart 2.81).
Stage dump: Round nozzle region = 6 vertices 163..2 (roots 163/2, knot 164/1, lips 165/0);
  the neck (v32/33 etc.) is in the body chamber region, so p-opt1 still put the uniform
  counter-field on the neck. Mass: total 334.65 g with hand.
Next: p-opt2 spares localNeckRestLengths edges too (hangingNozzleMask).

## p-opt2 (= commit 9e8d2577, mask = nozzle region + localNeckRestLengths edge vertices)
Spared 126/166 (Round), 116/199 (Heart) -> mask covers most of the body, not just the neck.
- Round/Heart: all folds 0 at 30/100/270 press+pull, but dent collapses (Round 270 12.0 -> 1.65 mm,
  Heart 17.3 -> 0.7, Bunny press becomes a bulge -16.9).
- Equal-bulge pull check (p-opt2 pull1000): Round 35.7 mm bulge fold 0 (off pull270 29 mm fold 4.8);
  Heart 44 mm fold 0 (off 50 mm fold 5.1) -> the field on the neck causes the pull folds.
- Equal-dent press check (p-opt2 press1000): Round dent 8.4 fold 4.06 at v161 (5 mm from knot);
  Heart dent 12.7 fold 2.76 -> press has a second cause (confounded: reaction lands near the patch).
- Donut/Notes/Treble: folds kept or worse (Treble pull30 1.52, Notes pull270 8.23).
- Full table: out/all-summary.txt (all-off vs all-on2), traces under out/all-off, out/all-on2.
Rendered frames (p-opt1, BS_KNOT_ZOOM=0.08): out/fr/{off,on}/round-press270/00080.png vs 00058.png
  (rest): neck crushed into an S, mouth blown into a ~23x21 mm bulb, knot at a sharp corner.
Gates: ident-g opt2 vs p-16275c2a ALL IDENTICAL (out/identg-opt2.txt). No Swift tests run (no test
  reaches the off option; test build ~15+ min under load 240).

## Next
1. Real neck classification for the reaction weights (smooth fade over the neck from the roots,
   e.g. referenceNeckResponseWeights-style smoothstep along local neck runs from the root, or arc
   length from the knot up to the probe's neck lenA), so the chamber keeps the reaction and the dent.
2. Press second cause: BS_STAGEDUMP=round:press270:123-126:30/31/32/33/34/161/162/163/164 (press starts
   at frame 121) to see which stage moves the neck (area/gas vs edges vs hold). Hypothesis: dent's
   displaced gas pressurises the soft neck.
3. Inference (not proven): the hold field also acts on the 0.3 kg hand mass at the patch, so only
   about M/(M+m_h) ~ 10% of F presses the skin -> App dent ~15x stiffer than Q44's free-branch
   calibration (2 cm at 20 N).

## Stage dump (22:20) Round press270 off, frame 123 (press frame 3, force still ramping), v31-34 (neck, fold at v32/33)
Per substep (4 per frame): predict moves the neck only 0.02-0.26 mm (F does not reach it);
membrane stage drags it -1.3..-1.9 mm x and area stage -0.9..-1.3 mm x / -0.6..-0.9 y (following the
chamber F pushed); attachment stage (Command hold) moves it back +1.8..+2.6 mm x / +0.8..+1.2 y.
Turn at v32 rises 24 -> 57 deg (membrane) -> 93 deg (area) in the first substep; shape stage
restores it; the post-shape turn grows 23 -> 30 -> 39 -> 51 deg over the four substeps as F ramps.
Output: out/sd2/off.txt.
