# 现有水充放气命令的正确性修正

接`data/investigations/liquid-command-and-throat-accounting/README.md`的只读核查。本轮做真实红测、最小改动与直接验证，不新增水功能，不碰形态/排空模型。起点为main的`28c7afe`，独立worktree分支`claude/liquid-command-fix`，提交`79cecaa`（记账修正）、`0579b26`（提交号补记）、`d5029a4`（合入前修正），不合并main、未push。机器Apple M5 MacBook Air、16GB、macOS26.5.1，构建`swift build`与`scripts/dev/test_fast.sh`（SwiftPM debug），A到E用`swiftc -O`。

## 口径：两种，不能合并

**第一轮这里写错了，已在合入前修正节纠正。** 下面是修正后的口径。

单次命令与绝对目标是两种不同的计价，不能为了共用一个公式合并：

- **单次充放气的mL是泵口的环境体积口径**（Q2）。气体按n = p_env·V/RT折算，液体就是真实体积。这一条本来就对，没有改。
- **「标准充气」「完全充气」是到达标准/极限形态**（原需求`docs/requirements/BalloonBoard-requirements-v1.md`）。容量取目标几何的`Region.volume(area:)`，目标面积A = A_defl·λ²与`Region.molesForEquilibrium`取的是同一个。

`n_goal·RT/p_env`**不等于**目标几何容量：`molesForEquilibrium`算的是(p_env + p_膜)·V/RT，再除以单独的p_env会把膜压对应的那部分气量也当成液体体积。标准态多4.35%，极限态多110.33%。

也不能用`Region.standardVolume`代替`volume(standardArea)`：`standardVolume`在init里按团块系数A^1.5算，而donut的环扇区是`volumeModel == .tube`（`MeshAsset.swift:266`对`ringSector`设定），两者不是同一个数。这一条按源码核对过，没有凭字段名替代。

气液混合时共用**一份**容量，用占用率`n/n_goal + V_liq/V_goal`表达：无水时回到原气量目标（干气因此逐位不变），无气时回到实际液体容量。超出时两者按各自份额等比例退回到合计为1。

**一处归因更正**：第一轮README称「`GasMixture.replace`（Q8等体积更换）早就是这么算的」，不准确。`replace`并非两向都用`nRT/p_env`：气体换水时用的是调用方传入的**当前实际气体体积**`currentGasVolume`（由`replaceGas`按平衡几何算出），只有水换气时才按环境压强把液体体积折成摩尔数。它没有用`nRT/p_env`定义目标液体容量，不能拿来给本轮的容量口径背书。

## 实测确认的缺陷与修正

### 一、单次与持续充水同时灌进一口空气

`PhysicsWorld`的`.once`与长按充气先用`nextGas.isLiquid ? .air : nextGas`调`addPuff`，再额外调私有`addLiquid`。选水时这两步都会执行，于是一条命令既加了一口空气又加了一口水。留档里提醒过「不能把水量增加当作正确充水」，实测确实如此。

修正：`addPuff`成为唯一加料入口，`species.isLiquid`时在同一函数内走液体分支；删除`PhysicsWorld.addLiquid`私有旁路与两处`nextGas.isLiquid ? .air : nextGas`。

### 二、加水绕过平滑、过充许可与「均匀」位置

原`addLiquid`直接`mix.liquidVolume += volume`再`setMixture`，一步到位：单次平滑（Q20默认0.1 s）对水无效。它的`switch`只列了`.cursor`，`.uniform`落进`default`归到气嘴腔，于是「均匀」充水实际只灌一个腔。它也不过问`allowOverInflation`。

修正：新增`distribute(deltaLiquid:placement:cursorChamber:duration:)`，与加气的`distribute`共用同一套位置份额（气嘴腔、光标腔、按标准容积摊到所有腔），走同一条`GasRamp`因而吃同一个平滑；过充许可用`equivalentVolumeRoom`按上面的统一口径判断。

### 三、纯水放气完全无效，混合内容物只扣气体

`removePuff`把请求体积折成摩尔数交给`drawDown`，`deltaLiquid`恒为0。纯水球`totalMoles`为0，命令整条落空；混合内容物扣完气体即停，水一滴不减。普通放气、全部放气一次、快捷键、长按放气、IPC默认`deflate`都走这里。

