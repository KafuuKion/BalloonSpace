# Menus sweep (read-only audit, 2026-12-06 ~14:02 +08)

Paths: AD = Sources/BalloonSpace/AppDelegate.swift, CM = ContextMenuController.swift, MS = MenuStructure.swift,
RT = R141OwnedAppRuntime.swift, RB = Sources/BalloonCore/RuntimeBackend.swift, PW = Sources/BalloonCore/PhysicsWorld.swift.

## Product-path facts
- Product menus ARE live: r141ConfigureVisibleUI(true) -> refreshR141Menus -> configureNativeProductMenus (AD:1138) -> configureMainMenu (AD:5318), configureStatusItem (AD:5362)/rebuildStatusMenu (AD:5425). They are NOT dead code (called outside lines 407-558). configureInteraction is dead (AD:1078 comment).
- All menu enqueue() calls go to AD:2622 -> `if let runtime = r141OwnedRuntime { runtime.submit(...) }` (sync, errors logged to stderr only: AD:2635). Context-menu sends go via submitAsync (AD:1004-1012), errors logged to stderr only (RT:1607).
- Gate: ContextMenuController `requires:` -> permitsProductMenuCommandOnQueue (RT:1271) = preflightOwnedRuntimeCommands (RB:23; with isOwnedBody=false everything used by menus passes except setNeckSoftnessOverride needs world.canAdjustReferenceNeckSoftness PW:9627) + admitWaterCommands refusals (RT:1752) + `.toMax` needs allowOverInflation (RT:1274). Disabled gated items get tooltip "当前运行路径暂不支持此操作；设置与入口保留" (CM:724).
- World executes every WorldCommand the menus emit (PW:1734-1990: setGas/setNextGas/autoInflate/openNozzle/tieNozzle/pin/connect*/bindForever/disconnect*/setLayer/setRetreatDisabled/setColor/setNeckSoftnessOverride/setSizeMultiplier/setDecor/removeBalloon/inflate).
- NC7Ordinary1xDailyEntry.profileRequested = true (NC7Ordinary1xDailyEntry.swift:4) => NC7OrdinaryAppCandidate.selected true (NC7OrdinaryAppCandidate.swift:28-29) => CM:401 materialAvailable is true for normal users.
- Dock menu: none (no applicationDockMenu anywhere). Dock icon click -> applicationShouldHandleReopen opens Settings (AD:3708). Class D.
- --debug-menu / option-click only adds a disabled metrics line to the status menu (AD:5410, 5428-5435). Its title is only written by updateFrameStatistics (AD:5699), called only from frameTick (AD:3564); frameTick is driven by rebuildDisplayLink, which on the product path is only called from dead startup code (AD:549) and legacy reconfigureWorldAfterRelease (AD:3385). => title stays "正在读取性能数据…" forever (C). The same appMetricsItem is shown to ALL users as first item of the app menu (AD:5322-5325) (C, visible placeholder).
- Released state ("释放所有资源", AD:3026 sets r141OwnedRuntime=nil, worldReleased=true): status menu items that use enqueue() fall to the legacy branch, which returns .unavailable (startupTransfer phase .released / ordinaryMaterialState nil, AD:2622+, StartupCommandTransfer.swift:30-32) => silent no-ops but items stay enabled. restartRendering (AD:3976) in this state has no runtime, so it executes the LEGACY body (AD:3984-4010: tracker.start, layers.teardown/rebuild, rebuildDisplayLink) on a released world (?: not run; reasoning from code only).

## Class legend
A works end to end; B reachable but broken/partial; C visible but no-op/placeholder; D not visible; ? undetermined.

