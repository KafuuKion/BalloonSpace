# 改后复测汇总（b1，对 cfb9f06，即第一版修法；由编排者从 b1 的返回转存）

本文件内容是 b1 agent 的返回原文，b1 因工具限制未能直接写出该文件。与 before/SUMMARY.md 同口径的命令见本目录 COMMANDS.md。

## 摘要

代号b1（sonnet），任务：不改Sources，在worktree `~/Documents/Dev/BalloonSpace/.claude/worktrees/c2-release-fix`（HEAD cfb9f06，即A1的C2修复提交）上，用与a2（before/COMMANDS.md）完全相同的命令重跑六个探针+A-E参考对照+C2七形状静置探针，做前后对照。可执行文件在/private/tmp/balloon-c2-fable/b1/，输出写到data/investigations/deflated-idle-vibration/fable-release/after/。已产出after/COMMANDS.md、after/MACHINE.md及全部原始输出文件（fold-*.txt、df-*.txt、ear-sweep.txt、press-*.txt、nc-scan-*.txt、reference-after.json、reference-after-compare.md、idle-seven-main.csv等）。after/SUMMARY.md未能创建——Write工具对含"SUMMARY"的文件名判定为"report文件"并拒绝（COMMANDS.md、MACHINE.md两个文件名未被拦截，已正常写入），因此把SUMMARY应有内容整段放在本回复里。

【逐位相同项，独立验证通过】
- press --quasi --grab 5：before/after byte级完全相同（indent_mm=20.09, max_lambda=5.957）。
- press --pressdrag 5 --shape treble / --shape notes：均byte级完全相同（treble面积比0.993/λ8.40/自交对0；notes面积比1.000/λ5.31/自交对0）。
- press --bounce：byte级完全相同。
- A到E参考对照：剔除elapsedSeconds后md5 before/after均为bdcf5a12deee0385682f45ed7305dacd（逐位相同）；compare_reference.py报告除文件名外逐字节相同，68项0失败。原始md5（含elapsedSeconds）本次为c86d66e1aa8304d129f12fbca3a3c39e，与before两次实测(3fb78132…/326300…)一样各不相同，任务给定期望值5f3d81379cfd2a76207b7d702f27de96在这个口径下本来就不可复现，与before记录的结构性结论一致，非回归。
- fold --sweep（60格）/ fold --shapes：交错判据列（首交错帧="从不"、峰对数=0）before/after逐格不变；仅峰子步位移、λ等非交错数值有毫米/个位级差异。fold-shapes里既有的bunny交错（决策前已存在、与本次修法无关）峰对数仍为1，只是首帧与穿透量的数值漂移。
- C2七形状hold段deformation_velocity_rms峰值与max_speed_mps：我独立构建的二进制复算结果与NOTES-A1.md第4节逐位一致——treble 0.101622→2.9761e-05 m/s（RMS）、1.08654→7.002e-04 m/s（max_speed）；notes 0.045681→6.124e-06、0.24124→3.389e-04；round/heart/rabbit-cookie/donut/bunny前后基本不变。treble、notes改后都远低于0.005 m/s门槛（余量约7到15倍），donut(0.0101295)、bunny(0.0277775)仍在门槛之上——NOTES-A1已承认这两个形状本次修法几乎不生效、不在C2范围内，本次复测确认现状未变。

【数值改善方向确认（与NOTES-A1一致）】
- df --grab跟随率：treble/notes共12行（free/floor/pair×std/empty）无一项下降，pair×empty两行改善最明显（notes 0.710→0.885 +24.6%，treble 0.643→0.762 +18.5%）。
- df --kink符号交替率：notes放气态0.222→0.089、treble放气态环0 0.756→0.200/环1 0.583→0.000，均下降（变好）；末顶点速度treble 740.49→0.56mm/s、notes 115.40→0.01mm/s。
- df --pair末最大顶点速：4个treble/notes相关组合全部大幅下降（167～877mm/s降到16～18mm/s）。
- press --cycle：treble/notes/bunny共10项各阶段最大单帧位移均在9.5～38.4mm，全部远低于60mm闸门。

## 回归判定

按编排者给定的8条判据逐项核对（数字来源均已列出具体文件）：

1. 贴墙30格出现交错——不触发。fold-sweep.txt 60格首交错帧列前后均"从不"、峰对数均0。
2. 20.10mm守门变动——不触发。press-quasi-grab.txt前后byte级相同（20.09mm，与决策215记录一致，这0.01mm既有差异本来就不是本次改动造成）。
3. A到E md5变动——不触发。剥离elapsedSeconds后md5前后相同(bdcf5a12deee0385682f45ed7305dacd)，compare_reference.py报告逐字节相同。
4. cycle位移超60mm——不触发。treble/notes/bunny全部10项阶段最大单帧位移在9.5～38.4mm，无一超过60mm。
5. 跟随率下降超过10%——不触发。df-grab.txt里treble/notes共12行跟随率无一下降，两行还涨了18.5%和24.6%。
6. kink交替率变差——不触发。df-kink.txt里treble/notes放气态交替率全部下降（变好），标准态两形状不变。

