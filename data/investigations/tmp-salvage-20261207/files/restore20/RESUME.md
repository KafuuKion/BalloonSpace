# restore20 (Opus thread X) — RESUME
Worktree: ~/Documents/Dev/BalloonSpace/data/worktrees/restore20 (branch claude/2d-restore20 from b839e95b).

## Status (14:45): DONE. Commit 0ac7fe6c (test only, no product code change). Not pushed.

## Finding
The on-screen "2 of 20 restored" was no restore: dataroot-2/runtime/product-use/native-ready.json has restore=null,
checkpointBytes=0, simTime=0, startupResetCountOnLaunch=true, startupRequestedBirthCount=3; app-onscreen-3.log has no
"restored"/"checkpoint-restore-fallback-fresh" event. resetCountOnLaunch=true (AppSettings.swift:601; same default in
1.2.2 AppSettings.swift:506; v1 4.1.4.3; USER-REQUIREMENTS item 2 = lifecycle as 1.2.2) => R141OwnedCheckpointStartup.select
(R141OwnedSession.swift:297) returns (url,false) without reading the save; the 3 default births come one per step
(NC7DefaultStartupBirths.attempt). The tester saw 2, then sent add 18 (product-enqueue commands 18 tick 6) -> capped 20.
Bodies 4/7/13 are Donuts (raw births, no placement log line).

## Evidence
- test-new.log: QuitRestoreBalloonCountTests 2/2 + real-checkpoint probe (probe/ZZRestore20RealCheckpointProbe.swift,
  env BALLOON_RESTORE20_CHECKPOINT) restored the real dataroot-2 save 20/20, exact digest, 20 after 30 steps.
- test-final.log: QuitRestore + StartupBirthCheckpoint + OwnedBirthCountSettings 9/9 pass.
- Build cache tbuild deleted (986 MB); input copies deleted (identical to onscreen/dataroot-*).
