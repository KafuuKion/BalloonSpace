// DeflatedIdleStabilityTests (reference backend) — retired 2026-12-05.
//
// 放气态静置颤动门禁：固定seed7，标准240帧，toEmpty480帧，再静置600帧。
// 只断言去刚体形变速度与形变位移二阶差，不钉面积或λ。
//
// 对应需求方的C2：treble、notes用toEmpty放气后无任何输入仍持续形变颤动。
// 真因是目标冲突：自碰撞屏障的接触间距目标（决策122 的环距壳，近端3 mm、远端16 mm）
// 大过放气态形状目标在同一处的间距，接触每子步把顶点推开、面积与形状匹配再压回，形成不衰减的极限环。
// 修法见`ContactSolver.selfGoalGapBound`（改前实测treble 0.101622 m/s／0.00201392 m，
// notes 0.0456809 m/s／0.00142993 m）。
//
// 「放气再充气之后必须完全恢复」（2026-09-19 第二轮加）守的是：充气过渡时两段膜互相扫过形成的交叉
// 再也拆不掉，球永久卡在自交位形上。`ContactSolver` 第一轮修法（cfb9f06）下 notes 落到 2 处永久真自交、
// 面积比 0.9933、末 600 帧形变速度 RMS 0.807 m/s；原始输出
// `data/investigations/deflated-idle-vibration/fable-release/raw/b3-pen-f7-{before,after}.txt`。
//
// Both guards moved to the App's construction (known-issue review, docs/reviews/known-issues-20261205.md):
// on the reference backend the world step throws terminal_motion_certificate_budget_exhausted while the
// deflated balloon idles, a certificate path the App's World (.ownedProduction via
// makeSharedWetReferenceFuture, HANDOFF 2026-12-05 06:50) does not run. The same scenarios and bounds run in
// ProductionReproTests.prodDeflatedIdleStability (0.002 m/s, 0.0001 m) and
// ProductionReproTests.prodDeflatedReinflateRecovery (no true self-intersection, chamber area ratio >= 0.999,
// idle deformation velocity). The BALLOON_C2_DISABLE_FIX=1 red/green hook (it set
// ContactSolver.selfGoalGapBound = false for this suite) went with the reference suite.