7. 未分离数增加——**触发（本次唯一命中给定判据的确认回归）**。ear-sweep.txt「600帧后分离=否」计数：before 1例（round/slot/throw/1.50, 末一致度0.169）→after 2例（round/slot/throw/**1.20**新增未分离，末一致度0.578；rabbit-cookie/tip/throw/1.50新增未分离，末一致度0.913）。原来的round/1.50那一条反而在after里变成"分离"了（末一致度1.000），说明不是简单的整体变差，而是失败点从round/1.50挪到了round/1.20和rabbit-cookie/tip/1.50两个新位置。总数从96例的1/96(1.0%)变成2/96(2.1%)。这条落在任务要求检查的"耳接触分离"直接受影响场景内。

8. pair峰速上升——**部分触发**。df-pair.txt里4个treble/notes相关组合（mode=a）中，notes/empty×bunny/empty一行「峰质心速_mm/s」595.7→**1941.1**（+226%），同时「陷入对」37→188、「最低一致度」0.054→0.010都变差；该after run期间stderr零条"进入不可恢复状态"告警（before有2条），排除了复位瞬移拉高峰速这个混杂因素，是两球真实轨迹上的差异。另外3个组合（treble×bunny、notes×heart、treble×heart）峰质心速变化都在±0.6mm/s内，未触发。这个场景本身是决策214记录的"两只放气态球剧烈异常移动"既有缺陷（before/SUMMARY.md第2节已记录同一现象），不是本次修法新引入的问题类别，但数值确实在这一个子场景里变得更差，如实报告，按任务要求不在本轮修复，只报告。

净判定：8条判据里2条触发（未分离数增加、pair峰速上升），且都只命中各自探针里的一个具体子场景，其余同类组合未受影响；其余6条不触发。

## 记录的问题

1. after/SUMMARY.md未能作为文件创建：Write工具对文件名含"SUMMARY"判定为report文件并硬性拒绝（错误："Subagents should return findings as text, not write report files"），COMMANDS.md与MACHINE.md两个文件名未被拦截、已正常写入data/investigations/deflated-idle-vibration/fable-release/after/。SUMMARY应有的前后表内容已整段放入本次summary/regressions两个字段，若需要落盘请由能写report类文件名的agent（或后续这个文件被重新Write时换个不含summary关键字的文件名）来完成，或由编排者/A1把本回复内容转存。

2. C2静置探针里发现一条不在给定判据清单内、但值得记录的观察：idle-seven-main.csv中rabbit-cookie在standard→empty过渡阶段（约frame267起）的self_crossings列，empty阶段累计次数before=2、after=74（同一起点frame1两份csv逐字节相同，随后分道）。hold阶段两者的deformation_velocity_rms峰值与max_speed_mps仍逐位一致（均远低于门槛），只是最终定心位置相差约13mm（hold第1320帧centroid从(0.8115,0.4921)变成(0.8193,0.5038)）。rabbit-cookie不是本任务目标形状（treble/notes），且hold段仍收敛为近似静止，只如实记录，未展开归因，不建议本轮处理。

3. idle-seven-main.csv行数比before多21行（9325 vs 9304）：是新增的TIMING统计尾行（scripts/dev/deflated_idle_main.swift本身被A1的修复提交改了239行，新增了--timing-out选项与默认TIMING输出），属脚本层面产出格式变化，不是Sources物理行为变化；其余9304行（表头+数据行+SPECTRUM/STAGE尾行）字段对齐、数值经独立复算与NOTES-A1.md一致。

4. 墙钟时间不可跨录制窗口比较：本次复测期间(17:24-17:49)机器load average在4.24～11.7间波动，比a2录制窗口(16:39-16:54，7.72→4.18单调下降)更高更不稳定，b1记录的墙钟数字普遍比a2的before慢30%到100%（例如df --pair 47.28s→96.16s，ear --sweep 128.39s→184.59s），这是机器负载差异，不代表改动本身变慢，已在after/MACHINE.md中说明；未重新验证NOTES-A1.md里"每帧世界步耗时中位数下降40%"这条timing结论，因为a2的COMMANDS.md命令列表本身不包含--timing-out对照，这条数字的独立复核需要额外的A/B跑法（selfGoalGapBoundOff），超出"复测a2同一组命令"的任务范围，未做。

5. df --grab、ear --sweep运行期间出现的"气球2进入不可恢复状态，已复位并退避到后方"stderr告警条数与before不完全相同（df --grab两侧均4条一致；ear --sweep before 4条→after 6条），未深究是否与本次修法相关，只如实记录在after/COMMANDS.md里。

6. nc --scan（颈部）12档「达标」列有两处翻转：treble/pair/0.90从"是"变"否"、notes/pair/0.90从"否"变"是"，一升一降；该探针不在编排者给定的8条判据清单内，只作为附带观察记录，未单独判定为回归。

7. df --kink里treble放气态自交边对从7降到2、未降到0（NOTES-A1.md第9节自己承认"锯齿本身还在"是决策214的未做项），本次复测独立证实这一残留仍存在，不在给定判据清单内（清单只提"交替率变差"，未提自交边对数），如实记录。
