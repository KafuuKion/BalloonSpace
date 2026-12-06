# waterfix (Opus thread, 2026-12-05)

Worktree data/worktrees/waterfix, branch claude/2d-waterfix on 73e3b288 (not pushed).

## Commits (all default on)
1. 35a017ad  A: water admission checks the stock after the puff's first piece
   (GasNetwork.requireRoomForWaterInput / firstWaterPuffPiece; PhysicsWorld.validateSharedWaterInput passes the piece).
   No gas beside the water -> noDryGasVolume; first piece (1/240 s of the .once ramp after addPuff's clamp) must pass
   the frame's ledger + cavity check at the accepted geometry.
2. e037c723  Wet cavity shares the dry local-fold rule; folds resolved geometrically
   (FixedDepthCavity.resolvingLocalFolds + knotSealedOuter, LocalFoldResolution, LocalFoldStatistics;
   VariableCapacityHydrostatic.evaluateLocallySealed(localFoldRing:); SelectedWetCavity.localFoldRing = 12, 0 = strict).
3. 054abf02  Empty water stock is not evaluated in SoftBalloon.beginSubstep (as lipDischarge); 7-family gate test.

## Rule
Local pair = same material loop, nearest endpoints <= numericalSelfContactLocalRing (12) apart along the material
loop (nozzle arc included; seal chord measured by its knots) = SoftBalloon.isMaterialRemoteSelfIntersectionPair.
Other crossings refuse. Each local crossing: cut the short side out at the crossing point (innermost first), validate
the resolved outline with the unchanged strict validator, evaluate on it; the crossing point is stored twice (once
per edge) and its load returns to that edge's endpoints with linear shape functions (exact energy derivative,
FD-tested). Only outlines HEAD refuses with intersectingBoundary take this path. B2 (held load) not needed.

## Gates
- Identity (perf20b ident.sh vs f-frozen): ALL IDENTICAL (labels waterfix, waterfix-final).
- Water suites (WaterPuffRepro|ProductionRepro|Hydrostatics|LiquidCommand|LiquidOutflow|WaterGrab):
  before 56 tests passed, 29 known issues; after 59 passed, 17 known, 0 failures (12 resolved, 3 new tests).
  logs/tests-baseline.log, logs/tests-after3.log; sum-*.txt per test.
- Extra wet suites (GasRegistry|OwnedRestoreBirthCap|GasNetwork): 23 passed, 6 known issues before and after
  (logs/extra-baseline.log, logs/extra-after.log).
- Gate (waterPuffsSettleGrabAndEmptyWithoutRefusal): all 7 pass; follow 0.915-0.925; full deflate leaves 0 water, 0 gas.
  Fold frames of 811: round 57 (221 evals, 235 folds), notes 185 (731), heart 3, treble 3 (10 evals, 20 folds),
  donut/bunny/rabbit-cookie 0.
- Cost: resolver 16 us; wet evaluation 1.03 ms simple vs 1.80 ms with folds (200-gon, same process; the extra is the
  strict O(E^2) validator on the resolved outline + failed strict attempts). Water frames already cost 4-9x air frames.
- Visible spikes (tools/visible-spike scan, outlines/fix3-vsp): water <= air visible frames in every family;
  fold-frame spikes only at the knot (round v1 51 frames <= 3.5 px: knot zig-zag lying on the floor contact under
  the water; heart v197 1 frame; treble v235 2 frames); notes 185 fold frames, 0 spikes.

## Found on the way
- Notes empty after a full deflate crosses its walls remotely (57-61 x 100-104, ring 40-46); dry air route too
  (207/240 deflate frames accepted by the dry solver). Fixed for wet by commit 3 (no water, no evaluation).
- Any remote crossing while water is present still refuses (rule) and would still freeze the App after 3 s.

## Files
scripts/ (runners, crossings.py, foldspikes.py, summarize.py), WaterfixDiagnosticTests.swift (not committed: BSOL dumps
water vs air + benchmark; copy into Tests/BalloonCoreTests and run with WATERFIX_OUTLINES=<dir>), logs/,
outlines/fix1-vsp and fix3-vsp (visible-spike scans; raw BSOL dumps deleted, regenerate with the diagnostic test).
Build caches (build/, tests/) deleted at close.

