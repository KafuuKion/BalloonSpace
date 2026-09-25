# P3-H跟进：退避后刚体模态保持（Q77）、HD7硬门、Newton批红控登记修正（2026-09-25）

Claude Opus 5.5，worktree分支`claude/v2-p3h-hold-2026-09-25`，基点main `841746b`（含P3-H决策287）。

## 进度（中断后从这里接着做）

- [x] 1 实现：`World.swift`的`WorldRetreatHold`、`WorldRetreatHoldState`、`WorldRetreatHoldTerm`，`WorldRetreatConfiguration.hold`（默认`.standard`，随retreat一起开），`World.retreatHoldTerms`、`addRetreatHoldTerms`，`assemble(hold:)`只在Newton的三处装配打开，段诊断`retreatHolds`、`retreatHoldDissipation`，`ledgerDissipation`在有保持项的段加这一行。参数扫描在`dynamics/scan.log`（round，43条），默认k=250/s、T=1.0s、fadeShare=1.0。
- [ ] 2 门：HD7（disc，WorldTests）与账本、对照；HD1至HD6复跑。
- [ ] 3 红控登记修正：RA21、R83、R85、RN3。
- [ ] 4 补测notes、donut、两只round。
- [ ] 5 受影响红控、四份绿门、旧门逐行对照、全量命令。

下一步：把WorldTests里临时的`ZP`探针（`testZPHoldProbe`、`holdRelease`）改成HD7门并加红控。
