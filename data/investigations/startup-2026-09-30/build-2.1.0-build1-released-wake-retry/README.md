# 2.1.0 build1释放与恢复验收

该复核针对`build/BalloonSpace-2.1.0.app`，BuildInfo revision`cd3feda`，配置并行度上限4。第一次尝试在脚本前置条件处被拒绝：用户设置里的低电量触发偏好为true，但当前实际系统状态是full/idle，脚本要求manual开关关闭且World2 published。该尝试没有写入设置，也不是App回归失败。第二次尝试保留用户的电池与低电量偏好，只按脚本白名单临时设置manual释放触发、恢复并读回原值，最终`passed=true`、`cleanup_errors=[]`，起止于2026-09-30T16:26:42.596Z至16:27:43.006Z。

释放/恢复验收中，ping与metrics共476次观察里，`world2IslandParallelism=4`、`world2Failure=null`、`world2IsolatedPreview=false`各476次；World2在469次观察为`published`，7次处于预期的`not-published`释放窗口；powerLevel为full 160次、released 6次、idle 310次。恢复后world再次published、球数4，控制脚本确认tick由10推进到26、simTime由0.150s推进到0.417s。此读数仅证实恢复后时钟有推进，不是FPS或稳定速度测试。

释放前的实体列表为ID及形状顺序`1 bunny, 2 donut, 3 heart, 4 bunny`；恢复后列表ID保持`1,2,3,4`，released archive与定时写出的wake archive形状顺序相同。settings快照前后逐字段相同，脚本报告差异为空，临时测试设置均已恢复。两份archive的connections均为空，空连接内容保持一致；没有非空连接，因此本轮不覆盖连接实体的恢复行为。脚本明确没有将预测试world文件写回，`world_file_restored=false`；本轮检查的是应用释放写档、恢复发布和后续周期存档，不是将旧档案人工恢复到磁盘。

App启动、测量和quit命令均返回0，quit后精确进程名检查无匹配，测试进程已关闭。该序列未执行用户拖拽或受控气球动作，未验证GUI运动FPS、GPU呈现FPS、实际worker并发数或视觉效果。`world2IslandParallelism=4`只证明该包报告的配置上限为4。

原始`launch-and-shutdown.json`、控制请求与响应`controller/requests.ndjson`、设置及存档快照均保留在本目录。离线复算脚本为`recompute-release-wake.py`，结果为`recomputed-summary.json`。首轮失败和重试结果分开留存，不覆盖首轮原件。
