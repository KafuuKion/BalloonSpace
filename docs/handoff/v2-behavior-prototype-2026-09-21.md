# 2.x行为短原型阶段记录

日期：2026-09-21。本记录汇总`data/investigations/rehaul-2026-09/behavior-prototype/`的真实资产短预检及第三候选的已完成有限验证。它不是产品验收、全量测试或出包记录。当前正式产品仍为1.2.2，`Sources`未改。

## 已证实的结果

首候选保留legacy未拉伸边长，以资产面积作为面积目标。在12个短场景中8个失败，不能作为2.x行为候选。该结果的输入、指标、失败门和逐帧产物见行为原型README及其`results/`。

normal真实边长诊断是隔离原因的反事实实验：只把膜和颈的距离约束静息长度改为normal真实边长，其他输入与固定预算不变。round与treble的normal无重力60步均为0新增真交叉，去刚体形变RMS峰值分别为0.170mm和0.298mm。该结果支持「首候选normal漂移及treble首步交叉主要由legacy未拉伸边长预应力触发」这一有限结论，不表示normal是静力平衡，也不表示充放气、拖拽、回弹或产品行为通过。

随后normal-slack候选将膜和颈改为只抗拉，结口保留双向弹性，并使fill从0平滑激活角刚度。normal静止按候选定义成立，round由normal充至fill0.6的短段出现颈轴长和根宽变化。treble在0.133s、fill0.553333发生2个孔环真交叉，孔面积已缩至初始的6.17%，轨迹以`invalidTopology`停止。该候选不合格，不能用孔径帽或孔专用补丁掩盖该失败。

## candidate-local-shape的已完成短预检

第三候选以真实资产局部二维剪切形态行替代angle行。每个三角形取`F=Ds*inverse(Dm)`，令`C1=(|f1|²-|f2|²)/2`、`C2=f1·f2`，能量为`U=mu2D*A0*(C1²+C2²)/2`，对应柔度`alpha=1/(mu2D*A0)`，其中`mu2D=membraneEA/sqrt(normalNetArea)`。推导上，刚体运动与一致缩放为零能，局部截面变形有恢复力。膜使用normal可编辑无应力参考和单向抗拉，它不是对真实乳胶预应力或材料参数的标定；fill平滑激活形态项，原边张力和面积约束保持。

真实资产网格直接进入候选：round为324节点、550三角形，treble为382节点、620三角形。原渲染节点提升为独立物理粒子，MVC仅用于初始化，不在每步硬插值。总乳胶质量0.0028kg按normal三角面积分配给全部节点。每个三角形必须满足`detF>0`，反向或退化立即视为失败；当前没有连续防翻转保障。粒子数、质量分布和约束行数都已改变，因此不把它称为单因子实验或与前两候选宣称同计算量。

4条预检均已跑完，未出现边界真交叉或三角形反向。normal静置的round与treble边界RMS接近机器精度，这是参考定义成立的结果。normal到fill0.6共30步时，round的颈轴长为4.245到4.459mm、root宽为11.531到11.736mm、lip宽为11.327到11.501mm，最小三角面积比为0.810；treble孔面积为0.000705935到0.000733907m²，增加3.96%，颈轴长为7.207到8.012mm、root宽为7.994到8.419mm、lip宽为12.268到12.715mm，最小面积比为0.843。内核数学测试为17/17，故意错梯度负向控制为16/17，适配与指标检查为11/11。

## 放空启动诊断与共同X(fill)研究阶段

`f05c206`确认首坏的全局面积行会把50到60mm位移集中到最低质量的neck和knot，内点只移动0.002到0.005mm。三份失败候选`e3462d0`、`4b665f5`与`1472e7e`均未过门。共同参考几何Kernel`134b37a`通过23/23及真实红绿。

共同X(fill)只作为body实验：每个三角的Dm和目标面积来自同一X，shape系数`mu*a_ref(fill)`抵消几何缩放，边的rest长度和局部面积权重固定为normal。它不搬实际顶点，也不把颈部的用户门改成参考形态动画。normal-Dm同面积曲线的对照中treble仍有1交叉，共同X首步两形状均无failure。

