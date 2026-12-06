# Thread V (late crush retreat at the screen edge) RESUME

Worktree: ~/Documents/Dev/BalloonSpace/data/worktrees/crushentry (branch claude/2d-crushentry from b839e95b, no commits yet)
Tmp: this folder. build/ = probe scratch (kept, built 14:15 with the trace edit), tbuild/ = test scratch (not created yet).
Deadline 19:00 +08 (2026-12-06). Option must be default off; rext=1 is the product configuration to measure.
Paused 14:25 at the coordinator's request (quota); resume after ~16:00 on message.

## 14:39 resumed
- Rebased onto 7cfc190f (b58be3e8: retreatReturnExtrusion ON by default = product config; identity baseline now
  mainprobe-frozen/p-b58be3e8). Trace diagnostics carried over (stash/pop).
- Implemented PhysicsWorld.closingWallPinch (Int, 0 off default; 1 current gap; 2 gap one closing step ahead) in
  PhysicsWorld.swift (new func closingWallPinch after closingWindowPinch; called in applyCrowdingRetreat as
  `closingWindowPinch(b) ?? (option != 0 ? closingWallPinch(b) : nil)`). Rule: window touched the body last frame,
  its face moved toward a display wall (wallsFor(b), normal == -n), body ahead of its previous face, window spans the
  body's rest width across the motion; retreat when gap < (1 - squeezeThreshold) * goalWidth(along n).
  Probe knob wallpinch. Frozen probe copy: p-wp1 (this folder).
- Round edge D0.1 g0 trace: off -> crush to 0.294, front at f15, 134/116/99 mm/f. wallpinch=1: front at f13 from area
  0.906, then 35-47 mm/f. wallpinch=2: front at f12, area 0.993, moves 7-15 mm/f (28 at entry). Mode 2 preferred.
