# 面材料单独承担膜拉伸的固定normal因果候选

日期：2026-09-23。独立数据目录基于`/private/tmp/balloon-v2-pressure-neck-2026-09-23`提交`c62ca27116dffb68d75ca679c6ede4470759988d`；使用同一正式Kernel和round、treble资产，不改Kernel、Sources、资产、旧267结果或参数。`domain-round.json`、`domain-treble.json`复制自267固定材料测点，确保root、25%、50%、75%、肩、knot、lip均用同一边索引与插值权重；本次不重新认定材料域。

两候选都从`makeLocalInflationReference()`创建，`inflationReferenceGeometry=nil`使三角Dm和参考面积固定normal；`.sharedCavity`面积目标仍随原FillCurve变化。`uniform-face`保留原267 baseline均匀三角μ，`soft-neck-face`只沿原267的`triangleQ`将11个round或3个treble局部三角μ乘以`1-0.7q`。两者都从`distanceConstraints`移除所有`.membrane`和`.neck`项，仅保留原`.knot`跨边。角约束原本为空；三角面积约束、质量、阻尼、接触、形状能、CCD、迭代预算及几何拓扑不变。这个删边候选只用于固定normal因果实验，不直接推广到共同X(fill)的三态模型；共同X态若同时无边拉伸与面积误差，压力来源会不同，仍需参考几何与目标面积分离设计。

复跑命令：`bash data/investigations/rehaul-2026-09/behavior-prototype/candidate-face-only-neck-2026-09-23/run-face-only-neck.sh <static|prefix|full> <round|treble> <uniform-face|soft-neck-face（动态模式）>`。运行从normal、fill0.5出发，f1至f60线性到fill1、f61至f120保持1、f121至f180线性回0.5、f181至f240保持0.5。每帧dt=1/120秒、2substep、原固定8outer；0重力，无固定点、grab或地面，`.sharedCavity`、`.compressionResistant`、`.boundaryIntegratedBarrier`。遇首次失败保存入口和前一已接受位置并停止该条，另一条仍可独立继续。

静态门原始JSON为`round-static.json`、`treble-static.json`：round原91条membrane、5条neck、1条knot，treble原139/5/1；两候选分别都变为0/0/1。保留的knot条目逐字段与原引用相同。三角拓扑、Dm、参考面积、三角面积约束、质量分配和第0三角μ接触尺度不变；soft候选只改变预定局部三角，knot/lip保护三角不变。全部静态布尔门为true。

12帧前门四条均完成至f12（fill0.6），0严格交叉、0材料反向、0失败停止。下表为原始`*-prefix-*.json`中的f12读数；root到肩长沿固定材料截点中点逐段累加，单位mm。此早期数据不代替max保持态判读。

|形状|候选|压力N/m|root到肩长mm|root宽mm|边界RMS速度m/s|此前最大单帧位移mm|
|---|---|---:|---:|---:|---:|---:|
|round|uniform-face|9.3283|41.124|12.086|0.0091|1.471|
|round|soft-neck-face|9.2890|43.556|12.383|0.0089|1.658|
|treble|uniform-face|8.9807|15.888|8.448|0.0462|1.488|
|treble|soft-neck-face|8.9715|16.395|8.641|0.0461|1.503|

`NeckFrame`逐帧记录边界点速度的RMS及最大值、所有材料点相对上一已接受帧的最大位移，以及压力、面积、全部固定截面、最小材料J、非局部边界gap、交叉和反向；f0/12/60/120/180/240保存全部材料点位置。四条full均按原曲线从初态独立运行至f240，未从前门状态续跑；全部原始数据、日志和计时见`{round,treble}-full-{uniform-face,soft-neck-face}.{json,log,time}`。

结论：按同一normal固定材料参考和同一面积目标，移除膜/neck距离边后，均匀三角材料的round与treble在f120都已同时出现root到肩材料段伸长以及root、25%、50%、75%、肩截面变宽；局部软区不是满足这一二元目标的必要条件。soft-neck-face还会进一步延长上颈，round尤其明显。此对照同时移除了membrane和neck距离边，不能分辨它们各自的贡献，也不能把候选直接推广到共同X(fill)三态模型。f120保持段末速度很低，但这里只报告有限60帧保持结果，不声称严格静态平衡或产品手感验收。

