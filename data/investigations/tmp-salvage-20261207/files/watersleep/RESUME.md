# Thread R (water sleep) resume point: FINISHED 2026-12-06 07:30

Worktree data/worktrees/watersleep, branch claude/2d-watersleep (from main 8c5f2fc4), not pushed, clean.
- 3c9eae0d options crushRetreatNeedsWindowHold (knob crushhold, 0 default / 1 liquid / 2 all) and
  liquidSurfaceSleepsSettled (knob lss, default false); regression WaterPuffReproTests.waterBalloonsFallAsleepOnTheFloor.
- 9b117768 substepStaticFriction mode 3 (knob ssf=3): liquid bodies + every body with sleepQuietSeconds > 0.

## Findings
1. Water-only bodies never asleep: crush retreat cycle, deficit vs standard area with no window (~0.75 >= 0.45),
   3 s dwell -> retreat -> immediate release -> repeat. Fixed by crushhold (1 or 2). CONFIRMED by traces.
2. liquidSurfacesEnabled blocks sleep: sleepers skip endFrame, oscillators would freeze mid-slosh (read).
   lss lets a body sleep when surfaces are within sleepMaxSpeed/60 of level and slower than sleepMaxSpeed.
3. Dry slack creep: membrane pass pushes patch +27 um/substep, area -8, shape -13, net 6.7 um = 1.6 mm/s; first-pass
   friction sees stored 0.3 mm/s vs true 1.6 mm/s. Not specific to full deflate. Mode 3 stops it (asleep 232-290).

## Gates (numbers in commit messages)
ident-g defaults/crushhold=2/full proposal ALL IDENTICAL; ssf=3 DIFFERS (many3, many10, heart side press).
feel 37.1/18.5/15.6/13.0, lag 19.2 for all proposed sets. runset 42/42, vscore 49/49 identical (crush2, ssf3p1).
Suites 61 tests / 9 suites pass. Timing (load 6-14): proposal vs defaults many20 cpu +1.9%, many3 cpu +7.3%;
proposal vs ssf=1,ssfp=1 many20 -0.2%, many3 +4.1% (timing/*.csv).

## Kept here
diag-src/ (untracked diag tests, never commit), bin/ (run_filter, why, ident-k, timing-k, exp*, audit-patch.py),
frozen/r1..r3-probe, out/ (traces), ident/, vis/ and vs/ (event csvs, no outlines), timing/ csv, logs/.
Build scratch (probebuild/, testbuild/) deleted. All of it is reproducible; delete when the merge is done.
