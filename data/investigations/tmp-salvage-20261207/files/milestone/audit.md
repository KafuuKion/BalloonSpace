# BalloonSpace 2D milestone audit (Opus thread W)

## Progress
- 13:54 started; HEAD b839e95b (main thread later at b58be3e8 + uncommitted PerformanceMonitor/AppDelegate/R141 edits for the 5 s / 30 fps overload rule). Read-only.
- 14:26 six Sonnet sweeps done; 14:35 gestures sweep done. Sweep tables (evidence per item): sweeps/menus.md, settings.md, ipc-hotkeys.md, shapes-materials.md, power-display.md, persistence.md, gestures.md (same folder).
- 14:40 top claims verified in code by thread W (marked "verified"); sweep-only claims marked "(sweep)".
- DONE. Unchecked: on-screen behaviour of everything (no App launch); physics quality items (HANDOFF ⓪–⑤) are engine boundaries, not audited as features.

## Structural finding (product path vs legacy)
- `applicationDidFinishLaunching` runs `startR141OwnedRuntime()` and returns (AppDelegate.swift:396-406). Lines 407-558 are dead. Product wiring: `r141ConfigureVisibleUI` (888-1132), `configureNativeProductMenus` (1138 -> configureMainMenu 5321 / rebuildStatusMenu 5428), `r141SettingsChanged` (4720), `r141ReevaluatePower` (2859), R141 lifecycle observers (~815-860), IPC in `R141OwnedAppRuntime.handle` (~3780-4054).
- `reevaluatePower()` calls `r141ReevaluatePower(); return` (AppDelegate.swift:3060-3061): everything after is dead, including `applyReducedDegradeActions` (3138 -> 3297).
- The CADisplayLink / `frameTick` (3527) is only created by `rebuildDisplayLink`, reached from dead or legacy-only code (549, 3432/3475 release reconfigure, 4006 legacy restartRendering, 4136 legacy screen reconfig, 4279 legacy watchdog). So everything fed by `frameTick` (metrics menu line, legacy watchdog) is dead on the product path.
- After "释放所有资源" (or an automatic energy "release"), `r141OwnedRuntime = nil` (3026). Every `if let runtime = r141OwnedRuntime {…} else legacy` branch then RUNS the legacy fallback. This is the one way the legacy code becomes live; see F2.
- Nothing else found that is legacy-only and reachable. Menus, settings, hotkeys, gestures all route to the R141 runtime (sweeps agree, spot-checked).

## Ranked fixes (user impact first)

F1. Pin is one-way (B) — verified. "贴住" always sends `.pin` (ContextMenuController.swift:226-230); nothing in Sources/BalloonSpace sends `.unpin` though the world handles it (PhysicsWorld.swift:1900) and admission allows it (RuntimeBackend.swift:~52). A pinned balloon can only be freed by deleting it. Req: v1 balloon-menu "贴住", R16. Fix S: when the clicked balloon `isPinned` (WorldSnapshot.swift:99) show "取消贴住" -> `.unpin(id:)`; add L() en/ja.

F2. Released state leaves live controls that silently do nothing or run legacy code (B) — verified. After 释放所有资源 the status menu's 气球操作 submenu and main-menu items (新增气球 ⌘N, 全部换成氦气 ⌘H, …) stay enabled (rebuildStatusMenu 5439; balloonActionItems 5513) and go to `enqueue` -> legacy transfer -> `.unavailable` (StartupCommandTransfer.swift:30-32), no feedback. "系统操作 > 重启渲染" calls `restartRendering` (3979), whose R141 branch is skipped (runtime nil), so it runs the legacy body: restarts the frozen tracker, tears down/rebuilds layers and starts the legacy CADisplayLink/frameTick on a released world (3988-4012). Req: R22 / v1 §4.1.4.1. Fix S: `restartRendering`: `if worldReleased { startRenderingFromRelease(); return }`; disable 气球操作 and the world-mutating main-menu items while `worldReleased` (or make them call startRenderingFromRelease first).

