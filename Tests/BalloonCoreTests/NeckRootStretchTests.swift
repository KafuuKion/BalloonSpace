// NeckRootStretchTests (reference backend) — retired 2026-12-05.
//
// 颈根边在窗口挤压下的拉伸比守门（决策186 量出、本轨修）。
//
// 决策186 实测：窗口从上把 round 压到主腔面积比 0.95 时，颈根边 λ 顶到引擎兜底
// `maxEdgeStretch = λ_max × 1.5 = 8.71`，远过材料上限 λ_max = 5.81，颈根被撑成喇叭口。
// 根因不是接触修正本身（逐阶段实测，接触前后 λ颈根 10.596 → 10.596，个别边还被压短），
// 而是紧随其后的腔面积零柔度硬约束把被压扁的主腔从颈里挤出去（一个阶段 10.6 → 33.7），
// 而 `projectEdges` 里那条 λ_max 硬帽只扫一遍高斯-赛德尔、只能把违约挪给邻边（33.7 → 16.3），
// 全流程唯一收敛的限幅器只剩 `clampEdgeStretch`，它的上限却是兜底线。
//
// 这条用例守的就是「颈根边不越材料上限」。`SoftBalloon.neckStretchClamp = .off` 时它必红
// （实测 λ 8.71），默认 `.neck` 时绿（实测 5.81）。
//
// The guard moved to the App's construction: on the reference backend the world step throws
// terminal_motion_certificate_budget_exhausted under the window press, a certificate path the App's
// World (.ownedProduction via makeSharedWetReferenceFuture, HANDOFF 2026-12-05 06:50) does not run.
// The same press (main chamber held at 0.95) and the same lambda_max bound on the neck-root edges
// (stations 0 to 4 from the lips) run in ProductionReproTests.prodWindowPressDoesNotStretchNeckRootPastLambdaMax.
