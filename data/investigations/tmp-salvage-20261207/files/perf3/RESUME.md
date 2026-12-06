# Thread J / perf round 3 — notes (session 2, resumed 2026-12-05 13:40)

Paths relative to `$TMPDIR/balloonspace-claude/perf3` (P3) unless absolute. Session 1 notes: RESUME-session1.md.
Worktree `~/Documents/Dev/BalloonSpace/data/worktrees/perf3`, branch `claude/2d-perf3`, not pushed.
Session 1 (four commits) is merged on claude/2d-continuation as b535dd61, 9a9d5773, ec5cf28f, a91ea348.

## State (session 2)

Branch reset to 2160cf31 (main thread's tip; contains the four merged commits), then:

| commit | what | files | probe |
|---|---|---|---|
| 64861ce2 (was 17dc50cf, message amended) | wet outline validator: padded-box sweep, same refusal as the all-pairs scan | FixedDepthHydrostatic.swift + new Tests/BalloonCoreTests/WetOutlineValidatorTests.swift | frozen/v1 |
| 27797f6a (was e8697992, message amended) | free-wall-gap pass one body per worker (>= 6 bodies) + diagnostic count read under its lock | PhysicsWorld.swift (stage), SoftBalloon.swift (3 lines in keepFreeWallGap) | frozen/v2 |

Worktree clean. P3-TEMP wet hash test: tools/P3WetHashTests.swift (copy into Tests/BalloonCoreTests for a build; never commit).
Trial merge onto claude/2d-continuation ff3ca8a9 (thread K's wet fold/volume commits, which also edit resolvingLocalFolds in
FixedDepthHydrostatic.swift): conflict-free (git merge-tree). Not rebased: wet results change with K's commits; gates were run on 2160cf31.
Kept for a wet follow-up: tbuild-base (2160cf31 tests + P3WetHashTests) and tbuild-new (tip) test builds, 1.6 GB; delete with
rm -rf $P3/tbuild-base $P3/tbuild-new when done.

## Evidence

- Baseline: `$TMPDIR/balloonspace-claude/wgx-frozen/sidepress-probe` (2160cf31). My build of 2160cf31 = frozen/g0:
  ident-g ALL IDENTICAL vs wgx-frozen. New drag hashes (re-derived on wgx-frozen): drag20 07149fd8d0362932, drag8 543a9d161554edd9.
- ident-g (tools/ident-g.sh, coordinator constants) + tools/ident-drag.sh: v1 and v2 ALL IDENTICAL / DRAG IDENTICAL (ident-v1.txt, ident-v2.txt).
- Validator:
  - WetOutlineValidatorTests: 30000 seeded random outlines, 0 differences vs the verbatim old scan
    (10306 accepted, 16341 intersecting, 3353 invalid; 512 degenerate-first, 2001 conflict-first, 1745 touch-only).
  - Temporary cross-check build (patches/FixedDepthHydrostatic.xcheck.swift, BS_P3_XCHECK=1: old scan run on every call, trap on
    difference): ~19.5k real wet validations on the 7-family wet route + 46.3k in the six water suites, all identical.
  - Wet route hashes (P3WetHashTests: vertices, water, moles, refusals per frame, 7 families): base == A == C.
  - Six water suites (WaterPuffRepro, ProductionRepro, Hydrostatics, LiquidCommand, LiquidOutflow, WaterGrab):
    base, A (with cross-check) and C (committed): 60 tests passed, 10 known issues, identical known-issue lines, 0 failed
    (suites-base.log, suites-A-xcheck.log, suites-C.log).
- Free wall gap: TSan (debug, v2 tree) many20 906 s, drag20 906 s, coverage many10 423 s: 0 reports; the coverage sample shows
  keepFreeWallGap on 10 concurrentPerform worker threads plus the caller (tsan-v2.txt).

## Timing

- step-c2..c4 (session-1 commits, old frozen chain, interleaved, load 6-20; timing/chain2.txt):
  c2 grid buffers: 20 wall -1.5% (2/6), serial -0.9% (3/6): not resolved (timer said 0.23 ms/frame).
  c3 fused stage: 20 wall -5.4% (5/6); serial +0.9% (0/6; serial does not use the stage); 3 balls unchanged.
  c4 snapshot fields: 20 wall +1.3% (4/8): not resolved (toggle said -0.09 ms at load 5-7).
- 20-ball profile of 2160cf31 (prof/g0p1..3): keepFreeWallGap 7.3% of main-thread samples; probe counter 1.9-2.1 ms/frame (5.1 in a loaded run).
- Wet route profile of 2160cf31 (prof/wetbase, simulation thread, share of stepOwned): wet evaluation (GasNetwork.updateChecked) 75%,
  FixedDepthHydrostatic.components 40% (intervals 28%), FixedDepthCavity.locallySealed/init (validator) 26%/25%, beginSubstep 11%.
- v1 wet (timing/wet-v1.txt, 4 interleaved pairs, load 6-15): wet frames -24..-33% per family, 4/4 each (round 6.83->5.21, heart 7.86->5.98,
  donut 10.93->8.13, bunny 9.55->6.99, notes 13.20->8.83, rabbit-cookie 9.68->7.02, treble 15.74->11.19 ms); dry frames unchanged; hashes same.
- v2 (timing/step-v2.csv + .fwg, v1 vs v2, 8 pairs, load 5-25): wall-gap pass 0.885 -> 0.504 ms/frame (8/8); 20 wall median -0.6%,
  median paired difference -0.31 ms (5/8); 20 serial, 3 balls unchanged. Stage not 1/8 of serial: one or two bodies dominate the pass.
- Remaining wet profile at the tip (prof/wetnew, share of stepOwned): components 43% (intervals 31%), beginSubstep 10%,
  locallySealed/init 3.7%/3.6%, outlineRefusal 1.3%.
- Remaining 20-ball profile at v2 (prof/v2p1..2, main thread): beginSubstep stage 30%, fused stage 19%, endSubstep 5.9%,
  ContactSolver.project 4.5%, buildCandidates 3.8%, provenanceCommitCurrentEndpoint 3.7%, keepFreeWallGap 2.7% (was 7.3%), makeSnapshot 1.9%.

## Next

1. components() exact speedup (40% of wet stepping): y-sorted active-edge sweep instead of scanning every edge per height band; events built
   in edge-index order so the x-sort input (and so groups, windings, unions, count) is unchanged. Outside the validator: the main thread asked
   to be told before touching anything else in the wet path, so it is proposed, not started.
2. Other ideas: late-peer filter cache, peerVertexInsidePairs, parallel walls1 (after a window-code audit), provenanceValidateRoot lock
   contention (SoftBalloon), F's list.

## Tools

tools/ident-g.sh, ident-drag.sh, timing.sh, timing-fwg.sh (+ free wall gap ms), timing-chain2.sh, tbuild.sh (test builds: base/A/C into
tbuild-base / tbuild-new), tsuites.sh (six water suites), wettime.sh (interleaved wet frame time, base vs new test builds), wetprof.sh +
incl-thread.py (profile the simulation thread of a test run), apply_fwg.py, tsan-bounded.sh, tsan-cover.sh, buildfreeze.sh, prof.sh, incl.py.

## Session 3 (from 15:07): components() exact sweep on dcec7678 (coordinator go-ahead; K edits SelectedWetCavity.swift and the
## local-fold resolver docs/option in FixedDepthHydrostatic.swift; stay inside components()/intervals/private helpers)

- Base wet hashes at dcec7678 (tbuild2-base.summary; K's commits changed them): round 4ac52e3549f67593, heart 67c194279fdbe9a4,
  donut 84e6278b22a06cf7, bunny 5b0bb04abca68acd, notes 6920e350c47fd9e0, rabbit-cookie fef3543460d98b73, treble f46d9d0b3f431d08.
- Patches: patches/components-new.swift.txt (the function), FDH.components-new.swift (committed state), FDH.components-xcheck.swift
  (P3-INSTR cross-check), WetTopologySweepTests.swift (equivalence test, old components verbatim); tools/mkpatches.py regenerates them
  from FDH.dcec7678.swift. tools/tbuild2.sh <base|A|C>, tsuites.sh now takes SUITES=<filter>.
- Standalone (standalone/, swiftc -O, stubs): 20000 cases x 3 calls seed 202612052 + 200000 x 3 for seeds 7 and 99: 0 mismatches.
  Micro-bench (stars 60-300 vertices + hole, 3 calls): full scan 2.8-3.0 ms/case, sweep 0.53-0.57 (about 5x).
- Extra wet suites: WetOutlineValidatorTests, GasNetworkTests, GasRegistryTests, OwnedRestoreBirthCapTests (+ FoldThroughTests, dry).
- 15:3x coordinator: continuation moved to ae66b163 (K's loop-fold rename + WetCrossingResolution .withinLoop default); components()
  byte-identical there. Worktree fast-forwarded to ae66b163; patches regenerated from FDH.ae66b163.swift (mkpatches.py).
- ae66b163 base (round-ae.summary): wet hashes == the dcec7678 ones above (all 7); six suites 63 passed, 9 known issues (23 lines);
  extra 26 passed, 6 known issues (9 lines); probe h1 ident-g vs wgx-frozen ALL IDENTICAL.
- A (cross-check, ae66b163): wet hashes == base; WetTopologySweepTests passed; [p3xcheck] 52818 route calls + 210210 six-suite
  calls, 0 DIFF; suites with BS_P3_XCHECK=1: same counts, known-issue lines identical.
- 16:2x: committed state installed (uncommitted until timing is in); round-c.sh running: C build + hashes, probe h2, suites, ident h1 vs h2.
- C (committed state): wet hashes == base; suites six 63 passed/9 known, extra 26 passed/6 known, known-issue lines identical;
  probe h2 vs h1 ident-g ALL IDENTICAL, drag20 07149fd8d0362932 / drag8 543a9d161554edd9 identical.
- Timing (timing/wet-c1.run, 4 interleaved pairs, load 7.8-15.6): wet -37..-53% per family, 4/4 each (round 5.78->3.30, heart
  6.50->3.59, donut 8.74->4.30, bunny 7.59->3.99, notes 9.40->5.92, rabbit-cookie 8.84->4.14, treble 11.33->5.36); dry unchanged.
- Committed 3ee7d780 on claude/2d-perf3 (parent ae66b163; merges cleanly onto continuation eea0aef1 = ae66b163 + HANDOFF only).
  P3WetHashTests kept out (env-gated harness; copy in tools/). Cleanup: tbuild-base, tbuild-new, build deleted; frozen keeps h1 (ae66b163)
  and h2 (3ee7d780); free 80 GiB. STOPPED after this item per coordinator; contact/wall ideas wait for a reply.

## Session 4 (20:30-): beginSubstep profile + stage orchestration on 66686b04 (coordinator; regions: K area pass, L mouth
## rigid-fit + PhysicsWorld insertion after late contacts, M membrane-solve dissipation, N App deferredStartupBirths,
## O pile sleep + ContactSolver deep pairs/L3 disc/wall/sleep. Mine: beginSubstep internals, stage orchestration, hot spots.)

- Worktree reset to 66686b04 (clean). Base probe frozen/k0 (66686b04): ident-g vs k0-based o3 run shows the constants hold.
- Profile prof/k0p1..3 (many20, load 22-29; tools/allthr.py all threads, sites.py call-site lines, lines.py self by line):
  main thread: beginSubstep stage (PW:5238) 30%, fused stage (5482) 17.5%, serial endSubstep 6.5% (provenance commit),
  gas stage 5.2%, wall-gap stage 5.0%, deferred-velocity stage 4.9%, ContactSolver.project 4.8%, peerVertexInsidePairs 2.3%.
  beginSubstep CPU (all threads): projectMembraneBending 65% (accumulateSpans 47% incl. inlined, rows build 6.5%,
  applyBendingDelta+removeRigid 14%, prepareBending 14% of which localNeckConstitutive 7%), prepareSelectedBodyTarget 18%,
  provenanceBeginEpoch 8% (policy-lock wait 6%), applyDrag 2%, unpressedVolume 1.6%, updateMasses 0.9%.
  Membrane solve is M's region now: not touched.
- Stage timer (o1/o2, P3-TEMP): per call (4 substeps/frame), load 8: beginSubstep stage wall 735 us, body sum 4693, max body
  569; fused 422/2164/253; small stages ~110 us wall for ~365 us sum (~60-70 us join overhead each). Per body cost ~ size:
  treble (285 v) ~2.4x round (166 v); in balloon order the 3rd treble/notes start ~300-400 us late.
- Change: forEachBodyConcurrently starts bodies longest first (smoothed per-stage per-body time keyed by call line).
  o3 (with toggle BS_P3_ORDER=0/1 + timer): ident-g vs k0 ALL IDENTICAL, drag20/drag8 identical.
- Final code (P3-TEMP stripped; instrumented copy patches/PW.order-instr.swift; final diff patches/order-final.diff, uncommitted in
  the worktree): only forEachBodyConcurrently(line:_:) + stored property bodyStageNanos (PhysicsWorld). Probe frozen/o4.
  o4 vs k0: ident-g ALL IDENTICAL (constants), drag20 07149fd8d0362932 / drag8 543a9d161554edd9 identical.
  TSan (debug, build-tsan, many20 bounded 910 s at load ~170): 0 reports; sample shows the stage on main + 9 workers.
- BLOCKED 21:10-22:35: load 145-270 (other threads' suites), no timing possible. To resume:
  bash tools/timing3.sh ord1 frozen/k0/sidepress-probe frozen/o4/sidepress-probe 6   (many20/10/3, interleaved)
  in-binary A/B: frozen/o3 with BS_P3_ORDER=0 vs 1 (BS_P3_STAGESTATS=1 prints per-stage wall/sum/max).
  Commit only if many20/many10 faster (new lower in most pairs); many3 is a control (no parallel stages below 6 balloons).
- Next candidates (each estimated < 0.3 ms/frame): policy-lock wait in provenanceValidateRoot (6% of beginSubstep CPU at load
  25; re-profile at low load first), prepareSelectedBodyTarget pieces (storeSelectedBodyGoal dictionary build ~2.5%,
  checkLocalMaterialState ~4%, evaluateDryTarget ~5%), small-stage join overhead (~60-70 us per small stage).