扩展实际49秒的12条轨迹中7条运行到末帧、5条失败。treble充气在第3帧出现3交叉，4条ground相关轨迹均失败：round为边界交叉，treble为0.716到1.381mm穿透。round与treble的static-max虽运行到末帧，仍分别欠目标面积0.00100017和0.00164870m²，边界去刚体形变峰值为3.391和8.724mm，不能写作静态形态通过。2条normal初态、无重力、无ground的固定对侧拖拽均运行165帧，非刚性边界形变峰值为round2.608mm、treble1.731mm，松手后速度与形变峰值均下降。它们只支持隔离条件下有局部形变和衰减，整体行为仍不通过。

共同X首步成本为round58.06ms、treble39.89ms；扩展场景完成子步中位约15.15到19.68ms，p99最高37.15ms。该成本当前不适合产品。它来自既有`candidate-local-shape/environment.txt`所记Apple M5、arm64、macOS26.5.1上的`swiftc -warnings-as-errors -O`短原型测量，不是正式产品benchmark，不能外推应用CPU%，也不在失败轨迹间假设同一完成工作量。下一同步步同时改变求解器并减少逐行几何工作，尚未量到加速。最终Kernel定向测试23/23通过。原始适配、逐帧结果和反例由`codex/v2-startup-diagnosis`的`39fbe9f`归档至本调查目录。

## candidate-local-shape的历史失败边界

该历史候选扩大后的12场景仅4条跑完、8条以`invalidTopology`失败。完整循环在无接触条件下从deflated首步即出现三角形反向和边界交叉。几何失败检查正确记录了失败，但不表示模型已经解决，也不能把失败一概归因于缺自接触、CCD或连续防翻转。启动期充盈驱动力、低fill形态刚度、内部独立粒子的响应和积分方式之间的原因当时尚未隔离。该候选不构成2.x通过，也不能归结为只剩调参数。

两条对侧固定、无地面的normal拖拽加松手已完成：均为20mm拖拽、165步、0边界真交叉、0三角反向。round和treble的去刚体边界形变峰值分别为3.398mm和3.129mm；松手前后0.25s速度均值分别为0.02096到0.007652m/s、0.01941到0.005085m/s，同窗形变峰值分别为3.398到2.007、3.129到1.120mm。这只证明隔离条件下存在局部形变与松手后衰减，不构成完整手感或产品验收。预检子步成本中位275.0us、p99为481.5us，来自Apple M5、arm64、macOS26.5.1上的`swiftc -warnings-as-errors -O`构建，原始环境输出见`candidate-local-shape/environment.txt`。本批结束后补录环境，运行期间未采样负载，因此不声称空载或正式产品benchmark；上一候选为105.0us和153.0us，但粒子和约束行数不同，不能外推应用CPU或解释为同工作量回归。

短预检预计为秒级，不触发长跑交接；若后续预计≥1小时，按开发指引2.7由需求方运行一行bash，结果增量保存并以任务标识、commit、时间和输出路径回溯。未运行全量测试，未出包，未改`Sources`。

## 可回溯记录

- 基线与场景定义：`data/investigations/rehaul-2026-09/behavior-prototype/README.md`
- normal单因子诊断：`data/investigations/rehaul-2026-09/behavior-prototype/diagnostics-normal-rest/README.md`，前置commit`651bf518d8ba5484fb645b6aa6e879c52c604cd8`
- normal-slack短预检：`data/investigations/rehaul-2026-09/behavior-prototype/candidate-normal-slack/README.md`，前置commit`2d1cbf1b9dca3adaf55c9e2d52def230d2be4610`，留档commit`16a8564`
- 最终归档来源：`codex/v2-behavior-probe`的commit`a6174f6`；本仓库保留的原始目录为`data/investigations/rehaul-2026-09/behavior-prototype/`，其中旧成本口径证据为`data/archives/behavior-prototype/results-pre-cost-fix-2026-09-21/`。

## 决策257的同步材料步研究

