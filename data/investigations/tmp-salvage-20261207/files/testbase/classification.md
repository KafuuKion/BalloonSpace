# Known-issue tests at handoff base 9a8c688c

Converted tests from 2c8dcd8d (claude/2d-continuation) run in release at 9a8c688c, `--no-parallel`, -j 3.
Full run: 234 tests in 42 suites (BalloonCoreTests + BalloonMeshKitTests), 59 issues (48 known), no process trap.

Classes: base result is about whether the `withKnownIssue` still records an issue at the base.
"Mode vs reason" compares the failure at base with the reason text written for the continuation
(same = same error token; DIFFERENT = fails at base but for another reason; expectation = assertion failure, compare message).

Counts (49 withKnownIssue tests): already failing at base: 48, cannot run at base: 1; passes at base: 0.
Disabled custom-gas tests (10): all trap at base.

## withKnownIssue tests (49)

| Test | Known-issue reason (continuation) | Base result | Mode vs reason | Base failure message |
|---|---|---|---|---|
| AttachmentTests.testRopeDoesNotMoveTheBalloons | Connecting a rope now changes the balloon trajectories; decision 150 expects bit-identical vertices | **already failing at base** | expectation (see message) | Expectation failed: (try vertices(connected: false)) == (try vertices(connected: true)) |
| CollapseResistanceTests.testWindowSweepDoesNotCollapse | Core rejects moving-window contact (unsupported_moving_window hard gate) | **already failing at base** | same | Caught error: World frame 18 failed at end_substep, body Optional(1): unsupported_moving_window |
| CollapseResistanceTests.testDensePackOfComplexShapesDoesNotCollapse | World step throws terminal_motion_certificate_budget_exhausted in a dense pack | **already failing at base** | same | Caught error: World frame 148 failed at end_substep, body Optional(5): terminal_motion_certificate_budget_exhausted |
| MembraneDegradationTests.testLowestQualityTierStaysBounded | Core rejects the rigid contact path (unsupported_rigid_contact_path) | **already failing at base** | DIFFERENT | Caught error: World frame 1 failed at spawn_build, body Optional(2): binding |
| DeflatedGrabTests.testDeflatedBalloonOnFloorFollowsTheCursor | Grab transport throws world_hard_wall_penetration on a balloon resting on the floor | **already failing at base** | same | Caught error: World frame 9 failed at external_transport, body Optional(1): world_hard_wall_penetration |
| DeflatedGrabTests.testTwoDeflatedBalloonsAreNotClassifiedAsWrapped | World step throws terminal_motion_certificate_budget_exhausted | **already failing at base** | same | Caught error: World frame 1955 failed at end_substep, body Optional(1): terminal_motion_certificate_budget_exhausted |
| DeflatedIdleStabilityTests.testDeflatedIdleStability | World step throws terminal_motion_certificate_budget_exhausted while deflated balloons idle | **already failing at base** | same | Caught error: World frame 281 failed at end_substep, body Optional(1): terminal_motion_certificate_budget_exhausted |
| DeflatedIdleStabilityTests.testDeflatedReinflateRecovery | World step throws terminal_motion_certificate_budget_exhausted while deflated balloons idle | **already failing at base** | same | Caught error: World frame 281 failed at end_substep, body Optional(1): terminal_motion_certificate_budget_exhausted |
| FrameDisplacementCapTests.testWindowBurstTransportTeleportsWhenCapIsOff | Core rejects moving-window contact (unsupported_moving_window hard gate) | **already failing at base** | same | Caught error: World frame 199 failed at end_substep, body Optional(1): unsupported_moving_window |
| FrameDisplacementCapTests.testWindowBurstTransportIsCapped | Core rejects moving-window contact (unsupported_moving_window hard gate) | **already failing at base** | same | Caught error: World frame 199 failed at end_substep, body Optional(1): unsupported_moving_window |
| FrameDisplacementCapTests.testContactTransportCapIsAdjustable | Core rejects moving-window contact (unsupported_moving_window hard gate) | **already failing at base** | same | Caught error: World frame 199 failed at end_substep, body Optional(1): unsupported_moving_window |
| FrameDisplacementCapTests.testCapNeverFallsBelowTheWindowsOwnTravel | Core rejects moving-window contact (unsupported_moving_window hard gate) | **already failing at base** | same | Caught error: World frame 123 failed at end_substep, body Optional(1): unsupported_moving_window |
| FrameDisplacementCapTests.testContactTransportDoesNotReachIntoDecision181Scope | Peak displacement after onset no longer exceeds the 40 mm the test expects, with or without the cap | **already failing at base** | expectation (see message) | Expectation failed: off.peakAfterOnset > 0.040 |
| GasNetworkTests.testEmptyEndProfileDeliversExactDeltaSmoothly | Empty-end ramp never reports isFinished within the expected steps | **cannot run at base** | - | EmptyEndProfile / GasRamp.emptyEnd / GasNetwork.emptyEndProfileMode do not exist at 9a8c688c (added by a792e383); test compiled out with #if false |
| LiquidCommandTests.testFullDeflateEmptiesMultiChamberWater | World step throws terminal_nonlinear_budget_exhausted during a full water deflate | **already failing at base** | DIFFERENT | Caught error: World frame 8 failed at spawn_build, body Optional(1): binding |
| LiquidCommandTests.testFullDeflateCancelsPendingWaterPuff | World step throws terminal_motion_certificate_budget_exhausted during a full water deflate | **already failing at base** | same | Caught error: World frame 107 failed at end_substep, body Optional(1): terminal_motion_certificate_budget_exhausted |
| LiquidCommandTests.testWaterPuffAfterFullDeflateStillWorks | World step throws terminal_motion_certificate_budget_exhausted during a full water deflate | **already failing at base** | same | Caught error: World frame 109 failed at end_substep, body Optional(1): terminal_motion_certificate_budget_exhausted |
| LiquidCommandTests.testFullDeflateEmptiesChamberThatReceivesTransferredWater | World step throws terminal_motion_certificate_budget_exhausted during a full water deflate | **already failing at base** | DIFFERENT | Caught error: World frame 8 failed at spawn_build, body Optional(1): binding |
| LiquidOutflowTests.testLiquidFallsFromUpperChamberToLower | Core now refuses this nozzle-less fixture (invalid_seed_no_nozzle) | **already failing at base** | DIFFERENT | Caught error: accepted_motion_no_nozzle |
| NeckRootStretchTests.testWindowPressDoesNotStretchNeckRootPastLambdaMax | World step throws terminal_motion_certificate_budget_exhausted under a window press | **already failing at base** | same | Caught error: World frame 115 failed at end_substep, body Optional(1): terminal_motion_certificate_budget_exhausted |
| NozzleSqueezeTests.testKnotWidthDoesNotFollowFlaredNeckRoot | World step throws terminal_motion_certificate_budget_exhausted | **already failing at base** | DIFFERENT | Caught error: World frame 484 failed at end_substep, body Optional(1): unsupported_moving_window |
| NozzleSqueezeTests.testBeyondKnotEdgesDoNotStretchUnderSqueeze | Core rejects moving-window contact (unsupported_moving_window hard gate) | **already failing at base** | DIFFERENT | Caught error: World frame 115 failed at end_substep, body Optional(1): terminal_motion_certificate_budget_exhausted |
| NozzleSqueezeTests.testNozzleAgainstWallDoesNotOscillate | World step throws terminal_motion_certificate_budget_exhausted | **already failing at base** | DIFFERENT | Expectation failed: (peakToPeak * 1000) <= 5.0 |
| RetreatRestoreTests.testRestoredRetreatLayerComesBackWhenWindowsClear | Archive restore without an ordinary gas/fluid archive is now rejected, so no body is born | **already failing at base** | expectation (see message) | Expectation failed: try restore(world, layer: .behind, explicit: false, |
| RetreatRestoreTests.testRestoredExplicitLayerNeverComesBack | Archive restore without an ordinary gas/fluid archive is now rejected, so no body is born | **already failing at base** | expectation (see message) | Expectation failed: try restore(world, layer: .behind, explicit: true, |
| RetreatRestoreTests.testRestoredNormalLayerIsUntouched | Archive restore without an ordinary gas/fluid archive is now rejected, so no body is born | **already failing at base** | expectation (see message) | Expectation failed: try restore(world, layer: .normal, explicit: false, |
| RetreatRestoreTests.testDiagnosticsReportRestoredRetreatState | Archive restore without an ordinary gas/fluid archive is now rejected, so no body is born | **already failing at base** | expectation (see message) | Expectation failed: try restore(world, layer: .behind, explicit: false, |
| SpawnFitTests.testSquashedRoundStaysInTheNormalLayer | A squashed but non-self-intersecting round now retreats behind; decision 169 says it stays normal | **already failing at base** | expectation (see message) | Expectation failed: s.balloons.first?.layer == .normal |
| SpawnFitTests.testSwitchingOffKeepsTheOldNormalLayerSpawn | Balloon no longer stays in the normal layer with the switch off | **already failing at base** | expectation (see message) | Expectation failed: s.balloons.first?.layer == .normal |
| SqueezeReleaseThresholdTests.testRetreatedBalloonReturnsOnlyAfterTheWindowStopsPressingIt | Core rejects moving-window contact (unsupported_moving_window hard gate) | **already failing at base** | same | Caught error: World frame 184 failed at end_substep, body Optional(1): unsupported_moving_window |
| SubstepCapTests.testLoweringTheCapChangesTheTrajectory | World step throws terminal_motion_certificate_budget_exhausted with a lowered substep cap | **already failing at base** | DIFFERENT | Caught error: World frame 3 failed at end_substep, body Optional(1): backward_residual_unresolved |
| SurfaceForceTests.testPressIndentsAboutTwoCentimetres | Surface press/pull response no longer matches the calibrated indent, bulge and follow amounts | **already failing at base** | expectation (see message) | Expectation failed: abs(r.depth - 0.02) <= 0.008 |
| SurfaceForceTests.testPullBulgesOutward | Surface press/pull response no longer matches the calibrated indent, bulge and follow amounts | **already failing at base** | expectation (see message) | Expectation failed: (try indent(force: .pull).depth) < (-0.004) |
| SurfaceForceTests.testCursorPullFollowsTheCursorInBothDirections | Surface press/pull response no longer matches the calibrated indent, bulge and follow amounts | **already failing at base** | expectation (see message) | Expectation failed: into.radial < (-0.002) |
| SurfaceForceTests.testCursorPullRelaxesWhenTheCursorStops | Surface press/pull response no longer matches the calibrated indent, bulge and follow amounts | **already failing at base** | expectation (see message) | Expectation failed: abs(stopped) < (abs(moving) * 0.5) |
| SurfaceForceTests.testCursorPullKeepsTheGrabbedPatch | Surface press/pull response no longer matches the calibrated indent, bulge and follow amounts | **already failing at base** | expectation (see message) | Expectation failed: cursor.before == cursor.after |
| SurfaceForceTests.testPressWhileDragging | Surface press/pull response no longer matches the calibrated indent, bulge and follow amounts | **already failing at base** | expectation (see message) | Expectation failed: moved > 0.15 |
| WaterGrabTests.testAllWaterBalloonsFollowCursorAtDefaultGrabLimit | Grab transport throws world_hard_wall_penetration on a balloon resting on the floor | **already failing at base** | same | Caught error: World frame 9 failed at external_transport, body Optional(1): world_hard_wall_penetration |
| WaterGrabTests.testDryAirGrabIsUnchangedByWeightScaling | Grab transport throws world_hard_wall_penetration on a balloon resting on the floor | **already failing at base** | same | Caught error: World frame 9 failed at external_transport, body Optional(1): world_hard_wall_penetration |
| WindowCrowdingUnionTests.testTrulyFullScreenStillCrowds | windowLayerCrowding() reports 0 for a truly full-screen window | **already failing at base** | expectation (see message) | Expectation failed: world.windowLayerCrowding() > 1.0 |
| WorldTests.testSingleDeepSampleDoesNotImmediatelyRetreat | A single deep sample now retreats the balloon at once (layer .front, isRetreated) | **already failing at base** | expectation (see message) | Expectation failed: snap.balloons[0].layer == .normal |
| WorldTests.testWindowCrossingBetweenSamplesProducesCollisionImpulse | Window crossing between samples no longer pushes the body past x = 1.5 | **already failing at base** | expectation (see message) | Expectation failed: (body.positions.map { $0.x }.min()!) > 1.5 |
| WorldTests.testSustainedCompressionRetreatsThenReturns | Sustained compression no longer leaves the balloon in the behind layer when checked | **already failing at base** | expectation (see message) | Expectation failed: snap.balloons[0].layer == .behind |
| WorldTests.testDeterministicTrajectories | Core rejects moving-window contact (unsupported_moving_window hard gate) | **already failing at base** | same | Caught error: World frame 17 failed at end_substep, body Optional(1): unsupported_moving_window |
| AssetRuntimeTests.testInflateDeflateSnapshotsAreContinuous | World step throws terminal_motion_certificate_budget_exhausted during inflate/deflate | **already failing at base** | same | Caught error: World frame 18 failed at end_substep, body Optional(1): terminal_motion_certificate_budget_exhausted |
| MeshKitTests.testRoundKeyframesAndAreaTables | KeyframeGenerator throws unsupported_keyframe_committed_pin_restore for the round input | **already failing at base** | same | Caught error: unsupported_keyframe_committed_pin_restore |
| MeshKitTests.testAssetRoundTripAndHoverStability | KeyframeGenerator throws unsupported_keyframe_committed_pin_restore for the round input | **already failing at base** | same | Caught error: unsupported_keyframe_committed_pin_restore |
| WorldMeshTests.testRegisteredMeshDrivesSpawnAndHovers | KeyframeGenerator throws unsupported_keyframe_committed_pin_restore building the round asset | **already failing at base** | same | Caught error: unsupported_keyframe_committed_pin_restore |
| WorldMeshTests.testMeshBuffersInteriorAndProjection | KeyframeGenerator throws unsupported_keyframe_committed_pin_restore building the round asset | **already failing at base** | same | Caught error: unsupported_keyframe_committed_pin_restore |

## Disabled custom-gas tests (10, enabled one at a time with --filter)

| Test | Disabled reason | Base result | Mode vs reason | Base observation |
|---|---|---|---|---|
| GasRegistryTests.testRegisterCustomGas | .disabled: stable daily registry precondition would trap | **already failing at base (trap)** | same | process exited with signal 5 (SIGTRAP); base already has precondition custom.isEmpty (Stable daily registry rejects custom gases, GasRegistry.swift:150) |
| GasRegistryTests.testInvalidCustomGasesAreIgnored | .disabled: stable daily registry precondition would trap | **already failing at base (trap)** | same | process exited with signal 5 (SIGTRAP); base already has precondition custom.isEmpty (Stable daily registry rejects custom gases, GasRegistry.swift:150) |
| GasRegistryTests.testMeanMolarMassWithCustomGas | .disabled: stable daily registry precondition would trap | **already failing at base (trap)** | same | process exited with signal 5 (SIGTRAP); base already has precondition custom.isEmpty (Stable daily registry rejects custom gases, GasRegistry.swift:150) |
| GasRegistryTests.testOverrideAppliesToCustomGas | .disabled: stable daily registry precondition would trap | **already failing at base (trap)** | same | process exited with signal 5 (SIGTRAP); base already has precondition custom.isEmpty (Stable daily registry rejects custom gases, GasRegistry.swift:150) |
| GasRegistryTests.testSlotsNeverShiftWhenAGasIsRemoved | .disabled: stable daily registry precondition would trap | **already failing at base (trap)** | same | process exited with signal 5 (SIGTRAP); base already has precondition custom.isEmpty (Stable daily registry rejects custom gases, GasRegistry.swift:150) |
| GasRegistryTests.testOldMixtureGrowsIntoNewSlots | .disabled: stable daily registry precondition would trap | **already failing at base (trap)** | same | process exited with signal 5 (SIGTRAP); base already has precondition custom.isEmpty (Stable daily registry rejects custom gases, GasRegistry.swift:150) |
| GasRegistryTests.testCodingIsByteCompatibleWithTheOldEnum | .disabled: stable daily registry precondition would trap | **already failing at base (trap)** | same | process exited with signal 5 (SIGTRAP); base already has precondition custom.isEmpty (Stable daily registry rejects custom gases, GasRegistry.swift:150) |
| GasRegistryTests.testWorldAcceptsCustomGasFromSettings | .disabled: stable daily registry precondition would trap | **already failing at base (trap)** | same | process exited with signal 5 (SIGTRAP); base already has precondition custom.isEmpty (Stable daily registry rejects custom gases, GasRegistry.swift:150) |
| LatexPropertiesTests.testGasMolarMassOverride | .disabled: stable daily registry precondition would trap | **already failing at base (trap)** | same | process exited with signal 5 (SIGTRAP); base already has precondition molarMassOverride isEmpty (GasRegistry.swift:138) |
| LatexPropertiesTests.testOverrideReachesTheMixture | .disabled: stable daily registry precondition would trap | **already failing at base (trap)** | same | process exited with signal 5 (SIGTRAP); base already has precondition molarMassOverride isEmpty (GasRegistry.swift:138) |

## Ordinary tests that FAIL at base (not known-issue; pass on the continuation run)

| Test | Base failure |
|---|---|
| PatternUVStabilityTests.testUVIsWeldedToTheSkinThroughEveryKindOfDeformation | Caught error: World frame 391 failed at end_substep, body Optional(1): terminal_motion_certificate_budget_exhausted |
| DeflatedGrabTests.testGrabForceDoesNotChatterUnderSustainedSelfContact | Caught error: World frame 1124 failed at end_substep, body Optional(1): terminal_motion_certificate_budget_exhausted |
| DeflatedGrabTests.testStandardStatePolygonHasNoVertexLevelZigzag | Caught error: World frame 8 failed at spawn_build, body Optional(1): binding |
| EarCaptureTests.testDeflatedBalloonHittingBunnyEarSeparates | Caught error: World frame 913 failed at end_substep, body Optional(2): terminal_motion_certificate_budget_exhausted |
| FoldThroughTests.testWallFoldDoesNotSelfIntersect | Caught error: World frame 2 failed at external_transport, body Optional(1): world_hard_wall_penetration |
| GasNetworkTests.testOverInflationRecoveryReturnsToStandard | Caught error: terminal_motion_certificate_budget_exhausted |
| GrabAnchorTests.testDragFollowsTheCursorForEveryShape | Caught error: World frame 1 failed at spawn_build, body Optional(1): binding |
| GrabAnchorTests.testHittableAreaIsNotVanishinglySmall | Caught error: World frame 1 failed at spawn_build, body Optional(1): binding |
| HitTestTests.testHolesAreNotHit | Caught error: World frame 1 failed at spawn_build, body Optional(1): binding |
| LiquidCommandTests.testUniformWaterPuffCoversAllChambers | Caught error: World frame 8 failed at spawn_build, body Optional(1): binding |
| LiquidCommandTests.testSevenShapesContentsAfterWaterCommands | Caught error: World frame 8 failed at spawn_build, body Optional(1): binding |
| LiquidCommandTests.testNozzleRemoveDeflateTakesWaterFromOtherChambersWhenNozzleChamberIsDry | Caught error: World frame 8 failed at spawn_build, body Optional(1): binding |

## Adaptations at base (test side only; Sources untouched)

- Package.swift: base manifest kept; only the two .testTarget entries from 2c8dcd8d added (base manifest differs elsewhere: candidateControlSocket, sidepress-probe).
- Tests/BalloonCoreTests and Tests/BalloonMeshKitTests checked out from 2c8dcd8d; the 26 files 2c8dcd8d deleted from those directories were removed from the worktree.
- GasNetworkTests.swift: testEmptyEndProfileDeliversExactDeltaSmoothly wrapped in `#if false` (EmptyEndProfile API absent at base);
  testRampToStandardCompletesOverTransition: `if GasNetwork.emptyEndProfileMode == 0` replaced by `if true` (base ramp is linear only).
- Build: `swift test` also builds the BalloonSpace app, which does not compile at base with this toolchain
  (AppDelegate.swift:5669 main-actor isolation, R141OwnedAppRuntime.swift:3317 'unpressedVolume' internal, SettingsTabs.swift:1521/1524 type inference).
  So the run built only `--product BalloonSpaceLiquidPackageTests` with `-Xswiftc -enable-testing`, then `swift test -c release --skip-build --no-parallel`
  (same SDK/plugin flags as scripts/dev/run_release_tests.sh).
