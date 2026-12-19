# BalloonSpace 1.5.113 build 163

基线为`main@5f6c072df`的1.5.112 build 162。修改集中在`Sources/BalloonCore/SoftBalloon.swift`。按交接包的两份说明和5张参考图核对结口、颈中段和肩部，保留原始网格与手感参数。

## 受压轮廓

- [Donut、Bunny、Rabbit-Cookie、Round](neck-hsqz100-f300-1.png)的两侧折角和反弯明显减轻。[Heart、Notes、Treble](neck-hsqz100-f300-2.png)的自由侧过渡也更平顺，Notes贴窗一侧保持平直。
- 以结口根部为固定端，从`j=3`开始按弧长等距采样，用7点二次拟合调整受压时的法向位移。修正量最多为该点的压力位移，遇接触点停止，随后沿用面积和动量校正。保留`j=0,1,2`及贴地保护。
- 两版均用Release探针跑`hsqz100`。每族453帧，按首帧为f0，取探针输出的绘制轮廓，以唇边中点对齐，同族左右同尺度。视频保留全部60Hz样本，以30fps播放。逐帧检查几何，解码成片抽看f0、118、147、164、181、206、246、300、309、327、362、452，另放大检查Notes和Treble。
- 下表为f300的辅助测量。从两侧根部沿轮廓取第8至29站，按1mm步长移动4mm弦，记录相邻弦方向变化的最大值。整段是否自然、结口是否清楚以图像和视频复核。

| 形状 | 1.5.112 | 1.5.113 |
| --- | ---: | ---: |
| Donut | 4.01° | 1.76° |
| Bunny | 2.91° | 1.23° |
| Rabbit-Cookie | 3.64° | 2.17° |
| Round | 2.75° | 1.69° |
| Heart | 2.25° | 1.77° |
| Notes | 5.54° | 2.74° |
| Treble | 4.92° | 3.60° |

7族f300唇边宽均为5.24mm。检查外环结口两侧各35条边与非相邻边的交叉，Notes的f177出现1帧局部交叉，v231距v232-v233所在直线约0.004mm，放大未见尖刺。其余6族为0帧。Notes深压时球身原有的轮廓重叠在两版均可见。

## Treble重新充气

[内孔逐帧对比](treble-retie.png)显示，旧版在第113帧把内孔从收缩状态突然移到另一端。内孔参与分段充气的面积分配，首段打开时会改变整个内环的位置。现在每次求解面积时，内孔都跟随气腔的整体充气进度，外环仍逐段充气。独立复现中第112到113帧内孔面积从原来的70.1到1014.5mm²，改善为741.1到739.1mm²。保留原连续性断言和150mm/帧阈值。

## Release验收

- 物理修复和版本提交为`29e3ab748`。13套并发Release测试73/73通过，0个问题、0次SIGABRT。Treble重新充气最大单帧形变从200.7mm降至15.1mm。
- `heldShoulderOpensWithTheNeck`的9组全部通过，宽度反转均为0。局部接触测试4/4通过。Rabbit-Cookie贴地测试穿透0mm，颈部越根6.909mm，结口反向折回3.782mm，受压面积比0.82235，释放后1.00021。
- `feelknobs`与1.5.112一致。回弹高度依次为36.7、18.6、15.7、13.1mm，拖拽滞后均值19.5mm、最大29.2mm，过冲67.9mm，落地压缩27.9mm。
- `rpop`392例、177次返回，突跳、失败、掉落、抛出均为0。`wsweep`840例，抛出、掉落、失败、强制换层均为0。
- 另查`vscore`49组。按同一旧算法统计，外凸标记帧从296增至304，内凹标记帧从185增至202，峰值仍为5.4px和12.0px。按900px/m渲染变化项，重点复看Heart顶部凹口与压窗、Notes内弯与结口、Round贴窗及Treble内孔。新增标记集中在原有凹口和接触端，未见新增明显尖刺。逐项结果见`integrated/vcmp.txt`和`integrated/audit/`。

## 构建与存储

