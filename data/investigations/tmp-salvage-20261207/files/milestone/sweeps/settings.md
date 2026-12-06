# Settings sweep (BalloonSpace 2D, R141 product path)

Method: read-only grep/read. 123 AppSettings fields; every one is in the lenient per-field decoder `get()` (AppSettings.swift:751-905, none missing), encoded by synthesized Codable, then `clamped()`.
Change route: SettingsStore.updateAdmitted (SettingsStore.swift ~118) -> NC7StableValidation.settings -> ownedSettingsCommit -> runtime.commitProductSettings (R141OwnedAppRuntime.swift:~1862) -> didChange -> settingsChanged (AppDelegate.swift:4792) -> r141SettingsChanged (:4720).
Physics fields go through NC7AppliedSettings.physics (NC7AppliedSettings.swift:30-125) -> runtime.submitSettings (R141OwnedAppRuntime.swift:1979) -> .applySettings (live, queued; preflight guard BalloonCore/RuntimeBackend.swift:58-76).
Power/cadence: reevaluatePower -> r141ReevaluatePower (AppDelegate.swift:2859) -> runtime.applyPower.
While worldReleased (energy "release"), settingsChanged only does appearance/menus/energy/power (AppDelegate.swift:4796-4803); physics edits are committed to the store but only reach the world on restore.

## B / C / hidden items (evidence)

| Class | Tab | Control / field | Evidence | Note |
|---|---|---|---|---|
| C | 通用 > 节能模式 | energySavingReducedLowerSubdivision | UI SettingsView.swift:890; only consumer AppDelegate.swift:3298-3302 in applyReducedDegradeActions, whose only caller is AppDelegate.swift:3135 in the legacy reevaluatePower body, after `r141ReevaluatePower(); return` (:3057-3058) | Persisted, never applied on product path. Product r141ReevaluatePower calls only applyReducedBalloonLighting. |
| C | 通用 > 节能模式 | energySavingReducedFixedSweep | UI SettingsView.swift:891; consumer AppDelegate.swift:3304-3311 (PhysicsWorld.membraneIterations), same dead caller | Never applied. |
| B | 通用 > 性能警报 | performanceAction = 中止 (.suspendRender) | AppDelegate.swift:3914-3915 `case .pause, .suspendRender: enqueue([.pause])` | Enum doc says close render windows; product only pauses. |
| C | 物理配置 > 球皮拉伸性质 | materialCurves | SettingsTabs.swift:691 "仅保存配置，尚不应用于气球"; no consumer found | Persisted and editable, explicitly not applied. |
| C | 气球配置 > 气量 | inflatePlacement, deflatePlacement | SettingsTabs.swift:284,291 disabled unless legacyWorld1LaunchArgument; text :293 | Picker disabled; value still mapped (NC7AppliedSettings.swift:63-64). |
| C | 气球配置 > 漏气 | autoInflatePlacement | SettingsTabs.swift:326, text :328 | Same. |
| C | 气球配置 > 类型 | shapeNeckSoftnessDefault per shape | SettingsTabs.swift ~480 enabled only with legacy arg; text :448 | Disabled in product. |
| B | 气球配置 > 退避 | maxFrameDisplacementMM | SettingsTabs.swift:355-356 enabled only with legacy arg; text :362 says still limits partial-cover auto recovery; consumer PhysicsWorld.swift:7408 | Slider disabled, value still has a narrow effect. |
| B | 气球配置 > 退避 | softness = 0 | SettingsView.swift:21-23 refusal message on unsupportedCommand("owned_settings_transition"); slider range 0...100 (SettingsTabs.swift:375) | 0 offered but refused/reverted when guard trips. Exact trigger unverified (OrdinaryMaterialCommandAdmission.swift:65 truncated; RuntimeBackend.swift:60-66 accepts 0...100) - "?". |
| C | 气球配置 | sizeUnit | single-option picker SettingsTabs.swift:243-245; no reader besides UI | No effect. |

## Hidden / not-in-UI fields
| Field | Why | Evidence | Applied? |
|---|---|---|---|
| balloonSleepEnabled, balloonSleepAfterSeconds | section hidden, balloonSleepControlsAvailable never true (user decision 2026-11-30) | SettingsView.swift:134,621 | Yes, mapped NC7AppliedSettings.swift:84-96, consumed PhysicsWorld.swift:4936,5012; user cannot change |
| reduceSolverIterationsWhenOverloaded | overloadIterationControlAvailable never true | SettingsView.swift:135,608 | mapped (NC7AppliedSettings.swift:97); no core consumer found - probably no effect "?" |
| allowRotationWhileMoving | handRotationControlsAvailable never true | SettingsTabs.swift:400 | mapped, consumed PhysicsWorld.swift:3860; hidden but applied |
| trackingMode | UI shows fixed text "轮询"; clamped() forces .event->.polling | AppDelegate.swift:4514,4772 | applied at tracker (re)start |
| pressureModePreference | written by pressure calibration | AppDelegate.swift:3864-3867 | used |
| schemaVersion | internal | SettingsStore.migrate | n/a |