F3. Water actions refused silently (B) — verified. R141OwnedAppRuntime.swift:1812-1819: auto-inflate with water ("automatic wet fill is not implemented") and replace contents with water are refused; inflate/hold with water on a body that fails `validateSharedWaterInput` too. Refusals go to stderr only (1604/1610); menu items 启用自动充气 (CM:340), 全部启用自动充气 (AppDelegate.swift:5524), 充气/标准充气 stay enabled. Req: R08/R25. Fix S: pass `.autoInflate(id,on:true)` and `.inflate(id,.once,nil)` as `requires:` in ContextMenuController (permitsProductMenuCommand already runs the water admission, R141OwnedAppRuntime.swift:~1284); disable 全部启用自动充气 when next gas is water. Document the rest.

F4. Fullscreen/Space: idle latch (B, likely; verify on screen) — verified in code. `powerState.spaceHidden = !layers.isOnActiveSpace` only on activeSpaceDidChange (AppDelegate.swift:1163). Surfaces are `.canJoinAllSpaces` (LayerManager.swift:880), so `isOnActiveSpace` is false only while they are ordered out — which is exactly the fullscreen freeze-hide (`setOverlayHidden`, LayerManager.swift:839). Returning from a fullscreen app's Space while still hidden latches `spaceHidden = true`; it is not recomputed when the overlay is shown again, so balloons stay at idle cadence until the next Space switch. Req: R18/R22. Fix S: recompute `spaceHidden` after `setOverlayHidden(false)` (onProductUI 676-679 and the covering-window path 602-607) before `reevaluatePower()`.

F5. Performance alert remainder (B). Criterion change is in the main thread's uncommitted diff (cadenceSample, AppDelegate.swift:642). Still open — verified: (a) slow-down only clears on 系统操作>重启渲染 (AppDelegate.swift:3985); with the new rule, slowed cadence is "intended" so the monitor can never see recovery -> permanent slow motion until the user finds 重启渲染. (b) Action "中止" (`.suspendRender`) only pauses on the product path (3914), unlike its description (close render windows). (c) Notification strings not localized (PerformanceMonitor.swift notify calls). Req: v1 §4.1.4.1, R22. Fix S: clear `slowDownFactor` after N s of non-overload at the slowed rate, or document; relabel/merge 中止 with 暂停 (or hide the option); wrap strings in L().

F6. Main-menu "正在读取性能数据…" never updates (C) — verified. Created at AppDelegate.swift:5324-5328, only written by `updateFrameStatistics` (5702) from dead `frameTick`. Visible to every user in the app menu (Settings focused). Fix S: drop the item on the product path (or fill from `runtime` metrics on a 1 Hz timer). Same for the debug-only status line (5432).

F7. Custom-shape generation unavailable in any build on this machine, but UI promises it (B) — verified. Default profile requires `BALLOON_SVG_AUTHORING_RUNTIME` (scripts/build_app.sh:63-70); no runtime is staged (no Python 3.14 framework; scripts/package_svg_python_runtime.py), so milestone builds use `=none` and `CustomShapeAuthoringProvider.json` is not bundled (scripts/package_resources.sh:92-100). `availableInProfile` is hard-coded `true` (CustomShapeAuthoringProvider.swift:34): Settings says drafts can be generated and added (SettingsTabs.swift:440); the wizard then refuses with "受信任生成器未配置或已改变。请联系构建提供者" (sweep). Req: R24. Fix S (fence): `availableInProfile = Bundle.main.url(forResource: "CustomShapeAuthoringProvider", withExtension: "json") != nil`; existing fallbacks at CustomShapeDraftWizard.swift:500, CustomShapeDraftLibrary.swift:129, AppDelegate.swift:3808/5790 then show the "尚不能添加为气球" text. Staging the runtime = L + needs user.

F8. Energy "降低速率" sub-toggles 降低细分 / 固定扫掠 do nothing (C) — verified. SettingsView.swift:890-891; only consumer `applyReducedDegradeActions` (3297) is called from dead code (3138). The third toggle (lighting) works via `applyReducedBalloonLighting` (2915). Req: R22. Fence S: hide the two toggles. (Fix would be M: unclear the product renderer/world honours those overrides.)