# Session 2 (2026-12-05 13:40-, on 2160cf31 after the merge as 2599a454/3a827e2d/bf960df9)

## Commits on claude/2d-waterfix (not pushed)
- d253de26 Water holds its own volume: an emptied body takes a water puff (default on)
  SelectedWetCavity.makeEvaluationRequest (capacity <= water > 0: water fills, capacity = water, no capacity
  gradient, gas suppressed for that evaluation, as at the collapsed reference), VariableCapacityHydrostatic
  (waterFillsCavity: depth = water/area rounded up), WetBulkDemand.target + Region.resolveSharedWetTarget (n = 0:
  smallest area holding the water, membrane pressure), GasNetwork ledger capacity = SelectedWetCavity.waterHeldCapacity
  (ramp, outflow, admission; admission no longer needs gas). Tests: prod twin unwrapped; new
  waterIntoAnEmptiedBodyHoldsTheWater (7 families, Notes known issue: remote crossing ring 29-30).
- c6bfa29b Wet fold rule: a crossing through a vertex is a crossing (default on): resolver detects the validator's
  crossesAtVertex crossings (Notes neck vertex exactly on the knot chord under shake: 338 dropped frames -> 0).

## Gates
- ident-g.sh vs wgx-frozen: ALL IDENTICAL (waterfix-k2 after A, waterfix-k2b at c6bfa29b).
- Water suites: base 2160cf31 60 tests / 10 known (logs/tests-base2.log); A 60 / 10 (prodWaterPuff resolved, Notes
  emptied added; logs/tests-k2a.log); final logs/tests-k2b.log.

## Reference backend full water deflate (task 2): logs/a1.log, logs/d2.log (reftrace)
Round pure water (setGas water) + toEmpty throws at deflate frame 41 in 11/12 perturbations (settle 50-70, seeds,
wall gap off/2/3 mm, dt 1/59); passes only with dt 1/61. Deterministic: the legacy body keeps its area while the water
drains (area 1.00 at 13% water), then slams shut when the water reaches 0 (area 1 -> 0.05 in 4 frames, 1.5-3.1 m/s)
and the certificate budget runs out in the rebound. Donut transferred water: throws in 9/12 (frames 95-108 or fill).
Legacy liquid model only (App refuses setGas water; App twins pass).

## Remote crossings with water (task 3): logs/d2.log, d3.log, d4.log, d5.log
App's World, water (3 puffs) vs air, default rule after c6bfa29b:
- gate route (settle, grab 0.3 m, deflate): 0 refusals, all 7.
- grab-and-shake 4 s: Notes 338 dropped frames before c6bfa29b (vertex exactly on knot chord), 0 after; others 0.
- window press to area 0.8: Notes 511 refused (remote rings 13-29, stall), rabbit-cookie 1 (ring 23, recovered),
  bunny 1 invalidGeometry (recovered); air 0.
- emptied route + water: Notes remote ring 29-30 at substep end (known issue in the test); pure-water full deflate:
  Notes stalls (235), six families clean, peak speed 0.72-0.92 m/s vs air 0.29-0.69.
