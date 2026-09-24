# 第三阶段集成：SSF-Q67批与第二批预览并入边界阻力集成

日期2026-09-25，Claude Opus 5.5，worktree分支`claude/v2-integ-ssf-2026-09-25`，任务标识`P3-INTEG-SSF`。基点是`claude/v2-integ-bfd-fix-2026-09-25`的头`53cd666`（main上P3-A、P3-C1、P3-D1的集成加边界阻力与合并后补做，WorldTests 129门，红控273个，证据`phase3-integration-bfd-2026-09-24/README.md`，下称BFD集成），合入`claude/v2-preview2-2026-09-25`的头`7d43164`（基点main `594e4c8`，不含边界阻力）。后者含SSF-Q67批`d3dbe8b`（证据`ssf-q67-2026-09-25/README.md`，下称SSF-Q67）与第二批预览（只有`preview-2026-09-25/`证据）。所有运行都是离屏单线程数值跑数（`VECLIB_MAXIMUM_THREADS=1`），没有启动App，没有截屏，也没有调用浏览器。结论只限下文列出的门、红控与静态核对。

结论摘要：

- 合并`c56e8d5`：没有冲突。两侧改动的文件只在`WorldTests.swift`重叠，git自动合并，合并后该文件相对`53cd666`的增删行与SSF一侧相对合并基点`479169a`的增删行逐行相同。`WorldGas.swift`、`P3GasMediumMath.swift`与`probe/AssetAdapter.swift`只有SSF一侧改过，原样进入。门表不变，仍为129门。
- 绿门：KernelTests两后端59/59，WorldTests四份129/129，P3-M接触12/12，P3-M气体37/37。
- 可比性：确定性哈希下129个门与`53cd666`逐行相同（Accelerate与portable都是），GS6-Q67、GS7-Q67两行与`d3dbe8b`逐行相同，portable的这两行与Accelerate逐行相同。KernelTests两后端与P3-M接触的日志与`53cd666`逐字节相同。P3-M气体只有E6c一个舍入量不同（下文说明）。
- 红控：登记表仍是`phase3-integration-bfd-2026-09-24/math/red-registry.tsv`这一张（273个），用该目录的`regen.sh`重生到合并后的源码。登记表逐字节不变，重生方式与前次相同（上下文匹配243个、按改动行重锚17个、手工1个、新增12个），14个diff只有hunk行号变化（RD12、RD13、RD14、RD18、RD19、RD20、RD21、RD28、RD29、RD30、RD35、RD37、RD39、RF6），其余259个逐字节不变。受本次合并影响的48个WorldTests红控单独编译、只跑预定门，全部变红；P3-M气体中改`P3GasMediumMath.swift`的14个红控（含RG7）全部变红，变红的门与原日志相同；SSF-Q67的静态红控复跑一次，结果文件逐字节不变。
- 全量模式重跑交编排者：48个，命令见「交编排者的全量模式重跑」，估计45至55分钟。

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

判据：diff的改动行或上下文因合并变化，或故障与预定门所涉代码走到`WorldGas.swift`、`P3GasMediumMath.swift`或SSF-Q67改过的测试代码。

|红控|个数|理由|
|---|---|---|
|RD1至RD40|40|P3-D1气体的全部红控：所涉代码是`WorldGas`的登记与World的气体路径，腔响应的压力侧改走`stretchArea`；其中13个diff行号变化；RD18至RD20（GS6）与RD22、RD24、RD30、RD38、RD40（GS7）的预定门函数在SSF-Q67资产上多跑一遍|
|RF6|1|改`WorldTests.swift`，hunk行号变化|
|RX6、RX9、RX10|3|统一账本与段起点的气体变质量更新（W65、W67的toMax与toStandard），走`P3FillMap`的平衡压力与质量|
|RY3、RY10、RY11、RY12|4|充气变质量上的`D_ω`与朝向保持重定基（W69、W73），夹具在mole path上走`P3FillMap`|
|RG1至RG10、RE4至RE7|14（P3-M气体）|diff改`P3GasMediumMath.swift`，SSF-Q67改了同一文件；RG7由SSF-Q67按新行重锚|

