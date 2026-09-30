# Notes长期慢移最小复现与分项观测

2026-10-01只读调查，生产来源HEAD为cd3fedab46f96ce35522527a9b03376cc783a83b。未运行App、编译、测试或物理探针。本页所有新场景均为待执行方案，没有新动态结果。历史裁决摘录见historical-decisions.json，来源内容SHA256见source-manifest.json；当前根因未判定。

## 历史边界

|证据|已证实或否决的内容|对当前调查的限制|
|决策80、97|原「膜与腔面积不相容」诊断被后续多尺度刚度对照纠正；联合面积KKT可行而收益中性|不能继续把旧解释当Notes当前根因|
|决策112、115、118|旧单向空气法向阻力整流转动；推测穿透产生能量泵；喉道目标不可达及反相形变振动|均是1.x具体路径，2.x没有这些逐阶段投影，不能搬旧补丁|
|决策122、145、190、196、204、214与notes-drag-intersection|自碰撞无符号距离、出生窄带压穿、单边解缠不守恒；贴墙150至300mm折叠可交错而自由拖拽干净；旧面积投影会重新造交叉|正常自由拖拽与贴墙折叠必须分开。旧抓取衰减曾让贴墙误差达到304至540mm，不能作为2.x跟手修法|
|Q48及决策129、141的补记|持续载荷下旧previousPositions搬运产生直流假速度；另有轮廓几何近不变但材料顶点沿轮廓流动。四档接触阻尼不能据此解决|必须同时测真实位置差、保存速度及材料点位移，不能只看顶点速度峰值|
|Fable NOTES-A1、A4、A5及发布README|旧近端3mm壳与放气形态冲突；0.5份额「两边相加」解释被推翻；ring gate猜测被试验否决；Y恢复3mm下限让treble0.130881m/s并留2处真交叉而被否决；X默认乳胶厚度0.5412mm与份额1.0，Notes部分静置/交错仍保留|原4/5步环距、壳半径、单边CCD参数不属于当前能量法。此前放宽Notes测试上界及接受交错是旧发布边界，本次授权重新处理|
|决策248、249|1.2.1 build15采用X，Notes交错、部分pair峰速回归按已知限制发行|不能把旧已发行视作当前静置已验收|
|决策259至264及Notes各接触候选README|barrier f5、面积权重f9分解失败；分离求解及距离精度候选仍有完整轨迹stall，零交叉未代表成功|首次拒帧必须保存旧状态与入口，不能将停住或整步未推进当静止|
|决策265、266、268至271|边界积分、删重复膜边、实际惯性与tau=0.04耗散先后进入候选。384帧tau末速度0.051699m/s，平移21.5%、转动29.7%、非刚性48.7%，不是静置通过|短释放、固定支撑、无地面协议不覆盖当前长期落地；不扫tau、不再加全局速度衰减|
|决策280及P3-A README|静摩擦平滑速度1e-4m/s已明定；靠墙round4.6µm/s蠕变，未测更长时间。段起点冻结摩擦帧；自摩擦关闭|Notes带摩擦长期静置未由该批动态覆盖；模型本来允许微滑，不可承诺精确stick|
|Q82及9/27裁决305、307|放弃多气室网络，保留共享腔和实验局部充盈；Notes连接区域细序有用户裁决，逐三角参考0.025仅研发警戒，ω0.5继续观察|外形左右两头不能称两独立物理腔。Q82参考改变导致的动态不得混入普通均匀充盈基线|

来源范围包括9/27及以前上述相关裁决、Fable三轮与复跑、固定支撑/自由拖拽及Notes接触候选的重复失败记录。不是旧所有工程任务的通读证明；没有把肩部美术、选中辉光或液体渲染错误列成慢移因果证据。

## 当前生产已确认事实

当前Resources/meshes/notes.balloonmesh只有1个blob腔、96个边界vertex、258个interior.triangles。历史178粒子夹具和不同资产中的三角351不能直接当当前粒子编号。当前World2ProductProbe以normal材料参考、三角面、单knot距离行、dampingRate=0和materialRelaxationTime=0.04构造真实Kernel；需要同时留源码与实际资产hash，不能只标Notes名字。

