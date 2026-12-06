# Thread AW (halfwin): windows that still squash or throw balloons at the screen edge

Worktree: ~/Documents/Dev/BalloonSpace/data/worktrees/halfwin, branch claude/2d-halfwin from 16275c2a.
Tmp: this folder ($TMPDIR/balloonspace-claude/halfwin). build/ probe scratch, frozen/ probes, gates/ gate output.
Working default: wallpinch=2 (closingWallPinch 2). Report off too.
Merge window: main thread merges ~22:40-23:00 +08; interim report at 22:40.

## Targets (thread V 17:08 item 5)
1. Half-height (partial) edge windows 0.4-2.5 m/frame: body stays in the normal layer, thrown out at 55-206 mm/frame
   (V's wp9 edge results: $TMPDIR/balloonspace-claude/crushentry/ws/edge{1.2,2.05}-on9/all.csv).
2. One jump of 0.4 m without prior contact squashes Rabbit-Cookie g1 X2.05 full (area 0.622); Treble g1 0.604.

## Log
- 21:37 started; base probe build -> frozen/p-16275c2a.
- Hypothesis from reading closingWallPinch (PhysicsWorld.swift ~7297): partial windows fail the "middle half" span
  check (wp-span); the jump fails "touched" (wp-nocontact). To confirm with BS_WS_TRACE=1 + BS_KNOBS=wallpinch=2.
- 21:45 traces (tr/): Round partial X2.05 g1 D0.4 wp2: f10 window jumps 1.877->2.277 face with no prior contact
  (wp-nocontact), body carried to the wall (move 223 mm, area 0.859), f11 wp-ahead fails (centre behind the old
  face), then thrown up/left over the window top at 50,45,39.. mm/frame. Rabbit-Cookie full X2.05 g1 D0.4: f10 jump
  without contact (wp-nocontact) squashes to 0.622, f11 wp-gap fires (too late). Round partial X1.2 g0 D0.4: f10 jump
  past the whole body (no contact), carried at 225-274 mm/frame riding the window's top corner, hold 88,86,67 mm/frame.
- Base edge matrices (edge/base-{off,wp2}-{1.2,2.05}.csv, D 0.1,0.2,0.4,0.9,2.5, both heights): wp2 changes no partial
  case; partial pop>40 67/70 (X2.05), 59/70 (X1.2).
- Option implemented (uncommitted at 21:55): PhysicsWorld.closingWallPinchEscape (Int, 0 off), probe knob wpescape.
  (a) with it, a window whose current sample intersects the body's box counts as touched; (b) span check failing:
  clear = distance across the motion to clear the nearer open window end (end closed if < rest width to the display
  wall beyond); look-ahead steps = max(mode-2 step, clear / maxFrameDisplacement); retreat if gap - steps*step < allowed.
- Probe build p-e1 (frozen/p-e1) of that source; gates-e1.sh <probe> <tag> runs edge/ident/feel/ws/rpop.
- Base gates running: gates/ws-base-wp2, gates/rp-base-wp2 (matrix.sh, wallpinch=2, base probe).
- Test helper in Tests/BalloonCoreTests/ClosingWallPinchTests.swift generalized (step, partial, escape, moveMaxHold);
  new tests still to add after measuring.
- 22:12 COMMIT 6a9e55d8 (option + knob wpescape). frozen/p-6a9e55d8 == p-e1. Gates on p-e1:
  ident-g off ALL IDENTICAL (gates/ident-off-e1.txt); feel wallpinch=2,wpescape=1 37.1/18.5/15.6/13.0, lag 19.2
  (gates/feel-e1.txt); edge matrix wp2 -> wp2+esc (python3 ecmp.py edge/base-wp2-X.csv edge/e1-esc-X.csv):
  X2.05 partial pop>40 67->0, popmax 169->2.5, area<0.7 27->0, areamin 0.507->1.000; full pop>40 1->0,
  areamin 0.604->0.969 (Rabbit-Cookie g1 0.4 jump 0.622->1.000, Treble g1 0.4 0.604->1.000).
  X1.2 partial pop>40 59->9, popmax 205.5->140.8, area<0.7 9->0, areamin 0.177->0.713; full pop>40 3->1, throws 13->2.
  Left at X1.2: partial 0.1 m/frame (Heart 52, Donut 49, Bunny 43, Notes 42/40: the rounded corner lifts the body
  onto the window top and carries it, area 1.0; slides on after the stop; rule correctly sees it cleared the end);
  Heart partial g0 0.2 (73); one-snap 2.5 (Round g1 141, Rabbit-Cookie g0 94: window lands with its trailing face at
  the body centre, not a corridor); Rabbit-Cookie full g1 0.4 (68, return pop at hold frame 20, thread U class).
- Running: tests-e1.log (ClosingWallPinch|RetreatReturn|CollapsedFrameEnd|SqueezeReleaseThreshold, incl. 2 new
  tests, uncommitted test edit); gates-e1.sh (ws-e1 then rp-e1); base chain ws-base-wp2 then rp-base-wp2;
  edgespk.sh spike scans gates/es-{base-wp2,e1}-{2.05,1.2}; ident-wp2-e1 (BS_KNOBS=wallpinch=2, esc off).
- 22:25 ident-g with BS_KNOBS=wallpinch=2 (escape off on both) base vs p-e1: ALL IDENTICAL (gates/ident-wp2-e1.txt).
  Default wsweep 840 (python3 rcmp.py gates/ws-base-wp2 gates/ws-e1): 116 changed (115 partial + Treble flick r
  full g1 0.1); every changed case pop <= 10.5 (was 46-117; pop>40 114 -> 0); area min of changed 0.77 -> 0.93; no
  throws/drops/fails either side. All pop>40 over 840: 634 -> 520. Spike scan pending (wcmp.py when vsp complete).
- 22:37 interim report sent to main (SendMessage). Pending: spike scans (ws-*, es-*), rpop (rp-base-wp2, rp-e1), tests-e1.log; then commit tests, final report.