其余225个WorldTests红控的diff逐字节不变，所涉代码（接触、摩擦、层级、手、边界阻力、材料）合并前后逐字节相同，legacy资产上129门逐行相同，所以`53cd666`上的全量结果对它们仍适用（见「限制」中门序与崩溃的说明）。

### 单独验证

WorldTests红控（`math/run-math.sh`，`SKIP_GREEN=1 NAMED_ONLY=1 JOBS=4`，每个红控单独编译、只跑预定门，构建目录`$TMPDIR/balloon-v2-integ-ssf/math`，分四批，共约20分钟）：48个全部变红（`math/selfcheck-named-gates.log`，逐个日志在`math/selfcheck-named/`）。GS6、GS7的8个红控都在legacy部分失败，例如RD18的登记常数对1.x相对差0.67，RD22的toStandard末态气量不等于固定n_std。

P3-M气体红控（`math/p3m-gas.sh`，默认只跑diff改`P3GasMediumMath.swift`的14个，约2分钟）：14个全部变红，每个的变红门与`phase3-math-2026-09-23/gas/red-*.log`相同；RG7在GS6b、GS6d、GS6e、GM3变红，与SSF-Q67的`results/p3m-gas-red-RG7.log`相同（`math/p3m-gas-red-*.log`）。改`P3RetreatController.swift`的18个红控不涉及本次合并，没有跑。

### SSF-Q67的静态红控复跑

照SSF-Q67 README第6节，在合并后的工作区运行（`TMPDIR`指向本批的暂存目录，Swift认证器也构建在那里）：

- `scripts/red_controls.py`（约1分50秒）：R-LF13至R-LF13g、R-LF14d、R-S1a、R-S1b在七形状上全红，R-S4在无孔五形状上全红（treble、donut按设计只报告），`all red True`；`results/red-controls.json`与`d3dbe8b`逐字节相同（`math/ssf-static-red.log`）。
- `lf0c/run-lf0c.sh`（编译合并后的`Kernel.swift`、`P3GasMediumMath.swift`、`WorldGas.swift`、`World.swift`）：LF0c通过，R-LF14b、R-LF14c在六个可登记形状上全红，`results/lf0c.json`逐字节相同（`math/ssf-lf0c.log`）。
- `adapter/run-adapter-check.sh`：输出与`results/adapter-check.txt`逐字节相同（`math/ssf-adapter-check.txt`）。

## 交编排者的全量模式重跑

任务标识P3-INTEG-SSF-RED。在本分支（或合并了本分支的worktree）上以全量模式（129门）重跑上表48个WorldTests红控。每个红控编译约1.5至2分钟、129门约2分钟，4路并行时每个约4分钟，48个约45至55分钟。构建目录用独立的`balloon-v2-integ-ssf-red/math`，与P3-INTEG-BFD-RED、P3-INTEG-BFD-FIX-RED以及本批单独验证的目录都分开。日志写本目录`math/red-<编号>.log`，状态行逐个输出，中断后可用同一命令缩短`RED_LIST`补跑。

`RD1 RD2 RD3 RD4 RD5 RD6 RD7 RD8 RD9 RD10 RD11 RD12 RD13 RD14 RD15 RD16 RD17 RD18 RD19 RD20 RD21 RD22 RD23 RD24 RD25 RD26 RD27 RD28 RD29 RD30 RD31 RD32 RD33 RD34 RD35 RD36 RD37 RD38 RD39 RD40 RF6 RX6 RX9 RX10 RY3 RY10 RY11 RY12`