World2FixedScene把产品摩擦滑块映射到WorldConfiguration，sleep默认由App设置启用。World.inertialTarget实际用weightRatio或逐粒子gas.weightRatios形成重力预测；惯性质量不等于重力重量，审计不得直接用Σm*g代替真实重量力。Kernel.makeGlobalEnergySystem含M/h²惯性、二次空气及边界阻力、compression材料、共享面积、自接触等完整gradient；World.assemble再加入外部/球间/地面接触、摩擦及连接。baseGradient仅是稀疏表示的一部分，不能用它代替完整合力。

P3ContactMath.SmoothCoulomb在s=0的f1=0；小滑移斜率为2|s|/epsilon-(|s|/epsilon)²，epsilon=v_eps*h，v_eps=1e-4m/s。因此单个固定法向载荷N、恒切向载荷T且0<T<mu*N时，理想准静态平衡需非零速度v=v_eps*(1-sqrt(1-T/(mu*N)))，而非零速度stick。它可以解释某些微滑移，但本次Notes的T/N、接触身份和速度尚无观测，不能先判根因。

World.commitSleep已有converged、未blocked、全部顶点速度及真实位移/h≤1e-4m/s、持续时长的成组门，睡眠后显式清速度并记sleepKineticLoss。该速度上限与摩擦平滑速度相同，睡眠能掩盖慢移的继续发展；不能以睡眠后归零证明原力平衡正确，也不应未经观测更改这套用户既有策略。

## 最小场景与逐层执行

第0层只在解除冻结后准备真实生产Scene/World离屏探针，serial cap1，保留当前所有能量、64outer cap、拆段、摩擦、精度及停止合同；环境VECLIB_MAXIMUM_THREADS=1。使用当前真实Notes资产和生产makeKernel入口，不替换为两个圆或旧XPBD。记录实际PhysicsSettings、WorldConfiguration、h、资产和二进制hash。固定每帧realElapsed=1/60、maxSubsteps=4，按实际advancedTime标时间，所有取样按接受piece的h计算，不按墙钟假设推进。

最小三例：N0零重力、无障碍、normal初态、零速度、无输入；N1同初态落在静止水平地面，以实际产品重力、摩擦与阻力静置；N2复用N1同一接受检查点，离墙瓣朝近墙瓣按旧实际协议0.30m/s、150mm移动，保持2s、结束，继续静置。N2必须由真实grabBegin/move/end生产手势，而不是额外fixed支持或直接覆写节点。墙为静止真实World边界，抓取位置按当前normal头部几何自动选择并存point/vertex，不能继承旧编号。若最小N1已复现慢移，先诊断N1，不展开N2或全参数矩阵。

每例先最多2s模拟时间的工作量预检，估算当前每piece成本后才扩到10s和30s。最长轨迹只能在前级无拒帧或首次失败已完整留档时决定，首stop/cross/invert立即结束。不能一开始执行几十秒压力夹具，也不能由2s无慢移判长期通过。Notes首复现后只加同样输入round控制；旧Fable的a落地、b窗口50%压后移开、c沿地板拖300mm作为有证据的次级场景，尚不首发三例全跑。

第1层观察现有sleep启用和sleep状态。为诊断微滑机制，可以由data探针复制接受World检查点，仅关闭该复制World的既有sleep策略再推进相同输入，明确标为诊断对照，不写用户设置、不改生产默认。此对照用于区分「被睡眠截断」与「真实动力学静止」，不把关闭sleep轨迹当产品验收。若有实际气体/局部充盈/退避blocked，按原因记录，不强迫它睡眠。

第2层才做有限因果对照：同检查点、相同初速度分别用产品h与h/2推进同一模拟时间；以及保持真实初态、仅在data复制World将摩擦系数设0或v_eps减半。每个变量独立、最多一条控制，不同时改刚度、质量、阻尼、cap或接触定义。目的是检验速度随v_eps缩放或随h收敛，绝不将诊断参数采纳为修复。

## 精确数据与判别

每个接受piece增量NDJSON：time/h、x0/x1/v0/v1/inverseMasses、actual y、gas及材料参考摘要、contact pair状态、sleep与blocked原因、stopReason/outer数/split、完整g及Newton correction、线性残差、能量账本各输入/耗散、所有活动接触间隙/法向/法向力、冻结摩擦t/lambda/coefficients、s/epsilon与切向力。每模拟0.25s留完整粒子检查点，第一异常/拒帧保存完整入口及返回状态；不得将NaN转0，使用null与nonfinite标记。

