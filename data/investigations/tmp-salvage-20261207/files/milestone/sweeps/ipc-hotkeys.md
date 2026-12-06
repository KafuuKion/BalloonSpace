# CLI/IPC + hotkeys sweep (read-only, 2026-12-06 ~14:00)
Files: Sources/balloonctl/main.swift (usage 30-74), IPC dispatch for product = R141OwnedAppRuntime.handle (R141OwnedAppRuntime.swift:3780-4047), forwarded to AppDelegate.runIPC (IPCCommands.swift:14-429).
configureIPC() (IPCCommands.swift:6) is called only from dead legacy code AppDelegate.swift:507. Product IPC is installed by R141OwnedAppRuntime.start (R141:724-728).
Product dispatch order: diagnostic.* (env-gated) -> authoring.* (headless only) -> ui.show/hide -> forward set {nozzle,retreat,autoinflate,decor,add,remove,inflate,deflate,color,pointer.grab,pointer.drag} (R141:3853-3857) -> {gas,settings.set,settings.reset,settings.open} to main (3858) -> {hotkey,menu,save,settings.get} (3868) -> metrics (3892/3897) -> capture (3902) -> queue switch: ping/list/metrics, pause, resume, quit, fixtures; default = reject (4044).

## balloonctl commands (usage text) vs product
| cmd | class | evidence |
|---|---|---|
| ping | B | R141:3948 returns runtime state(), no pong/version/build/power fields (legacy runIPC:16-30 fields absent). balloonctl ping still exits 0 (prints JSON). |
| help | C | falls to default R141:4044: error "R141 candidate supports ping/list/metrics/add/..." ; usage line 39 documents it; legacy IPCProtocol.commandNames (IPCCommands.swift:516) unreachable. |
| statusbar | C | same default reject R141:4044 (legacy handler IPCCommands.swift:32 unreachable). Listed in usage line 40. |
| list | B | R141:3948 state(): per balloon id/shape/fill/moles/tied/asleep/size only (R141:3225-3233). Missing color, layer, gas, selected, pinned, autoInflating, hasDecor, x/y, top-level count. balloonctl `present` (main.swift:165-177) prints "-" for 颜色/层级/气体 columns. paused + balloonsAsleep present. |
| metrics | B | R141:3897-3901 state()+timingFields(); lacks cpuPercent/gpuPercent/physicsStepMilliseconds/powerLevel/slowDownFactor present in legacy (IPCCommands.swift:396-420). frameCadence present only if FrameCadenceDiagnostics.enabled (R141:4210-4213). (`--pipeline true` variant is private, R141:3892.) |
| displays [--write] | C | default reject R141:4044 (legacy IPCCommands.swift:86). Usage 43-45 tells users to run it for multi-screen "balloons vanish" reports; on product it only errors. |
| windows | C | default reject R141:4044 (legacy IPCCommands.swift:35). Usage 46-48. |
| retreat [--write] | A | forwarded R141:3853 -> IPCCommands.swift:170; data from current()?.metadata.retreatDiagnostics (PhysicsWorld.swift:8171) via currentCommandTargetSnapshot (AppDelegate.swift:4920). ? not run. |
| add --shape --color --count | A (? runtime) | forwarded; runIPC:220-250 uses enqueueWithResult -> r141 runtime.submit (AppDelegate.swift:2617/2630). Errors: unknown shape/color (226,231), "世界尚不可接纳" (248). Normalizer may refuse (submitOnQueue:1638). Color name = settingsStore.balloonColors key (usage example 浅粉色) - ? key vs display name not verified. --count 0 returns added:0 OK. |
| remove (--id/--ids/--selected/--all) | A | forwarded; resolveIDs (IPCCommands.swift:491) uses r141 currentCommandMetadata; returns applicationConfirmed:false (async). |
| inflate [--mode once|toStandard|toMax] | A/B | forwarded; enqueueIPC -> runtime.submit (AppDelegate.swift:2598). B-note: CLI `toStandard` = InflateMode.toStandard (WorldCommand.swift:111), which may deflate an over-standard balloon; hotkeys use fillToStandard (increasingOnly, PhysicsWorld.swift:4331/4364). CLI cannot select fillToStandard? InflateMode(rawValue:) accepts "fillToStandard" (IPCCommands.swift:281) but usage doesn't list it. Water: refused (R141:1793, validateSharedWaterInput) -> IPCError. |
| deflate [--mode deflateOnce|toEmpty] | A | same path. |
| gas --species | A/B | forwarded to main (R141:3858); gasMenuSpecies handles custom gases (AppDelegate.swift:5608). setGas liquidWater on existing body rejected "not implemented" (R141:1801). Usage line 57 lists liquidWater as valid species -> B for water. |
| color --color | A | IPCCommands.swift:296 with world-generation guard (AppDelegate.swift:2592). |
| decor --slots/--tints/--seed/--none | A (?) | forwarded; IPCCommands.swift:307. Not exercised. |
| autoinflate [--on] | A/B | forwarded; --on true on wet/water-contents rejected (R141:1805 "automatic wet fill is not implemented"). |
| nozzle [--tie] | A | forwarded (R141:3853); tie/open commands. |
| pause / resume / quit | A | R141:4023/4026/4043. (pause/resume handled in runtime, not forwarded.) Note resume on hidden-loop observation env is one-shot (R141:4027-4031, diag only). |
| settings.get [--key] | A | R141:3868-3874 -> runIPC:355. |
| settings.set --key --value | A/B | -> runIPC:364 updateAdmitted; invalid values rejected with "设置更新被拒绝". Value of CLI Int/Double/bool/string only; array/object values need --json. balloonctl parseArguments turns numeric-looking strings to numbers (main.swift:97-100): a numeric colour name e.g. `--color 0` becomes Int -> "需要参数color". minor. |
| settings.open | A | R141:3858 -> openSettings(); ack is handler-completed only (IPCCommands.swift:386). |
| settings.reset | A | resetToDefaultsAdmitted (IPCCommands.swift:389). |
| common --socket, --raw | A | main.swift:15, 85. |
| --json '<req>' | A | main.swift:194. |