- Test written: Tests/BalloonCoreTests/ClosingWallPinchTests.swift (mode 2 vs off; not yet run).
- Running: edge matrix off/wp1/wp2 (runedge.sh -> edge/*.csv), rpop base map off/wp2 (rpop/base-*).

## 15:10 rule revised (frozen probe p-wp4 = current worktree source)
- Edge matrix p-wp1 (rest-width span) wp2 vs off: X2.05 10/112 changed, X1.2 7/112, all better; misses notes/treble.
- Span check changed twice: rest goalWidth across -> current box (treble/notes fixed at 0.05-0.2) -> middle half of the
  current box extent (slow heart bulged 8 mm past the window end the frame the gap crossed the limit; lying treble g1 5 mm).
- Guard diagnostics in closingWallPinch (only when diagnosticRetreatCountsEnabled): wp-nocontact/ahead/span/gap.
- Running (15:10): tr/slow-wp4.csv, edge/wp4-*.csv (compare with edge/off-*.csv via cmp.py), ident-off.txt
  (ident-g vs p-b58be3e8), rpop/base-wp4 (vs rpop/base-off, summ.txt files), tests.log (tbuild).
- Still to run: wsweep default matrix off vs wp2 (840 cases), rpop slow set, feel gate (option on/off), vscore on/off.

## Uncommitted in worktree (diagnostic only, no physics change)
- scripts/dev/sidepress-probe/WindowSweep.swift: with BS_WS_TRACE=1 the trace line adds the outline box, the retreat
  reason/entry tick/worst squeeze from snapshot retreatDiagnostics, and the per-frame PhysicsWorld.diagnosticRetreatCounts
  (enabled only under trace). Not committed yet; commit together with the probe knob.

## Findings (numbers)
Round edge r full g0 D0.1 X2.05 (tr/ trace, probe build/release/sidepress-probe):
  f10..f14 normal layer, area 0.994 / 1.000 / 0.906 / 0.617 / 0.294, worst squeeze 0.00 / 0.05 / 0.00 / 0.28 / 0.60,
  every frame "三条都不成立" (not crowded, not covered, not crushed). Box at f13 x 2.278..2.400: the body is pinned
  between the window's right face (2.278) and the display wall (2.4). f15 enters the front layer as 遮盖 (covered),
  only because the window has landed flush and covers the box (压扁成立 also true that frame). Then 134,116,99.. mm/frame.
Why nothing fires earlier (read in PhysicsWorld.applyCrowdingRetreat ~4647 and closingWindowPinch ~7067):
  - movingHit: only with env BALLOON_R141_IMMEDIATE_MOVING_WINDOW_RETREAT=1 (off in the product).
  - newWindowDeepCover: only windows not yet in windowFirstSeen (this window was seen 10 frames before).
  - closingWindowPinch knows two corridors only: display TOP wall + a window pushing up (+y), and two windows
    pushing +x/-x. A window pushing toward a display SIDE wall (this case) or a lid pushing down onto the floor
    (thread U's 0.478 case) has no corridor -> never fires.
  - crushed: deficit >= 0.45 plus 3 s dwell (crushRetreatDelay); end-frame squeeze observe: q >= 0.50 for 0.16 s.
    Both far too slow for a window closing in 3-5 frames.
Slower speeds also pop (tr/slow-base.csv, round/heart/treble, full, dir r, X2.05):
  round g0 D 0.005/0.01/0.02/0.05/0.1/0.2: pop 18.8/46.4/86.5/113.8/115.9/77.8 mm, areaMin 0.59/0.37/0.19/0.11/0.29/0.60
  heart g0 pop 35-80, area 0.22-0.75; treble g1 slow is clean (area 0.95+).
  NEW FAILURE: treble edge r full g0 D0.02: 119 throws, 119 dropped frames (whole hold refused), areaMin -0.000,
  clearFrame -1. Report it even if the fix does not cover it.

## Planned fix (next step)
Option `PhysicsWorld.closingWallPinch` (Bool, default false; probe knob `wallpinch`), inside closingWindowPinch:
one general corridor rule for a closing normal-layer window and the display wall opposite it, on any side
(x: left/right walls, y: floor under a lid; the existing top-wall case stays as is). Corridor width = gap between the
window's closing face in the CURRENT sample (lastObstacles, before projection) and the display wall; closing =
previousFrame shows the face moved toward that wall. Require a window contact on the body from the last accepted
frame (frameContacts) with the pushing normal; do not require a wall contact yet (that comes one frame too late:
round f12 has wall contact only at f12). Reuse the existing stadium capacity test (capacity < targetArea -> pinch,
blockers = [window.id]); retreat as the existing pinch path does (forceRetreat, enteredClosedWindowCorridor = true).
Expected round D0.1: fires at f12 or f13 instead of f15. Then check the front-layer re-inflation (with rext=1).
Must also check the release: isContactWindowRetreat(b) will be true for this entry (closedCorridor) -> the end-substep
rigid speed limit applies for 0.35 s; check the return path used (observeRetreated with blockers) is not stuck.

## Commands
Build: cd worktree && SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk swift build -c release --product sidepress-probe --scratch-path $TMPDIR/balloonspace-claude/crushentry/build
Trace: env BS_WS_TRACE=1 BS_WS_FAMILIES=round BS_WS_MOTION=edge BS_WS_DIR=1 BS_WS_X=2.05 BS_WS_TRAVEL=0.1 BS_WS_HEIGHT=full BS_WS_GRAVITY=0 BS_WS_HOLD=25 <probe> ~/Documents/Dev/BalloonSpace <out> 0.6 0.4 3 0 wsweep
Summary of a wsweep CSV: python3 $TMPDIR/balloonspace-claude/crushentry/summ.py <csv>
Edge matrix (both X, travels 0.1,0.4,0.9,2.5, both heights, g 0,1, dirs default): BS_WS_MOTION=edge BS_WS_X=<1.2|2.05> BS_WS_TRAVEL=0.1,0.4,0.9,2.5 ...; compare with $TMPDIR/balloonspace-claude/edgesnap/{def,bo}-*.csv
Gates: see task brief (ident-g.sh vs mainprobe-frozen/p-dcc006fd, feelknobs.sh, vscore.sh, targeted tests with tbuild).

## 15:10 slow set with p-wp4 (tr/slow-wp4.csv, round/heart/treble/notes, full, X2.05, D 0.005..0.2, g0/1)
- Every crush case now retreats early: area min >= 0.77 (round 0.005), pop <= 28 mm except treble g1 0.02 (35.5,
  untouched, same as off). Treble g0 0.02 all-refused case (119 throws/drops, "nonpositive numerical area" from f38)
  is prevented with the option (front, area 0.901, 0 throws). With the option off it remains (report it).

## 15:32 committed on claude/2d-crushentry (not pushed)
- 0753d092 option closingWallPinch (0 off default, 1, 2) + ClosingWallPinchTests; 0a9ffd4a probe knob wallpinch + trace.
- Gates done: ident-g off vs p-b58be3e8 ALL IDENTICAL (ident-off.txt); feel off/1/2 37.1/18.5/15.6/13.0, lag 19.2
  (feel.txt); tests 57 tests 13 suites pass, 0 known issues (tests.log).
- Edge matrix (edge/wp4-*.csv vs off-*.csv): 29/224 changed, all better; all full 0.1 cases fixed.
- Still running: rpop base-wp4 (vs base-off), vscore vs-off/vs-on, wsruns.sh (ws/def-*, ws/edge*-*, spikes).
- Then: rpop slow set off/on; cleanup build/ tbuild/; final report.

## 15:55 after commit 0753d092 (uncommitted changes in worktree, probe p-wp6)
- Gates on p-wp4 (committed rule): vscore off vs on identical (vs-vcmp.txt). wsweep default 840: 5 differ (flick 0.4 g1
  cases) -> bug: window that jumped past the body centre still counted (check used previous face). Fixed: centre >= now.
- rpop base (rpop/base-off vs base-wp4): 146/392 differ; area never worse, areaOut<0.7 84->17; but 69 cases jerk worse
  (push/lid frac 0.5 and slow push/cover): retreat from the allowed squeeze (Round area 0.85) re-inflates in ONE frame
  (velocity caps do not bound the area projection): centroid -47 mm, jerk 57.6.
- Added boundCorridorRetreatRecovery (under the same option): while speedLimitRemaining > 0 for isContactWindowRetreat
  bodies off the normal layer, per substep no vertex moves more than retreatMaxSpeed*dt from substep start
  (holdWallContact pull-back, before wall projection). Round push f0.5: jerk 57.6 -> 25.2.
- Edge spike scan (p-wp4): peaks 12 px gone in changed cases, but g1 cases resting retreated in the floor/wall corner show
  knot-vertex spikes 2.3-5.2 px for 12-69 hold frames (rabbit v224, treble v235, bunny v1, round v1; heart v197 is
  pre-existing in the before phase). Running ws/corner-rest (normal-layer rest in that corner, no retreat) to see if the
  corner alone does it.
- Running wsruns6.sh: ws/corner-rest, ws/edge*-on6, ws/def-on6, rpop/base-on6 (compare with *-off).

## 16:06 p-wp7 (worktree uncommitted: bound + trailing-face check `centre > trailing(window)` instead of `centre >= now`)
- p-wp6's `centre >= now` broke 0.2 m/frame edge cases; final ahead check: centre >= previous face AND centre > window's
  trailing face now. Flick 0.4 misfires gone (normal layer, pops 78-92 as off); slow set retreats early incl. D0.2.
- gates7.sh (progress in gates7.progress): ident-off7.txt ALL IDENTICAL (vs p-b58be3e8). Edge on7 (ws/edge*-on7,
  cmp in ws/edge*-cmp7.txt): same changed cases as wp4, pops lower (Round X1.2 g0 37 -> 11 mm), but NEW entry spike:
  rabbit-cookie g1 0.4 X2.05 f13 inward 12 px at v11/v21/v37 (per-vertex clamp kinks). Corner-rest knot spikes shift
  (notes g1 X1.2 v1 8.8 px f39-42; round g1 X1.2 v164 6.5 px f25-29).
- Trying p-wp8: uniform bound (one factor for the whole outline = lerp of two smooth outlines). Built from a tmp copy
  src8/ (worktree is busy with the wp7 test build, tests7.log) into build8/. If wp8 is clean: port the edit to the
  worktree, rerun gates + tests on it; else fall back to committed rule + trailing check only (no bound).
- spk.py <events.csv>: compact list of visible spike frames.

## 16:22 bound variants (all built from tmp copy src8/ into build8/; worktree still holds wp7 = per-vertex bound)
- p-wp8 uniform factor: no entry notch, edge pops 0.2-19 mm, BUT defers the pop: rabbit-cookie g1 0.4 X2.05 held
  against the wall for the whole 0.35 s limit, then springs off at 48.7 mm/frame (f33-35). Rejected.
- p-wp9 per-vertex factor smoothed along each loop (erosion +-6 then mean +-6; never above the vertex's own factor):
  building; wait9.sh runs ws/edge*-on9. Decide wp7 / wp9 / no bound by ~17:00, then port to worktree, gates, commit.
- Note: tracing needs BS_KNOBS=wallpinch=2 (a positional knob is ignored).
- tests7.log (wp7 worktree source) running.
- 16:24 wp7 results: tests7.log 57/13 suites pass; ws/def-on7 vs def-off 0/840 differ; rpop base-on7 vs base-off: jerk>=60
  149->98, >=100 90->74, areaOut<0.7 84->17, <0.5 20->5; jerk worse(>5 mm) 39 cases (max 32), better 78, area never worse
  (wp4: worse 69, max 62). Spike pk>=8 cases 110->50, frames 14209->17438 (longer low knot spikes at rest).
- p-wp9 (smoothed per-vertex): rabbit notch gone but Notes g1 X2.05 f14 inward 6.5 px v104 (new). Heart g1 X1.2 knot
  v197 7.1 px f30-32. Any non-uniform clamp seems to notch somewhere. src8 copy of wp9 source: PhysicsWorld.wp9.swift.
- p-wp10 building: uniform factor (wp8) but applied AFTER wall projection + projectStaticWallMaterialOrder (the pre-wall
  measure saw the wall-side vertices pushed into the wall each substep, so the whole body froze). wait10.sh -> ws/edge*-on10.

## 16:44 DECISION: wp9 (smoothed per-vertex bound) ported to the worktree (uncommitted; + doc comments only)
- Edge peaks vs off in changed cases: wp4 (no bound) worse 4 (treble 11.3, heart 6.4), wp7 worse 5 (rabbit 12.0 notch),
  wp9 worse 3 (heart g1 2.7, notes g1 X1.2 knot v1 8.5 at corner rest f38-44 = also wp7, round g1 X1.2 knot 5.9),
  wp10 (uniform after walls) worse 4 + deferred pop 32 mm. Pop max: wp4 37, wp7 12.6, wp9 11.0, wp10 32.
- gates9.sh on p-wp9 (binary = worktree source minus comments): ident-off9, tr/slow-wp9.csv, ws/def-on9, rpop base-on9,
  slow-on9, feel9.txt, vs9-*. tests9.log = targeted tests on the worktree (tbuild).
- Then: maybe add a bound test (Round 0.05 m/frame moveMaxAfter), commit, cleanup (build/ build8/ tbuild/ src8/), report.
