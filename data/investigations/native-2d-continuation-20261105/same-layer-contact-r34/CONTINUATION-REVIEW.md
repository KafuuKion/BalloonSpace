# R35–R42接受原点与同层恢复接续

2026-11-07本轮仍没有可合流的同层恢复修复。生产保持R33 App/R31 Core，World `e8353fff`、Contact `7b4c6c8e`、Soft `44e3142e`。仅本线程为产品写者；最新用户`Sentinel_998e62a53dc48191b926a1da61cda16f`要求本机最多1项，低气量线已安全交接后idle。未新建session、App、UI或权限配置，TextEdit不重试。

## 实际结果与拒用边界

所有接续从同一个R34诊断末态检查点开始，未重播既有靠近/释放场景。每个候选恰好一个新World；R39另有一次明确记录的单步失败因果复现，未作为通过重试。每个候选独立完整Core，未混链接旧新对象。宿主加载的实际dylib身份均按执行记录核对。

| 候选 | 接受正步 | 实际限制或拒绝 | 结论 |
| --- | ---: | --- | --- |
| R35 | 0 | 临时q不是实际Coverage Root；拒绝后宿主再次取终态触发exit−5 | 拒用；此异常保留，不称正常退出 |
| R36 | 2 | 正式Root/history一致，原局部最大穿深增长门仍拒绝真实整体退出 | 拒用 |
| R37 | 4 | 已接受的真实全域材料合法，但人工喉口闭合弦代理为负，冷变换另门拒绝 | 拒用 |
| R38 | 128 | 对齐真实材料域后仍被局部事件/物理接触抵消而卡住 | 拒用；时间接受不是重叠清除 |
| R39 | 0 | QP后重建质量平移破坏新绝对分离行；单步因果捕获显示约0.715mm丢失 | 拒用 |
| R40 | 13 | 恢复计划成为唯一平移所有者后前进；下一次纯binary64平移使既有超cap边再增约3.95e-17m | 拒用；原生零步值检查已确认 |
| R41 | 17 | 四邻ULP网格第18步全触及原cap，不能构造该次请求 | 拒用；纯变换门与整体退出证据分开 |
| R42 | 32 | 不可行的可选搬运保留核准零位移后继续；第33步`reference_current_endpoint_representable_endpoint_contact_unresolved` | 拒用；尚未清除重叠 |

R41的17步、R42的32步均核对：实际接受前q加实际搬运，等于预测原点、history原点和共享接触原点的逐位值；封闭气体mixtures/standardMoles/maxMoles/speciesIDs/links不变。R42末次接受态的数值交叠面积从0.005093105300372257m²降到0.00029593276576068327m²，仍有14处Fraction严格交叉，质心距0.04562960566288552m。面积来自Shapely，只是独立数值指标；严格交叉直接使用记录的IEEE坐标。恢复初始完整嵌套检查点完全相同。拒绝后不再调用终态getter，**没有证明R42同World回滚**；末次接受CP是独立保留的恢复输入。

原始结果：[R41决定](representable-escape-r41/DECISION.json)、[R41几何审计](representable-escape-r41/ANALYSIS.json)、[R42决定与精简系统值](admissible-escape-r42/DECISION.json)、[R42几何审计](admissible-escape-r42/ANALYSIS.json)。完整实际stderr派生的`admissible-escape-r42/DETACHED-REFUSAL.json`为ignored大证据；没有为诊断再跑一个World。

## 已明确的有效局部证据

[旧/新纯变换对照](representable-escape-r41/TRANSFORM-CONTRACT-RESULT.json)使用R37已接受态、准确旧R37与新R41真实Core，0物理正步。实际材料全域合法、人工闭合弦约−2.001e-7m²；旧库准确拒于`contact_provenance_transform_nozzle`，新库真实变换通过，q/history精确平移，v/m逐位不变，实际材料域仍合法。这只验证变换门语义，不为整体候选或App验收背书。旧对照输出的`qHistoryTransportBitsExact:false`表示旧拒绝分支未作该观察，不是宣称其状态已修改。