Candidate rule (SelectedWetCavity.localFoldRing = 1_000_000, i.e. every same-loop crossing cut out, short side):
all shake/press 0 refusals (bunny's invalidGeometry stays), Notes emptied route 0; remote-cut frame ends: Notes press
25 (cut-out area median -0.7 %, worst 6.2 %, 56 vertices), rabbit-cookie press 244 (median 0.5 %, worst 0.8 %),
Notes emptied 39 (~0 area). Cross-loop crossings still refuse (none seen).
Diagnostics (not committed): diag/WaterfixRemoteCrossingDiagTests.swift, diag/WaterfixRefDeflateDiagTests.swift.

# Session 3 (2026-12-05 ~15:00-, on ff3ca8a9 = a383da47 + ff3ca8a9 merged into claude/2d-continuation)
Commit 4fcfc1dc on claude/2d-waterfix (not pushed): WetCrossingResolution {.strictOutline, .localRing(n), .withinLoop};
SelectedWetCavity.crossingResolution = .withinLoop (replaces static localFoldRing = 12); evaluateLocallySealed(crossings:)
default .strictOutline for direct callers; LocalFold* renamed LoopFold*, resolvingLocalFolds -> resolvingLoopFolds
(resolution:). Validator internals untouched (thread J).
Tests: wetCavityResolvesLocalFolds (renamed part of ...AndRefusesRemoteCrossings), wetCavityResolvesARemoteCrossingWithinALoop
(circle 48, arc 17...31 reversed -> edges 16/31 cross at ring 14; strict and localRing(12) refuse, withinLoop 1 fold, seal
{46,1}, level rises; hole spike through outer wall refuses), Notes unwrapped in waterIntoAnEmptiedBodyHoldsTheWater,
windowPressesAWaterBalloonWithoutRefusal (notes, rabbit-cookie; diag press route; smallest ratio 0.821 / 0.800).
Gates:
- ident-g.sh k3 wgx-frozen vs new probe: ALL IDENTICAL (logs/ident-k3.log).
- Water suites logs/tests-k3.log vs tests-k2b.log (k3/cmp.py): only expected differences: emptied known 1 -> 0;
  ...AndRefusesRemoteCrossings -> wetCavityResolvesLocalFolds + wetCavityResolvesARemoteCrossingWithinALoop; new press test
  (failed in tests-k3 only on my first depth check smallest <= 0.82 with Notes at 0.8208; threshold 0.85, passes in extra-k3).
- Extra suites logs/extra-k3.log vs extra-k2b.log: 15/15 same; plus press test (passed) and the dumpPressRoute diag.
- Seven-family gate numbers bit-identical to k2b (follow 0.9147-0.9254, same fold counts, 0 water/0 gas after deflate).
Press visible-spike scan (outlines/press-k3-vsp; txt per run in outlines/press-k3; BSOL dumps deleted):
- visible frames water vs air: notes 167 vs 205, rabbit-cookie 64 vs 426. Refused frames: 0 in all four runs.
- frame-end remote crossings (outline at frame end, ring > 12): notes water 25, air 31 (air ring 34-50, 57-64 x 97-106);
  rabbit-cookie water 248 (ring 13-14 mostly), air 19. The dry solver also ends frames with remote crossings under a press.
- notes water visible >= 4 px: 8 events; inward notch v189-196 f321-329 up to the 12 px cap, formed before the first fold
  frame (329) -> not the cut; v71 6.7 px inward, window contact, f345-346, inside the cut span 68..94 of the frame-end
  crossing 67-68 x 94-95 ring 27 -> the only cut-side visible event (2 frames). Air: no visible >= 4 px.
- rabbit-cookie: same notch places with and without water (v70-74: air 261 events, water 31; v155-159; v185-189); no new
  place with water.
Diag files in diag/ updated to the new names. WaterfixDiagnosticTests.swift has dumpPressRoute (copy in, run with
WATERFIX_OUTLINES, filter WaterfixDiagnosticTests/dumpPressRoute; remove before commit).
Build caches deleted at close.

# Session 4 (on ae66b163), stopped at the usage limit
Item 1 measured (diag/WaterfixPureWaterDiagTests.swift; outlines/pw-k4 csv, pw-k4-vsp scan): pure-water deflate under
.withinLoop, 7 families: 0 refused, 0 water / 0 gas after. Water peak speed 0.72-0.92 m/s always at deflate frame 29 = last
frame of the 0.5 s linear water drain (final exact exchange removes the remainder; area ratio 0.33 -> 0.25 in that frame),
body vertices far from the nozzle. Air (quintic gas ramp, tapers to 0) 0.29-0.69 m/s. Water body mass 1.54 kg vs 0.0056 kg;
pure-water body not settled at deflate start (rms 0.23 m/s at f0). NOT done: regression test/commit, item 2.

# Session 5 (resumed on ae66b163 after the usage limit)
Item 1 landed 9d95e2d5 (reported to main via SendMessage): GasNetwork.liquidDrainProfile/GasRamp.liquidDrainTake, the
drain-to-empty of a chamber holding only water follows EmptyEndProfile (x = water / standard volume). Peak vertex speed
pure-water deflate 0.72-0.92 -> 0.28-0.63 m/s (air 0.29-0.69 unchanged); Donut transferred-water LiquidCommand test unwrapped;
new pureWaterFullDeflateEmptiesWithoutRefusal. ident k5 ALL IDENTICAL; gate/emptied/press md5 identical to k3.
Logs: pw-k4 (before), pw-k5 (after), tests-k5, extra-k5, lc-k5, ident-k5; scans outlines/pw-k4-vsp, pw-k5-vsp.
Item 2 (Notes water-only notch, press) diagnosed, no fix (dry endpoint pipeline):
- diag/WaterfixNotchDiagTests.swift (stage hook trace; k3/stages-*.txt).
- Water and air both carry the Notes remote wall crossing (57-63 x 98-104, ring 36-46) mid-substep at f316-320.
- Water only, f317: the interval between hooks 6.5 and 6.7 (owned endpoint preparation incl.
  prepareReferenceEndpointGeometry repair; wall gap ruled out with freeWallGapFloor=0, self-CCD proposal ruled out with
  selfCCDEnabled=false: bit-identical) moves the arc v79-84 by 34 -> 64 -> 130 mm in substeps 1-3 (air <= 7 mm).
- From f318 substep 3 every substep ends with all 267 velocities exactly 0; window stage moves the body ~54 mm/substep
  kinematically; the stem walls v189-196 fold into the 8-12 mm notch f320-329 (scan cap 12 px).
- Old rule (localRing 12) refused first at f329, so the notch predates .withinLoop.
Build caches deleted.

# Session 6 (item 2 fix on dea3b802)
Root cause (K7-DIAG hooks, patch k7/k7-diag.patch): projectReferenceEndpointCrossings "conflict-local-curve" restores the
substep-start arc by a similarity fixed by the two end vertices; Notes water f317 arcs of 48-50 vertices, 160-180 mm over
a 5-9 mm end chord (lever/chord 36,19,19), swung 33.9/63.9/130.4 mm (2.7-26.7 mm substep motion). Zeroed velocities:
finishReferenceCurrentEndpoint catch path aligns history (workingPreviousPositions = safe) even for the unvalidated commit.
Water only: unresolved knot pair 261-264 near the nozzle (f301-308) + water load; air endpoint has no crossings at f317.
Fix (one rule): offer the similarity only when its max motion <= 2 x the arc's own substep motion (the bound a curve
translated by its end displacements always meets). Variants (outlines/k7-*): bound keeps rabbit-cookie water unchanged;
"keep history on unvalidated commit" cuts zero-v frames 452->44 but rabbit-cookie water >=4px 41->265 (product call).
Translated-curve fallback (k7-blend) also works (Notes 135 visible/2 >=4px) but is larger; not chosen.
Exposed latent defect: round pure-water deflate f688 refused HydrostaticRefusal.numericalResolution (FixedDepth line 398,
h 3.1e-17 <= 64 ulp): jet discharge (GasNetwork nozzle-open liquid outflow) clamped the request to the rounded stock and left
the exact ledger's sub-ULP tail 6.6e-24 m^3. Fix: request q*dt, ledger clamps exactly.
Gates: ident ALL IDENTICAL (k7bound, k7final); runset ol md5 identical 4d47efd3c54d, vcmp totals equal; feel
37.1/18.5/15.6/13.0, lag 19.2; many20 wall -0.4% / serial CPU +1.8% (load 9-14, noise). Notes water: 8->2 >=4px, peak
12.0->6.8 px, notch frames 5->0, zero-v 452->380; air unchanged. Logs k7c-*, tests-k7c, extra-k7c.
Build caches (tests2, build, k7 probes, ident/timing work dirs) deleted at close; worktree clean at af7c6991.

