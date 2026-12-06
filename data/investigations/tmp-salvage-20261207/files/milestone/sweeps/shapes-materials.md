# Shapes / materials sweep (read-only, 2026-12-06 ~14:00)
Build: scripts/build_app.sh:63-73. SVG profile with BALLOON_SVG_AUTHORING_RUNTIME unset -> build exits 1; "none" -> builds without runtime (warning). Generic profile: no runtime.
Absent runtime UI: graceful. Provider throws provider_unconfigured/provider_binding (CustomShapeAuthoringProvider.swift:91,122,125) -> status text "受信任生成器未配置或已改变。请联系构建提供者，原草稿保留。" (CustomShapeAuthoringUI.swift:44); import/draft save still work; generate button disabled (DraftWizard.swift:121 canGenerate needs authoringService).
Flags: world2AuthoritativeActive stays false on product path (only set in legacy fn 1801/1832/2349) so guard at AppDelegate.swift:3805 passes.

A (works, by code reading, not run): 1 SVG import (DraftLibrary.swift:110, Wizard), 2 drafts open/save/resume/recover source (DraftLibrary:124-130), 3 save-as-new-shape (Wizard:371,540; fork id, "（新形状）" name; on-screen confirm still pending per HANDOFF 2026-12-03), 4 add balloon to world (AppDelegate:3804-3850 -> R141 registerCustomAsset R141OwnedAppRuntime:690; saved in checkpoint via CustomShapeWorldReferences.capture :2234; restore needing originals prompts NSOpenPanel AppDelegate:5241), 8 pattern images + overlay decor wired on product path (contextMenu.resolveDecor AppDelegate:1073; setPatternImages 4587).
B:
- Delete/rename custom shape: no delete UI at all (grep delete/rename in DraftLibrary/AuthoringUI/Wizard/Store: none). Rename only via edit+save (Wizard:359; onSaved AppDelegate:3893 updates names). Changed content of an in-use shape refused with message (AppDelegate:3809) - graceful. => D for delete, A for rename.
- Settings text claims generation works even w/o runtime (SettingsTabs.swift:440; availableInProfile hard true, AuthoringProvider:32). Cosmetic.
- Curve "选择曲线" selection has no consumer (HANDOFF gap 7; MaterialCurveLibraryView:62,157; Editor:53) -> looks effective, is not. B.
- Curve editor gaps still open (08:02 list): 4 absolute-pressure only, no dP view; 5 preview pressure unlinked to app ambient; 6 field text not in form undo; 7 above; 8 closing form clears library undo history; 10 repeated import stacks copies; 11 unreadable library shows "曲线库为空" (misleading). 9 invisible (extra applySettings). User-visible: 4,5,6,7,8,10,11.
C:
- "应用于气球（尚不可用）" always disabled (MaterialCurveLibraryView.swift:664); save(applyToFutureBirths) throws candidateDisabled (MaterialCurveSettingsEditor.swift:35; msg :810). Honest labeling at SettingsTabs.swift:691 and View:29. Curves do not affect balloons.
- Custom-shape neck softness: per-balloon menu locked at 50 for preserved-asset recipe, disabled with note (ContextMenuController.swift:434; OrdinaryMaterialControlPolicy.swift:7-12). materialAvailable (ContextMenuController:401) depends on NC7OrdinaryAppCandidate.selected (profile) ? not verified true for generic build.
- Local inflate/deflate placement pickers disabled on product path (SettingsTabs.swift:284,291,326 + note 293); "颈部充气时序暂不可调节" note SettingsTabs:448.
D: headless-only IPC authoring (AppDelegate:5785); shape delete.
Other placeholder strings: none besides unsupported SVG path/transform messages (Wizard:453-455), Store schema msgs.
