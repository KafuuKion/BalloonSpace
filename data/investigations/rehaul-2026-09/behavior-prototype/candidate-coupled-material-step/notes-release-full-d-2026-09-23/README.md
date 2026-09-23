# Notes D从初态完整手势

2026-09-23。本目录是仅一条完整动态轨道：从notes资产normal、fill0.5初态，以`42215ac3f2b2a36c775535513724ed5e8b1a5524`的已审Kernel，采用1.x资产normal公式得出的总惯性0.030843232173335178kg、空气阻力整球系数`C=0.020702087025012555`、统一旧阻尼`dampingRate=0`。这些输入见本目录`notes-normal-asset-values.json`；总质量依原normal边界材料质量份额放大，固定83/84的inverseMass仍为0。材料仍是uniform-face：删.membrane/.neck DistanceConstraints、仅保留原.knot，三角均匀μ与原reference不变。sharedCavity、boundaryIntegratedBarrier、compressionResistant、0重力、无地面、抓点41、方向[-0.9533999322530077,0.301709411818658]、1m/s移动24帧共200mm、保持240帧、释放120帧、dt1/120、每帧2子步×8outer均未改变。此处实际质量是按1.x normal内容物及环境附加质量估算的固定候选值，不是已实现的随状态变化质量或完整气动模型。

`run-release-d.sh prefix`先从初态跑至f12，0 stop/cross/invert，minJ0.748399，最小gap5.678e-6m。通过后，`run-release-d.sh full`再从初态跑一次至f384。完整轨道0 stop/cross/invert；minJ0.369665在f55，最小非邻接边界gap2.898772e-8m在f267；最大单帧粒子位移49.584mm在f268，未添加位移帽或速度帽。峰抓点反力5.139N在f43，峰跟随误差0.103mm。固定支撑本身可能限制200mm目标，跟随误差只作为观测量。逐帧原始结果在`full-results.json`，含f264/f384的完整入口和结果状态；首失败入口字段为null，因为没有失败。

松手前f264相对normal初态的质量加权去刚体轮廓RMS为61.623mm、边界速度RMS0.079m/s、实际共享面积压力3.868N/m。f265最大单帧粒子位移37.926mm、边界速度RMS1.475m/s、边界单点峰速4.969m/s；f267分别42.874mm、2.817m/s、5.437m/s。f265、f267的最小gap分别4.736e-7m和2.899e-8m，均无严格交叉；f268达到49.584mm及6.059m/s边界单点峰速。释放最初30帧(f265..294)边界速度RMS平均1.562m/s、单点峰速6.059m/s；最后30帧(f355..384)分别0.193m/s和0.637m/s。f384去刚体RMS为6.140mm，较f264的61.623mm减少约90.0%；边界速度RMS0.247m/s，实际压力0.073N/m，仍有运动，不能称已静止或完整产品手感通过。当前空气阻力是速度平方型，低速时不能保证快速静置；此处未因此添加材料阻尼或任何速度帽。f384抓点世界位移相对初态42.969mm，其中按全边界同一刚体对齐后的单点非刚性残差12.390mm；最佳刚体转角8.558°。相对normal的形变才用于恢复判读，不能将绕短距离固定点的姿态变化混为局部形变。

`analysis-summary.json`由`analyze-full-d.py`仅离线读取原JSON生成，记录每个关键帧的压力、面积、速度、接触间隙、minJ、相对normal刚体转角及形变。`full-d-world.png`与`full-d-rigid-aligned.png`都已实际查看：各自8帧面板使用同一毫米刻度，参考f0灰虚线、实际蓝实线，网格按原环逐一闭合；刚体配准只消平移旋转，不缩放。f24/f264表现为固定左支撑下的折弯，释放初期持续大幅变化；f384在刚体配准后轮廓与f0接近，固定支撑附近尚有局部差异。这些图不替代动态观感验收。

短段目录`../notes-release-inertia-air-drag-2026-09-23/`的D轨从旧2.8g/旧阻尼手势保存的f264状态临时替换质量和阻力，f284相对normal形变91.201mm、边界速度RMS0.875m/s。这里完整D从新质量和阻力条件下的normal初态演化，f264本身不是同一状态（本轨f264形变61.623mm、速度RMS0.079m/s；短段入口形变61.409mm、速度近零）。因此短段数值仅用于干预机制比较，不充当本轨的逐帧对照。本完整轨f284相对normal形变90.376mm、速度RMS0.895m/s，但随后继续回弹振荡，f384才下降至6.140mm；短段末值不足以判最终恢复。

运行：在本worktree根执行`bash data/investigations/rehaul-2026-09/behavior-prototype/candidate-coupled-material-step/notes-release-full-d-2026-09-23/run-release-d.sh prefix`，确认`prefix-results.json`的`executionStatus=ran-to-requested-end`与0 cross/invert后，执行同一命令末尾`full`。重算图和汇总：`MPLCONFIGDIR=/tmp/balloon-v2-mpl-cache XDG_CACHE_HOME=/tmp/balloon-v2-xdg-cache python3 data/investigations/rehaul-2026-09/behavior-prototype/candidate-coupled-material-step/notes-release-full-d-2026-09-23/analyze-full-d.py`。本机`swiftc -O`探针编译连同前门、完整轨道分别实测17.32秒和17.09秒，完整物理step累计3.358秒；这不是App性能或并行负载基准。结果只证明这一固定支撑数据协议下的拓扑与部分恢复行为，不推广为自由拖拽或产品验收。


## main归档与当前结论

本目录从提交`d183bc4928086bab0aed2925c93e3a7968ae56f1`按路径归档；原始driver保存在`historical-source/`，活动runner固定从Kernel来源`42215ac3f2b2a36c775535513724ed5e8b1a5524`提取Kernel到临时目录。probe适配器及notes资产已与该来源核对一致。完整轨道无停止、交叉或反向；f384去刚体形变从61.623mm降至6.140mm，下降约90%，但保持末与释放末边界速度RMS仍为0.079/0.247m/s，不能称静置或产品手感通过。释放前30帧与末30帧RMS均值为1.562→0.193m/s，f265最大单帧位移37.926mm、最大值49.584mm在f268。此处不把松手距离或速度直接当作最终验收结论。本次只归档既有数据，不重跑。
