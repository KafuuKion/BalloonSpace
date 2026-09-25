# 第三阶段集成：SSF-Q67批与第二批预览并入边界阻力集成

日期2026-09-25，Claude Opus 5.5，worktree分支`claude/v2-integ-ssf-2026-09-25`，任务标识`P3-INTEG-SSF`。基点是`claude/v2-integ-bfd-fix-2026-09-25`的头`53cd666`（main上P3-A、P3-C1、P3-D1的集成加边界阻力与合并后补做，WorldTests 129门，红控273个，证据`phase3-integration-bfd-2026-09-24/README.md`，下称BFD集成），合入`claude/v2-preview2-2026-09-25`的头`7d43164`（基点main `594e4c8`，不含边界阻力）。后者含SSF-Q67批`d3dbe8b`（证据`ssf-q67-2026-09-25/README.md`，下称SSF-Q67）与第二批预览（只有`preview-2026-09-25/`证据）。所有运行都是离屏单线程数值跑数（`VECLIB_MAXIMUM_THREADS=1`），没有启动App，没有截屏，也没有调用浏览器。结论只限下文列出的门、红控与静态核对。

结论摘要：

- 合并`c56e8d5`：没有冲突。两侧改动的文件只在`WorldTests.swift`重叠，git自动合并，合并后该文件相对`53cd666`的增删行与SSF一侧相对合并基点`479169a`的增删行逐行相同。`WorldGas.swift`、`P3GasMediumMath.swift`与`probe/AssetAdapter.swift`只有SSF一侧改过，原样进入。门表不变，仍为129门。
- 绿门：KernelTests两后端59/59，WorldTests四份129/129，P3-M接触12/12，P3-M气体37/37。
- 可比性：确定性哈希下129个门与`53cd666`逐行相同（Accelerate与portable都是），GS6-Q67、GS7-Q67两行与`d3dbe8b`逐行相同，portable的这两行与Accelerate逐行相同。KernelTests两后端与P3-M接触的日志与`53cd666`逐字节相同。P3-M气体只有E6c一个舍入量不同（下文说明）。
- 红控：登记表仍是`phase3-integration-bfd-2026-09-24/math/red-registry.tsv`这一张（273个），用该目录的`regen.sh`重生到合并后的源码。登记表逐字节不变，重生方式与前次相同（上下文匹配243个、按改动行重锚17个、手工1个、新增12个），14个diff只有hunk行号变化（RD12、RD13、RD14、RD18、RD19、RD20、RD21、RD28、RD29、RD30、RD35、RD37、RD39、RF6），其余259个逐字节不变。受本次合并影响的WorldTests红控按审查Q1改为18个（diff行号变化的14个与预定门为GS6、GS7的8个取并集），另有全量模式下所有红控都会跑到的GS6、GS7的SSF-Q67部分；早先按旧判据单独编译、只跑预定门的48个（含这18个）全部变红，保留作复核。预定门排在GS6之后的115个红控另逐个单独编译、只跑GS6与GS7，SSF-Q67部分没有一个陷入trap或抛出。P3-M气体中改`P3GasMediumMath.swift`的14个红控（含RG7）全部变红，变红的门与原日志相同；SSF-Q67的静态红控复跑一次，结果文件逐字节不变。
- 全量模式重跑交编排者：18个，命令见「交编排者的全量模式重跑」，估计15至20分钟。

## 合并与冲突

`git merge --no-ff --no-commit claude/v2-preview2-2026-09-25`，自动合并完成，没有冲突，结果为合并提交`c56e8d5`（合并提交不能带路径提交，暂存的1603个文件先核对都属于SSF一侧相对合并基点的改动，再整体提交）。

两侧相对合并基点`479169a`（ACD集成头）的改动：