R42只在原请求与四邻网格均不满足原约束时核准identity，未提交未核准方向、未放松cap/容差/求解预算。仅本步实际相对搬运严格向外的旧重叠pair使用同一绝对质心分离行和终点责任；其他pair、第三体、墙、自接触和完整材料域原门仍在源码中。普通/第三体/墙的额外运行控制因主证据拒绝而**未运行**，不能写成通过。相关准备源保留，下一候选须先满足主证据。

## 剩余阻断与下一只读入口

R42实际拒绝捕获的前三个全局系统均60维、161硬行、coordinateConverged=true，relative KKT约7.87e-10、7.89e-10、1.61e-9，没有Newton失败。QP方向仍被外部body0 edge115/body1 edge45的segment-crossing截到约1.218e-9、1.219e-9、1.230e-9；最终局部61维系统和终点拒绝也保留。需要比较这些**实际方向的有限entry feature**与冻结的接触行及当前终点局部求解责任。不能因此移除事件门、抬预算或把KKT通过当几何通过。本轮未实施下一候选。

R42补丁41001B，SHA256 `0c89bbe91e77e5e3d5054e474314959fdd0cddef5b44e1f4c218b17c9f9fc406`，准确值以[CANDIDATE](admissible-escape-r42/CANDIDATE.json)为准；三个当前候选源identity也在那里。生产前像和候选完整副本保留于该目录`preimage/`、`candidate/`，ignored且父ACTIVE。接入须按精确前像CAS，不覆盖其他人的dirty源码。

[R42/C40组合边界](admissible-escape-r42/COMBINATION-BOUNDARY.json)证实相对稳定C40的三源零fuzz前向及逆向全部原hash恢复，**只限源码上下文**，组合Core构建为0。保留R31归还guard、R33 App profile及122App清单。C46是失败的低气量候选，未应用。低气量owner的最新完整入口在[SINGLE-OWNER-COORDINATION](SINGLE-OWNER-COORDINATION.json)，C40仍是其稳定可恢复基线，C41–C46均不promote。

## 本轮数据及恢复

- 源、补丁、脚本、精简结果与本记录按当前主题保留；完整三源前后像、组合/逆向副本、冻结系统及CP为ignored父ACTIVE恢复输入。
- [CONTINUATION-RAW-MIGRATION](CONTINUATION-RAW-MIGRATION.json)记录25个独有CP、7,932,922逻辑B归入各子题`raw/checkpoints`，同卷no-clobber移动，物理回收0B。冻结RUN-PLAN/RESULT保留旧tmp字符串；当前入口通过[resolve_raw.py](resolve_raw.py)解析，不改冻结字节。
- [CONTINUATION-CACHE-CONSERVATION](CONTINUATION-CACHE-CONSERVATION.json)记录仅自有停止R35–R41缓存的新xz9载体、成员清单、完整独立恢复和原件退役；不重压旧载体。[restore_continuation_cache.py](restore_continuation_cache.py)按精确任务名恢复到不存在的原根，无需重建。
- 当前R42 native/module/host保持热存，当前R31 native、R31/R33签名包及既有335Core/126App恢复值不动。父reservation仍ACTIVE，不因本轮停止而释放其余依赖。
- 最终源CAS、进程结束、空间和storage_check结论见[CONTINUATION-CLOSEOUT](CONTINUATION-CLOSEOUT.json)。同卷移动不产生回收；共享Mac空闲变化不可归因于本线程。

最终结算：45个有界自有组均记录结束，0运行中的编译/World，最终共享锁非阻塞核对可用；除R35实际异常和首次自身链接检查失败外均exit0，两次失败均保留。614文件627,876,514逻辑B/629,215,232分配B原缓存保全后退役，新载体187,918,916逻辑B/201,633,792分配B；保全前后实际可用94,990,430,208→95,417,815,040B，不单独归因物理回收。当前R42热值87文件89,657,670逻辑B/89,849,856分配B，父ACTIVE保留。最终存储检查0错误，三项既有warning为excessive_cache_usage、pending_data_lifecycle、pending_worktree_disposition；检查时可用95,410,778,112B，约88.9GiB。首次新增索引链接缺目标已补齐，首失败与实际复查分别保留，未改检测规则。