四条全程均241帧、0严格交叉、0材料反向、无失败停止。下表f120相对共同f0的root到肩长与固定材料截面宽度均以mm计，knot/lip为各自左右点宽，不等于root到肩长。

共同f0的25%/50%/75%宽：round为10.454/14.214/17.974mm，treble为9.816/11.873/13.931mm；共同f0的knot/lip宽：round为18.188/11.327mm，treble为13.824/12.268mm。

|形状与候选|root到肩长f0→f120|root宽f0→f120|25%/50%/75%宽f120|肩宽f0→f120|knot/lip宽f120|压力N/m|目标/实际面积m²|
|---|---:|---:|---:|---:|---:|---:|---:|
|round uniform-face|38.428→50.570|11.531→14.034|13.655/18.729/23.707|23.062→30.422|18.211/12.257|31.374|0.129514/0.127946|
|round soft-neck-face|38.428→74.537|11.531→18.717|22.246/24.174/26.083|23.062→31.213|18.220/14.093|31.102|0.129514/0.127959|
|treble uniform-face|14.895→19.367|7.994→9.985|12.472/15.262/18.052|15.988→20.839|13.852/12.882|30.608|0.126338/0.124807|
|treble soft-neck-face|14.895→22.325|7.994→11.168|13.580/16.421/19.265|15.988→22.094|13.855/12.898|30.574|0.126338/0.124809|

旧267固定normal对照的f120 root到肩长：round baseline/candidate为36.136/38.564mm，treble为13.697/14.026mm；旧基线和软区候选都保留距离边，本次对应uniform-face和soft-neck-face则去掉距离边。新旧压力也不同：旧round 57.981/57.592N/m、旧treble 49.294/49.204N/m，新值见表。故可判定此受控删边改变了伸长方向，不能把所有数值差额只归于局部软区，也不跨模型宣称相同压力。

回程f240四条root到肩长、所有固定截面宽和面积返回各自f0的数值精度内。去刚体形变RMS在round uniform/soft分别为1.31e-13/5.06e-12mm，treble为1.16e-8/1.16e-8mm；f240边界速度RMS分别为4.59e-8/9.60e-6/3.73e-6/4.08e-6m/s。f120边界速度RMS分别为1.54e-7/2.36e-6/2.41e-6/2.35e-6m/s，约定顺序同上表。f60到f120上颈长变化依次为+0.010/+0.070/+0.005/+0.010mm，说明在本次保持时长内读数接近稳定，但不替代无限时平衡证明。

|形状与候选|最小材料J|最小非局部gap mm|全程最大单帧材料点位移mm（帧）|全程最大边界点速度m/s（帧）|命令wall time s|
|---|---:|---:|---:|---:|---:|
|round uniform-face|0.999494|2.515471|1.471（f1）|0.019963（f1）|13.59|
|round soft-neck-face|0.999494|2.087555|1.931（f60）|0.024242（f121）|12.67|
|treble uniform-face|0.996445|1.084111|1.488（f1）|0.131572（f2）|13.91|
|treble soft-neck-face|0.984747|1.084111|1.503（f1）|0.131400（f2）|14.35|

性能是2026-09-23本机arm64、Apple Swift6.3.3、每条命令重新`swiftc -O`编译并运行该原型的wall time，不代表App成本或可独立归因于求解器。`plot-face-only.py`只读取保存的四条full JSON，用`mesh.loops`逐个闭合外环和孔，生成`face-only-contours.png`与`face-only-neck-detail.png`及`keyframe-analysis.json`中的固定root到knot、knot到lip和root到lip短段读数。两图已实际查看，无外环接孔的虚假连线；蓝色虚线是uniform-face、橙色实线是soft-neck-face，图用世界坐标和同一mm比例，未逐帧缩放或刚体对齐。图上的世界姿态差与上面的去刚体形变读数须分开解释。
