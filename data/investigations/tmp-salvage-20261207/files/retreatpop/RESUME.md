# Thread U (retreat pop) RESUME

Worktree: ~/Documents/Dev/BalloonSpace/data/worktrees/retreatpop (branch claude/2d-retreatpop, from c0d15218)
Tmp: this folder. Build scratch: build/ (probe), tbuild/ (tests).

## Status
- 08:30 started. New probe mode rpop (scripts/dev/sidepress-probe/RetreatPop.swift) maps returns to the normal layer.
- Known case reproduced on p-63b273ff (trace-bunny.txt): bunny cover r full g1 0.4: front-layer covered retreat at f10,
  bunny tips over in the front layer, coverage < 0.75 at f89 -> returns with 205 vertices inside; 20 quiet frames
  (entry ramp 0.35 s), then f110 (ramp end) 131.7 mm jump, area 0.541.

## 10:15 findings (probe rpop, frozen probes in frozen/)
- Map tools: tools/matrix.sh <probe> <out> <knobs> [env...]; tools/summ.py <dir> [--rows] [--win 30]; tools/{stop,slow,crush,base}set.sh <probe> <tag> <knobs>.
- m-base (p-base, leave 0.02 m/f): 392 cases, 114 releases, 2 pops (bunny cover g1 0.4, jerk 128.8 at +21, area 0.541).
- m-slow (leave 0.003): 3 pops (+ donut cover l g1 31.2, area 0.93), 6 re-entries (round cover g1: return at cov 0.75 depth ~190 mm,
  ramp lifts it, covered again, loop every 1-2 s).
- m-crush (squeeze slider 100, hold 240): 5 pops, all covered releases (round cover g1 static hold 24.8/18.5, donut 31.2, bunny).
- m-stop (windows jump to partial overlap and stay): one-sided cover cuts to 0.7 return clean (jerk ~6); two-window squeeze2stop
  cut 0.17-0.27 jerk 15-24, area 0.935-0.961, all at +21.
- Mechanism: entry ramp normalEntryContactRamp per-substep factor 0.0116..0.159 then 1 at the 0.35 s end; material holds the
  body against fractional pushes (two-sided or surrounding windows), so the remaining cut lands in the last frame.
  App path: materialRunResponseEnabled false (env), so no covered-window recovery; pointwise projectWindows only.
- Options (off by default, in PhysicsWorld): retreatReturnMaxCut (gate in txnReturnToNormal; probe knob rcut),
  retreatReturnExtrusion (bounded extrusion at retreatMaxSpeed rel. to substep start, entry extends while capped; knob rext).
  Bunny case: off 128.8/0.541; rext 21.5/0.78 (squashed, then stuck 64 verts at window bottom below floor);
  rcut 0.5: waits to f289 then 3.7/0.995. rcut 0.8 does not hold (World cut uses goalWidth, rotation-aware).
- Running: stop map in off/E/G(0.5)/EG (m-stop-*), then slow/crush/base for chosen set.

## 10:15 (second session) decisions
- treble lidstop "regression" under E = probe artifact: the stop sample jumps the lid 24 cm into a body still rising
  (off with the same overlap: 77-81 mm). Probe now ends a release response before a window jump > 5 cm (hitAt column).
- E nearest-side: bunny 44.6 (fold). Exit modes tried (p-opt8/p-opt9 knob rexit): 1 one exit (bunny 11.7, squeeze2stop
  22.0 area 0.888), 2 all sides with room (bunny torn, area 0.76), 3 sides with room minus the exit's opposite
  (bunny 11.4, donut 7.8, round cover 11.2 single release, squeeze2stop 5.2). Chosen: 3 (now the only code path, knob removed).
- G 0.5 alone: bunny 6.8, donut 4.2, round 9.1, squeeze2stop 23.8 (cut 0.25). Kept as alternative option, documented.
- Conflict metric removed (did not separate pops). Tests: Tests/BalloonCoreTests/RetreatReturnTests.swift (new, not yet run).
- Maps running on frozen/p-opt9: m-stop-{off,E3}-9, m-base-{off,E3}-9 (E3 = rext=1,rexit=3).

## 11:10 committed (worktree, not pushed)
- 9598c275 options retreatReturnExtrusion (E: bound + sides with room minus exit's opposite) and retreatReturnMaxCut
  (G wait gate), both off; RetreatReturnTests (default pops as known issues; E clean).
- 526bf590 probe rpop mode (knobs rext, rcut).
- Maps on frozen/p-opt9 (E3 = rext=1,rexit=3 == p-final rext=1, checked identical rows): m-{stop,base,slow,crush}-{off,E3}-9
  with summary.txt and rows.csv. Pops off->E: base 2->0, stop 1->0, slow 3->0, crush 5->0; re-entries slow 6->0, crush 2->0.
- Residuals with E: treble cover r g0 (slow/crush leave) one-frame 12 px inward dent at +7 (bound itself; body-wide scale
  experiment runi did not remove it; runi improved squeeze2stop 5.2->0.8, reverted, follow-up candidate);
  coverstop spike frames 255->292 at 1.5-2.6 px (bunny g1 window-contact vertex), peak 11.0->11.1.
- Suites (tbuild, deleted): RetreatReturn/Retreat*/SqueezeReleaseThreshold/World/ProductionRepro: 68 tests 9 suites pass, 7 known issues (5 existing + 2 new).
- Gates: tools/gates.sh running on frozen/p-final (+ p-final-rext wrapper); progress in gates.progress.

## 11:40 gates done (tools/gates.sh on frozen/p-final; outputs ident*.txt, feel.txt, rs-vcmp.txt, vs-vcmp.txt, ws-{off,on}/summary.txt, rows.csv)
- ident off vs p-63b273ff: all hashes/files/stdout identical (script's many3/many10 stored constants stale for base too).
- ident on (rext=1) vs off: vertex hashes and files identical; stdout only knobs line + run-varying checkpoint hash.
- feel "", rext=1, rcut=0.5: 37.1/18.5/15.6/13.0 mm, drag lag 19.2 mm, identical.
- runset (43 rows) and vscore (50 rows) off vs on identical.
- wsweep 840 cases: 7 rows differ, all deep covered returns (bunny cover g1 131.7 -> 15.8, area 0.541 -> 0.996).
- Cleaned: build/, tbuild/, ident outputs, vsp event dirs, superseded maps and probes. Done; report sent.