F9. Quit impossible when the final save fails (B) — verified. applicationShouldTerminate catch (AppDelegate.swift:1262-1266) cancels termination with no "quit anyway"; persistent disk-full/permission error => only force quit. Autosave failures are logged only (R141OwnedAppRuntime.swift:~2252). Fix S: add "不保存并退出" to that alert.

F10. balloonctl advertises commands the product rejects (C) — verified. Usage lists help/statusbar/displays/windows (Sources/balloonctl/main.swift:39-48); product default case rejects (R141OwnedAppRuntime.swift:4054). `list` lacks color/layer/gas so the table prints "-" columns; ping/metrics fields reduced (sweep). Req: R19, v1 §4.3.1. Fix S: answer `help` in the R141 handler; remove statusbar/displays/windows from usage (or M: re-implement displays/windows from runtime state); add color/layer/gas to `state()` list rows (S-M).

F11. Force Touch needs per-launch calibration, not said (B) (sweep, plausible). Pressure host exists only after "校准当前气球画布" (AppDelegate.swift:3853-3880); calibration not persisted; dropped on hide/pause/display change. Caption only says default off. Req: R05-R07. Fence S: caption "仅本次运行有效；重启、暂停或换屏后需重新校准". Persisting = L.

F12. Smaller items (S each):
- Material curve "选择曲线" has no consumer (MaterialCurveLibraryView.swift:62,157; gap ⑦) — hide/disable or caption. Gaps ⑩ duplicate import, ⑪ "曲线库为空" on unreadable library (sweep).
- Opened world file is not checkpointed until next autosave (R141OwnedAppRuntime.swift:2195-2230); call saveCheckpoint after open.
- 极限充气 disabled tooltip blames the run path when the cause is "启用过充" off (ContextMenuController.swift:724).
- `sizeUnit` single-option picker with no reader (SettingsTabs.swift:243-245) — cosmetic.
- PowerGovernor.swift:9-10 stale "未接线" comment.

## Fence list (control — how — where)
1. 曲线库「选择曲线」 — hide or disable with caption "仅保存，尚不应用于气球" — MaterialCurveLibraryView.swift:62,157. ("应用于气球（尚不可用）" already disabled, :664.)
2. 节能「降低细分」「固定扫掠」 — hide — SettingsView.swift:890-891.
3. App-menu metrics line — remove on product path — AppDelegate.swift:5324-5328.
4. Custom-shape generation — derive `availableInProfile` from the bundled manifest — CustomShapeAuthoringProvider.swift:34.
5. balloonctl usage — drop statusbar/displays/windows, keep help only if implemented — balloonctl/main.swift:39-48.
6. 性能警报后行为「中止」 — relabel as 暂停 or remove from picker — the performanceAction picker in SettingsView.swift (Section 性能警报) + AppDelegate.swift:3914.
7. Water: gate 启用自动充气 / 全部启用自动充气 / 充气 via `requires:` — ContextMenuController.swift (~300-345), AppDelegate.swift:5524.
8. Released state: disable world-mutating menu items while `worldReleased` — AppDelegate.swift:5439, 5513, configureMainMenu 5321.
9. Force Touch caption — SettingsView.swift:~510.
Already fenced (keep, just document): local inflate/deflate/auto-inflate placement pickers (SettingsTabs.swift:284/291/326, caption 293/328), per-shape default neck softness (~480, note 448), maxFrameDisplacementMM disabled (355-356), neck softness locked at 50 for custom/preserved shapes (ContextMenuController.swift:413-434), hidden: balloon sleep controls, rotation-while-moving, overload-iteration (SettingsView.swift:134-135, SettingsTabs.swift:400).

