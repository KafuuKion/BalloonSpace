# Power / display / dock audit (read-only, HEAD of claude/2d-continuation)
Files under Sources/BalloonSpace. R141 path: AppDelegate.swift startR141OwnedRuntime 572-865; reevaluatePower 3052 -> r141ReevaluatePower 2859.

## A (works on product path)
- Power reasons all wired in r141ReevaluatePower (AppDelegate 2859-2990): noBalloons, screenLocked/displayAsleep/systemAsleep (r141SystemLifecycleChanged 1145), spaceHidden (1160), allQuiet (runtime.quietForPower 2884), thermal (r141UpdateThermalPolicy 3229 + observer 856), fullscreenWindow (r141FullscreenCovered 2983, tracker.onScreenCoveringWindowsUpdate 609), energySaving manual/battery/lowPower (2875-2877; battery timer 845, low-power notif 851), application source (ApplicationEnergySourceMonitor via startApplicationEnergySourceMonitoring 2836, called 858), manualRelease (releaseAllResources 5460/startRenderingFromRelease 5470), release/resume (r141ReleaseOwnedResources 3002, resume at 2905 startR141OwnedRuntime(resumingEnergyRelease:true)).
- HANDOFF "no detector for quiet/fullscreen" is STALE: both have live detectors (PowerGovernor.swift:9-10 note, AppDelegate 2884-2885, 3052). PowerGovernor.swift header comment 9/10 ("骨架，未接线", "恒为false") is also stale.
- Dock icon show/hide: applyAppearanceSettings 4518 -> applyDockActivationPolicy 4525; called at startup 573 and on settings change 4724.
- Dock click protection: LayerManager 605/631/946 + DockGeometry.triggerRects; tracker.onPointerWindowsUpdate 590. Independent of Dock obstacle filter.
- Dock obstacle: filter.dock -> tracker.filter (586, updated 4797/4800); WindowTracker DockAX sampler 17.
- mainDisplayOnly / multiDisplayMode / selectedDisplayIDs: applyDisplaySelection 4549, r141SettingsChanged 4757-4772 rebuilds mapping.
- Screen reconfig: r141ScreensChanged 1193 (no-op short-circuit if probes unchanged).
- captureHz / trackingMode / windowBoundsInset / obstacle filter live-apply: 4774-4786.
- Launch at login: applied at startup (861, non-headless only) and on change (4745).
- Performance alert chain: performance.start 632-641 (non-headless), performAction -> applyPerformanceAction 3912 (R141 branch 3913-3924): pause = enqueue([.pause]), slowDown = factor*2 (max 64) + reevaluatePower -> runtime.applyPower(slowDown:), quit, none handled in monitor.
- Release-all/start-rendering menu items: wired (5453-5475).