|文件|BFD集成一侧|SSF一侧|处理|
|---|---|---|---|
|`Kernel.swift`、`World.swift`|边界阻力、朝向保持、`setBoundaryDrag`、按新质量重定基|未改|取BFD集成一侧|
|`WorldGas.swift`|未改|`GasMeshFile`可选解码`maxNeckDisplacement`，有该字段时以`(D, N, max-Δ)`上的腔面积表作`stretchArea`|取SSF一侧|
|`P3GasMediumMath.swift`|未改|`P3ChamberResponse.stretchArea`（缺省等于`chamberArea`）与按fill的`lambda(fill:)`、`membranePressure(fill:)`、`membranePressureFillDerivative(fill:)`；`equilibriumMoles`、`P3FillMap`的平衡压力、状态导数、势与`molesDerivative`的压力项在Ã上取λ|取SSF一侧|
|`probe/AssetAdapter.swift`|未改|可选解码`maxNeckDisplacement`；带该字段的资产，结块边以外的`unstretchedEdgeLength`必须等于放气态边长|取SSF一侧|
|`WorldTests.swift`|W67(e)逐段核对、W72、W73等|`Paths.q67Assets`、`Paths.q67LambdaFraction`、`loadAsset`与`gasFixture`的资产目录参数，GS6、GS7各在SSF-Q67资产上再跑一遍并打印`GS6-Q67`、`GS7-Q67`|git自动合并，两侧并存|

门表顺序：SSF一侧没有新增门，GS6-Q67、GS7-Q67是GS6、GS7函数里的第二行读数，不是门表里的新条目，所以门表仍是BFD集成的W1至W51、G1至G9、W52至W61、C1至C3与C7至C12、GS1a至GS17、W62至W67、BM1至BM9与BM11至BM23、W68至W73，共129门。GS6与GS7里先跑legacy资产（读数行逐字不变），再跑SSF-Q67资产，legacy部分失败时直接抛出，SSF-Q67部分不运行。

语义核对：`stretchArea`只由`WorldGas`在资产带`maxNeckDisplacement`时给出，World与Kernel不读它；legacy资产上`stretchArea`缺省等于`chamberArea`，所以边界阻力、朝向保持与World的气体路径在legacy资产上逐位不变，由下节的逐行比对给出。2.x World的构造只用`materialMasses`与结口行，不读`unstretchedEdgeLength`（SSF-Q67 README 1.4），AssetAdapter的新校验只在带字段的资产上生效。

## 绿门

`math/run-math.sh`（从BFD集成的`run-math.sh`复制，只改目录：红控的登记表与diff读BFD集成目录，日志写本目录，构建目录默认`$TMPDIR/balloon-v2-integ-ssf/math`；四份WorldTests两份一组并行，每份仍单线程），`SKIP_RED=1`，约5分钟：

- KernelTests两后端59/59（`kernel-tests.log`、`kernel-tests-portable.log`）。
- WorldTests四份129/129：Accelerate单线程与portable，各带与不带`SWIFT_DETERMINISTIC_HASHING=1`（`green.log`、`green-portable.log`、`green-dh.log`、`green-portable-dh.log`）。
- P3-M接触单元门12/12（`p3m-contact-green.log`）。
- P3-M气体单元门37/37（`math/p3m-gas.sh`，`p3m-gas-green.log`）。

GS6-Q67与GS7-Q67的读数与SSF-Q67 README第3节相同：Ã在f≤0.5与腔面积逐位相同，f>0.5至少低于腔面积0.53%，λ(1)对0.995·λ_max的相对差6.1e-8，(0.5,1)内无折点，donut拒收；n_max/n_max1x为round 1.081、heart 1.725、notes 1.934、treble 1.838、bunny 1.781、rabbit-cookie 1.771。

## 可比性

比对由`math/compare-green.py`完成（`math/compare-green.log`）。GS6-Q67与GS7-Q67两行各自算一个条目，GS6、GS7本身保留legacy读数行与PASS行。

|日志|对照|结果|
|---|---|---|
|`green-dh.log`|BFD集成`53cd666`的`green-dh.log`|129个门逐行相同|
|同上|SSF-Q67 `d3dbe8b`的`results/worldtests-green.log`，GS6-Q67与GS7-Q67|2条逐行相同|
|同上|同上，其余101门|100门逐行相同，W67不同|
|`green-portable-dh.log`|BFD集成`53cd666`的`green-portable-dh.log`|129个门逐行相同|
|同上|本批`green-dh.log`的GS6-Q67与GS7-Q67|2条逐行相同|

W67与`d3dbe8b`不同，只因为BFD集成的合并后补做给W67(e)加了逐段核对，输出行末尾多了` perPiece32: ...`；去掉这一段后两者逐行相同。`d3dbe8b`没有portable日志，所以portable的两行新读数只与本批Accelerate的同名行比，两者逐行相同。

