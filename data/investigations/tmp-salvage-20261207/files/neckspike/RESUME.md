# Thread AU (neckspike) — resume notes

Worktree ~/Documents/Dev/BalloonSpace/data/worktrees/neckspike, branch claude/2d-neckspike (base 2db9faf2).
Tmp N=$TMPDIR/balloonspace-claude/neckspike. Time box: report by 23:30 +08.

## State (19:47)
- Base probe frozen: $N/frozen/p-2db9faf2 (build dir $N/build).
- Base census running: $N/gates/vs-base (vscore.sh); base seam grid: $N/seam-base.txt (tools/seamgrid.sh).
- Stage dump RC cycle f164-165: $N/sd/rc (log.txt, ol/, png/). Mouth: rootA 223 knotA 224 lipA 225 lipB 0 knotB 1 rootB 2.
- f165: stem knotA..rootB flat on window face x=3130.18; rootA 1.6 mm off; knotA tip 3.7 mm past rootA, turn 156 deg.

## Commands
- build: SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk swift build -c release --product sidepress-probe --package-path <wt> --scratch-path $N/build
- census: BS_GATE_TMP=$N/gates VISIBLE_SPIKE=$N/gates/tools/visible-spike scripts/dev/gates/vscore.sh <probe> $N/gates/vs-<label> [knobs]
- seam: PROBE=<probe> $N/tools/seamgrid.sh <label> "<knobs>"  (output $N/seam/sg-<label>)
- vertex trace: python3 $N/tools/mp.py <bsol> a-b[:step] v,v,a-b

## Next
- pick mechanism from census + stage dumps

## 20:10 progress
- Base gates (p-2db9faf2): vscore A(knot needles) 1728 (win 1270, free 458), other 121, inward-new 611, peak 9.7 px
  ($N/gates/vs-base, mechA via tools/mechA.py); seam heart 1.70 (1 run jump>10pt, 34 mm), gdonut 1.87 ($N/seam-base.txt);
  feel 37.1,18.5,15.6,13.0 / lag 19.2 max 28.7 / overshoot 67.9 / compression 27.9.
- Candidate: SoftBalloon.membraneBendLimit (knob bendlim, deg; cap = max(bendlim, |goal turn|+bendlimover)), 2 mm arms,
  tent, transport, after late contacts (PhysicsWorld next to vturn). Knobs bendlimover/arm/pass/press/convex/tr/wall/scope.
- Finding: scope 0 (everywhere) breaks feel even at 150 deg: Round knot folds 180 deg on the floor in the drop/drag
  (v1,v2,v3,v160-165). Heart cycle hold has free 180-deg Z-folds v26/v167 near the window (93k moves).
- On rc/treble/heart cycle (tools/one.sh): knot needles 162 -> 60 (bendlim=120) / 54 (over10) / 37 (over0); other 0 -> 23/12/7.
- c3 adds bendlimscope (1 skip near screen-wall contact, 2 only near window contact, 3 window or balloon).