共同X和材料能量不变时，同一步Gauss-Newton加Accelerate稀疏Cholesky使原treble充气f3交叉反例在localCells中消失。固定结构与符号分析仅在单次step内复用，3帧状态逐值未变；outer CPU约减半，但单次wall只降低4.64%，不能声称帧成本减半。严格Phi下降的原10条有4次晚期stalled；停止诊断以极小5.37e-12m修正复现找不到严格下降，但诊断代码改变舍入分支，不能冒称原4点逐值复现。停止精度改为未限步max自由粒子修正<=1e-7m且整步几何可行，仍施加微小更新，避免低速漂浮被截停；最后一步不声称浮点Phi严格单调。最终31/31及各次真实红绿证据已留档，localCells10/10运行到末帧，0stalled、0failure、0cross、0invert，整体行为仍未验收。M5上的`swiftc -O`短原型子步中位1.445到4.950ms、p99最高12.335ms，不能外推应用CPU。

sharedCavity将cell面积能量替为一份净面积`U`，以稀疏K加rank-one求解，不是叠加两份气压。round首3帧正常；treblef2出现2组outer body凹口严格交叉，0材料反向，前帧gap为1.4766/1.4520mm，非孔、颈或epsilon假阳性。缺自接触响应尚未完成因果隔离，不能据此判全腔pressure定义错误。sharedCavity不进default、不扩大场景，径向拖拽4条在决策257阶段暂停未跑。决策258后来给出CCD与自接触首2/3帧短证据，但共享模式径向拖拽在release f51停止；后续先验证局部压缩材料公式候选和静态几何修正，禁止把旧环距壳、位移帽或抓取衰减搬入。Command+左键旧手感不是硬基准；孔适度收小符合预期，39.18%是同max参考到静置而非normal到max比例。颈实际共享压力驱动长宽、柔软/回弹、地面/多球/七形状、GasNetwork和完整app均未验收。

## 决策258的自接触阶段

`3d5282c`归档的真实treble首2帧中，CCD关闭时f2有2个真交叉，开启后为0且继续增长；首3帧round与treble均完成。径向localCells两条完成。sharedCavity加barrier的两条径向拖拽均在release f51停止：round为局部秩1压扁，treble为正gap被静态容差误判。它们是实际停止诊断，不是共享压力定义被否定，也不构成行为验收。真实CCD夹具来自`db91f59`，已归档到`shared-cavity-first3/ccd-fixture/`。接触分项profile中结构与symbolic占64.73%，CPU175.236ms是并行负载下6帧过程，不能外推应用性能。缓存专题`141e9c953e70f139f11291386f737ec2316749a7`与静态容差修正`7caeaf30191637e5733388f761cb22338e580027`在本机`swiftc -O`短原型中保持40/40绿和状态相同：3帧round/treble结构重建8次、复用59次，CPU175.236到82.241ms，结构113.424到16.646ms，wall154.627到61.694ms，最大位置差6.00445e-16m、面积差1.11022e-16m²；静态修正后41/41绿，改前唯一红项为真实正间隙夹具，真穿越负控仍检出，均不能外推应用性能。notes大外力仍待测，后续先验证`docs/handoff/v2-local-compression-material-2026-09-21.md`的材料公式候选，该候选未实测。

## 决策259的压缩抗性材料阶段

Kernel`025fbb2`以压缩抗性形态能替代旧形态能，43/43绿，旧实现红控和导数反号负控均变红。刚体平移和旋转仍零能，一致缩放零能不再是要求，旧实验仍可重放。round径向拖拽的新材料完整165帧，最小detF0.882995、0严格交叉、0材料反向，峰值抓力1.211130N、峰值去刚体形变4.21090mm，松手速度0.0336635到2.77541e-5m/s；treble完整165帧，最小detF0.886255、峰值抓力0.386161N、形变9.31248mm、速度0.138148到0.000533792m/s。两形状充气首3帧均完成，0交叉、0反向，净面积增长round0.00142690189m²、treble0.00141830417m²。treble全程最小detF0.990971，第3帧为0.996705。

notes固定支撑大外力未通过：disabled在f4有2组主体严格交叉；barrier在f5以`factorizationFailed`停止，0交叉、0材料反向、最小gap6.460986e-14m、已执行段峰值抓力416.877109N。它没有进入保持或松手，固定支撑不是产品墙，不能写成已防止notes交错。缓存和矩阵数值离线诊断尚未分离真因。新材料成本更高，所有数据仅为本机`swiftc -O`短原型，不能外推产品性能或整体行为验收。

## 决策260的面积加权接触能量阶段