不带确定性哈希的两份日志与BFD集成的同名日志相比，只多GS6-Q67、GS7-Q67两行，另有W2旧实现对照行不同（这一行本来就不稳定）。KernelTests两后端与P3-M接触的日志与`53cd666`逐字节相同。

P3-M气体门：37门全过，与SSF-Q67的`results/p3m-gas-green.log`相比只有E6c一个读数不同（静压力矩2.367e-15对2.416e-15），与`phase3-math-2026-09-23/gas/green.log`相比也只有E6c（对2.425e-15）。E6c不调用腔响应。同一构建方式换用`53cd666`的`P3GasMediumMath.swift`（合并前、不含`stretchArea`）时E6c为2.435e-15，其余36行与合并后的日志逐字相同，所以这一差别来自整模块编译下同一文件的代码生成（SSF-Q67 README第3节记录过同一现象），不是计算改动。原`run-math.sh`按文件增量编译，缺`PortableSparseCholesky.swift`无法构建合并后的`Kernel.swift`，本批的`p3m-gas.sh`按整模块编译，与SSF-Q67的做法相同。

## 红控处理

### 登记与重生

登记表只有一张：`phase3-integration-bfd-2026-09-24/math/red-registry.tsv`（273个），diff也在该目录。本批没有另建登记表，本目录的`run-math.sh`从那里读取登记与diff，把红控日志写到本目录。

重生用该目录的`regen.sh`（本批只加了可选的`REGEN_OUT`，覆盖暂存目录，默认不变；本批用`$TMPDIR/balloon-v2-integ-ssf/regen`，不碰BFD集成的默认目录）。结果：

- `regen-status.log`与重生前逐字节相同：上下文匹配243个、按改动行重锚17个、手工重生1个（RB6），新增12个（RY1至RY12）由`tools/manual/`写出。
- `red-registry.tsv`逐字节不变，预定门与重生方式都不变。
- 14个diff有变化，全部只是hunk头的行号，增删行与上下文都与重生前相同：RD12、RD13、RD14、RD18、RD19、RD20、RD21、RD28、RD29、RD30、RD35、RD37、RD39（`WorldGas.swift`里SSF一侧插入的`maxNeckDisplacement`字段与`stretchMax`几行把后面的行号推后）与RF6（`WorldTests.swift`里SSF一侧在前面插入的`Paths`与GS6、GS7几行）。其余259个diff逐字节不变。
- 没有红控的diff改`P3GasMediumMath.swift`或`probe/AssetAdapter.swift`。

SSF-Q67批没有新增WorldTests红控，它的红控是认证器上的静态红控与LF0c工具内的R-LF14b、R-LF14c，以及P3-M气体的RG7重锚（`phase3-math-2026-09-23/gas/red-RG7.diff`）。

### 受本次合并影响的红控

判据（按独立审查Q1改写）。legacy资产上`stretchArea`是缺省值，即`chamberArea`本身（`WorldGas`只在资产带`maxNeckDisplacement`时另建表），所以`equilibriumMoles`、`P3FillMap`的平衡压力、状态导数与势在legacy资产上逐位不变，在任何红控下也是如此：故障若改`chamberCurve`，缺省的`stretchArea`取的就是改过的同一张表。除GS6、GS7外，WorldTests的门都只用legacy资产，所以合并对红控的影响只有三类：

1. diff文件因重生而变化：14个，都只变hunk行号（RD12、RD13、RD14、RD18、RD19、RD20、RD21、RD28、RD29、RD30、RD35、RD37、RD39、RF6）。
2. 预定门是GS6或GS7：8个（RD18、RD19、RD20为GS6，RD22、RD24、RD30、RD38、RD40为GS7）。这两个门的函数在legacy资产之后再跑一遍SSF-Q67资产。
3. 全量模式下每个红控都会跑GS6、GS7的SSF-Q67部分。一个红控若在legacy部分通过，却在SSF-Q67部分陷入trap，门序在GS6之后的门就不会运行；若只是抛出，只多一个FAIL，不影响按登记的判定。这一条对全部273个红控都成立，但只对预定门排在GS6之后的红控有后果：预定门都在GS6之前的，trap发生时它们的FAIL行已经写出。

前两类的并集是需在全量模式重跑的18个：RD12、RD13、RD14、RD18、RD19、RD20、RD21、RD22、RD24、RD28、RD29、RD30、RD35、RD37、RD38、RD39、RD40、RF6。第三类由下文的GS6、GS7扫描核对。

