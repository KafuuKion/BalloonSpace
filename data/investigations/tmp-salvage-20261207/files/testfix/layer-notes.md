# layercheck notes (read-only analysis, 2026-12-05)
- All three cases are also withKnownIssue on the reference backend; both backends share PhysicsWorld retreat code (BalloonCore).
- Case 2: all squeeze return paths dwell-gated (RetreatStateMachine.swift:331-346). Return 2 frames after move => entry at frame ~1 (new-window deep cover, PhysicsWorld.swift:4623-4655), dwell already elapsed by frame 21.
- Case 1: App placement births .behind when no normal slot (BalloonStartupPlacement.swift:51-57); explicit centre birth fully covered => covered immediate retreat (PhysicsWorld.swift:4596-4604, 4697). Default maxSqueezeSlider 50 => squeeze 0.5 retreats.
- Case 3: windowLayerCrowding counts only normal or crowded-retreated (PhysicsWorld.swift:6227-6246); covered retreat preferred over crowded (4693-4700).
- Run 2026-12-05: 45 tests / 4 suites passed, 24 known issues (log run1.log). Prod case1 app birth .behind at (0.153,0.113); explicit centre birth normal -> behind. Case2 fails at ProductionReproTests:813 (2-frame behind check), same as reference WorldTests:125. Case3 all three .behind, crowding 0 both modes. Build cache deleted.