- `scripts/build_app.sh release`生成[1.5.113应用包](../../../../build/BalloonSpace-SVGNextCandidate-1.5.113.app)。`BuildInfo.txt`记录`revision=29e3ab748`、`version=1.5.113`、`build=163`、`configuration=release`、`source_tree_state=clean`。发布输入SHA-256为`272fc293404c7d80bd49efe880f3743b41f91ea8840394f50448e5c05cb19780`。
- 严格签名校验通过，`balloonctl --help`退出码0。沿用1.5.112已校验运行时，包内1085个文件复核通过。旧包1.5.111、1.5.112原地保留。
- 构建后`python3 scripts/dev/storage_check.py`返回`ok=true`、`issues=[]`。本轮开始可用78233600000字节，构建后44436815872字节。以下为文件逻辑大小和按`st_blocks`统计的分配字节，按目录内硬链接去重。

| 路径 | 逻辑字节 | 分配字节 | 处置 |
| --- | ---: | ---: | --- |
| `build/BalloonSpace-SVGNextCandidate-1.5.113.app` | 125234663 | 127877120 | 本机交付 |
| 本目录3张PNG | 627308 | 630784 | 随验收记录保留 |
| `$TMPDIR/bs-cold-abdt19a4/` | 30232830063 | 30543388672 | [历史资料冷存](../../../indexes/cold-archive-20261219.md)的临时压缩、分卷和恢复副本，已完成核验，可清理 |
| `$TMPDIR/bs-retie.YppfVAD0/` | 507815605 | 519970816 | 内孔诊断副本，补丁和对比图已留存，可清理 |
| `$TMPDIR/balloonspace-alg-20261219/swiftpm-scratch/` | 1002406133 | 1015824384 | 复用探针和测试缓存 |
| `$TMPDIR/balloonspace-alg-20261219/swiftpm-release-app/` | 681066195 | 697593856 | 复用打包缓存 |
| `$TMPDIR/balloonspace-test-data/p7-163/` | 450398499 | 482791424 | 保留对比视频和本轮复核数据，统计于15:26 |

本轮本地原件移动0字节，物理回收0字节。

## 复核入口

使用`SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk`和`$TMPDIR/balloonspace-alg-20261219/`内的`swiftpm-scratch`、`swiftpm-release-app`。运行`swift test -c release`，沿用交接包第3.1节的13套筛选条件，保持默认并发。用同一冻结探针执行`scripts/dev/gates/`内的`feelknobs.sh`、`matrix.sh`和`vscore.sh`。

临时目录`$TMPDIR/balloonspace-test-data/p7-163/`内，`base/`与`integrated/`分别保存前后两组输出。图像与视频由`geom.py`、`view.py`、`closeup.py`按`BS_REQJ_SCEN=hsqz100`与`BS_OUTLINES`生成的轮廓绘制，`band.py`、`bounds.py`用于几何复核。独立内孔对照见`$TMPDIR/bs-retie.YppfVAD0/`。`integrated/neck-compare.mp4`为7族同步对照，`integrated/neck-closeups.mp4`为按形状分章的1080p特写。视频和大文件保留在临时目录。

| 文件 | SHA-256 |
| --- | --- |
| 1.5.112冻结探针 | `392a91a70edad5058c3afb00cf1cd4c63471a04fb5d1e817e64837cdf8cf72ed` |
| `integrated/probe` | `3626dc181053f2494669a5d62199b6373f2672f528935e77a7daf1dd8430ae66` |
| `integrated/neck-compare.mp4` | `566fdf92a26cb608987010e56c23841177e1478ff07168bfdb7dea876275fd8b` |
| `integrated/neck-closeups.mp4` | `d85b2333034d85f06713768093f185a89b0bcf5e104f531a60f8335241cf728e` |
| `integrated/tests.log` | `7664fa13500f6fa294e7a924b66419dd474034c78aa1cd7761125dfd74b2de80` |
| `integrated/rpop/cases.csv` | `66e78b94fad626f5f280d6f15d9569267f0957dc693751991806a49a4d7ae9ba` |
| `integrated/wsweep/all.csv` | `903c077c128294d044ae12d8da6db35b2434a3c5fea4fadb0e5decf1b5eab717` |