## 1. Status-bar item menu (rebuildStatusMenu AD:5425)
| Menu | Item | Handler | Product-path behaviour | Class | Notes |
|---|---|---|---|---|---|
| status (debug only) | metrics line (disabled) | AD:5428 | shown only with --debug-menu or option held; title never updated | C (debug only, hidden from normal users) | see product-path facts |
| status | 气球操作 > 全部充气一次 | AD:3584 inflateAll | enqueue .inflate(.once) per hotkeyTargets(all) -> runtime.submit | A | refused silently (stderr) if nextGas==water and a target can't take water (RT:1793-1795) |
| 气球操作 | 全部极限充气 (enabled iff allowOverInflation) | AD:5514 hotkeyItem -> runHotkey .inflateAllToMax AD:4439 | submitAsync .inflate(.toMax) | A | enable state mirrors setting; submit itself does not check allowOverInflation (only permits RT:1274) |
| 气球操作 | 全部放气一次 | AD:3612 | .inflate(.deflateOnce) | A | |
| 气球操作 | 全部完全放气 | AD:3616 | .inflate(.toEmpty); preflight passes (RB:33 isOwnedBody=false) | A | |
| 气球操作 | 解除全部连接 | AD:5517 -> runHotkey .disconnectAll | .disconnect(ids all, kinds .all) | A | |
| 气球操作 | 全部解开气嘴 | AD:5518 -> .openAllNozzles | .openNozzle each | A | there is no status-bar "全部气嘴打结" (only per-balloon in context menu) |
| 气球操作 | 全部更换气体 > species list | AD:3628 setGasAll | .setGas; list excludes liquidWater (MS:23) + custom gases (AD:5613) | A | .setGas(water) would be refused (RT:1813) but not offered |
| 气球操作 | 全部更换充气气体 > species list | AD:3633 setNextGasAll | .setNextGas (includes liquid water, MS:26) | A | water allowed here; consequences in B rows below |
| 气球操作 | 全部启用自动充气 | AD:5521 -> .autoInflateAll | .autoInflate(on:true) | B | if nextGas==liquidWater (or body wet) the command is dropped: RT:1809-1811 "automatic wet fill is not implemented"; error only to stderr (AD:2635), menu stays enabled, no UI message |
| 气球操作 | 全部禁用自动充气 | AD:3620 | .autoInflate(on:false) | A | |
| 气球操作 | 新增气球 > 随机气球 | AD:5665 | .addBalloon via runtime | A | births beyond maxBalloonCount are dropped in World (PW:1076-1087) silently |
| 新增气球 | > <shape> > 随机颜色 | AD:5673 | same | A | |
| 新增气球 | > <shape> > <color> > 按颜色配置 / 无花纹 / 玛瑙 / 彩云 | AD:3638 addBalloonFromMenu | .addBalloon | A | |
| 气球操作 | 移除全部气球 | AD:3624 | .removeBalloon each | A | |
| 气球操作 | 图案配置… | AD:3703 | opens Settings on patterns tab | A | |
| 气球操作 | 全部移动到所有窗口后面 > 仅移动一次 / 保持在后方 | AD:5559 layerMoveAllItem, AD:5574 | .setLayer(ids,.behind,sticky) | A | 仅移动一次 greyed when no window covers (MS:102) |
| 气球操作 | 全部移动到所有窗口前面 > 仅移动一次 / 保持在前方 | same | .setLayer(.front) | A | |
| 气球操作 | 启用过充 (check) | AD:3676 | settings toggle | A | |
| 气球操作 | 启用过充恢复 (check) | AD:3677 | settings toggle | A | |
| 系统操作 | 全局快捷键 (check) | AD:3685 | settings toggle -> hotkeys.apply (AD:1130) | A | |
| 系统操作 | 禁用退避 (check, global) | AD:3692 | toggles retreatBehind/FrontEnabled settings | A | mirrors settings (RT:4361-4362 passes them to world) |
| 系统操作 | 允许向窗口后方退避 / 前方退避 | AD:3686-3687 | settings toggles | A | |
| 系统操作 | 节能模式 / 使用电池时启用节能模式 | AD:5605-5606 | settings toggles -> r141ReevaluatePower AD:2859 | A | |
| 系统操作 | 重启渲染 | AD:3976 | runtime.refreshPresentation (product branch AD:3977-3984) | A (normal) / ? (when released: runs legacy branch AD:3985+, see facts) | |
| 系统操作 | 另存世界副本… | AD:5187 | only listed when r141OwnedRuntime != nil (AD:5309) | A | |
| 系统操作 | 打开世界存档… | AD:5211 | listed also when released (AD:5304 canChooseWorldFile) | A (running) / ? (released: goes through documentOpens/drainDocumentOpens; not traced) | |
| status top | 暂停 / 解除暂停 | AD:3662 togglePause -> setNativeProductPaused AD:3647 | runtime.setProductPaused / resumeProductFromUserPause | A | disabled when released (MS:138) |
| status top | 释放所有资源 | AD:5460 | manualReleaseRequested + reevaluatePower -> r141ReevaluatePower (AD:2859-2905) -> teardown (AD:3026) | A | dead duplicate lines after `return` (AD:5463-5465) harmless |
| status top | 启动渲染 (enabled only when released) | AD:5470 | clears flag -> startR141OwnedRuntime(resumingEnergyRelease:) AD:2907 | A | |
| status top | 设置… | AD:3715 openSettings | opens settings | A | |
| status top | 退出 BalloonSpace | AD:3600 quit | terminate -> applicationShouldTerminate (save + confirm) | A | |
| status (released) | all 气球操作 items | AD:2622 legacy branch | enabled but silent no-op while released (no balloons shown) | B (minor) | menu does not grey them when worldReleased |

