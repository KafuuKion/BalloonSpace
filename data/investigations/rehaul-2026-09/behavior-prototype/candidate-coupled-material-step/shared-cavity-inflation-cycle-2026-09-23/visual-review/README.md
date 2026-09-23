# 完整充放气周期的固定比例轮廓叠图

日期：2026-09-23。任务标识：`shared-cavity-inflation-cycle-2026-09-23-visual-review`。只读取本周期既有的f0、f90、f180、f270轮廓SVG和`Resources/meshes/round.balloonmesh`、`treble.balloonmesh`的deflated、standard、max三态，不重跑物理，不修改Kernel、参数或资产。

主图：[round与treble的2行4列叠图](round-treble-four-state-overlay.png)。另有[round单行叠图](round-four-state-overlay.png)、[treble单行叠图](treble-four-state-overlay.png)和[颈部固定倍率细节](round-treble-neck-detail.png)。每格中彩色实线是周期实际轮廓，灰色虚线是对应资产参考轮廓；两者的外边界与treble孔边界均绘制。横纵轴单位均为mm。颈部细节图沿用原SVG的点位颜色：root绿色、lip蓝色、knot橙色；实际点为小实心、参考点为较大空心，紫色实线/虚线分别连接实际/参考root中心和lip中心。

本周期逐帧JSON没有顶点位置。脚本从已保存SVG的路径像素及`world bounds`文字，按原`ProbeOutput.writeSVG`的`scale=760/max(width,height)`、`x=70+(worldX-minX)*scale`、`y=830-(worldY-minY)*scale`反算顶点。SVG路径和边界均按12位有效数字写出，因此图中实际坐标是「SVG显示精度」重建值，不是求解器原始双精度状态。路径顶点数与资产`vertexCount`核对：round96、treble144；顶点顺序与资产loops一致。

每帧以对应资产三态的同索引边界顶点做等顶点权重最小二乘刚体对齐，只移除平移、旋转，禁止镜像；没有逐帧缩放或非刚性匹配。主图的8格共用同一x、y范围且纵横等比例，故屏幕上的尺寸变化就是毫米尺寸变化。单形状图的4格也共用同一范围。颈部细节图各格均为75×75mm正方窗口，窗口中心放在当帧参考颈root与lip的4点均值；只有观察窗口随参考颈移动，坐标尺度固定，实际颈相对参考的横向偏移仍保留。脚本：[render-overlays.py](render-overlays.py)。运行命令：`MPLCONFIGDIR=/tmp/balloonspace-curvature-mpl XDG_CACHE_HOME=/tmp/balloonspace-curvature-cache python3 data/investigations/rehaul-2026-09/behavior-prototype/candidate-coupled-material-step/shared-cavity-inflation-cycle-2026-09-23/visual-review/render-overlays.py`。

`AssetAdapter.swift`把匹配资产`nozzle.regionName`的isNozzle throat两端`vertexIDs[0]`、`vertexIDs[-1]`定义为root pair，`nozzle.lips`定义为lip pair，`nozzle.knot`定义为knot pair。两个形状实际均是root[93,2]、lip[95,0]、knot[94,1]；原SVG写出这六个点，细节图在实际和参考轮廓上分别复标。`Metrics.swift`的`neckDimensions`把「颈轴长」定义为root两点中点到lip两点中点的欧氏距离，不含root上方由较宽球身渐缩至root的整段视觉过渡。f90的该局部轴长为round4.245043mm、treble7.207100mm；图上可见的较长渐缩轮廓从root绿色点的上方开始，因此不能用这两个轴长描述整条视觉细颈。若该过渡段也应算入产品所说的「颈长」，当前指标没有覆盖；这是测量口径待判，不在此改指标或资产。

|形状与帧|实际root到lip轴长mm|参考root到lip轴长mm|
|---|---:|---:|
|round f90|4.245|4.245|
|round f180|7.502|9.507|
|treble f90|7.207|7.207|
|treble f180|9.020|13.088|

图上直接可见：f0两种形状的实线与deflated虚线重合；f90两种形状的实线与standard虚线重合。f180的round实线主体接近圆形，下方root到lip段比max虚线短，虚线底端延伸更低；treble实线仍显示上、下起伏及孔，但上部、腰部、下部和孔边界与max虚线有可见差异。颈部细节图显示f180两形状实际lip底端高于参考lip底端；treble实际颈还相对参考颈横向偏移。f270两种形状的实线几乎回到deflated虚线。这些是本图的形状观察，不将与旧max参考的差异单独判作产品失败，用户需结合目标观感判读。

treble实际孔面积从f90的0.000705934938m²增至f180的0.000728771150m²，增加3.234889%。f180实际孔面积比max资产参考小40.185%，只表示同帧实际与参考有差异，不表示本轮实际孔「随充气缩小」，也不作失败判定。

既有逐帧面积、孔面积和数值门记录仍在父目录`round-inflation-cycle.json`、`treble-inflation-cycle.json`与`cycle-analysis.json`。本图只回答轮廓外观和统一比例的几何比较，不新增动力学判据。
