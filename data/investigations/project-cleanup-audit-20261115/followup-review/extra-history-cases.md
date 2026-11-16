# 补充历史检索案例

## gate1零步与sweep0.3

目标是处理联合QP把零步误判收敛后的世界冻结。2026-10-30的workflow2轨Z在目标仍有跟踪误差、当前最优为零步时继续迭代，40次上限保持。idle、dragcorner、corner冻结帧分别由158、177、428降为0；在A4 sweep0.3、ROLLBACK=0、GEOM=1及窗口900002的条件下，旧HEAD在1241帧拒绝，单合gate1后1250至1500共251帧世界零位移。球先被移动窗压扁，自接触使gate2步长为0；原记录要求gate1不能单独合入。来源为[原工作记录](~/Documents/Dev/BalloonSpace/data/investigations/external-agent-handover-20261030/external-agent-progress-20261030/PROGRESS.md)第138至154行和保全route-binding「gate1独立修复后冻结」。

后续workflow7的pin.patch只放行舍入级贴合；真实0.1至2mm自交仍阻断，结果及回归见同一原记录第210至215行。它是不同候选。旧工作树HEAD `a060b238e7a52d5ac3fa3eb850464c0a9b30c5a7`映射到`c9d2c17499082f261776d082d2d6b5e864470363`，当时修改还需独立patch，不能把映射commit当作含patch。patch原路径`data/test-data/untracked/h1-continuation-20261030/eval-zerostep/zero-step.patch`，SHA256 `c19cb408eaad17fcf426a5123f9e17addfa9487eaab35a0e19d744abcc9a1d62`，可由preservation helper按原绝对路径与该SHA读取。

## Q82逐顶点与逐三角查询

现有physics路线概览`v2-gas-shared-cavity`记有逐顶点参考反向与逐三角目标偏移，逐尝试leaf尚无直接并列两种参考定义及首反例的专用条目。可增加别名「Q82逐顶点参考」「Q82逐三角目标」「per-vertex material reference」「per-triangle material reference」「局部充盈参考」，并指向`DECISION-REGISTER.md`决策304至305及`local-experiment-lessons.md:19`。现有`v2-q82-nonlinear-flow`、`v2-q82-world2-adapter`、`q82-fast-triangle-root`、`q82-seed-retry-full-cycle`可作为后续相关条目；它们分别讨论气体流、适配、三角求根或完整循环。

待确认：gate1原harness逐帧数据未在本轮恢复；旧工作树HEAD与patch之间的实际应用关系依原工作记录及保全索引，后续如要运行须重新核对。
