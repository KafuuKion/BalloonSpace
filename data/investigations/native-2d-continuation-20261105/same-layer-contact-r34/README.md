## 2026-11-07 R35–R42接续仍未通过整体恢复

[当前接续结果与恢复](CONTINUATION-REVIEW.md)覆盖R35–R42真实失败。最新R42接受32正步、原点/history/共享接触原点与库存逐位一致，仍14处严格交叉，第33步终点接触拒绝，不合流；生产R33/R31保持。三个QP已收敛而实际外部事件约1.2e-9，需要核对有限entry与机械响应。旧/新真实Core的零物理步对照仅证明人工代理冷变换门与实际材料域不一致，不代替整体通过。本机仅唯一产品主线，低气量C46已安全交接idle，C40为其稳定恢复基线。下方R34原阶段及CLOSEOUT保留历史语义，最新结算见CONTINUATION-CLOSEOUT。

# R34：同层深重叠持续卡住；首个隔离候选拒用

生产保持 **R33 App / R31 Core**，World `e8353fff`。本轮确认真实恢复缺陷，尚未获得可合流修复；没有启动App、UI动作、新会话或TextEdit重试。父reservation继续ACTIVE，不能因本阶段收口释放当前R31原生库、R31/R33签名包或既有回滚值。

## 有界实际证据

从R32保存的松手后同behind检查点续算，未重播靠近/释放。原生R31库和模块身份沿用既有完整构建。恢复后的完整嵌套CP与源完全一致，q/history/v/m也逐位相同。

| 路径 | 新正帧 | 终态严格交叉 | 数值交叠面积 | 结论 |
| --- | ---: | ---: | ---: | --- |
| 当前R31续算 | 96 | 16（起始6） | 0.0050931053 m² | 后段位置逐位不动，最大速度约0.905 m/s，持续重叠 |
| 首个R34隔离候选 | 96 | 12 | 0.0050960656 m² | 再次卡住，最大速度约0.844 m/s，拒用 |

[基线审计](ANALYSIS.json)、[候选审计](CANDIDATE-ANALYSIS.json)对选定帧的IEEE坐标使用Fraction严格交叉判定；Shapely面积只是独立数值指标。两臂初始完整CP均0差异。候选[补丁](R34.patch)只将活动World的wrapped/deep pair搬运递延到最终请求端点，并尝试按实现量搬运history；170.485s隔离原生Core编译通过，随后实际96帧反证证明该改法不够。[拒用决定](CANDIDATE-DECISION.json)优先于“编译通过”，没有产品应用或App构建。

## 已定位的两项相互作用

随后仅从本轮R31卡住的终态执行 **一个新的1/480s子步**。使用库中已有静态opt-in值捕获，事后读取值缓冲，没有注入observer/callback或改Core。一次成功前的两次非阻塞共享锁忙均未启动World；最终正常释放，见[诊断释放](diagnose-stalled-r31/LOCK-RELEASED.json)。

[实际冻结系统审计](diagnose-stalled-r31/ANALYSIS.json)显示三次最终接触求解均为34维、707观察、492硬间隙行，33次坐标迭代后KKT未收敛，系数全0；几何事件fraction=1、限幅前后方向均0。因此这次静止不能归因于event limiter切掉了非零方向。早期pair位置/history搬运仍发生，随后位置被恢复至接受原点，最终接受位置逐位不变，搬运过的history却留在速度重建中；滤波前两体质量均值速度约为相反的0.48m/s。这里的速度是准确阶段值，不冒充整个最终滤波输出。

同一捕获的实际34维field可将既有2mm质量加权整体分离表示到约1.04e-17m误差；其中176个零目标硬行将被该方向违反超过1e-12m。独立[整体位移几何](COARSE-RECOVERY-GEOMETRY.json)也显示，总交叠面积可以下降而多个局部最近法向深度变差。因而不能只移动history更新时机，或把初始重叠中的每个局部深度都当成必须单调的恢复条件。该离线field重建不是另一次QP解或已接受位移。

**剩余修复门：**需要让初始同层重叠的实际恢复方向、完整接触域和最终实现的history搬运共同拥有同一接受状态；保留第三体/墙/自交约束及正常不交叠场景。现有证据不授权删掉所有深pair接触、放宽容差/增加迭代、延迟显式层归还或合流这个失败候选。本轮不再盲编第二完整Core，也不把C40单体轨迹当多体修复。

## 当前低气量接入边界

最新可恢复目标是C40 `29556f65…`，不是已拒绝的C38/C39，也不是后来行为拒用的C41。[174源只读CAS](../r33-c37-integration-review/current-c40/CAS.json)通过；[源码边界审查](../r33-c37-integration-review/current-c40/SOURCE-BOUNDARY-REVIEW.json)保留C31气腔参考、库存/存档和系口生命周期开放门。C40仍约50°保持旋转，原owner继续独立候选。C40的C23接线有单体scope，不能据此关闭本题多体门。R31归还guard和R33 profile必须保留，后续任何World产品修改都需要精确前像合流。

## 数据、进程与恢复

- [过程收尾](PROCESS-CLEANUP.json)：8个构建/测试组正常结束，另有缓存保全工具组正常结束；没有信号、权限拒绝、其他进程终止或待处理UI。共享锁未被本线程继续持有。
- 9个独有CP、2,845,865逻辑B，已同卷无覆盖迁入`raw/checkpoints/{baseline,candidate,diagnostic}`。这是 **0 B物理回收**。[迁移表](RAW-PATH-MIGRATION.json)保留每件hash/mode/nsmtime及原tmp→当前路径；冻结RESULT/RUN-PLAN字节和旧路径不改。当前分析脚本通过[路径解析](resolve_raw.py)读取新位置；[旧tmp显式恢复](restore_previous_tmp.py)只在原目标不存在时复制并核验。
- 自有停止缓存89件、89,791,466逻辑B / 89,980,928文件分配B，已用新`xz -9`载体完整独立恢复、逐件hash/mode/nsmtime验证后退役。载体`raw/r34-cli-cache.tar.xz`为26,905,660B，文件分配27,570,176B；[保全清单](CACHE-CONSERVATION.json)记录精确成员。正常恢复入口为[restore_cli_cache.py](restore_cli_cache.py)，拒绝覆盖现有缓存。未重压旧载体，也未退役R31现用native或父ACTIVE回滚值。
- 原始stdout/stderr、完整状态RESULT及源码前像/候选为ignored可恢复证据；简要结论、补丁、host和分析脚本保持可评审。[最终结算](CLOSEOUT.json)及[存储检查](STORAGE-FINAL.json)记录新范围、实际空闲量与剩余全局警告；共享Mac的空闲差额不归因成隔离物理回收。