修正：`removePuff`先按位置确定被扣库存，再决定介质分配：

- `.nozzleRemove`、`.cursor`、`.uniform`是凭空移除，没有出口可言，按被选库存里**气体等效体积与液体真实体积的比例**同时扣两种，免得只扣一种、另一种永远留着。
- `.nozzleVent`是真的往外放，复用唇口浸没判断（下面第五条）决定放出来的是水还是气，与喷流同一口径。

液体部分由新增的`drawDownLiquid`分摊，沿用`drawDown`「主腔优先、但不把它压到其余腔含量之下、扣不动的部分按现有存量摊给其余腔」的同一套理由（决策111：donut只认气嘴腔会把一个扇区抽干，而扣不动的部分被`max(...,0)`静默夹掉，用户持续放气毫无反应）。`.uniform`按各腔可扣水量摊，覆盖所有现有腔，没有水的腔分到0。

`availableLiquid`扣掉了已排队未生效的扣减量，所以连续输入不会对同一份水重复预留，也就不会出现负库存。

### 四、完全放气会留下一腔残水（留档的未决项，实测为真）

留档写「多腔与腔间转移交错后的最终余量尚无测试证据」。本轮实测：donut开重力、换水后`.toEmpty`，残留0.40 L量级。原因是`rampTotal(.empty)`按**命令时刻**的存量建固定`deltaLiquid`斜坡，而排空期间`transferLiquid`还在按重力把水从高腔搬到低腔，接收腔多出来的那部分没人负责。

修正：完全放气的液体段改为盯住**当前**存量，按剩余时长匀速排空（`GasRamp.drainsLiquidToEmpty`）。最后一步的比例恰为1，无论中途被搬进来多少水都归零。气体段不动。

### 五、「气嘴向外放气」放水没有推力，且推力口径是错的

原来用`r.species = .liquidWater`借位标记「这段是向外放」，推力按`F = ṅ·M·v_jet`算。纯水球走这条根本没有扣减，也就没有任何推力。

修正：

- 唇口浸没判断抽成`lipDischarge(env:)`，返回「出水还是出气」与出水时的液柱静压。喷流（解开气嘴）与向外放气共用这一份，不各写一套。`update`里喷流分支的数值没有变，只是换成调用同一个函数。
- `GasRamp`增加真正的`vented`字段。加入真实液体斜坡之后，借用`species`无法与「一段真的在减水的斜坡」区分开，这个借位必须拆掉。
- 向外放水的推力按实际排出的水质量算：ṁ = ρ_water·V̇，v_jet = √(2·Δp_drive/ρ_water)，与喷流分支同一托里拆利口径。不把水的体积折成摩尔数再乘气体摩尔质量，那样既不是真实质量也不是真实速度。

### 六、自动充气往纯水球里打空气

`autoInflateSpecies`在选水时回退成`.air`，且「满没满」只看`totalMoles`。纯水球的`totalMoles`恒为0，于是自动充气会一直往水球里打气直到标准摩尔数。

修正：有液体在场或选定介质是液体时，按统一口径判断是否已满并加入选定介质；干气无液体时走原分支，算式一字未改。

### 七、标准与完全充气把两份满容量叠起来

`rampTotal`的目标只按摩尔数算，选水时又回退成`.air`。纯水球执行「标准充气」会在水还留着的情况下再灌一份标准气量。

修正：干气且选定介质非液体时走原摩尔数分支，算式一字未改；一旦有液体在场或选的是液体，改按环境等效体积算目标，不足的部分用选定介质补足，超出的部分按两种内容物各自占的体积比例退。`rampTotal`因此需要环境，新增`env`参数，三处`PhysicsWorld`调用与一处`KeyframeGenerator`调用同步更新（后者传的是它本来就有的`env`，介质是`.air`、无液体，走原分支）。

## 明确正确、未改的路径