## 2. App main menu (configureMainMenu AD:5318) — installed on product path; visible only when app is active/Dock icon shown
| Item | Handler | Behaviour | Class | Notes |
|---|---|---|---|---|
| 正在读取性能数据… (disabled) | AD:5322 | never updated (frameTick dead on product path) | C | visible to all users |
| 新增气球 (⌘N) | AD:3574 addBalloon | random registered shape/colour via makeSpawnCommand -> runtime | A | uses registeredShapes, not availableShapes (comment AD:3576) |
| 全部充气一次 (⌘I) | AD:3584 | as status | A | |
| 全部换成氦气 (⌘H) | AD:3589 heliumAll | .setGas(helium) all | A | ⌘H collides with the system Hide shortcut (AppKit may route to Hide first) ? not verified |
| 重置气球 (⌘R) | AD:3567 resetBalloons | .removeBalloon all + .addBalloon(count:3) via runtime.submit; ordinaryResetBatch flag ignored on product path | A | not atomic: old balloons animate out and still occupy slots (PW:1072-1080), new births may wait; no confirmation |
| 另存世界副本… | AD:5187 | as above | A | |
| 打开世界存档… | AD:5211 | as above | A | |
| 设置… (⌘,) | AD:3715 | | A | |
| 请求辅助功能权限（事件模式追踪） | AD:3594 | WindowTracker.requestAccessibility(prompt:true) | A | |
| 退出 BalloonSpace (⌘Q) | AD:3600 | | A | |
| 编辑 > 剪切/复制/粘贴/全选 | NSText selectors | standard responder-chain | A | |

