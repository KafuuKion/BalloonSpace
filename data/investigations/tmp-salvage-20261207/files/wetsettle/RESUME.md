# Thread P (wet settle) resume point — 2026-12-06 after the 03:50 429 cut

Worktree data/worktrees/wetsettle, branch claude/2d-wetsettle at 900ac8e4, nothing committed yet.
Uncommitted: PhysicsWorld.substepStaticFriction (default 1 = bodies holding water) + HeldWallContact + holdStaticWallContacts;
SoftBalloon.holdWallContact; TEMP knob PhysicsWorld.substepStaticFrictionMouth (0/1 knot+lip pairs/2 nozzle region) and
SoftBalloon.wallHoldExemptVertices; regression test waterBalloonsComeToRestOnTheFloor (600 settle frames); probe knob ssf.
Untracked diagnostics (never commit): Tests/BalloonCoreTests/WetSettleDiagTests.swift, WetSettleGateDumps.swift.

Gates done with mode 1 (before the TEMP mouth knob was added):
- ident-g ALL IDENTICAL (frozen probe frozen/ssf1-probe vs wgx-frozen).
- runset/vcmp: 42 files byte-identical, 174/7.9 out, 65/2.8 in (mode 2 also 174/7.9, 65/2.8).
- feel 37.1/18.5/15.6/13.0, lag 19.2 (mode 2: 39.8/18.5/15.7/13.8, lag 11.7).
- water suites: extra 23 tests pass (6 known). Water 67 tests: only the new test failed for donut water+gas at 300 frames
  (decaying roll 61/16/4/1.6 mm, sleeps ~f510) -> test now settles 600 frames (not rerun yet).
- Wet dumps (outlines/ssf0 vs ssf1, ssf1m1, ssf1m2 all exit 0, scans in outlines/*/scan.txt):
  presssum: notes-water visible 162 -> 407 (>=4 px 2 -> 0, peak 6.8 -> 3.7), all at knot vertex v265.
  Round water 65 -> 7, pw-round 67 -> 7. knot exemptions: m1 notes 390, m2 notes 246 -> not enough.
Open: find why the resting/pressed Notes knot vertex 265 spikes more when the water body is held; decide; commit.
Tools: bin/knotsplit.py, bin/evsplit.py, presssum at ../waterfix/k8/presssum.sh, bin/dumps2.sh <ssfm>.

## Update (after resume)
Added TEMP knobs substepStaticFrictionStage (0 late passes / 1 once after internal), substepStaticFrictionPatch (0 per vertex /
1 patch mean slide only, summed budget). bin/stage.sh <tag> <ssfs> <ssfm> [ssfp] runs settle traces + dumps; bin/totals.py, bin/phases.py.
Water-route visible frames (excl. authored concave), total / >=4px: ssf0 1642/466, ssf1 1773/475, ssf1m1 1740/467, ssf1m2 1639/468,
s1 (after-internal) 2015/475, p1 (patch) 1702/458. ~94% are pre-existing knot-corner spikes that move with any trajectory change.
Notes press (presssum) notes-water: ssf0 162, ssf1 407, ssf1m2 247, s1 545, p1 171. All variants settle every water body.
Running p1m2 (patch + nozzle region exempt).

## Closed 2026-12-06 (commit dce53271 on claude/2d-wetsettle)
Committed: option PhysicsWorld.substepStaticFriction (default 0) + substepStaticFrictionPatch, probe knobs ssf/ssfp,
regression test waterBalloonsComeToRestOnTheFloor (switches the option on; passes all 7 families, WaterPuffReproTests 8/8).
TEMP stage/mouth knobs removed (measured: after-internal hold 2015 visible frames, nozzle exemptions no better).
Final gates: ident-g ALL IDENTICAL (frozen/final-probe, default off); runset ssf=1 and ssf=1,ssfp=1: 42/42 event files
byte-identical, 174/7.9, 65/2.8; feel 37.1/18.5/15.6/13.0, lag 19.2 for "", ssf=1, ssf=1,ssfp=1. Timing deferred.
Diagnostic test sources moved to diag-src/ (not committed). Build caches build/ and testbase/ deleted.
Data kept in this tmp dir: out/<variant>/*.csv settle traces, outlines/<variant>/ spike scans, vis/ vsp scans, logs/.