D (not shown and not used): none found; every field has a reader.

## Field table (A unless noted; live = on change, launch = at start/birth)
### 通用
launchAtLogin: SettingsStore.updateExplicitLoginItem (real SMAppService in updateAdmitted; applyLaunchAtLogin is a no-op stub) live, A (no-op in headless/debug).
showDockIcon :4533, showMenuBarIcon :4522, language :4520/4749: live A.
maxRenderFPS/physicsHz :2919, captureHz :2946/4772: live A.
mainDisplayOnly/multiDisplayMode/selectedDisplayIDs :4540,4761, NC7AppliedSettings:55: live A.
windowObstacleFilter x6: tracker.filter :4783, WindowTracker.swift:586-593,1010: live A.
performanceAlertNotify/BufferSeconds/ActionNotify/Action: PerformanceMonitor.swift:87-106: live A (suspendRender = B).
idlePowerSavingEnabled + 5 per-reason toggles + quietMotionPersistenceSeconds: AppDelegate.swift:2872-2893: live A.
powerSavingThermal*, thermalReleaseHysteresis: r141UpdateThermalPolicy :3229: live A.
energySavingMode{Manual,OnBattery,LowPower}, energySavingBehavior, application* : :2879-2884, :2847: live A.
energySavingReduced{RenderFPS,PhysicsHz,CaptureHz}: :2919,:2946 A; DisableLighting :3285 A; LowerSubdivision/FixedSweep C.
### 颜色配置 / 图案配置
colors, patternImages, shapeOverlays: commitProductSettings (R141OwnedAppRuntime.swift:1862-1895), applyOverlaySettings :4577: live A. patternCurvature/overlayInkCoverage/overlayStretchFade :4595-4597, maxOverlayLayers :4580: live A.
### 气球配置
defaultBalloonCount, resetCountOnLaunch, randomColor/ShapeOnLaunch: NC7BirthCommandNormalizer.swift:13-17, AppDelegate.swift:615-617: launch A (defaultBalloonCount also hotkey :4454). maxBalloonCount live A.
defaultBalloonSizePercent: :4698-4710, :4757 live A.
over-inflation (4), single inflate/deflate volume, autoTie, leaks (4), autoInflateRate, retreat probabilities/enables, coverage, squeeze limits, friction: NC7AppliedSettings -> world live A (? whether retreat limits are consumed by PhysicsWorld.swift:6428 or BalloonWorld2/P3RetreatController.swift:246 in owned runtime - unverified).
windowBoundsInset :4779 live A. liquidSurfaceVisible :4627 live A.
surfaceGestureStyle + 5 surfaceForce* : NC7AppliedSettings:121-125 live A. allowSpinWhileGrabbed live A. interactionBindings :4741 live A.
globalSizeScale, shapeSizeScale: live, future births only A. enabledShapes: AppDelegate.swift:1840, at birth A.
### 物理配置
gravity/ambientPressure/ambientMedium/timeScalePercent (0 -> pause R141OwnedAppRuntime.swift:1986)/frictions/transitions/gasMolarMass: live A.
customGases: A? (admission depends on R141OwnedSession.admitsWorldGasCatalog, value not read).
Lighting: lightingEnabled, lightingGain, specularGain, maxLightsPerBalloon, windowsAsLightSources, windowLightingMultiplier, windowLighting: applyLightingSettings :4625-4645 live A. edrHighlightsEnabled: layers.edrHighlightsEnabled didSet LayerManager.swift:438-449; legacy explicit rebuild :4845 is dead; A? not verified on native desktop surface.
latex.*: live, future births only A. materialCurves: C.
### 快捷键
globalHotkeys + hotkeys: applyHotkeySettings :3678, gated on r141InputVisible :4743; runHotkey handles all actions :4439: live A.

## Counts (approximate)
- 通用 ~46 controls: A ~43, B 1, C 2 (+3 hidden-but-applied fields).
- 颜色配置: A. 图案配置 (~6): A.
- 气球配置 ~51: A ~44, B 2, C 5 (+1 hidden-but-applied).
- 物理配置 ~30: A ~29 (2 with "?"), C 1.
- 快捷键 ~25: A.