## Product-only / undocumented-in-usage commands (reachable via generic `balloonctl <cmd> --k v` or --json)
- hotkey --action <HotkeyAction raw> : A (R141:3880) but returns ok immediately; calls runHotkey with NO r141InputVisible / globalHotkeys / "is bound" gate (the real key path is gated at AppDelegate.swift:1126-1129). Result is async (submitAsync) so a refused command is silent.
- menu --action, save, capture [--name --diagnostic --lockCamera ...], pointer.grab, pointer.drag, ui.show/ui.hide: public in product (menu/save/capture/ui.* have no env gate; R141:3841,3868,3902). Not in balloonctl usage = D for documentation. capture writes files (R141:3902-3944) - unrestricted local command.
- Env/headless-gated private: diagnostic.sharedWetOutflow (BALLOON_SHARED_WET_OUTFLOW_FIXTURE=1 + isolated checkpoint, R141:3781), diagnostic.sharedWetFirstFill (…FIRST_FILL_FIXTURE, 3791), diagnostic.sharedWetInitial (…INITIAL_FIXTURE, 3801), diagnostic.ownedOverlayEdit (BALLOON_R141_OWNED_OVERLAY_FIXTURE, 3811), diagnostic.pressureIntegration (BALLOON_R141_PRESSURE_INTEGRATION, 3821), authoring.* (LiquidReleaseBootstrap.isHeadless + paused + canWriteCheckpoint, 3831), capture --lockCamera (BALLOON_R141_FIXED_CAPTURE_CAMERA=1, 3912), menu nozzle:<id> (BALLOON_R141_NOZZLE_PRODUCT=1, AppDelegate.swift:698), diagnostic.releaseWindows (pipeline env, R141:3957), txnFixtureRefusal (headless only, 3971), diagnosticStep/mixedContact/mixedTripleContact/mixedRelease/diagnostic.emitContactCapture/diagnostic.wetSaveRestoreFence (state-gated fixtures, 3945-4022; mixed* gated on scene flags, diagnosticStep only when paused - no env flag).
- Anything else: R141:4044 error (balloonctl prints it, exit 1). The legacy "未知命令…balloonctl help" message (IPCCommands.swift:427) is never produced on product.