## B (partial/broken)
B1. Performance alert fires at process CPU > 100% (one core): PerformanceMonitor.swift:35 threshold=100, :77-78 cpuPercent over; cpu = task CPU of all threads (processCPUSeconds 150). Product runs per-balloon parallel physics (~270-290% CPU for 20 balloons per HANDOFF 2026-12-06 11:50), so default action slowDown halves simulation every ~5 s (buffer) down to 1/64. Fix: M (change criterion: per-core-normalized, or "step over budget"; user decision pending) ; S to simply raise threshold/ default action to "无".
B2. Slow-down never clears automatically: slowDownFactor only reset in restartRendering (AppDelegate 3982) and only on R141 path; nothing resets when load drops (PerformanceMonitor.swift:80-84 only resets its own timer). Also performance.reset() at 3983. Persists across energy release/resume (AppDelegate 211 is not reset in startR141OwnedRuntime). Fix: S-M (clear on sustained non-overload, or on settings change); or fence by default action "无".
B3. performance.overloadChanged NOT set on product path: only assigned in dead legacy block (AppDelegate 505). Loss: only the `.setOverloaded` command (World2 optional solver tolerance, World2BackendCandidate.swift:175) -> on R141 there is no consumer at all; PerformanceMonitor.isOverloaded still computed but unused. Effect: none visible. Fix: none needed (S to delete dead hook) / fence.
B4. Frame-loop watchdog absent on product path: frameLoopWatchdog Timer created only in dead block (AppDelegate 553-555); checkFrameLoopWatchdog 4264 reads lastFrameTickAt/rebuildDisplayLink (CADisplayLink legacy). R141 has its own presentation timers (R141OwnedAppRuntime reschedulePowerTimers 2065) with no stall recovery. ? Not verified whether R141 render timer can stall after display unplug; r141ScreensChanged does refreshPresentation(rebuildDesktop:true) 1211. Fix: M to add equivalent for R141 (or fence as legacy-only); verify on screen.
B5. spaceHidden evaluated from hidden windows (stale latch): AppDelegate 1160 `powerState.spaceHidden = !layers.isOnActiveSpace`; LayerManager.swift:830 isOnActiveSpace = surfaces.contains{window.isOnActiveSpace}, and setOverlayHidden (LayerManager 839-844) does orderOut for frozenHidden (fullscreen window pause, energy freezeHidden) => isOnActiveSpace=false. Only re-evaluated on activeSpaceDidChange, never on window re-show/startup. Scenario: while overlay hidden (fullscreen covering or freezeHidden), switch Space -> spaceHidden=true; hidden reason ends, overlay shown, spaceHidden stays true -> world stuck in `idle` (reduced cadence) until next Space change. Also ordering ? at notification time isOnActiveSpace may lag. Fix: S-M (recompute spaceHidden when overlay shown/hidden state changes or base it on NSWorkspace visible state, or use a short delayed recheck).
B6. Menu-bar edge as wall: no dedicated implementation found; DisplayManager.regions (DisplayManager.swift:104-112) use full screen frame, so menu bar region is not a wall; only possible via windowObstacleFilter.systemUI (default false, AppSettings.swift:97; WindowTracker.swift:593). FullscreenPauseEvaluator only uses menu-bar strip for the balloon-centroid exemption (AppDelegate 2983 doc). ? whether requirement expects a wall -> check docs/requirements. Fix: ? (M if needed).
B7. Cosmetic/stale: PowerGovernor.swift header 9-10 says fullscreen "未接线"; AppDelegate 1188-1191 r141RefreshSystemSuspension has unused `enabled` local; r141 lifecycle observers lack NSWorkspace.willSleepNotification handling except futurePressureWillSleep (AppDelegate 394-395, which only invalidates pointer); system sleep is covered by sessionDidResignActive (documented PowerGovernor 100). Fix S (comments).

## C (visible but no-op)
- SettingsView 566 "窗口追踪模式" is a fixed label ("轮询") not a control (only info). Not a no-op setting.
- No visible setting found that is a pure no-op on R141 beyond B items. Not fully enumerated: powerSavingThermalStartLevel / thermalReleaseHysteresis / temperature threshold -> go through settingsStore.powerPolicy (SettingsStore 261) -> r141UpdateThermalPolicy; wired. Energy-saving reduced toggles (DisableLighting, LowerSubdivision, FixedSweep): applyReducedBalloonLighting called 2915; LowerSubdivision/FixedSweep consumers NOT verified (?).

## D (not visible)
- none found.

## TODO/FIXME grep (PowerGovernor, PerformanceMonitor, DisplayManager, LayerManager, WindowTracker, R141OwnedAppRuntime): only R141OwnedAppRuntime.swift:1748-1819 water "not implemented"/unsupported (not in my area) ; PowerGovernor.swift:9-10 stale "未接线" note.

## Notes
- Headless gating: performance monitor, thermal observers, Dock policy, launch-at-login skipped in headless (632, 855, 861); fine.
- Tracker stops (stop/start) on every capture-Hz change/power transition; "idle" intentionally keeps rate (2940).
