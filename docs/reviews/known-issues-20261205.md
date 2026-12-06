# Known-issue review 2026-12-05 (thread Q)

Scope: every `withKnownIssue` in the release suite at 3a06d9ca: BalloonCoreTests 42 tests / 51 records and
BalloonMeshKitTests 5 tests / 5 records, 47 tests / 56 records in all. Baseline: `scripts/dev/run_release_tests.sh`
(release build), 0 failures, all 56 records known.

Terms:
- "ref" is the reference World most of these tests build, `PhysicsWorld(settings:rng:)` stepped with `step(realElapsed:)`.
- "App" is the App's World: `makeSharedWetReferenceFuture` with the NC7 catalog, `.ownedProduction`, and `stepOwned`
  with 4 substeps, built by the `ProductionWorld` helper in ProductionReproTests.swift. The App always starts the
  R141 owned runtime (`applicationDidFinishLaunching` → `startR141OwnedRuntime()`), so the AppDelegate
  `world.step(maxSubsteps: 4)` loop is unreachable. Live window samples pass through `WindowFrameInterpolator`
  before `stepOwned`. Saves are R141OwnedSession v3 (`captureOwnedCheckpoint` / `restoreOwnedCheckpoint`).

Categories:
- (a) outdated: the expectation contradicts a confirmed requirement or a deliberate model change.
- (b) test construction: a non-App or ill-posed setup.
- (c) real product defect.

## Result

