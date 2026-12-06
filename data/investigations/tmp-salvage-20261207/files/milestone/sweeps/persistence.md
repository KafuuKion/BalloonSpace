# Persistence + startup births sweep (read-only, product path R141)
Paths relative to Sources/BalloonSpace. Class: A works, B partial, C visible no-op, D not visible.

## Dead on product path (legacy, not product behaviour)
WorldPersistence.swift (load/saveOrdinary/restoreCommands), NC7StrictJSON, NC7RestoreAdmission, StartupCommandTransfer (AppDelegate startupTransfer), AppDelegate legacy saveWorldState body (:5003+) and 60 s timer :497 are all after the R141 early return. Product save = runtime.saveCheckpoint (AppDelegate.swift:4997-5001). Plain JSONDecoder + Core validation replaces strict JSON on the product path (R141OwnedAppRuntime.swift:2276). Only NC7StableCheckpoint.drain/readSettings (settings store) is shared.

## 1 Automatic save
- A periodic autosave 60 s, Timer -> world queue (R141OwnedAppRuntime.swift:758-762, autosaveOnQueue :2247), skips unchanged digest (:2253-2255), atomic write (:2257).
- B autosave failure only logged ("autosave-error", :2250); no user alert/badge. Quit path does alert. (S: optional)
- A quit: applicationShouldTerminate (AppDelegate.swift:1228-1263) saves (saveForTermination :2167); failed-simulation case warns "当前世界未保存" with cancel / quit-without-save (:1243-1256); other save errors cancel quit with NSAlert (:1259-1262).
- B if storage permanently fails (disk full) quit is cancelled every time; only way out is force quit. (M, low priority)
- A energy release: r141ReleaseOwnedResources saves then drains, aborts release on failure (:3002-3011); restart goes through startR141OwnedRuntime(resumingEnergyRelease:true) (:2907) which forces restore (reset=false, :616).
- D no menu item for manual save: r141SaveOwnedFromMenu (:1220) has no #selector reference anywhere; saveWorldState reached only via IPC onProductSave (:800-805). Harmless (autosave).

## 2 Restore on launch
- A flow: initializeAfterTrackerSnapshot -> R141OwnedCheckpointStartup.select (R141OwnedSession.swift:276-307) -> restoreCheckpoint (R141OwnedAppRuntime.swift:2271-2440).
- A restored: bodies (Core restoreOwnedCheckpoint), gas/water/state, nozzle tie, connections, layers, custom-shape references (:2253 capture, validate in admittedMeshShapes R141OwnedSession.swift:48-110), decor via overlaySlotReferences remap (:2325-2333), paused flag (:2337, :2430), pending commands minus pointer holds (:2395), selection while paused (:2341), waiting startup births (:2399, :2431). Settings: file settings reconciled with current ones (:2288-2292, reconcileSettings); user prefs are not replaced.
- A refused/corrupt checkpoint: file stays untouched at its path; a new numbered ".recovery[.N].json" becomes the working save (R141OwnedSession.swift:294-306, :886-888 log); modal alert "未能恢复上次的世界" with Finder reveal (AppDelegate.swift:876-885, wired :685-688, fired from finishNativeStartup defer R141OwnedAppRuntime.swift:893-897). Not shown headless.
- B each refusal creates another recovery number and the next launch restores from the newest recovery, never retries older (comment :288-289 says by design); a user who fixes cause (e.g. missing custom shape) has to open the old file by hand via "打开世界存档…". Not documented in UI text beyond path. (fence/doc)
- A old-save recovery (老档 restore): version 3 current, v2 (single Donut recipe) and v1 (step replay) accepted (R141OwnedSession.swift:42-47; restore branches R141OwnedAppRuntime.swift:2358-2379); v1 refused if replay digest differs (:2412). Claim in HANDOFF 06:50 ① (entry points, no maxBalloonCount check on restore) verified by reading; code at :2271-2440 matches.
- B legacy 1.2.2/2.x WorldPersistence archives are NOT read by the product path (worldPersistence only in dead code AppDelegate.swift:1443,1730). R19 says migration of old envelopes is unimplemented. So a pre-R141 world.json is silently ignored and a fresh world starts. (L, fence: state in docs)
- Core does not check maxBalloonCount on restore (06:50 claim); App settings rejection fixed c559be8d (NC7StableValidation.ownedBirthCount) - not re-verified by running.