- **更换介质`.setGas(.liquidWater)`**：等体积替换，`GasMixture.replace`的记账正确，本轮发现不影响它。未改。
- **解开气嘴排水**：走`GasNetwork.update`的喷口出流，是独立的真实物理路径，不是命令记账。未改，只把唇口判断抽成共用函数，数值不变。
- **干气单次充放气**：`testDryGasSinglePuffAndDeflateStillWork`在改动前就是绿的，是既有正确路径，这里只钉住它没被液体改动波及。
- **出生与恢复气球**（`PhysicsWorld:1111、1154`的`nextGas.isLiquid ? .air : nextGas`）：不在本任务列出的命令入口内（单次、持续、标准、完全、自动充气），且改它会牵动出生形态与大量既有测试。如实记录，未改。
- **喉道不记账与末端附肢**：属于另一个模型任务（A2、C8、末端附肢进入液体），本包不做。

## 红绿与验证

被测动作一律经真实`WorldCommand`入口。少数用例的**准备阶段**直接调`gas.setMixture`造出没有对应单条产品命令的初始状态（混合内容物、只有部分腔有水、气嘴腔无水），准备之后被测的仍是真实命令。第一轮README与测试文件头写的「不直接调`GasNetwork`」不准确，已更正。新增`Tests/BalloonCoreTests/LiquidCommandTests.swift`。

- **第一轮改前**：日志实际执行**11项，10红1绿**。原始日志`red-before.log`。唯一未失败的是`testDryGasSinglePuffAndDeflateStillWork`（干气路径本来正确）。`testSevenShapesContentsAfterWaterCommands`当时尚未加入，**它不是那10项红测中的一项**。
- **第一轮改后**：加入七形状烟雾用例后共**12项全绿**。原始日志`green-after.log`。
- **合入前修正轮**：新增9项，其中**7项红**（`round2-red-before.log`）；修正后全部21项绿（`round2-green-after.log`）。

红的10项与各自钉住的失败：

| 用例 | 改前实际 |
|---|---|
| `testSingleWaterPuffAddsOnlyWater` | 充水同时加入了空气 |
| `testSingleWaterPuffFollowsPuffSmoothing` | 水一步到位，不走平滑 |
| `testUniformWaterPuffCoversAllChambers` | 均匀充水只进了气嘴腔 |
| `testSingleDeflateRemovesWaterFromPureWaterBalloon` | 水量一点没变 |
| `testHoldDeflateRemovesWaterContinuously` | 水量一点没变 |
| `testMixedContentDeflateRemovesBothByEquivalentVolume` | 只扣气体，水不动 |
| `testNozzleVentDeflateOfWaterProducesThrustOpposingNozzle` | 无扣减、无推力，方向判据为正 |
| `testStandardInflateWithWaterSelectedDoesNotStackTwoFullCapacities` | 水上再叠一份标准气量 |
| `testAutoInflateWithWaterSelectedDoesNotPumpAirIntoWaterBalloon` | 往水球里打进0.0641 mol空气 |
| `testFullDeflateEmptiesMultiChamberWater` | donut残留4.017e-4 m³水 |

**既有套件**：`GasNetworkTests`11、`LiquidOutflowTests`8、`WaterGrabTests`2、`HydrostaticsTests`3、`ReferenceExperimentTests`7、`WorldTests`13、`LegacyPhysicsWorldTests`5，共49项0失败。日志`related-suites.log`。

**A到E参考对照**：`compare_reference.py`68项0失败（`reference-A-E-after.md`）；去掉`elapsedSeconds`后与仓库基线`data/tests/swift-reference-run-2026-09-19.json`**两种口径的md5都逐位相同**：紧凑`5f3d81379cfd2a76207b7d702f27de96`、默认`bdcf5a12deee0385682f45ed7305dacd`，与提交`a24a72e`、`5e5fe8a`记录的历史值一致。干气路径确实没有被改动波及。`data/tests/amalgam.swift`按既有约定随Core改动重新生成后一并提交。

```
python3 scripts/dev/amalgamate.py
swiftc -O data/tests/amalgam.swift -o <harness> && <harness> A B C D E --time > <json>
python3 scripts/dev/compare_reference.py <json> -o <md>
```