在compressionResistant、sharedCavity及固定notes支撑协议下，原barrier同类f5以`factorizationFailed`停止；`areaWeightedBarrier`延后到f9仍以`factorizationFailed`停止。新候选失败前0严格交叉、0材料反向，轨迹最小gap1.009295e-10m、已执行段峰值抓力1010.952136N、峰值跟随误差20.219mm、去刚体形变17.6781mm，却没有完成200mm移动、保持或松手。它不构成notes防交错或释放恢复通过，按门没有运行径向和充气首3帧回归。

Kernel45/45数学回归绿，不能替代真实门。旧f5冻结离线诊断中输入有限，symbolic状态0、numeric状态-1，关闭结构缓存重组仍失败；K对角最大最小比8.64e15仅支持严重病态解释，不是严格条件数或唯一根因。新f9冻结诊断确认3个活动接触行与全部输入有限，缓存和fresh重组均为symbolic状态0、numeric状态-1且未执行solve；K对角跨度9.03664e15不是严格条件数，主导v34×edge11-12行gap1.009295e-10m、`kappa*b'= -1.693792e8N`、`kappa*b''=1.677871e18N/m`，其余行二阶为2.24362e11/3.48097e8，归一化Jacobian最大相关0.2687，未见重复或近相关。14/14离线断言绿，仍未证明唯一根因。停止接触尺度或倍率尝试，接触低秩项独立求解只是未实施方向。用户要求在剩15%阶段wrap-up暂停，暂无Claude交接，不启动新检查。

## 2026-09-22复工登记与决策261

需求方已明确恢复2.x工作。2026-09-21因剩15%而wrap-up暂停的历史事实不撤销，今日未查询Claude或额度。本阶段只登记待实测方案，不记录任何新的数值或行为结论。

决策261选择先试接触项分离求解：在固定外迭代中，保持现有能量、精确一阶导数与PSD二阶近似，把活动接触和sharedCavity面积行从稀疏基底K0经小型Schur系统分离，再回代同一个线性问题。它不改变compressionResistant、areaWeightedBarrier、质量、抓取柔度、dHat、子步、8次外迭代或CCD，也不引入正则项、二阶帽、接触倍率搜索、增加迭代或跳过失败帧。

该表示能否在f9冻结帧分解、是否给出有限下降方向、能否超过notes失败点及能否完成移动、保持、松手，都尚未实测。它不能被写成数值稳定、notes防交错或释放恢复通过。具体方程、残差口径、冻结帧红绿与后续阶段门见`docs/handoff/v2-contact-separated-solve-2026-09-22.md`。本登记未改`Sources`或测试，未出包，1.x仍为1.2.2 build16。

frame9冻结实测现已成立：原稀疏表示cached和fresh-no-cache均numeric状态-1；分离后K0对角范围179.10252440070872到51427.59231769228N/m且symbolic和numeric状态均为0，3条接触加1条sharedCavity面积行的4x4小系统分解成功，15/15门检通过。第一增广方程缩放残差5.899266532014862e-17，主导接触第二式缩放残差3.1920854312869604e-8且绝对残差6.444750474833616e-18m，精确总梯度与方向内积-20.455814550518944。冻结入口速度置0而非原动态速度；scratch从含大项的gradient减回g0有舍入限制，正式实现须直接构建baseGradient。结果只支持进入正式Kernel与动态前缀验证，不能写成notes防交错、完整移动、保持或松手通过。证据归档于`data/investigations/rehaul-2026-09/behavior-prototype/kernel/contact-separated-solve-freeze/`；本阶段未改`Sources`或测试，未出包。

正式独立原型现已接入同一表示：组装时直接保留baseGradient，活动接触与sharedCavity面积只进入同一Schur小系统且不重复，旧动态pattern计数删除，因为接触不再进入稀疏pattern。数学回归46/46通过；反转`Jz`和漏接触两个负控均43/46，新增集成回归均真实变红。共享面积解析测试保留首个显著右端relative residual<1e-12；收敛后极小右端的relative residual因机器舍入会到0.024，改由absolute force residual<1e-12N和解析位置判断，不加入无单位分母下限。接入只证明数学回归与小规模直接组装一致，真实notes12帧和384帧协议仍待独立probe裁决。证据归档于`data/investigations/rehaul-2026-09/behavior-prototype/kernel/contact-separated-solve/`；本阶段未改`Sources`或测试，未出包。