旧判据另列了RD的其余23个与W6x的7个（RX6、RX9、RX10、RY3、RY10、RY11、RY12），理由是它们走`WorldGas`或`P3FillMap`。按上面的逐位不变，这30个的行为与`53cd666`相同，不再列入全量重跑；与它们同门、同样走气体路径的RX8、RX11至RX14、RX16、RX17、RY1、RY2、RY4、RY8、RY9、RC3当初没有列入，判据与名单不一致，改写后两组一样处理。早先按旧判据对48个做的单独验证保留，只作复核。

|红控|个数|理由|
|---|---|---|
|上面的18个|18|diff行号变化，或预定门是GS6、GS7|
|RG1至RG10、RE4至RE7|14（P3-M气体）|diff改`P3GasMediumMath.swift`，SSF-Q67改了同一文件；RG7由SSF-Q67按新行重锚|

其余255个WorldTests红控的diff逐字节不变，legacy资产上所涉代码的行为合并前后逐位相同，129门在确定性哈希下逐行相同。它们的全量结果来自两次运行，都在main `1e3c8df`的`phase3-integration-bfd-2026-09-24/math/`下（`FULL-RUN.md`与`red-*.log`；本分支基于`53cd666`，不含这些日志）：

- 219个来自`9e3bfd4`的全量运行P3-INTEG-BFD-RED（WorldTests 128门，没有W73，271个红控中269个按登记变红，另两个RX7、RX16在补做中修复）。
- 36个来自`53cd666`的P3-INTEG-BFD-FIX-RED（129门）：RX7至RX14、RX16、RX17、R101、R110、RB19至RB30、RB36、RB37、RB43至RB46、RY6至RY9、RY11、RY12。

所以这255个的证据是两级「未受影响」的推论相连：`9e3bfd4`到`53cd666`见BFD集成README「合并后补做」，`53cd666`到本分支见本节，中间没有在含W73与SSF-Q67的源码上以全量模式复核（见「限制」）。

### 单独验证

WorldTests红控（`math/run-math.sh`，`SKIP_GREEN=1 NAMED_ONLY=1 JOBS=4`，每个红控单独编译、只跑预定门，构建目录`$TMPDIR/balloon-v2-integ-ssf/math`，分四批，共约20分钟）：旧判据的48个全部变红（`math/selfcheck-named-gates.log`，逐个日志在`math/selfcheck-named/`），其中包括上面的18个。GS6、GS7的8个红控都在legacy部分失败，例如RD18的登记常数对1.x相对差0.67，RD22的toStandard末态气量不等于固定n_std。

GS6、GS7扫描（审查Q1，`math/gs-q67-scan.sh`，`JOBS=6`，构建目录`$TMPDIR/balloon-v2-integ-ssf/gs-q67-scan`，六批共约44分钟）：每个红控照`run-math.sh`的`red()`打补丁、单独编译，用`WORLD_TESTS_ONLY="GS6 GS7"`运行，看两个门各自在legacy部分失败，还是跑到了-Q67那一行，以及进程是否写出RESULT行。扫描了预定门排在GS6之后的全部115个（RD4至RD40、RX1至RX17、RB1至RB49、RY1至RY12，含上面的18个），另加RD1至RD3，共118个（`math/gs-q67-scan.log`，逐个日志在`math/gs-q67-scan/`）：

- 108个两门都跑到-Q67行并PASS。
- 10个有一门在legacy部分失败，SSF-Q67部分按设计不运行，全量模式下也一样：RD18两门都是；RD19、RD20是GS6；RD2、RD8、RD22、RD24、RD30、RD38、RD40是GS7。
- 没有一个陷入trap，没有一个在SSF-Q67部分抛出，也没有编译失败。

预定门都在GS6之前的其余155个（R1至R110、RA7至RA21、RC1至RC25、RF1至RF4与RF6，RF6的预定门是W54）没有扫描：trap只会截掉排在它后面的门，它们的预定门FAIL行已经写出。审查者另在自己的暂存目录抽查了16个（R56、R58、R60、R62、R70、R18、RX17、RY2、R83、R85、R80、RY4、RB2、RB3、RY1、RB35），GS6、GS7都通过、两行-Q67读数都打出、没有trap；其中RX17、RY2、RY4、RB2、RB3、RY1、RB35在本扫描里结果相同。