## Documentation list (boundaries for HANDOFF/PROJECT_STATUS/release notes)
- Water: no automatic water fill; no replacing existing contents with water; water fill only on bodies the shared-water admission accepts; refusals are logged only.
- No balloon burst/pop (by R11).
- Local inflation (R09): UI exposes uniform fill only; placement pickers disabled.
- Custom shapes: generation needs the bundled SVG Python runtime (absent from this build); no delete-shape UI; replacing an in-use shape is refused (use 另存为新形状); on-screen confirmation of save-as-new / no-viewBox remap pending (⑥).
- Material curves (R23): edit/save/backup/CSV only, never applied to balloons; gaps ④-⑥, ⑧, ⑩, ⑪ open.
- Force Touch: off by default; per-launch calibration.
- Performance alert: new 5 s / 30 fps rule; slow-down persists until 重启渲染 (unless F5a fixed); 中止 = 暂停.
- Persistence: pre-R141 (1.2.2/2.x world.json) saves are not migrated (R19); refused checkpoint -> app continues from `.recovery.N.json`, the original is kept and must be reopened manually; startup-birth deferral (thread N) not confirmed on screen; generic-profile Info.plist lacks `.bssave` (only the SVGNext profile declares it).
- Dock: user-reported "balloon behind the Dock steals Dock clicks" (2026-11-06) not confirmed fixed; auto-hide / magnification / multi-screen / front-layer balloons unverified.
- Menu-bar strip is not a wall unless the systemUI obstacle filter is on.
- No frame-loop watchdog on the product path; display unplug recovery = r141ScreensChanged only, unverified on screen.
- CLI: product IPC is a subset (ping/list/metrics/add/remove/inflate/deflate/color/decor/nozzle/retreat/autoinflate/gas/settings.*/hotkey/menu/save/pause/resume/capture/quit); list/ping/metrics carry fewer fields than the legacy ones; undocumented hotkey/menu/save/capture/pointer.*/ui.* are reachable without a flag.
- Shortcuts: main menu ⌘H = 全部换成氦气 (no system Hide).
- Global softness 0: world admits it (RuntimeBackend.swift:69); the "此版本不支持…刚体模式" message (SettingsView.swift:21-23) is now only a fallback label; outward behaviour unverified on screen (⑧).
- Engine-quality boundaries (not features): spikes/knot needle, large piles not sleeping, Donut deep-press interpenetration, crush-retreat at screen edge (thread V), 5 remaining known-issue tests, 20-ball 50 fps target, HANDOFF ⑧ on-screen list.
- HANDOFF corrections: "静止降频、全屏暂停仍无现行探测器" is stale (quiet-motion and covering-window detectors wired, AppDelegate.swift:2884/2983/609); "被来源账本拒绝的离场平移仍立即删除" is stale (c1603788).

## Per-area status summary (A unless listed)
- Status menu (~33 rows): A except F2 (released), F3 (全部启用自动充气). App menu (12): A except F6. Context menu (~30): A except F1, F3, 极限充气 tooltip, size-multiplier silent reject on unsupported scale (PhysicsWorld.swift:3083-3088, NSLog only). Connection menu: A. Dock menu: D.
- Settings: 123 fields persisted (lenient per-field decode); C: F8 toggles, materialCurves, placement pickers, shape neck default, sizeUnit; B: 中止, maxFrameDisplacementMM (disabled but effective). Physics edits while released are refused ("Resume rendering before changing physics settings", AppDelegate.swift:3018-3022).
- Hotkeys: 24 actions, all bindable, all A on product path (autoInflate* hit F3; addSelectedCountBalloons adds defaultBalloonCount — confirm meaning).
- Gestures: grab/drag/throw, surface press/pull, marquee, delete+exit, connections, press-hold inflate/deflate, layers, retreat, bindings: A by code. Deflated-on-ground grab had a hard-wall-penetration known issue (HANDOFF:164) — on-screen check.
- Power: all reasons wired on product path; F4, F5; no watchdog.
- Persistence: autosave 60 s on world queue, save on quit/release, restore v1-v3 checkpoints, recovery copy, open/save-copy/double-click/drag: A. F9, F12 open-not-checkpointed.
- Localization: zh/en/ja real; unwrapped: PerformanceMonitor notifications.
