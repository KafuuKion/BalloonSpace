# P3-H跟进：退避后刚体模态保持（Q77）、HD7硬门、Newton批红控登记修正（2026-09-25）

Claude Opus 5.5，worktree分支`claude/v2-p3h-hold-2026-09-25`，基点main `841746b`（含P3-H决策287）。

## 进度（中断后从这里接着做）

- [x] 1 实现：`World.swift`的`WorldRetreatHold`、`WorldRetreatHoldState`、`WorldRetreatHoldTerm`，`WorldRetreatConfiguration.hold`（默认`.standard`，随retreat一起开），`World.retreatHoldTerms`、`addRetreatHoldTerms`，`assemble(hold:)`只在Newton的三处装配打开，段诊断`retreatHolds`、`retreatHoldDissipation`，`ledgerDissipation`在有保持项的段加这一行。参数扫描在`dynamics/scan.log`（round，43条），默认k=250/s、T=1.0s、fadeShare=1.0。
- [x] 2 门：`WorldTests`新增HD7（(a)保持项闭式、精确二次模型、形变模态自由、权重；(b)滑块20/50/80 disc释放，开保持与关保持对照；(c)账本8/16/32/64子步；(d)移动旋转disc遮盖退避保持运动状态），单跑通过；HD2加0拆分判据。保持项在求解后、账本装配前从trial移走（`trial.pieceHolds = []`），不进segmentLedger。
- [x] 3 红控登记修正：R83、R85去掉W33；RN3改点名W1 W14 W15 W50；RA21改点名HD2（W61在上限64下已不走舍入下限收敛，全量里只有W68两次、HD2一次走到；RA21使HD2那一段拆分）。新增RH23至RH29（HD7）。regen：311个diff，231 ok、19重锚、11手工；旧304个中69逐字节相同、230只变hunk行号、5个上下文变而改动行相同（R33、RD31、RX17、RX5、RX9），改动行无变化。
- [ ] 4 补测notes、donut、两只round。
- [ ] 5 受影响红控、四份绿门、旧门逐行对照、全量命令。

下一步：四份绿门（run-green.sh build/world/world-portable/world-dh/world-portable-dh）与compare-green.py；受影响红控单跑（RH23至RH29、RA21、R83、R85、RN3、R33、RD31、RX17、RX5、RX9、点名HD1/H2的RH1、RH3、RH6、RH13、RH14、RH18、RH22），每批不超过5个。