P3-M气体红控（`math/p3m-gas.sh`，默认只跑diff改`P3GasMediumMath.swift`的14个，约2分钟）：14个全部变红，每个的变红门与`phase3-math-2026-09-23/gas/red-*.log`相同；RG7在GS6b、GS6d、GS6e、GM3变红，与SSF-Q67的`results/p3m-gas-red-RG7.log`相同（`math/p3m-gas-red-*.log`）。改`P3RetreatController.swift`的18个红控不涉及本次合并，没有跑。

### SSF-Q67的静态红控复跑

照SSF-Q67 README第6节，在合并后的工作区运行（`TMPDIR`指向本批的暂存目录，Swift认证器也构建在那里）：

- `scripts/red_controls.py`（约1分50秒）：R-LF13至R-LF13g、R-LF14d、R-S1a、R-S1b在七形状上全红，R-S4在无孔五形状上全红（treble、donut按设计只报告），`all red True`；`results/red-controls.json`与`d3dbe8b`逐字节相同（`math/ssf-static-red.log`）。
- `lf0c/run-lf0c.sh`（编译合并后的`Kernel.swift`、`P3GasMediumMath.swift`、`WorldGas.swift`、`World.swift`）：LF0c通过，R-LF14b、R-LF14c在六个可登记形状上全红，`results/lf0c.json`逐字节相同（`math/ssf-lf0c.log`）。
- `adapter/run-adapter-check.sh`：输出与`results/adapter-check.txt`逐字节相同（`math/ssf-adapter-check.txt`）。

## 交编排者的全量模式重跑

任务标识P3-INTEG-SSF-RED。在本分支（或合并了本分支的worktree）上以全量模式（129门）重跑上面的18个WorldTests红控。每个红控编译约1.5至2分钟、129门约2分钟，4路并行时每个约4分钟，18个约15至20分钟。构建目录用独立的`balloon-v2-integ-ssf-red/math`，与P3-INTEG-BFD-RED、P3-INTEG-BFD-FIX-RED以及本批单独验证、GS6与GS7扫描的目录都分开。日志写本目录`math/red-<编号>.log`，状态行逐个输出，中断后可用同一命令缩短`RED_LIST`补跑。

`RD12 RD13 RD14 RD18 RD19 RD20 RD21 RD22 RD24 RD28 RD29 RD30 RD35 RD37 RD38 RD39 RD40 RF6`

`cd ~/Documents/Dev/BalloonSpace/.claude/worktrees/v2-integ-ssf-2026-09-25 && M=data/investigations/rehaul-2026-09/behavior-prototype/phase3-integration-ssf-2026-09-25/math && (echo "P3-INTEG-SSF-RED commit $(git rev-parse --short HEAD) start $(date '+%F %T')"; MATH_SCRATCH="${TMPDIR:-/tmp}/balloon-v2-integ-ssf-red/math" SKIP_GREEN=1 JOBS=4 RED_LIST="RD12 RD13 RD14 RD18 RD19 RD20 RD21 RD22 RD24 RD28 RD29 RD30 RD35 RD37 RD38 RD39 RD40 RF6" bash $M/run-math.sh; echo "P3-INTEG-SSF-RED end $(date '+%F %T')") 2>&1 | tee $M/run-math-ssf-red-$(date +%Y%m%d-%H%M).log`

与另两次运行的关系：P3-INTEG-BFD-FIX-RED的36个在`53cd666`的源码上，本批没有碰它，与本表没有重合。若要在合并结果上一次跑完两份清单，把两个`RED_LIST`合并为54个（约55至65分钟，接近1小时，按开发指引2.6先估算成本再定，或交需求方在本机运行）。若要全部273个在合并结果上重跑，去掉`RED_LIST`，约3.5至4小时，交需求方在本机运行；这也是关闭「两级未受影响推论」的唯一办法。

## 与1.x的差异

本批没有跑1.x对照，没有新增语义，只汇总合入部分与1.x的已知差异（详见SSF-Q67 README第4节与BFD集成README「与1.x的差异」）。