## 3 Menu / double-click / drag
- A menu "另存世界副本…" (saveWorldCopy AppDelegate.swift:5185-5209) and "打开世界存档…" (:5211-5222, :5311-5313); name is "save a copy", not "save as": the running world keeps autosaving to the internal checkpoint. Menu exists only when r141OwnedRuntime != nil or worldReleased (:5304) - when released only Open is shown (:5310).
- A open by double-click/drag/Open With: application(_:open:) (:5065) -> enqueue -> drainDocumentOpens (:5093); gated by readyForDocumentOpen set after startR141OwnedRuntime (:398). Opens before ready are queued and drained at :399 and after every snapshot (:655).
- A replace confirmation with 3 buttons incl. "先另存当前世界…" (:5224-5235); flow cancels if save cancelled. Released world: parked with alert, continue/cancel (:5036-5048).
- A paused state: world file carries `paused` (R141OwnedAppRuntime.swift:2233, restore :2430); opening a file sets the world to the file's paused state, UI model synced via onPauseChanged (AppDelegate.swift:622-629). Not a bug but opening a file saved paused leaves app paused without notice. (? not verified on screen)
- A also handles .bscurve and .bsshape through the same entry.
- B opening a file only updates the live world; internal checkpoint not written until the next autosave (<=60 s) or quit; a crash in between loses the opened world (openedWorldRecovery covers only failed-world recovery, :2213, :1142). (S: call saveCheckpoint after successful open)
- B "needsOriginalDrafts" recovery flow (:5240-5290) only reachable for worlds using custom shapes absent locally - A in principle; not exercised (?).
- B packaging/Info.plist (generic profile) has no CFBundleDocumentTypes and no world-save UTExportedTypeDeclaration (only bsshape/bscurve, lines 27-60); packaging/SVGNext-Info.plist (selected when build-profile flags match, scripts/build_app.sh:57-60) declares all three (bssave :66-120, document types :9-30). Default build-profile.json contains both flags so the shipped bundle should use SVGNext plist; the generic plist would break double-click and UTType(exportedAs:) of the save panel (AppDelegate.swift:5032). (S: add entries to generic plist or fence)

## 4 File format
- Extension .bssave, UTI dev.kion.balloonspace.world-save conforming to public.json (SVGNext-Info.plist:100-120; R141OwnedSession.swift:391). Also accepts plain .json whose header has version+frameDigest and no schema/format (:344-380).
- Version field: v1-v3 (matchesConfiguration R141OwnedSession.swift:42-47); anything else refused as configuration mismatch.
- Validation: header sniff (isWorld), then JSONDecoder, resources/mesh digests, Core file binding (settings, pending, shapes, tick, simTime; R141OwnedAppRuntime.swift:2338-2346, 2380-2383), frame digest comparison. Errors: "存档中的帧、气球状态或形状资源未通过核对…" (AppDelegate.swift:5301-5306). NC7StrictJSON is not used here (decoder is lenient on unknown keys/duplicate keys). (B for strictness only; fence)
- Size cap 128 MiB read and write (R141OwnedSession.swift:392-393, :404-412 / :420). Write refuses folder inside the app data root and wrong extension (:414-420).
- B file-open failure text for non-world (.bssave with wrong content) -> "这个文件不是世界存档。" A.

## 5 Startup births
- A first launch / reset: nativeResetCountOnLaunch = !resumingEnergyRelease && settings.resetCountOnLaunch (AppDelegate.swift:616; default true AppSettings.swift:602); births = min(defaultBalloonCount, maxBalloonCount) (NC7BirthCommandNormalizer.swift:11-19) with random shape/color options.
- A when not resetting and a checkpoint restores, no default births are requested (R141OwnedAppRuntime.swift:861).
- A with reset=true an existing checkpoint is not read but the next save overwrites it (select :306-307 returns (active,false)); no backup (by design of "reset"); a recovery file is not created. (? user expectation; fence/doc)
- A deferred births: attempt() normalizes each request, steps Core, keeps the request if rejected for no free space, retries only when layout changes (NC7BirthCommandNormalizer.swift:139-169); runtime tries every frame (R141OwnedAppRuntime.swift:3123-3127). Verified HANDOFF 22:40: startupBirths optional field (R141OwnedSession.swift:20-30), written only to the app checkpoint (R141OwnedAppRuntime.swift:2239), restored only when externalData == nil (:2398-2401, :2431), cleared on a world-file open. Test file Tests/BalloonSpaceAppTests/StartupBirthCheckpointTests.swift exists. Claim confirmed in code; on-screen confirmation still pending per HANDOFF.
- B restoring drops anything except single-count addBalloon requests of known shapes (NC7BirthCommandNormalizer.swift:128-134); a removed custom shape's waiting birth vanishes silently. Minor.
- B interplay with max count: defaultBirths clamps to maxBalloonCount at launch, but deferred births waiting do not re-clamp after the user lowers max; Core rejects new births when at max -> request is retried (and removed only on success), possibly blocking later requests head-of-line (requests.first only; line :139). Not verified by test (?). S-M.
- A power: noBalloonsForPower counts deferred births so app doesn't freeze before births land (R141OwnedAppRuntime.swift:2561-2563).

## R rows
- R19 (settings/restore/CLI, confirmed-current.md:281): world save file works on the R141 path; text says old-envelope migration not implemented and it is not (see B in 2). Partly met.
- R23 pattern/curves (:278): not persistence; 06:50 lists code anchors only; table itself says curve library is edit/apply-disabled and SettingsSheet/native panels unverified -> NOT met; HANDOFF itself notes no dedicated "pattern must not change material" guard.
- R27/R28 are not table rows; they are Dock-click sections (confirmed-current.md:125-131). R28 manual gate passed once on user's machine (:127) but limited (no auto-hide/zoom/multi-screen/front-layer); later user report (:131) says still broken -> open, not met. 06:50 notes dockEdge from a separate cache (trigger bar not exactly same sample).
