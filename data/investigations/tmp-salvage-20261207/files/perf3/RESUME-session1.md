# Thread J / perf round 3 — RESUME (paused 2026-12-05 ~09:55 at the main thread's request)

All paths below are relative to `$TMPDIR/balloonspace-claude/perf3` (P3) unless absolute.
Worktree: `~/Documents/Dev/BalloonSpace/data/worktrees/perf3`, branch `claude/2d-perf3`, clean, not pushed.

## State

Four commits on `claude/2d-perf3`, rebased onto cac9d264 (cac9d264 = f0fa676d + docs only; the
second rebase changed 0 source lines per commit). All four are bit-identical (see Identity).

| # | commit (rebased) | old-base twin | files | probe (new base / old base) |
|---|---|---|---|---|
| 1 | f242ab42 skip peer rows with no penetration before reading either body | 2ab5df5a | ContactSolver | frozen/r1, frozen/c1 |
| 2 | b89f656d candidate grid build through buffers, ranges once | e3f2fb2e | ContactSolver | frozen/r2, frozen/c2 |
| 3 | 8b7cbf98 fused per-body stage: internal constraints .. endpoint preparation | c00ac99d | PhysicsWorld only | frozen/r3, frozen/c3 |
| 4 | 4772041d snapshot lambda/optical fields one body per worker | c3917862 | PhysicsWorld only | frozen/r4, frozen/c4 |

No SoftBalloon.swift change. No uncommitted or WIP work. The order around thread H's new serial
`free_wall_gap` pass (after the late peer closure, before contact damping) is untouched; the fused
stage ends before the late walls/contacts.

## Gains (20 balls = many20; wall = BS_WALLCLOCK median ms/frame; headless Core ms, not frame rate)

- #1: toggle on the dev tree (tog-dev1, 6 interleaved rounds, load 8-12): disabling cost +0.89 ms (6/6).
  timing/step-c1 (f-frozen vs c1, 6 pairs, load 10.6-28.8): 20 wall 15.23 -> 14.22 (-6.7%, 5/6),
  20 serial CPU 30.61 -> 29.98 (-2.0%, 5/6), 3 wall 3.29 -> 3.25 (3/6), 3 CPU 3.21 -> 3.28 (+2.0%, 1/6: noise
  at that load, to recheck).
- #2: section timer only (single runs, load ~7): grid build 389 -> 163 us/frame. NO interleaved-pair
  measurement yet (step-c2 was stopped by the pause). Run it before merging if the rule must hold.
- #3: toggle (tog-dev1, load 8-12): returning to the separate stages cost +0.50 ms (5/6).
  Section timer: internal+attach+walls+endpoint 545 -> 416 us/substep.
- #4: toggle (tog-dev2, load 4.8-7.3): serial fields again cost +0.09 ms (6/6); makeSnapshot 279 -> 230 us/frame.
- Final on the new base, timing/final-d-r4 (d-frozen vs r4, 8 pairs, load 10-34, very noisy):
  20 wall 16.89 -> 16.55 (-2.0%, 6/8); 20 serial 33.03 -> 31.95 (-3.3%, 6/8);
  3 wall 3.46 -> 3.40 (-1.9%, 4/8); 3 CPU 3.40 -> 3.36 (-1.0%, 5/8). Repeat at a quieter load.
- Section timers, whole tree (instr -> dev2, 20 balls): substep 2205 -> ~1960 us; physics frame mean
  10.75 -> 10.37 ms in single runs at load ~7.

## Dropped (numbers)

- nearestEdge squared-distance skip of the root: disabling it was faster, -0.05 ms (5/6, tog-dev2). Dropped.
- per-pair y-buckets in PhysicsWorld.vertexInside: -0.03 ms median (3/6, tog-dev1); timer 108 us with vs 99 us without. Dropped.

## Identity (all ALL IDENTICAL)

- Old base, each commit vs f-frozen: ident-c1..c4.txt (ident.sh: many3/10/20, knob20, heart side press,
  reqj heart/donut/rabbit-cookie) plus tools/ident-drag.sh (drag20, drag8 vertex hashes): all identical.
- New base, each rebased commit vs `$TMPDIR/balloonspace-claude/d-frozen/sidepress-probe` with
  tools/ident-d.sh (the coordinator's constants many10 1cf59763a84bd5e3, many20 383f977459a4ef44,
  knob20 9dd53e8de91c0f69) plus drag: ident-rebased.txt, all identical (drag20 f749903e1d37d682, drag8 e41e5e392b00f5cf).
- #4 snapshot fields: fieldcheck-c4.txt — lambda/optical field hashes equal, parallel vs parbody=0 (many20, many10, drag20),
  measured with a temporary probe patch (P3-TEMP, never committed).
