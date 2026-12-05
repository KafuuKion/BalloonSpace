// NozzleSqueezeTests (reference backend) — retired 2026-12-05.
//
// 气嘴在挤压与边界接触下的三条守门（需求方 1.1.0 实机第 2、3、10 条）。
//
// 三条的改前读数（同一套工装、`scripts/dev/neck_contact_main.swift --knot` / `--corner` 复现）：
// - 结口宽跟着被撑开的颈根一起涨：round 从上压到主腔面积比 0.90 时 **+459%**（15.6 → 87.4 mm）。
// - 结口之后那一小片跟着鼓：同一档结后四边形面积 **+490%**，heart 更是 +1560%。
//   三条边（结→唇两条与唇边）的长度不得超过关键形态给的上限；只封顶不封下限，这一片仍可整体平移、
//   绕结口转、被压弯——需求方要的「不膨胀，仅仅是软的」。
// - 气嘴顶在墙上自激扭动：round 气嘴朝左贴左墙静置 15 s，气嘴尖相对球心峰峰值 **138 mm**、
//   颈轴角扫过 **358.8°**、整球转角峰峰值 47.3°、7 帧一个周期；根因是决策123 的翻转兜底
//   （`unfoldInvertedRegions`）每帧按刚体拟合把被压扁的气嘴从墙里顶出来，接触再把它压回去。
//
// All three guards moved to the App's construction (known-issue review,
// docs/reviews/known-issues-20261205.md). On the reference backend the moving-window press throws
// terminal_motion_certificate_budget_exhausted or unsupported_moving_window, and the wall fixture throws
// terminal_motion_certificate_budget_exhausted, paths the App's World (.ownedProduction via
// makeSharedWetReferenceFuture, HANDOFF 2026-12-05 06:50) does not run. The same scenarios and bounds run in
// ProductionReproTests.prodKnotWidthDoesNotFollowFlaredNeckRoot (+40 % knot width at 0.90),
// ProductionReproTests.prodBeyondKnotEdgesDoNotStretchUnderSqueeze (heart, 1.10 x keyframe cap) and
// ProductionReproTests.prodNozzleAgainstWallDoesNotOscillate (round against the left wall).