# Session 7 (rabbit-cookie air press notch, on 66686b04) - stopped at usage limit, nothing committed
Trace (diag/WaterfixRabbitNotchDiagTests.swift): v70-74 notch = authored -80 deg concave corner at v71 (24 mm deep at rest)
closing under the press into a local self-crossing (67-68 x 74-75 ring 7, 68-69 x 72-73 ring 4) from f339, held to f605.
Endpoint repair not involved (6.5-6.7 move <= 0.5 mm). Per substep: membrane reopens corner 29.7 mm, uniform area pass
(projectGasAreaUniform, areasmooth=4) recloses 26.3 mm and creates the crossing; membraneTransport 0.25 leaves a ghost
velocity 0.25*29.7mm/dt = 1.8 m/s closing the corner (velocity v66 (1.37,-0.02) vs real 0.1 m/s).
Candidate A transport bound (k8/transport-bound.patch): ghost gone but spikes worse (RC air >=4px 269->327, Notes air
peak 2.2->5.0), feel broken (14.2 mm single rebound), all dry hashes change. Rejected, reverted.
Smoothing variants (press dumps outlines/k8-*, presssum.sh): s8: RC air 269->92 (v185-189 7->91), RC water 41->5;
arc: RC air 45 (v155-159 41); s8arc: RC air 13, RC water 41->81. Feel: s8 unchanged; asarc lag 19.2->21.0.
Heart seam mean 2.75 -> s8 4.56 / asarc 3.09 / s8arc 3.53 mm. Runset vcmp for knobs: k8/kg/vcmp-*.txt (was running).