## Socket
- Fixed ~/Library/Application Support/BalloonSpace/control.sock (IPCServer.swift:36-41, falls back to /private/tmp/balloonspace-<uid>/control.sock if path >=100 bytes); balloonctl mirrors the rule (main.swift:14-23). AppDelegate.ipc = IPCServer() default (AppDelegate.swift:193). No env override on app side; only balloonctl has --socket. If another live instance owns the socket, the 2nd silently does NOT bind (IPCServer.swift:62-69, only NSLog) - the 2nd app runs with no IPC. R141 start also writes current-control.json under its output dir (R141:730).
- Server reads one 64 KB chunk per connection, one request (IPCServer.swift ~100); fine for CLI.
- `balloonctl --help` documents help/statusbar/displays/windows which product rejects (C), and lists ping/list/metrics whose product output is a different shape (B). Exit codes documented 0/1/2/3 hold.

## Hotkeys (AppSettings.swift:427 HotkeyAction, 24 cases)
Settings control: ALL 24 have a row in the Settings 快捷键 tab (SettingsTabs.swift:743-775 ForEach HotkeyAction.allCases by category, ColorValue.swift:164 category, recorder + × clear + global toggle + conflict label). Registration on product path: applyHotkeySettings at AppDelegate.swift:1130 (inside r141ConfigureVisibleUI(true)) and settingsChanged paths 4743/4822, only when r141InputVisible; hotkeys.stop() when UI hidden (AppDelegate.swift:904). Global = Carbon RegisterEventHotKey; non-global = local NSEvent monitor (HotkeyManager.swift:44-60). Conflicts shown in settings via model.conflicts (3678-3682). Legacy hotkeys.perform at 494 is dead.
runHotkey (AppDelegate.swift:4439) uses runtime.submitAsync on product; targets via runtime.productBalloonIDs with lastSelected fallback (4353-4356).
| action | class | product behaviour |
|---|---|---|
| addRandomBalloon | A | randomBalloonCommand -> NC7 newBalloon (4371,1764). |
| addSelectedCountBalloons | B? | adds max(defaultBalloonCount,1) random balloons (4454). Requirement text "所选数量" ambiguous; if the intent is a count chosen in a menu/UI this uses settings default (3) instead - ? requirement owner. defaultBalloonCount 0 still adds 1. |
| removeRandomBalloon | A | |
| removeSelectedBalloons | A | selected or last-selected fallback. |
| inflateRandomOnce / SelectedOnce | A | .once. |
| inflateSelectedToStandard / AllToStandard | A | fillToStandard (4464-4466) = increasing only, matches "大于标准不受影响". |
| inflateRandomToMax / SelectedToMax / AllToMax | A | .toMax. |
| deflateRandomOnce / SelectedOnce | A | .deflateOnce. |
| connectSelected | A (?) | ConnectionInteractionRequest.connectPair; silent no-op if not exactly a valid pair. |
| bindSelectedForever | A | silent no-op unless >1 selected (4482). |
| disconnectAll / BalloonToBalloon / BalloonToWindow | A | .disconnect(ids: all, kinds). |
| openRandomNozzle / Selected / All | A | .openNozzle (water refusal path possible, R141:1744 admit for .openNozzle). |
| autoInflateRandom / Selected / All | A/B | .autoInflate on:true only (no off toggle - matches req). B-note: rejected silently (submitAsync) when target holds/will get water (R141:1805). |
IPC `hotkey` action: A (see above, bypasses gates). Local-vs-global: non-global mode only responds while app has key focus; on a menu-bar accessory app with settings closed that effectively never fires (no key window) - ? by design per spec ("焦点在应用范围内").
No hotkey action is legacy-only/no-op on product path except the silent preconditions noted.
D (not exposed): requirement "快捷键默认留空" - verify defaults empty: AppSettings.hotkeys default not checked (? grep not done).

## Requirements served
R19 (设置/恢复/CLI: "CLI保留", "快捷键冲突与选择对象"); v1 §4.3.1 "应用需要支持CLI，以便其他应用控制" (no per-command list; so the minimum is a working control surface); v1 §4.1.4.5 hotkey list.