- The BS_HASH checkpoint hash is NOT stable run to run on the same binary; only vertex hashes are compared.

## TSan (debug, --sanitize=thread, final old-base tree c4): 0 reports

tsan-c4.txt: many10 600 s, many20 900 s, drag20 900 s (bounded, stopped) — 0 reports.
tsan-cover.txt: many10 420 s with a 20 s mid-run sample: the sample saw the fused stage (78 lines) and the
snapshot field closure (42) — 0 reports. Not rerun on the new base (stages unchanged; H's pass is serial).

## Remaining profile (20 balls, dev1/dev2 section timers, per substep unless noted)

begin stage (parallel; membrane bending etc., SoftBalloon) 763 wall / 5.0 ms work; fused stage 416;
late peer 191 (peerVertexInsidePairs 110, late project 81, filter+rest ~50); early project 182
(collectIntrusions ~78 per call); serial endSubstep loop (provenanceCommit) 175; velocity tail 117; gas 115;
walls1 53; damping 31; terminal walls 23. Per frame: beginFrame 564 (grid 163, query 274), makeSnapshot 230,
endFrame 81. New since f0fa676d and not yet measured: serial free_wall_gap pass (SoftBalloon.keepFreeWallGap).

## Exact next steps after 13:40

1. Timing (nothing else running; note the load):
   `bash tools/timing.sh step-c2 frozen/c1/sidepress-probe frozen/c2/sidepress-probe 6`,
   same for step-c3 (c2->c3) and step-c4 (c3->c4, 8 pairs); then repeat
   `bash tools/timing.sh final-d-r4b $TMPDIR/balloonspace-claude/d-frozen/sidepress-probe frozen/r4/sidepress-probe 8`.
   (tools/timing-chain.sh runs the whole chain; it was stopped during step-c2.)
2. Profile the new base tip: `bash tools/prof.sh r4 frozen/r4/sidepress-probe` (x3), `python3 tools/incl.py prof/r4*/sample.txt`;
   measure the free_wall_gap pass share.
3. Candidate ideas (none started): cache the late-peer `compressedPeers` filter within a frame
   (needs a frameCandidates generation; <= ~0.2 ms/frame); exact speedup of peerVertexInsidePairs
   (profile first; buckets did not help); parallel walls1 loop (audit projectWindows /
   prepareCoveredWindowRecovery for world writes; ~0.15 ms/frame); provenanceValidateRoot policy-lock
   contention (~0.3 ms/frame, SoftBalloon); F's list: persistent workers, slim provenanceCommit,
   velocity tail pipelined with the serial endSubstep loop; free_wall_gap per body in parallel
   (writes unlocked diagnostic statics: would need per-body accumulation; SoftBalloon, coordinate with H).
4. Any new parallel stage: TSan build `swift build -c debug --product sidepress-probe --sanitize=thread
   --scratch-path $P3/build-tsan -j 3` (SDKROOT as below), then tools/tsan-bounded.sh / tools/tsan-cover.sh.
5. At the end: delete build caches (build, build-tsan), keep these notes.

Release build: `SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk swift build -c release --product sidepress-probe --scratch-path $P3/build -j 3`
(or `bash tools/buildfreeze.sh <label>`, which freezes into frozen/<label>). BalloonCore compiles an explicit source list
(packaging/liquid/build-profile.json): temporary code must go into existing files.

## Files that matter

- Probes: frozen/r4 (final, new base), frozen/r1..r3, frozen/c1..c4 (old-base chain), frozen/dev2 (old-base
  dev tree WITH P3 section timers BS_P3_TIMERS=1 and toggles BS_P3_NOREJECT/NOFUSE/NOSNAP/NOROOT),
  `$TMPDIR/balloonspace-claude/f-frozen/release/sidepress-probe` (old baseline), `$TMPDIR/balloonspace-claude/d-frozen/sidepress-probe` (new baseline).
- CSV/txt: timing/final-d-r4.csv, timing/step-c1.csv, timing/chain.txt, timing/tog-dev1.*, timing/tog-dev2.*,
  instr-run/instr.txt and dev1.txt (section timers), ident-*.txt, fieldcheck-c4.txt, tsan-*.txt, prof/base1..3 (f-frozen profiles).
- Instrumented sources (relative to 20a00a18): patches/dev2-instr.diff, patches/*.instr.swift.
- Tools: tools/ident.sh (old constants), tools/ident-d.sh (new constants), tools/ident-drag.sh, tools/timing.sh,
  tools/toggles.sh + pairsum.py, tools/tsan*.sh, tools/prof.sh + incl.py + callers.py, tools/buildfreeze.sh,
  tools/strip_cs.py, tools/splitdiff.py, tools/apply_fuse.py, tools/apply_snap.py, tools/fieldcheck.sh.