- 极限气量：1.x只有round的`maxLambdaFraction`为0.995，其余形状为0.985；2.x的SSF-Q67资产七形状统一0.995，又加Q67颈部体积，n_max/n_std round 5.27对1.x 4.88，其余形状为1.x的1.7至1.9倍（需求方已确认可接受）。WorldTests里只有GS6-Q67、GS7-Q67用SSF-Q67资产，其余门与动态仍用legacy资产，读数与1.x口径的比较不变。
- max颈部：1.x的max只在颈根变宽，2.x的SSF-Q67资产颈根几乎不变宽，颈身鼓成收向结口的长锥。
- 静止边长：SSF-Q67资产的`unstretchedEdgeLength`是放气态边长，1.x与legacy资产是编译值；2.x World不读这一字段，probe路径的`ProbeAsset.masses`读它（SSF-Q67 README 1.4）。
- 空气阻力、滚动阻力与旋转设置项的差异沿用BFD集成README，本批不变。

## 限制

- 本批没有以全量模式跑任何红控：18个需重跑的交编排者，其余靠单独编译的预定门运行（旧判据的48个）与GS6、GS7扫描（118个）。扫描只证明SSF-Q67部分在这些红控下不陷入trap，不证明全量模式下其它门的顺序效应；后者对legacy资产按逐位不变推论，以全量运行为准。
- WorldTests里没有专门打GS6-Q67、GS7-Q67新判据的红控：GS6、GS7的8个红控都在legacy部分变红。`stretchArea`缺失、λ(1)越过截断这类故障由SSF-Q67的LF0c工具（R-LF14b、R-LF14c）与P3-M气体的RG7覆盖，不在WorldTests的登记表里。
- 255个未受影响的红控沿用此前的全量结果：219个来自`9e3bfd4`（128门，P3-INTEG-BFD-RED），36个来自`53cd666`（FIX-RED），日志在main `1e3c8df`的`phase3-integration-bfd-2026-09-24/math/`，本分支里没有。证据链是两级「未受影响」的推论（`9e3bfd4`到`53cd666`，再到本分支），中间没有在含W73与SSF-Q67的源码上以全量模式复核；只有全部273个在合并结果上重跑才能关闭。
- P3-M气体只跑了改`P3GasMediumMath.swift`的14个红控，改`P3RetreatController.swift`的18个没有跑（该文件两侧都没改）。
- 第二批预览的动态（`preview-2026-09-25/`）在`d3dbe8b`（不含边界阻力）上录制，本批没有在合并源码上重录。P3-D1极限数值检查（SSF-Q67第5节）同样没有在边界阻力开时复跑。
- SSF-Q67 README第8节的未决（0.995在P3-D2a、P3-D2b按LF9b、LF3、LF16、LF17重核，超λ_max的参考几何，C12对有孔形状只报告等）不因本次合并改变。

## 未决

- 是否为GS6-Q67补一个WorldTests红控（例如`WorldGas`不解码`maxNeckDisplacement`，使λ(1)越过截断），纳入同一张登记表。
- 预览动态与极限数值检查在边界阻力开时是否需要复跑，由编排者定。

## 文件

- `math/run-math.sh`：绿门与红控（登记与diff读`phase3-integration-bfd-2026-09-24/math/`）。
- `math/compare-green.py`、`math/compare-green.log`：可比性比对。
- `math/p3m-gas.sh`：P3-M气体绿门与改`P3GasMediumMath.swift`的红控。
- `math/gs-q67-scan.sh`：审查Q1的GS6、GS7扫描（按`RED_LIST`逐个打补丁、单独编译，只跑GS6与GS7，判定legacy失败、跑到-Q67行、抛出或trap）。
- 日志：`math/kernel-tests*.log`、`math/green*.log`、`math/p3m-contact-green.log`、`math/p3m-gas-green.log`、`math/p3m-gas-red-*.log`、`math/selfcheck-named-gates.log`与`math/selfcheck-named/`、`math/gs-q67-scan.log`与`math/gs-q67-scan/`、`math/ssf-static-red.log`、`math/ssf-lf0c.log`、`math/ssf-adapter-check.txt`。
- `phase3-integration-bfd-2026-09-24/math/`：`regen.sh`加`REGEN_OUT`，14个diff的行号重生。

## 提交

|提交|内容|
|---|---|
|`c56e8d5`|合并提交（无冲突）|
|`e7ea3d9`|diff重生、绿门与可比性、单独验证、SSF-Q67静态红控复跑、README|
|本行所在提交|按独立审查Q1、Q2：受影响红控判据改写为18个，GS6与GS7扫描118个（`gs-q67-scan.sh`），255个未受影响红控的全量证据来源与两级推论|