# Session 8 (RC air press corner fold: area-pass fold clip, on 9e7c7a3a; timing deferred per user)
Option SoftBalloon.gasAreaFoldClip (knobs areafoldclip/areafoldring/areafoldkeep), off by default: projectGasAreaUniform's
step may not newly cross two edges of one loop (<= ring 12 apart) that start >= ContactSolver.selfContactGapFloor apart;
such a pair keeps 0.5 x first-contact fraction (repeated passes). Momentum removal uses the clipped steps.
Ungated (touching pairs too): fires on knot vertices (round v0-5, 0.12 mm steps): feel 37.3/18.8/16.0/13.3 lag 20.0, Heart
cycle outward 24->136. Rejected. Gap-gated (k9/gap-probe): feel 0 fires unchanged; many3/10/20/knob20 identical;
heart side press seam mean 2.75->2.69 max 11.41->10.26, centroid jump 18.5->15.9 mm (12 fires); reqj heart 242 / donut 87
fires, RC 0 (identical); vcmp total 174->177 (only Heart cycle outward 24->27, peak 7.9 same).
Press (>=4px frames/peak; tip RC air 269/12, RC water 41/12, Notes water 2/6.8, Notes air 0/2.2):
 gap ring12: RC air 8/6.2, RC water 13/6.7 (visible 66->268, small: v210s + 3.4 px, v180s - 4.4 px), Notes w 1/4.1, a 0/2.2;
   RC air frame-end remote crossings 19->272 (181-184 x 201-205 ring 19-24, neck walls).
 gapall (ring 0 = loop): RC air 37/11.2 (outward v195-219 crushed neck from f362), RC water 11/7.4, Notes w 0/3.3 (visible 26),
   Notes a 0/2.4; RC water folds 273->3, zero-v 275->10; Notes water zero-v 380->207; remote crossings ~0.
 transport at clipped vertices: no gain. taper over smoothing window: worse (ring12 RC air 101, loop 240; v155-159).
Diag: k9/press.sh, outlines/k9-*, k8/presssum.sh, diag/WaterfixRabbitNotchDiagTests.swift.
Committed 02fb4393 (rebased on a1870963): option gasAreaFoldClip, off, ring 12, keep 0.5, gap gate; transport and taper
sub-options removed. Clean probe: off ALL IDENTICAL; on hashes = gap-probe (heart 2e57d0774f05, reqj-heart 0cec09b0f636,
reqj-donut 616f52cbe569, reqj-RC unchanged); press dumps with clean code (default temporarily on) byte-identical to k9-gap.
Water suites with clip on: 64 passed / 8 known (= tests-k7c); extra 23 / 6 known. Timing deferred. Caches deleted.