## 20:26 candidate s2o0 = bendlim=120,bendlimover=0,bendlimscope=2 (probe $N/frozen/p-c3, uncommitted c3 code)
- feel identical (no windows in feel; scope 2 acts only where a window pressed a vertex of the turn's span).
- census vs base: visible outward 1849 -> 559, peak 9.7 -> 6.1 px, new inward 611 -> 480 (peak 12 = heart hsqz, untouched);
  knot needles 1728 -> 556 (win 1270 -> 417, free 458 -> 139), other 121 -> 3 (parity check vs-c3off running).
  small rises: notes wrestn out 52 -> 63 (pk 3.3 -> 3.9), heart wrestn inward 25 -> 33.
- seam: heart 1.70 -> 1.67 (worst jump 34 -> 26 mm, 1 run >10pt both), gdonut 1.87 -> 1.74 (0 runs >10pt).
- renders $N/png: Treble f182 needle gone (knot stem crumples to ~1 mm cluster on the face), RC f165 needle -> small tooth.
- rpop base/s2o0 running ($N/gates/rpop-*), then wsweep, ident-g.

## 20:50
- Committed 00fac376 (option + probe knobs); frozen $N/frozen/p-00fac376; ident-g off vs p-2db9faf2: ALL IDENTICAL
  ($N/gates/ident-off-00fac376.txt). p-00fac376 reproduces p-c3 census on treble-wrest byte for byte.
- rpop (matrix.sh): base pops 0 throws 0 releases 115; s2o0 pops 0 throws 1 (rabbit-cookie cover r g0 D0.4: f210
  refused "nonpositive numerical area", recovered; base reaches the same crushed mouth (all six points merged) but no refusal).
  Repro: $N/rp1 (BS_RP_FAMILIES=rabbit-cookie BS_RP_MOTION=cover BS_RP_DIR=1 BS_RP_GRAVITY=0 BS_RP_D_cover=0.4 ... rpop).
- c4 (uncommitted): do-no-harm guard membraneBendLimitKeepsAreas (knob bendlimarea, default 1): a call whose moves
  collapse a region area or make selectedDryAreaCollapsed newly true is undone. Building p-c4; wsweep base running.

## 21:05
- rpop refusal (rabbit-cookie cover r g0 D0.4, f210) persists with guard level 1 (c4), bendlimmerged 0.05/0.2 (c5),
  press 2, over 30, bendlim 110/130, tr 0; only bendlimpress=0 avoids it, but p0 is weak: census knot needles 1728 -> 1638
  ($N/gates/vs-p0). c4 guard s2o0 census: knot 477 (win 346 free 131), other 3, inward 455, peak 6.5 ($N/gates/vs-c4s2o0).
- c6 (building): guard level 2 (bendlimareag, default 2) also undoes a call that takes a nonpositive region / dry area lower.
- wsweep base done ($N/gates/wsweep-base.summ.txt); wsweep c5 s2o0 running.

## 21:20
- Committed 7016a2b1 (area guard level 2 default, bendlimmerged knob off, doc). Probe p-7016a2b1 = p-c6 (built from
  the same code; the commit only added doc-comment lines after the build).
- c6 guard level 2 still meets the rpop refusal (chaotic: base/cand trajectories differ from f150; full-contact crush).
- wsweep: base and c5 s2o0: 840 cases, 0 throws/recovered/failed (spike scan summary pending: $N/gates/wsweep-c5s2o0.summ.txt).
- Final seam (fin): heart 1.69 (base 1.70), worst jump 26 (34); gdonut 1.75 (1.87), worst max 20.88 (19.72), 0 jumps.
- Running: final census $N/gates/vs-fin, final rpop $N/gates/rpop-fin. Then ident-g off (p-2db9faf2 vs p-7016a2b1), tests.

## 21:20 final numbers (p-7016a2b1, knobs bendlim=120,bendlimover=0,bendlimscope=2)
- census $N/gates/vs-fin: outward 1849 -> 495, peak 9.7 -> 6.2; knot 1728 -> 492 (win 1270 -> 362, free 458 -> 130);
  other 121 -> 3; new inward 611 -> 441 (peak 12 same). vcmp: $N/gates/vcmp-base-fin.txt.
- seam fin: heart 1.69 (1.70), gdonut 1.75 (1.87), gdonut worst max 20.88 (19.72), heart worst jump 26 (34).
- wsweep (c5 = same physics without guard level 2): 840 cases no refused frames; out frames 5209 -> 4609,
  in 924 -> 935, peaks 12 both; some rows higher peaks (flick full 0.4 out 9.2 -> 12, snap partial 0.4 in 5.6 -> 12).
- renders $N/png: tr182, rc165, h176 base vs candidate.
- pending: rpop fin, tests ($N/notes/tests.log), ident-g off p-7016a2b1.

## 21:35
- Committed 18b97575 (bendlimmax step cap knob, off). p-18b97575 = p-c7 (exact tree). ident-g off vs p-2db9faf2:
  ALL IDENTICAL ($N/gates/ident-off-18b97575.txt; also 00fac376 identical).
- rpop fin (7016a2b1 physics = 18b97575 with bendlimmax off): pops 0, throws 1 (recovered, RC cover r g0 D0.4 f210),
  releases 115 -> 116, push selfX 0 -> 2 and spikes 0 -> 2 fr 4.1 px; jerk max lid 12.3 -> 11.7, push 14.5 -> 13.7.
- Refusal case: bendlimmax 0.2/0.5/1 still refuse; 0.2 + bendlimpass=1 does not (census x02p1 running $N/gates/vs-x02p1).
- Tests: first run filter matched nothing (10 min build OK); rerun with ContactTests|NozzleSqueezeTests|WindowEdgeAnchorTests|
  WindowCrowdingUnionTests -> $N/notes/tests2.log.

## 21:50
- Commits: 00fac376 option; 7016a2b1 guard; 18b97575 step cap knob; 31eed846 doc (final numbers). ident-g off OK on 18b97575.
- Step cap census: x05 knot 705 pk 8.0; x02p1 1438 pk 9.4 (avoids rpop refusal but loses the gain) -> not default.
- wsweep per file (c5 vs base): 51 files peak +>2 px, 94 files peak -> lower. Treble snap-l-full-g0-d0.2: base and cand
  trajectories diverge at the snap (cand thrown to the left screen edge, knot squashed there: 0 -> 11.7 px at f43).
  Repro $N/ws1 (BS_WS_FAMILIES=treble BS_WS_MOTION=snap BS_WS_TRAVEL=0.2 BS_WS_HEIGHT=full BS_WS_DIR=-1 BS_WS_GRAVITY=0 ... wsweep).
- c8 (uncommitted, building): membraneBendLimitMaxWindowDepth (knob bendlimdepth mm): skip a body in a substep where a
  window pushed a vertex out from deeper than this (jumps, not presses). Test on ws1 case, rpop refusal case, census.
- Tests: WindowCrowdingUnion+WindowEdgeAnchor 13 tests passed ($N/notes/tests2.log); tests3 (ClosingWallPinch|FoldThrough|
  WindowLifecycleEvent|WindowFrameInterpolation) running.

## 21:46 c8 (bendlimdepth) results
- p-c8 built (uncommitted tree: membraneBendLimitMaxWindowDepth + knob bendlimdepth mm). ident-g off vs p-2db9faf2: ALL IDENTICAL
  ($N/gates/ident-off-c8.txt).
- ws1 Treble snap-l-full-g0-d0.2: base 0 visible; s2o0 4 visible pk 11.71 f43; d3 and d1.5: 0 visible (same as base).
- rp1 RC cover r g0 D0.4: s2o0 refuses f210; d3 and d1.5: no throw.
- Running: census vs-d3, vs-d15 (batch6), rpop-d3 ($N/gates/rpop-d3), tests3 rerun (first run failed only because it compiled
  mid-edit: main.swift had the knob before SoftBalloon had the static).
- Coordinator note (21:40): send interim report 22:40 via SendMessage to main, keep going, final via SubagentHandback.
- Floor-resting knot needle (coordinator: Heart edge g1 d0.05-0.2 wallpinch=2 hold): repro ws1/hb1, hb-1 (base) and hc1/hc-1
  (candidate d3) identical: 65/71 visible frames. Knot vertices lie on the floor at their AUTHORED turns (v196 151, v197 88,
  v1 160, v2 -168 deg authored; f1 before the window already 1.9 px at v197). The needle is the authored knot drawn as is;
  the bend limit (goal-relative) does not and should not act there. Next step would be drawing-side or mesh-side.

## 22:15
- census d3: knot 1363 (win 976 free 387) other 121 pk 9.6; d1.5: 1487 pk 9.7 -> depth skip at 1.5/3 mm loses the gain
  (pressing windows advance several mm per substep). ws1/rp1 at 10 mm: both fixed; 20 mm: snap only; 40 mm: neither.
- Running: census vs-d10 (batch7), rpop-d10 ($N/gates/rpop-d10). rpop-d3 aborted (moved to rpop-d3-aborted).
- tests3 rerun: 20 tests in 4 suites passed (ClosingWallPinch|FoldThrough|WindowLifecycleEvent|WindowFrameInterpolation).
- Committed fa9e09b2 (bendlimdepth knob, off). p-fa9e09b2 = p-c8 binary (commit adds comments only). ident-g off identical.
- Floor needle (Heart edge g1 d0.1 wallpinch=2): hold f30-57 v197 floor-pressed, turn 133-158 vs authored 88 (not authored!);
  f1 'before' at authored turn. Later hold frames v2 inward at -135..-144 (authored -168: below it). Scope 2 never acts.
- c9 (uncommitted, building): scope 4 (window or screen wall pressed the span) and 5 (screen wall only). Test: feel
  (Round knot on the floor was what broke feel under scope 0), Heart edge g1 case, census.

## 22:40
- census d10: knot 1206 (win 870 free 336) other 121 pk 9.5 -> bendlimdepth measured negative at every useful depth.
  rpop d3/d10 runs aborted (moot): $N/gates/rpop-d3-aborted, rpop-d10-aborted.
- Interim report sent to main via SendMessage (22:38).
- Committed c13e883f: scope 4 (window or screen wall) / 5 (screen wall only), off; ident-g off ALL IDENTICAL
  ($N/gates/ident-off-c9.txt); p-c13e883f = p-c9 binary.
  Heart edge r full g1 0.1 wallpinch=2: visible 65 -> 44 (s4) / 48 (s5), peak 7.1 -> 3.4 / 3.2 px.
  Feel moves: s4/s5 over0 rebounds 36.3/17.6/15.1/13.2 lag 18.8; s5 over30 37.1/18.4/15.9/13.8 lag 20.0.
  Feel-scene limit hits: Round knot v1 (180 vs goal 114), v162/163 (180 vs -60/-29): 180-degree floor folds in the reference.
- Floor needle mechanism: Heart falls (g1) and lands knot-first while sliding left ~5 mm/frame (f28 -> f30, v197 turn
  102 -> 152, floor-held tip) = same class as the feel reference's Round knot folds. Product trade-off, user decides.
- Running: edge set (wallpinch=2, BS_WS_MOTION=edge, travel 0.05,0.1,0.2) base vs candidate: $N/gates/edge-base, edge-cand.
- 22:42 removed aborted rpop-d3/d10 runs (1.06 GB, incomplete, reproducible: p-c8 + bendlimdepth knobs).