`cd ~/Documents/Dev/BalloonSpace/.claude/worktrees/v2-integ-ssf-2026-09-25 && M=data/investigations/rehaul-2026-09/behavior-prototype/phase3-integration-ssf-2026-09-25/math && (echo "P3-INTEG-SSF-RED commit $(git rev-parse --short HEAD) start $(date '+%F %T')"; MATH_SCRATCH="${TMPDIR:-/tmp}/balloon-v2-integ-ssf-red/math" SKIP_GREEN=1 JOBS=4 RED_LIST="RD1 RD2 RD3 RD4 RD5 RD6 RD7 RD8 RD9 RD10 RD11 RD12 RD13 RD14 RD15 RD16 RD17 RD18 RD19 RD20 RD21 RD22 RD23 RD24 RD25 RD26 RD27 RD28 RD29 RD30 RD31 RD32 RD33 RD34 RD35 RD36 RD37 RD38 RD39 RD40 RF6 RX6 RX9 RX10 RY3 RY10 RY11 RY12" bash $M/run-math.sh; echo "P3-INTEG-SSF-RED end $(date '+%F %T')") 2>&1 | tee $M/run-math-ssf-red-$(date +%Y%m%d-%H%M).log`

与另两次运行的关系：P3-INTEG-BFD-FIX-RED的36个在`53cd666`的源码上，本批没有碰它；其中RX9、RX10、RY11、RY12与本表重合。若要在合并结果上一次跑完两份清单，把两个`RED_LIST`去重合并为80个（约1.5小时，超过1小时，交需求方在本机运行）。若要全部273个在合并结果上重跑，去掉`RED_LIST`，约3.5至4小时。

## 与1.x的差异

本批没有跑1.x对照，没有新增语义，只汇总合入部分与1.x的已知差异（详见SSF-Q67 README第4节与BFD集成README「与1.x的差异」）。

- 极限气量：1.x只有round的`maxLambdaFraction`为0.995，其余形状为0.985；2.x的SSF-Q67资产七形状统一0.995，又加Q67颈部体积，n_max/n_std round 5.27对1.x 4.88，其余形状为1.x的1.7至1.9倍（需求方已确认可接受）。WorldTests里只有GS6-Q67、GS7-Q67用SSF-Q67资产，其余门与动态仍用legacy资产，读数与1.x口径的比较不变。
- max颈部：1.x的max只在颈根变宽，2.x的SSF-Q67资产颈根几乎不变宽，颈身鼓成收向结口的长锥。
- 静止边长：SSF-Q67资产的`unstretchedEdgeLength`是放气态边长，1.x与legacy资产是编译值；2.x World不读这一字段，probe路径的`ProbeAsset.masses`读它（SSF-Q67 README 1.4）。
- 空气阻力、滚动阻力与旋转设置项的差异沿用BFD集成README，本批不变。

## 限制

- 只跑了受影响的48个WorldTests红控的预定门（单独编译），全量模式没有跑。全量模式里门序固定，GS6、GS7排在W62至W73与BM门之前；某个红控若在legacy部分通过而在新增的SSF-Q67部分陷入trap，其后的预定门不会运行。这种情况只可能出现在走到GS6、GS7的故障上，legacy与SSF-Q67两部分跑的是同一段代码、只换资产，本批没有逐个排除，以全量运行为准。
- WorldTests里没有专门打GS6-Q67、GS7-Q67新判据的红控：GS6、GS7的8个红控都在legacy部分变红。`stretchArea`缺失、λ(1)越过截断这类故障由SSF-Q67的LF0c工具（R-LF14b、R-LF14c）与P3-M气体的RG7覆盖，不在WorldTests的登记表里。
- 225个未受影响的红控沿用`53cd666`上的全量结果（P3-INTEG-BFD-RED与P3-INTEG-BFD-FIX-RED），本批没有在合并源码上重新确认。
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
- 日志：`math/kernel-tests*.log`、`math/green*.log`、`math/p3m-contact-green.log`、`math/p3m-gas-green.log`、`math/p3m-gas-red-*.log`、`math/selfcheck-named-gates.log`与`math/selfcheck-named/`、`math/ssf-static-red.log`、`math/ssf-lf0c.log`、`math/ssf-adapter-check.txt`。
- `phase3-integration-bfd-2026-09-24/math/`：`regen.sh`加`REGEN_OUT`，14个diff的行号重生。

## 提交

|提交|内容|
|---|---|
|`c56e8d5`|合并提交（无冲突）|
|本README所在提交|diff重生、绿门与可比性、单独验证、SSF-Q67静态红控复跑、README|