计算真实mass centroid、质量加权平移速度、关于它的角动量/转速、去平移旋转后的形变RMS及shape Hausdorff距离。左右head的几何分组按normal材料位置选择并冻结粒子集合，保存显式IDs；分别量head centroid、面积、杆梁弯曲、head相对位移。不把两组当两腔，不额外施两份面积约束。轮廓位置近恒定但同编号材料点持续切向运动，应分类为网格流动；两头面积/相对位置变化则是非刚性松弛，不能等同整球漂移。

对每项梯度取真实力F=-g，按body累计ΣF及Σ(x-C)×F；内部项的局部峰力可以很大而总合力很小，不能用「残差大」直接认定其推动质心。分项包括惯性、材料、共享压强、self contact、drag/material damping、ground/window/body contact、friction、hand/connection及retreat。用完整系统Σg和完整Newton驻点误差核对分项和；动力学另核对(P1-P0)/h与实际外力+内力+耗散力。禁止只看baseGradient或不含接触横向梯度的法向代理。

|假说|可证伪观测|
|数值非零合力/力矩或未真正解到驻点|无外力N0仍有持久P/L增长、内部项ΣF/torque异常、full g残差解释运动；h细化后漂移显著下降。若项和闭合且预测符合真实载荷，则不支持此解释|
|残余内应力驱动可耗散形变|N0或释放后两head/梁RMS继续变，机械能下降且内部净力近0；平移/转动分量与外接触转化可另解释。只有局部大应力、而几何与能量不变，不足以支持|
|平滑静摩擦固有蠕变|主要是接触切向滑移，0<T/(mu*N)<1且速度在v_eps尺度，与上述解析平衡或多帧完整受力相符，v_eps减半近等比减速。若无摩擦/无载荷仍同速、或非刚性变化主导，则不能用此解释|
|动摩擦或新接触没有本段摩擦|abs(s)>=epsilon、frame缺失/首次admission或法向冻结偏差，与运动时序吻合；须用段前真实frame验证，不刷新帧假造static合同|
|左右头几何松弛及接触形态交换|相对head位置/面积、梁曲率显著变化且角/平移不能消去；无gas输入时一共享腔仍可局部变形。若完全刚体运动，则该解释被排除|

新漂移检测只报告累计质心、角度、形变及0.25s窗口斜率，并给屏幕points换算。暂不发明静置通过阈值，不把0.1mm或速度死区偷写成物理门。有限轨迹只报告该时长，真实产品长期观感须在2.1发行完成后单独验收。

## 最小诊断代码落点

Kernel.swift:globalInertialTarget/makeGlobalEnergySystem、frozenStrainRateComponents、共享面积与self lowRank行；World.swift:inertialTarget(9032附近)、assemble(3297附近)、solveIsland(3538附近)/outerConvergence、advanceSegment接受速度回算(6337附近)、frictionFrames(7776)、islandFrictionRows(7901)、addFriction(8009)、commitSleep(5535)。P3ContactMath.swift:SmoothCoulomb与FrictionRow.evaluate。World2ProductProbe.swift:真实资产makeKernel(410附近)，World2FixedScene.swift:产品配置及grab映射。

先用data-only探针与现有内部装配函数在复制World上读项。现有完整gradient可读，但同一次assemble的逐项gradient尚无完整统一公开接口；若需精确分项，不在本轮改生产，也不以重建不同位置的系统替代原件。待解冻后可提交一个只在诊断开关启用时捕获各现有累加边界差分的最小观测补丁，源操作次序保持、不缓存/修改objective。完整力与账本仍由原生产路径计算，观测额外数组不进入普通运行。

修复应由首次可重复异常决定。加速度/速度死区、强制锁点、Notes特判、关闭self contact、旧grab力衰减、提高容差或commitAtCap均不作为候选前提。若最终仅证实平滑摩擦固有creep，精确静摩擦属于物理模型合同变更，应独立设计静止约束与可逆解锁并验证微小拖拽，不得靠任意速度帽假装数值修复。