**七形状内容物烟雾验证**（`seven-shapes-contents.md`）：同一串命令`setGas(.liquidWater)` → `inflate(.deflateOnce)` → `setNextGas(.liquidWater)` + `inflate(.once)`，七个形状都精确减去再加回771.1 mL并回到原值，残余气体全为0 mol。

| 形状 | 腔数 | 换水后(L) | 放一次后(L) | 充一次后(L) | 残余气体(mol) |
|---|---|---|---|---|---|
| bunny | 1 | 9.3800 | 8.6089 | 9.3800 | 0 |
| donut | 6 | 5.9306 | 5.1595 | 5.9306 | 0 |
| heart | 1 | 14.9509 | 14.1798 | 14.9509 | 0 |
| notes | 1 | 14.8616 | 14.0904 | 14.8616 | 0 |
| rabbit-cookie | 1 | 10.8046 | 10.0335 | 10.8046 | 0 |
| round | 1 | 14.9820 | 14.2109 | 14.9820 | 0 |
| treble | 1 | 14.8623 | 14.0911 | 14.8623 | 0 |

bunny与rabbit-cookie在这里是1腔，与留档「末端附肢被并进喉道、不参与内容物」一致，不是本轮改动造成的。

## 重跑入口

```
scripts/dev/test_fast.sh --filter LiquidCommandTests --scratch-path <scratch>
scripts/dev/test_fast.sh --filter GasNetworkTests --filter LiquidOutflowTests --filter WaterGrabTests --filter HydrostaticsTests --filter ReferenceExperimentTests --filter WorldTests --scratch-path <scratch>
BALLOON_LIQUID_CONTENTS_OUTPUT=<路径> scripts/dev/test_fast.sh --filter LiquidCommandTests/testSevenShapesContentsAfterWaterCommands --scratch-path <scratch>
```

## 合入前修正（接`79cecaa`、`0579b26`）

主代理与Sol的复核见`data/investigations/liquid-command-and-throat-accounting/integration-review/`。本节是据此做的修正。两项阻塞我先用真实`WorldCommand`独立复现，数字与复核一致，不是照单接受。

### 阻塞一：绝对目标的液体容量用错了计价

第一轮把`n_goal·RT/p_env`当成液体的目标容量。`standardMolesPerChamber`与`maxMolesPerChamber`来自`Region.molesForEquilibrium`，算的是(p_env + p_膜)·V/RT，除以单独的p_env就把膜压对应的气量也算成了液体体积。极限态膜压大得多，误差被放大一倍以上，直接越过该命令声明的极限几何。

独立复现（round纯水，真实命令）：

| 命令 | 改前最终水量(L) | 目标几何容量(L) | 比例 | 改后最终水量(L) |
|---|---:|---:|---:|---:|
| 标准充气 | 15.633902 | 14.981805 | 1.043526 | 落在目标±1%内 |
| 完全充气 | 76.247110 | 36.251649 | 2.103273 | 落在目标±1%内 |

修正提交`d5029a4`的提交说明把上述L数值误写为mL；历史提交说明不改，本表以原始m³输出换算后的L为准。

修正：新增`targetVolume(chamber:target:)`取目标面积A = A_defl·λ²处的`volume(area:)`，λ分别是`lambdaStd`与`maxLambdaFraction·law.lambdaMax`（沿用既有目标定义与倍率，没有另设形态）。`rampTotal`的液体分支改用占用率`n/n_goal + V_liq/V_goal`，目标为1。

**同一容量定义同时用到了另外两个入口**，不是只修`rampTotal`：`standardOccupancy()`与`standardGoals()`供禁止过充时的剩余容量（`addPuff`两个分支）与自动充气的停止条件共用。待生效斜坡按现有命令语义计入占用率，不叠两份满容量。

### 阻塞二：完全放气没有覆盖待生效的充水

`rampTotal(.empty)`只给命令时`liquidVolume > 0`的腔建清空段，也没处理已排队未生效的正液体斜坡。单次平滑2秒、清空过渡0.5秒时，清空段跑完后旧充水继续灌回，771.120mL全部残留。

