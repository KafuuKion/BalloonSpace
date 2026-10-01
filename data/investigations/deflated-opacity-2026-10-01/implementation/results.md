# 放气态中心透明度修正与验证

日期：2026-10-01。生产改动仅在BalloonRenderer.swift的顶点shader。中心倍率使用material.z + max(material.y - material.z, 0) * (1 - stretch)，stretch与既有放气态高光共用smoothstep(1.35,3.0,lambda)。不改物理、Notes、快照生产或材质参数，不增加设置及状态阈值。

低拉伸时水晶与珠光的中心遮盖力向现有边缘倍率恢复；哑光、金属和共用shader的窗口辉光/描边/连接线保持原规则。lambda>=3时中心项与旧shader相同。它是局部lambda规则，充气或受压状态中lambda<3的局部也会变化，不能声称所有normal画面逐像素不变。用户alpha继续作用于中心。

原shader5项测试完成，3个方法产生29个预期断言失败，2个兼容性方法通过。原记录器因没有串行XML而报FileNotFoundError；完整XCTest日志显示所有方法和最终套件正常结束、0unexpected，没有崩溃。recovered-summary.json由test_results.py和review_evidence.py核验，保留原execution.json，不重跑成功执行。新shader4路Release测试构建成功，串行Metal14/14通过，复用产物9路纯功能28/28通过，输入前后无漂移。旧与新shader各110帧真实Metal导出，39帧标准拉伸或哑光/金属负控的透明PNG逐字节一致。固定圆形、无图案、水晶、lambda=1的最中心完整覆盖像素alpha由0.623529升至1.0；用户alpha=0.5时由0.313725升至0.576471，用户透明度仍有效。记录及PNG见old-red/、new-green-metal/及pixel-comparison.json。

既有仅读取冻结输入的DeflatedRenderSmoothingInvestigationTests.testFrozenSnapshotsAfterSmoothing另运行1/1通过，全部7种900像素放气图已目检。六种快照所有lambda<1.35，中心恢复为厚实平面颜色，未观察到中心泛白的透明渐变或孔洞填充；treble的lambda范围1.6578至2.9735，沿已有曲线保留高光与中心渐变，孔洞仍打开。这些快照是历史已保存输入，不是本轮新2.x物理模拟。frozen-review的before/after文件名是附加平滑0/6的比较，均使用新shader，不能当作old/new透明度对照；仅after是本轮常规预平滑画面。未做主App体验或新算法性能验收。

总计本轮新shader43项针对性检查通过，0失败、0跳过。run_checks.py旧physics_or_performance_tests=false字段表示没有2.x物理或性能验收，不表示所有旧夹具完全不调用PhysicsWorld：EDR离屏测试使用旧PhysicsWorld静置设置其单球渲染输入，本轮不据此验收其物理行为或恢复EDR实屏调查。新增5项透明度测试与冻结出图均不步进物理世界。

覆盖边界：图案覆盖none/agate/cloud，不包含BalloonDecor贴图叠层的完整产品目检；真实App放气观感仍需用户体验。没有后台App运行、屏幕共享或用户设置/存档写入。EDR超paper white及菜单栏问题按用户要求仍暂停，正式发布仍等待外部性能候选。