| Category | Tests | Outcome |
|---|---|---|
| (b) moved to an existing passing App-World twin | 15 | reference test removed; a comment names the twin |
| (b) rewritten on the App's World, or setup/measurement corrected | 13 | expectations kept; all pass |
| (a) outdated | 11 | retired with citations; replaced by a current-requirement test where one applies (Q84 ×2, R15, R16) |
| (c) fixed | 4 | offline keyframe generator, 1 source change |
| (c) open | 4 | still `withKnownIssue` (the crossing test now on the App's World), with the diagnosis in the message; plus a new App-World twin of the press test, also wrapped |

After the review, 5 tests / 5 records stay known issues: SurfaceForceTests ×3,
WorldTests.testWindowCrossingBetweenSamplesProducesCollisionImpulse and the new
`ProductionReproTests.prodPressIndentsAboutTwoCentimetres` (the press defect on the App's World).


**Update 2026-12-06 (press force).** The App-World twin pressed at "vertex-mean centroid + half width", which on the App's meshes is about 38 mm outside the balloon next to the neck (the dense neck pulls the vertex mean about 115 mm below Round's widest point). It now presses just inside the widest outline vertex. There Round indents 0.2 mm at 5 N, 12.0 mm at 270 N; 2 cm needs about 450 N. The user raised the default without redoing physics: 30 N, range 0-50 N, the largest range in which no family folds its knot (70 N pulls fold 0.9-2.0 mm, 270 N presses 3.9-4.4 mm). The 2 cm calibration stays open and wrapped; the held-press knot inertia is the recorded cause (docs/requirements/confirmed-current.md 2026-12-06). New passing guard: `prodBoostedDefaultForceKeepsTheKnotClean`. At 30 N the reference-world `testPullBulgesOutward` and `testCursorPullFollowsTheCursorInBothDirections` pass and are unwrapped, so 3 records stay known issues (both press-calibration tests and the window crossing). `testSurfaceForceSetSwitchesDirection` is pinned to 5 N: on the reference world an ungrabbed 30 N pull stretches an edge to lambda 7.55; its App twin `prodSurfaceForceSetSwitchesDirection` covers the grabbed and pinned paths.

**Update 2026-12-06 (window crossing, thread S).** The window crossing test is fixed and unwrapped. The new
`testWindowFlickAcrossEveryFamilyKnocksItAhead` wraps one open default (Donut and Treble left behind a flicked
window, 4 records), so the known issues are the two press-calibration tests and that one. See "Window crossing".
**Update 2026-12-06 later (user decision).** `windowSweepCarryOnBackoff` is on by default, so that test is unwrapped
(every family knocked ahead) and the separate option-on test is folded into it; the only known issues left are the
two press-calibration tests. The reference DeflatedGrabTests two-deflated test was retired to its App-World twin
(Inventory).
**Update 2026-12-06 (retreat returns, thread U, then user decision).** Thread U added `RetreatReturnTests` with two
known-issue wraps (the default return popped on the entry ramp's last frame: a deep-covered Bunny and a two-window
squeeze, R15). The user turned `retreatReturnExtrusion` on by default, so both default tests are unwrapped and expect
the eased exit; two option-off tests keep the old pop as the measured contrast. The known issues stay the two
press-calibration tests.
## Inventory

The "Tip failure" column gives the first recorded issue at 3a06d9ca.

### (b) moved to existing App-World twins (all twins pass on the App's World)

| Test | Tip failure (ref) | Twin |
|---|---|---|
| AssetRuntimeTests.testInflateDeflateSnapshotsAreContinuous | frame 54 terminal_motion_certificate_budget_exhausted | prodInflateDeflateSnapshotsAreContinuous |
| CollapseResistanceTests.testDensePackOfComplexShapesDoesNotCollapse | frame 215 terminal_motion_certificate_budget_exhausted | prodDensePackOfComplexShapesDoesNotCollapse |
| DeflatedGrabTests.testDeflatedBalloonOnFloorFollowsTheCursor | frame 9 world_hard_wall_penetration | prodDeflatedBalloonOnFloorFollowsTheCursor |
| DeflatedIdleStabilityTests.testDeflatedIdleStability | frame 280 terminal_motion_certificate_budget_exhausted | prodDeflatedIdleStability |
| DeflatedIdleStabilityTests.testDeflatedReinflateRecovery | frame 280 terminal_motion_certificate_budget_exhausted | prodDeflatedReinflateRecovery (measurement corrected, below) |
| EarCaptureTests.testDeflatedBalloonHittingBunnyEarSeparates | frame 916 terminal_motion_certificate_budget_exhausted | prodDeflatedBalloonHittingBunnyEarSeparates |
| LiquidCommandTests.testFullDeflateEmptiesMultiChamberWater | frame 164 qp_budget | prodFullDeflateEmptiesMultiChamberWater |
| LiquidCommandTests.testFullDeflateCancelsPendingWaterPuff | frame 112 rank_unresolved | prodFullDeflateCancelsPendingWaterPuff |
| LiquidCommandTests.testWaterPuffAfterFullDeflateStillWorks | frame 111 terminal_motion_certificate_budget_exhausted | prodWaterPuffAfterFullDeflateStillWorks |
| NeckRootStretchTests.testWindowPressDoesNotStretchNeckRootPastLambdaMax | frame 187 terminal_motion_certificate_budget_exhausted | prodWindowPressDoesNotStretchNeckRootPastLambdaMax |
| NozzleSqueezeTests.testKnotWidthDoesNotFollowFlaredNeckRoot | frame 85 terminal_motion_certificate_budget_exhausted | prodKnotWidthDoesNotFollowFlaredNeckRoot |
| NozzleSqueezeTests.testNozzleAgainstWallDoesNotOscillate | frame 85 terminal_motion_certificate_budget_exhausted | prodNozzleAgainstWallDoesNotOscillate (wait corrected, below) |
| WaterGrabTests.testAllWaterBalloonsFollowCursorAtDefaultGrabLimit | frame 9 world_hard_wall_penetration | prodAllWaterBalloonsFollowCursorAtDefaultGrabLimit |
| WaterGrabTests.testDryAirGrabIsUnchangedByWeightScaling | frame 9 world_hard_wall_penetration | prodDryAirGrabIsUnchangedByWeightScaling |
| WorldTests.testSingleDeepSampleDoesNotImmediatelyRetreat | ref retreats at once (layer front, 挤压, overlap 0.316) | prodSingleDeepSampleDoesNotImmediatelyRetreat: the App stays normal (overlap 0.281) for 10 frames (Q12) |
| DeflatedGrabTests.testTwoDeflatedBalloonsAreNotClassifiedAsWrapped (added 2026-12-06) | frame 1998 historical_curvature_radius_unresolved once `crushRetreatNeedsWindowHold` = 2 leaves the two deflated bodies in contact (0 → passes) | prodTwoDeflatedBalloonsAreNotClassifiedAsWrapped (passes with the 2026-12-06 defaults) |

### (b) rewritten on the App's World, or setup/measurement corrected (all pass)

| Test | Tip failure | Fix and evidence |
|---|---|---|
| CollapseResistanceTests.testWindowSweepDoesNotCollapse | ref: frame 18 unsupported_moving_window | ProductionWorld; worst area 0.998, λ 4.37 |
| MembraneDegradationTests.testLowestQualityTierStaysBounded | ref: frame 18 unsupported_rigid_contact_path | App placement (`appBirths`), 7 families ×40 under 6 windows; 17 born (above the half-quality count); worst λ 25.2 < 1000 |
| NozzleSqueezeTests.testBeyondKnotEdgesDoNotStretchUnderSqueeze | ref: frame 484 unsupported_moving_window | new prodBeyondKnotEdgesDoNotStretchUnderSqueeze; ratio 0.90, worst 0.937 ≤ 1.10 |
| SqueezeReleaseThresholdTests.testRetreatedBalloonReturnsOnlyAfterTheWindowStopsPressingIt | ref: frame 184 unsupported_moving_window | ProductionWorld; 挤压 at frame 42; held behind at 40 % cover, returns at 20 % |
| WorldTests.testDeterministicTrajectories | ref: frame 17 unsupported_moving_window | ProductionWorld, 4 balloons and a moving window, 120 frames, bit-equal balloons (epoch UUID and stepDuration excluded) |
| RetreatRestoreTests ×4 (RetreatLayerComesBack, ExplicitLayerNeverComesBack, NormalLayerIsUntouched, DiagnosticsReport) | ref: restore helper expectations | Uses the App's save path (`captureOwnedCheckpoint` → `restoreOwnedCheckpoint` into a fresh App World); the original expectations all hold |
| SubstepCapTests.testLoweringTheCapChangesTheTrajectory | ref: frame 3 terminal_motion_certificate_budget_exhausted | `testFewerOwnedSubstepsChangeTheTrajectory`: 4==4, 4≠2, 4≠1 on `stepOwned`; 3 substeps are refused (`unsupportedTransition("owned_frame_substeps")`) |
| GasNetworkTests.testEmptyEndProfileDeliversExactDeltaSmoothly | `ramp.isFinished` false | Floating-point residue on the plain binary64 dry clock; the test now requires the exact delta and a finish within the rounding residue |
| ProductionReproTests.prodDeflatedReinflateRecovery | App: velocity RMS 0.0053 > 0.005 m/s | The treble sleeps after about 60 idle frames, the notes after about 20; sleep freezes positions but keeps the last `velocities`, which read 5.3 mm/s RMS while nothing moved. Measured from displacement (the sleep rule's own basis): 0.07–0.25 mm/s awake, 0 asleep. Bound unchanged |
| ProductionReproTests.prodNozzleAgainstWallDoesNotOscillate | App: peak-to-peak 5.4 mm > 5 | After the translate the body still travels about 180 mm and lands near frame 270. The tip's distance from its final pose decays monotonically (4.9 mm at frame 300, 0.29 at 420, 0.018 at 540); the body is asleep from 566 to 1500. The wait is now 600 frames; bound unchanged |

### (a) outdated

| Test | Tip failure | Citation and replacement |
|---|---|---|
| LiquidOutflowTests.testLiquidFallsFromUpperChamberToLower | invalid_seed_no_nozzle | R09/Q63: one shared cavity; the multi-chamber network is not a 2.x requirement. Retired |
| SpawnFitTests.testSwitchingOffKeepsTheOldNormalLayerSpawn | layer not normal | The App placement births behind whether or not the switch is on. The v1 max-squeeze spawn is superseded by Q64 (fully covered balloons retreat too) and by the user's 2026-10-30 rule 「被覆盖就直接触发退避，不反复计算」. Retired |
| SurfaceForceTests.testCursorPullKeepsTheGrabbedPatch | cursor patch changed | Q84/R04 (input-interaction-long-term-2026-10-14 §一): the default mode's force point follows the mouse; the original mode keeps the first-clicked point. Rewritten as testSurfacePatchFollowsTheCursorOnlyInCursorStyle |
| SurfaceForceTests.testPressWhileDragging | `moved > 0.15` | Q84/R04: both ⌘ modes hold the whole balloon. Rewritten as testCommandGestureHoldsTheBalloonWhileTheCursorMoves (moved 0.11 / 0.018 mm; indent kept) |
| SurfaceForceTests.testCursorPullRelaxesWhenTheCursorStops | stopped pull not < half | Decision 152's lag model, superseded by the Q84 whole-body hold (a resting cursor keeps its pull). Retired; release is still guarded by testReleaseRestoresShape |
| FrameDisplacementCapTests ×5 (BurstTeleportsWhenCapIsOff, BurstIsCapped, CapIsAdjustable, CapNeverFallsBelowTheWindowsOwnTravel, DoesNotReachIntoDecision181Scope) | ref: unsupported_moving_window ×4; `peakAfterOnset > 0.040` | `clampContactTransport` skips owned production bodies by design ("Preserve the actual shared-contact result"). Item 10's burst is handled by `WindowFrameInterpolator`, and decision 181's cap was deleted 2026-11-29. The retreat pop came from late, crushed retreats, which the 10-30 rule removed. Retired; R15 「退避恢复不把球突然弹开」 is the new testBandRetreatDoesNotPopTheBalloons (App World, all 6 retreat at frame 0, peak 0.13 mm/frame ≤ 40 mm) |
| AttachmentTests.testRopeDoesNotMoveTheBalloons | vertices differ | Decision 150's one-way bead chain is superseded by the live material rope (`ensureMaterialRope`: "Ordinary connections use the same live chain before any pointer gesture"). Retired; R16 「中段拖弯带动两端、松手回弹」 is the new testRopeMidpointDragPullsBothEndsAndSpringsBack (App World: dragging the rope's middle 0.25 m moves both ends 394 mm; the 144 mm bend relaxes to 0.27 mm within 1 s of release) |

### (c) fixed

| Test | Tip failure | Fix |
|---|---|---|
| MeshKitTests.testRoundKeyframesAndAreaTables, testAssetRoundTripAndHoverStability; WorldMeshTests.testRegisteredMeshDrivesSpawnAndHovers, testMeshBuffersInteriorAndProjection | unsupported_keyframe_committed_pin_restore | The offline `KeyframeGenerator` wrote its pin-restore and bending-smoothing poses straight into a SoftBalloon whose committed provenance refuses unannounced writes. The writes now go through `commitGeneratorPose`: `beginExplicitRebuild`, `setPositions`, `sealColdProvenance`, skipped when bit-identical. The offline asset compiler `balloonc` (`KeyframeGenerator.generate`, Sources/balloonc/main.swift) hit the same refusal. The App only calls `makeBalloon`, which does not reach the changed code. All four pass |

### (c) open

| Test | Measurements | Diagnosis |
|---|---|---|
| WorldTests.testWindowCrossingBetweenSamplesProducesCollisionImpulse (decision 172) | ref and App: leftmost vertex not past x 1.5 | See "Window crossing" below. Rewritten on the App's World with a window spanning the balloon's height. Fixed and unwrapped 2026-12-06 (thread S, see the update there) |
| SurfaceForceTests.testPressIndentsAboutTwoCentimetres, testPullBulgesOutward, testCursorPullFollowsTheCursorInBothDirections; new ProductionReproTests.prodPressIndentsAboutTwoCentimetres | 1x side press, 240 frames: ref 1.81 mm, App 0.37 mm (calibration: 19.9 mm at 5 N, PhysicsSettings `surfaceForceNewtons`). 20 N: ref 5.38 mm, App 1.43 mm. Pull: App −0.68 mm (needs > 4 mm). Cursor push at 0.3 m/s: ref −1.73 mm, App −0.10 mm (needs −2 mm) | See below |

Surface force: the fades do not explain it: fill fade 1 (fill 1 / 0.35, capped), deformation brake 1, self-penetration fade 1, width
ratio about 1. The full force reaches the patch, and the local skin response is stiff. On the App's World it is about
13.5 kN/m, roughly linear (0.37 → 1.43 mm for 5 → 20 N). That is about 14 times the Q44 physical estimate (about
1 kN/m, "20 N 内陷 21.0 mm") and about 54 times the last calibration. Recalibrating the force alone would need about
270 N, outside the 0–20 N settings range. So the fix belongs in the membrane's local stiffness: the membrane/bending
solve `projectMembraneBending` (thread M) and the gas-area projection `projectGasAreaUniform` (thread K) restore the
patch. Re-gating the numbers needs the user's feel check.

Window crossing (decision 172: a window that sweeps through a balloon between samples must push it ahead, not pass
through). The input is a 0.9 m jump in one 1/60 s sample, a fast flick. At 60 Hz capture `WindowFrameInterpolator`
passes it through unchanged, so the App can reach it. The old 0.4 m window was shorter than today's 0.38 m-tall
round at that position: y 0.688..1.070, so the top 70 mm was outside the window's path. That part is test
construction. With a window spanning the whole balloon, `stepOwned` throws `selected_dry_reference` (selected dry
target pose refused, "nonpositive numerical area"): the sweep presses the whole outline onto the leading face. With
the old window it does not throw and pushes the body at vx 5.9 m/s, but 37 of 166 vertices end behind the window and
9 inside it, with 4 outline crossings of the window faces. The overlap clears within about 30 frames (leftmost x
1.758). The reference World behaves the same way (9 behind, 15 inside). The sweep transport, area refusal and
contact paths are in threads O/L/K's regions; not changed here.

**Update 2026-12-06 (window crossing, thread S).** Measured on the App's World with the probe mode `wsweep`
(`scripts/dev/sidepress-probe/WindowSweep.swift`: one balloon, seed 1, board 2.4 x 1.6 m, samples through
`WindowFrameInterpolator`, refusals handled as `R141OwnedAppRuntime.advance` does; 840 cases: seven families, flick /
snap / cover, one-frame travel 0.05-0.9 m, full or partial height, both directions, gravity 0/1).
- Where it threw: only a thin window spanning the balloon's whole height and crossing all of it in one sample, at
  0.4 and 0.9 m per frame: 54 of 840 cases (Round, Heart, Bunny, Notes, Rabbit-Cookie). Partial height and covers
  never threw. Mechanism as above: the first-substep sweep puts every crossed vertex on the current leading face,
  the outline collapses, `numericalPoseComponents` refuses "nonpositive numerical area".
- What the App user saw: `recoverRefusedFrame` forced a retreat (seed 1 drew the front layer), the window passed
  over the balloon, which came back to the normal layer 19-20 frames later; 0 dropped frames, 0 World failures.
  With both retreat switches off, each throw dropped one frame (the interpolator had already moved on), the
  balloon stayed where it was and the window landed beyond it; 0 failures.
- Donut and Treble never threw: their endpoint commit (`finishReferenceCurrentEndpoint`) backs off to half of
  the step toward the substep start, so they move about 0.35 m, the window lands beyond them and they are left
  behind it, at rest, on the normal layer.
- Fix (default, every accepted frame unchanged): `PhysicsWorld.windowSweepCarry` 1 re-steps a refused frame in
  which a sweep crossed a balloon once, from the same pre-frame state, with the sweep carry: the body moves with
  the leading face as one piece by the largest required advance (`windowSweepCarryCompression` 0) and gets the
  window's speed along the sweep (capped by the vertex speed limit). All 54 cases: no refusal, normal layer,
  knocked 0.41-1.03 m ahead, area at least 0.960 of the settled area, outline self-crossings at most 5 in a frame
  and 0 at the end, clear of the window from the first or second still frame.
- Options (`windowSweepCarryOnBackoff` on by default since the user's 2026-12-06 decision; the rest off):
  `windowSweepCarryOnBackoff` also re-steps an accepted frame in which
  a sweep advanced a body by at least half its depth and its endpoint then backed off (fixes the Donut/Treble
  pass-through); `windowSweepCarry` 2 carries on every sweep (with compression 0.5 it also removes the
  partial-height straddle below, but changes ordinary window pushes).
- Still open (accepted frames, unchanged by the default): a partial-height window at 0.9 m per frame leaves up
  to 102 vertices inside it and 19 outline self-crossings (the outline folds around the window); a covering
  window landing on a resting Bunny (cover, full, gravity on, 0.4/0.9 m) is released from the covered retreat by
  box coverage below 0.75 while 205 vertices are still inside the window, then is crushed to 0.54 of its area and
  pops 132 mm in one frame (R15 「退避恢复不把球突然弹开」).
- Tests: `testWindowCrossingBetweenSamplesProducesCollisionImpulse` unwrapped; new
  `testWindowFlickAcrossEveryFamilyKnocksItAhead` (Donut and Treble "left behind" wrapped as the open default) and
  `testWindowFlickAcrossEveryFamilyWithBackoffCarry` (the option, every family).

## Notes for other owners (not changed here)

- Sleep (thread O): `commitIdleSleep` freezes a sleeping body's positions but leaves its `velocities` array in place
  (treble velMax 11 mm/s; deformation RMS 5.3 mm/s constant over 1100 frames). Even awake, the App's velocities read
  about 30 times the displacement rate of an idle body (11 mm/s versus 0.33 mm/s). Anything reading
  `body.velocities` as motion (diagnostics, snapshot consumers, wake-up) sees motion that is not drawn.
- Window sweep (threads O/L/K): see "Window crossing" above. Fixed 2026-12-06 (thread S): a whole-balloon one-frame
  sweep no longer makes `stepOwned` refuse the frame; the open remainder is listed in the update there.

## Confirmed by running vs by reading

- Running (release, filtered `run_release_tests.sh` and temporary probe tests, now removed): every number above, all
  rewritten and new tests, the generator fix, the sleep and velocity observation, and the App-World twins.
- Reading only: the App wiring facts (R141 runtime always started, interpolator placement, save format, ⌘
  handling in `.grabMove` / `.surfaceForceMove`, `clampContactTransport` skip), the requirement citations, and that
  the App calls only `KeyframeGenerator.makeBalloon` (custom-shape seed export), not the changed paths. No Core physics source changed, so the physics gates (ident-g,
  feelknobs, runset spikes) were not needed.

Update 2026-12-06 late (added 2026-12-07): a third `withKnownIssue` site exists:
`RetreatLayerEntryBoundTests.squeezedRoundMovedBehindReinflatesWithinTheFrameBound`, mode 2 of the default-off
option `retreatLayerEntryBound` measured 47.4 mm against the 41 mm bound (38160d8a). Mode 1 and the off contrast
pass. Follow-up: docs/handoff/threads/layerentry.md step 2.