# Session 9 (2026-12-06 after 03:50, on f5c31572): whole-ring clip + rigid mouth piece
New option SoftBalloon.gasAreaMouthRigid (knob areamouthrigid): projectGasAreaUniform replaces the mouth piece's steps
(regions[nozzle.regionIndex].vertexIDs) by their mass-weighted best rigid motion (Procrustes), before the fold clip.
Ring-0 clip on current code = earlier numbers (RC air 37/11.2 px, water 11/7.4). Its RC air "outward tips" v209/v218
(contact, 12-19 mm from knot) are the bottom neck flap: from f320 the A-side neck wall (v222->v212) runs 16-19 mm past
the knot along the floor and back (same in tip and ring0). Tip: the flap's upper wall crosses the lower (remote
crossings 181-184 x 201-205, hidden in fill). Ring0: it lies flat on it -> render shows a white crescent at the floor
(k10/png/rc-air-*-370.png). Ring0 turns an invisible crossing into a visible fold: not adoptable as is.
Press: rigid alone ~unchanged (RC air 269, water 41, Notes water visible 162->330 at 6.8 px); rigid+ring12 RC air 7,
water 13; rigid+ring0 RC air 114 (worse). Rigid: feel unchanged, all dry hashes change, heart seam 2.75->2.75 max 10.75.
vscore (L's 7x7, mechA A/Awin/Afree/other/inw/pkA): base 1728/1270/458/121/611/9.7; rigid(roots in) 1577/1107/470/121/611/7.7;
trans-only 1550/1057/493/121/624/7.8; noroots 1470/1061/409/121/626/9.9. Rigid per family: treble 647->417, bunny 70->34,
round 140->200, heart 231->285 (wrest scenes worse: round 98->152, heart 113->148, RC wrestn 38->65).
Noroots per family: treble 419, bunny 22, round 159 (round wrest pk 7.6->9.7), heart 239; heart seam 2.75->3.37, max 16.89.

# Session 10 (2026-12-06): option form fixed to roots in (gasAreaMouthRigidRoots default true)
Reason: roots out worsens the heart side-press seam (above) and raises the needle peak; roots in leaves seam and feel unchanged.
Clean probe k10/final-probe (sha f5e6e1c6...) via k10/buildprobe.sh; gates k10/final-dry.sh + final-wet.sh (option on via
K10-TEMP in worktree for the wet suites). Results below.
Results (clean probe, all confirmed by running): ident off ALL IDENTICAL; on hashes = earlier rigid probe (many3 4dee4379a1647902,
many10 4cba6259c3348a70, many20 e67078eba1fb92fc, knob20 65f945b47fcbf799, heart 5a5320a0aa0d, reqj-heart 16cab3feacef,
reqj-donut 2acc71337fd5, reqj-RC 5c730af2c69b) -> heart seam = earlier rigid (2.747 / 10.75). Feel 37.1/18.5/15.6/13.0 lag 19.2.
H runset/vcmp: outward 174/7.9 -> 97/7.7, inward 65 -> 55 (treble cycle 124->48, RC cycle 14->9, heart cycle 24/7.9->27/6.3).
vscore final = vs-rigid byte-identical (1577/7.7). Press (option on) = k9-rigid: RC air vis 426->403, >=4px 269, pk 12;
RC water 41; Notes water vis 162->330 pk 6.8; Notes air pk 2.2->3.3. Water suites 60 tests/1 known pass; extra 23/0 pass
(current base f5c31572 changed those tests vs a1870963; no option-off rerun on this base).
Committed f53c3e71 on claude/2d-waterfix (option off, roots-in form). Timing not run.
Cleanup: tests2, build, opt/opt2/opt3 probes, vs-final (dup of vs-rigid) deleted; +1.3 GiB free (82.3 GB free).
