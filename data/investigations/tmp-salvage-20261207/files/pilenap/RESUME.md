# Thread AX (pilenap): large piles that never fall asleep
Worktree data/worktrees/pilenap, branch claude/2d-pilenap from 16275c2a.
- frozen/p-16275c2a: base probe (current defaults).
- tools/pilen.sh <probe> <out> "<Ns>" "<layouts>" label=knobs ... (SAVE=1 saves pile.ckpt, DIAG=1 sleep diag trace)
- r/base: baseline 9/10/20 x L0-5, 60 s, saved piles r/base/base-N*-L*/pile.ckpt
## Status
21:47 baseline running.
21:53 baseline (r/base.txt): N9 6/6, N10 5/6 (L5: false deep pairs treble0-round7, round1-round7 => treble1/treble7/round8 18-31 mm/s), N20 2/6 (L1,L3,L4,L5 awake; steady limit cycles, a few vertices 1-2 mm/frame: N20L1 notes3 v153, rc10 v151; N20L3 rc2 v60, rc8 v109, treble9 v229, notes13 v0, rc14 v0).
- tools/loadab.sh: A/B knobs from saved piles (r/base/base-N*-L*/pile.ckpt), r/ld1 = prior options (deepover2, bfavg9, cornerrows, deepv2).
- r/st1, r/st2: BS_PILESTAGE traces (N20L3 rc idx1 v58-62; N20L1 notes idx2 v151-155).
22:12 births (60 s, current defaults, r/births1.txt): dov2 alone 6/5/0 = 11/18; bfavg9+cornerrows+deepover2 6/5/5 = 16/18 (N10 L0 13.9 mm/s, N20 L5 12.2 mm/s left: sub-visible).
  ld1 (20 s from saved piles): no single option clears N20 L3; combos leave knot-region jitter (Notes v264, RC v3; 0.2-0.33 mm/frame, maxdrift <0.45 mm).
  Mechanisms traced: r/st1 (RC2 v59/60 edge shared by 8 Treble9 rows: Jacobi friction overshoot, period-2 +-500 mm/s; fixed by bfavg9), r/st2 (Notes3 v152/153 x RC10 v150-152 interlock, membrane vs contact +-4-6 mm/substep), r/st3 (Notes1 knot v265/v0/v1 edge/shape/attach/late-contact passes fight, net +-5 mm/s).
- New option PhysicsWorld.sleepJitterBand (knob sleepband, mm), build frozen/p-band1.
- Seam gate tools/seamgrid.sh (sg/off.txt base: heart 1.70, gdonut 1.87 sample-weighted).