真实notes12帧前门与384帧完整手势均完成：384帧0严格交叉、0主体严格交叉、0材料反向、0分解失败，最小Jacobian0.877511、最小gap9.261705e-13m，Kernel累计wall13.3990s（M5、Swift6-O短原型，非app基准）。数值和拓扑门通过，但正向行为未通过。200mm目标移动，抓点实际仅54.852111mm，峰值跟随误差145.147889mm、抓力7257.394438N；保持末形变17.712450mm，松手末17.709761mm，仅恢复0.002689mm。松手早30帧到晚30帧速度8.062297e-7到1.320423e-8m/s仅说明卡住后趋静，不是回弹。outer f265、f266、f294、f355、f384均completed而非converged，16outer用满，feasibilityLimited=16，f384接受步长2.61e-10到4.18e-9，只支持极小限步耗尽预算，未分离CCD、材料或lineSearch原因。round和treble径向165帧及两形状充气首3帧均完成，保持既有局部形变与松手衰减；treble全程最小Jacobian0.990971，末帧0.996705。旧表示本次f8失败，历史记录为f9；独立旧f8重放未复现，不能写成逐位确定重现。原始逐帧结果、红基线、回归与SVG归档于`data/investigations/rehaul-2026-09/behavior-prototype/candidate-coupled-material-step/notes-contact-separated-solve/`，本阶段未改`Sources`或测试，未出包。

唯一一次释放停滞插桩诊断后，决策262先纠正point-edge内投影距离和gradient的数值表达。f265和f384未缩步Newton方向约14.55mm、materialScale=1，均completed而非converged；CCD对vertex34×edge11-12的接触为真实几何命中，随后line search再缩小。50位Decimal核对原binary64输入确认投影残差normal不垂直边，normal·unitEdge为3.079503e-5、-1.193038e-6、-3.065117e-7；后两处Kernel`J·delta`称张开，cross解析导数-9.524259e-9和-2.435483e-9m却为闭合，CCD二次根正确。因此不能再把现行gradient·direction<0称为已证实真实几何能量下降方向，也不能把停滞单独归因于曲率。法向和gradient精度缺陷与Gauss-Newton省略距离几何曲率并存，尚未分离因果。最小待实测候选为内投影直接用`abs(cross(e,r))/length(e)`和垂直单位normal，端点仍用直接点点差，其他能量、参数、二阶近似、CCD和预算不变。诊断目录为`data/investigations/rehaul-2026-09/behavior-prototype/kernel/contact-separated-recovery-diagnosis/`，候选设计为`docs/handoff/v2-contact-distance-precision-2026-09-22.md`。Kernel实施中，尚无新动态结果。

最小公式修正的数学阶段已完成：正式data原型内投影使用cross距离与垂直单位normal，端点继续直接点点差。独立50位Decimal检查中旧实现3/3红、新实现3/3绿；新增真实frame384冻结几何回归后旧Kernel46/47且唯一新增项红，新Kernel47/47，开合符号恢复正确。该结果只恢复同一几何距离、gradient与CCD的一致性，notes12帧、384帧、round与treble回归尚无新动态结果。不能写成notes通过，也不能把剩余停滞单独归因于省略曲率。证据归档于`data/investigations/rehaul-2026-09/behavior-prototype/kernel/contact-distance-precision/`。

距离精度版本的notes12帧前门完成，完整手势却在保持f42首次stalled，未进入release，0严格交叉、0材料反向，最小Jacobian0.877697、最小gap5.160430e-14m、峰值抓力7257.376019N、跟随误差145.147520mm；未运行round、treble径向及充气首3帧回归。决策263只批准f42冻结输入的离线曲率A/B：保持精确能量和gradient以及参数、CCD、预算，明确改变二阶近似，加入一条解析2x2正曲率low-rank行（一阶0）。尚未接入正式Kernel、没有新动态结果，不能写成2.x通过。证据为`data/investigations/rehaul-2026-09/behavior-prototype/candidate-coupled-material-step/notes-contact-distance-precision/`，方案为`docs/handoff/v2-contact-geometric-curvature-2026-09-22.md`。