## 3. Balloon right-click context menu (ContextMenuController.build CM:189), wiring AD:991-1075
| Item | Handler | Command / gate | Class | Evidence / notes |
|---|---|---|---|---|
| 贴住 | CM:226 | .pin(point); requires pin cmd (preflight ok) | A* | World pins (PW:1882). *No Unpin item exists anywhere: `.unpin` is never sent by any menu/router code (grep: only WorldCommand.swift:186, PW:1900, World2). A pinned balloon cannot be released from the UI (B if release is required) |
| 连接到最上层窗口 (1 selected) | CM:234 | .connectToWindowEdge; disabled+tooltip "没有可连接的窗口" when none | A | |
| 连接已选2只气球 (2 selected) | CM:244 | ConnectionInteractionRequest.connectPair | A | |
| 气球之间仅支持两两连接 (3+) | CM:249 | disabled by design | C (intentional disabled hint) | matches R16 spec confirmed-current.md:279 |
| 连接到最上层窗口 (0 selected) | CM:251 | always disabled | C (intentional; unreachable normally because menu needs a balloon) | |
| 你们永远在一起吧 | CM:253 | .bindForever, enabled when >1 selected | A | |
| 解除全部连接 | CM:261 | .disconnect(targets,.all); enabled when connected/shared | A | |
| 禁用退避 (check) | CM:274 | .setRetreatDisabled per selected; state from readSubmittedRetreatDisabled | A | PW:1956 |
| 移动到所有窗口后面 > 仅移动一次 / 保持在后方(check) | CM:290-300, MS:73 | .setLayer | A | 仅移动一次 greyed when canMoveOnce false (MS:102) |
| 移动到所有窗口前面 > 仅移动一次 / 保持在前方 | same | same | A | |
| 充气 | CM:303 | .inflate(.once) | A | silently refused if nextGas==water and body can't take water (RT:1793, validateSharedWaterInput) |
| 极限充气 | CM:307 | .inflate(.toMax); gated: disabled if !allowOverInflation (RT:1274) | B (minor) | disabled-state tooltip says "当前运行路径暂不支持此操作" (CM:724) though the real reason is the setting |
| 标准充气 | CM:312 | .inflate(.toStandard) | A | same water caveat |
| 放气 | CM:316 | .inflate(.deflateOnce) | A | |
| 完全放气 (disabled while auto-inflating) | CM:322 | .inflate(.toEmpty) | A | |
| 解开气嘴 / 气嘴打结 | CM:329 | .openNozzle / .tieNozzle | A | PW:1760-1764 |
| 更换气体 > species | CM:333, gasMenu CM:369 | .setGas | A | liquid water not offered (MS:23); custom gases appended (AD:5616) |
| 更换充气气体 > species | CM:337 | .setNextGas (includes water) | A | |
| 启用自动充气 / 禁用自动充气 | CM:340 | .autoInflate(on) | B | enabling is refused (RT:1809-1811) when nextGas==water or body is wet; item stays enabled, no message, only stderr; label state read from submitted pending list so it may flip label? (label derives from builtAutoInflate RT:2837, which reads pending not accepted -> after refusal not pending, so label stays) |
| 更换颜色 > presets / 自定颜色… | CM:380, pickColor AD:2070 | .setColor | A | NSColorPanel keeps sending enqueue() with captured id with no worldGeneration guard (AD:2095) ? minor |
| 图案 > per-slot toggles / 随机换一组 / 无图案 | CM:530 | .setDecor | A | PW:1986 |
| 颈部柔软度 (slider/field + 使用默认值) | CM:400 | .setNeckSoftnessOverride; parent gated by world.canAdjustReferenceNeckSoftness (PW:9627) | A / ? | policy mismatch: UI policy treats nil archive as editable (OrdinaryMaterialControlPolicy.swift:7) but world gate returns false for nil archive (PW:9630) -> parent greys out; not verified which balloons have nil archive |
| 尺寸倍率 (slider/field + 恢复原尺寸) | CM:465 | .setSizeMultiplier; gated | A / B(minor) | PW:3080-3090: resize silently returns on unsupported derived scale ("NC7 resize rejected" NSLog only) |
| 新增气球 > 数量 slider/field | CM:604 | count limited to maxBalloonCount (productMenuReads) | A | |
| 新增气球 > 随机气球 | CM:642 performAdd | .addBalloon xN | A | |
| 新增气球 > <shape> > 随机颜色 / <color> > 按颜色配置/无花纹/玛瑙/彩云 | CM:673 | same | A | |
| 移除气球 / 移除所选气球 | CM:353 | .removeBalloon | A | |
| 暂停 / 解除暂停 | CM:358 | setPaused -> setNativeProductPaused AD:1033 | A | |
| 设置… | CM:363 | AD:1018 | A | |

### Connection (rope) context menu (showConnection CM:131, wired AD:1034-1043)
| Item | Handler | Behaviour | Class | Notes |
|---|---|---|---|---|
| 断开连接 | CM:152 | .disconnectConnection via sendScopedConnectionCommand -> runtime.submit(connectionScope:) (AD:1044) (RT:1660-1674 checks scope + active) | A | |
| 重新连接到最上层窗口 (only when click near window endpoint) | CM:167 | .reconnectConnectionToWindowEdge via AD:1050 | A | enabled needs reconnectConnection != nil (set) and a target window; tooltip "没有可连接的窗口" |

## 4. Dock menu
None. D. (grep applicationDockMenu/dockMenu: no hits.)

## 5. Env-var / argument gating
- No BALLOON_* environment checks found in menu code (ContextMenuController, MenuStructure, menu parts of AppDelegate).
- `--debug-menu` (AD:5411, listed in supported args AD:383): adds only a never-updating disabled metrics line. Not shown to normal users (also option-held opening shows it).
- CM:401 materialAvailable depends on NC7OrdinaryAppCandidate.selected || launch arg; selected is always true in the product (see facts) so effectively not gated.

## Counts (items counted as leaf actions; submenu parents and repeated shape/colour/species lists counted once)
- Status menu: ~33 rows: A 30, B 2 (全部启用自动充气; released-state enabled-noop group), C 1 (debug metrics, hidden).
- Main menu: 12 rows: A 11, C 1 (stale "正在读取性能数据…"; plus ? on ⌘H shortcut collision).
- Context menu: ~30 rows: A 25, B 3-4 (启用自动充气; 极限充气 misleading tooltip; 尺寸倍率 silent resize reject; Pin has no Unpin), C 2 (intentional disabled hints), ? 1 (neck softness nil-archive mismatch).
- Connection menu: 2 A. Dock menu: none (D).