修正明确了旧斜坡与新绝对命令的先后含义：完全放气是绝对目标，**接管取消命令当时已排队的充水斜坡**（`deltaLiquid > 0`且非清空段）。取消的只是这一批；之后用户再发的新充水命令是新输入，不受影响，由`testWaterPuffAfterFullDeflateStillWorks`钉住（该用例改前就是绿，这里只是确认没有被改成无条件永久禁止）。同时清空段改为**每个腔都建**，因为排空期间`transferLiquid`会把水搬进原本没水的腔；`update`里清空段的触发条件相应改成认`drainsLiquidToEmpty`而不是`deltaLiquid != 0`，否则当前为空的腔拿不到段。

donut局部有水场景实测：改前残留3.78075e-4 m³，改后低于标准几何容量的1e-3。

### 源码线索：确认为真，已修

`removePuff`先只按主腔的`liquidAvailable`选介质，再调用会向其余腔分摊的`drawDownLiquid`。最小复现用donut：气嘴腔无水、其余腔有水、全球无气（重力把水从上方气嘴腔搬到下方腔之后的正常状态，准备阶段用`setMixture`造出）。改前扣水量为0，整条命令落空。

修正：选介质的库存范围改成`chamberIndices`，与`drawDown`／`drawDownLiquid`真正会扣到的范围一致。这是既有「主腔不足时从其他腔取内容物」语义的一部分，没有引入新的输水模型。

`.nozzleVent`不在此列：它由唇口浸没判断决定介质，物理出口就在唇口，气嘴腔没水时本来就不该有水出来。如实记录为有意保留。

### 本轮红绿

新增9项，改前**7项红**：`testPureWaterStandardInflateReachesStandardGeometricVolume`、`testPureWaterMaxInflateReachesMaxGeometricVolume`、`testAutoInflateWithWaterStopsAtStandardGeometricVolume`、`testOverInflationGateWithWaterStopsAtStandardGeometricVolume`、`testFullDeflateCancelsPendingWaterPuff`、`testFullDeflateEmptiesChamberThatReceivesTransferredWater`、`testNozzleRemoveDeflateTakesWaterFromOtherChambersWhenNozzleChamberIsDry`。

改前就绿的2项如实记录为改前正确：`testWaterPuffAfterFullDeflateStillWorks`、`testMixedStandardInflateSharesOneCapacity`（第一轮的混合目标分支在这个欠量混合输入上已经落在一份容量内）。

修正后**全部21项绿**（`round2-green-after.log`）。相关49项仍0失败（`round2-related-suites.log`）。A到E仍68项0失败，两种口径md5仍与仓库基线逐位相同。七形状烟雾表与第一轮逐行相同。

测试里的容量判据由测试自己按`Region`的公开口径算（`targetGeometricVolume`用`region.volume(area: deflatedArea·λ²)`），不调用被测的新helper，也没有把容差放宽到10%去掩盖单位错误：纯水标准与极限用的是±1%。

### 本轮未验收

- 光标位置的充放水、均匀放水没有直接行为回归。
- 水推力只断言方向与水量下降，没有断言推力大小，所以「推力来自真实排出的水质量」在本轮仍只是实现口径，不是实测结论。
- `.nozzleVent`在气嘴腔无水而其余腔有水时不出水，按物理判断是有意行为，没有为它写回归。

这三项留作未验收，没有为它们新增防护或开关。

## 边界

改动文件仅`Sources/BalloonCore/GasNetwork.swift`、`Sources/BalloonCore/PhysicsWorld.swift`（只在命令分发附近）、`Sources/BalloonMeshKit/KeyframeGenerator.swift`（一处调用点跟随签名）、`Tests/BalloonCoreTests/LiquidCommandTests.swift`（新增）与`Tests/BalloonCoreTests/GasNetworkTests.swift`（一处调用点跟随签名）。未动`ContactSolver`、`SoftBalloon`、`Region`、资产与Renderer，未改真实气嘴解开后的流量模型与物理本构。没有新增设置项、功能开关、哈希或兼容层；`GasRamp`新增的两个字段是内部结构体的状态，不是用户可见开关，理由见第四、五条。未跑全量测试，未启动主应用，未出包，未push，未合并main。共享决策与状态文件未编辑，留给主代理合并时登记。
