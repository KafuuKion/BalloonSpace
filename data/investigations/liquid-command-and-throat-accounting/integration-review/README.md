# 水充放气命令候选合入复核

## 结论

提交`79cecaa`与文档补记`0579b26`暂不应合入。两项有界复现均走真实`WorldCommand`入口，并确认用户正常命令组合仍有缺陷：

1. 同一输入批次先安排2秒平滑的单次充水，再立即执行完全放空。3秒后请求的771.120mL水全部残留，完全放空没有覆盖尚未生效的充水斜坡。
2. 纯水round执行标准充气后，最终水量是标准目标几何容量的104.353%；执行完全充气后，最终水量是极限目标几何容量的210.327%。用`目标摩尔数*RT/p_env`作为液体目标体积不等于目标几何的`Region.volume(area:)`。

本次没有修改候选源码，没有运行旧49项、参考试验或全量测试。探针基于`0579b26969b8800256cbc3bde5e4a97e6c4430db`的隔离源码，用`swiftc -O`编译；原始结果见[results.json](results.json)，stderr见[probe.stderr](probe.stderr)，内容为空。

## 复现一：待生效充水后立即完全放空

输入使用默认round与真实命令：`setNextGas(.liquidWater)`、`inflate(.once)`、`inflate(.toEmpty)`放在同一批，单次充水平滑设为2秒，完全放空过渡为0.5秒。没有直接改`GasNetwork`库存。

| 读数 | 数值 |
|---|---:|
| 请求充水量 | 771.120mL |
| 命令批次首帧后当前水量 | 6.426mL |
| 命令批次首帧后待生效水量 | 764.694mL |
| 3秒后水量 | 771.120mL |
| 3秒后气体摩尔数 | 1.154e-16mol |
| 残水/标准几何容量 | 5.147% |

`GasNetwork.rampTotal(.empty)`只为命令当时`mixtures[ci].liquidVolume>0`的腔建立`drainsLiquidToEmpty`段（候选`GasNetwork.swift:716-723`），也没有取消已排队的正液体斜坡。这个输入中完全放空命令执行时水还在pending斜坡里，因此没有清水段，后续充水斜坡照常把771.120mL全部加入。

同一代码结构还有一个必须直接回归的多腔情况：命令时无水的腔不会获得清水段，但完全放空期间`transferLiquid`仍可能把水搬进该腔。当前已有donut测试先用`setGas(.liquidWater)`让所有腔都有水，不能覆盖原本为空的接收腔。

## 复现二：标准与极限液体目标

两组均先用真实`setGas(.liquidWater)`等体积换水，再分别发送`setNextGas(.liquidWater)`与`inflate(.toStandard/.toMax)`，推进1.5秒。目标几何容量直接读取同一round腔的`Region.volume(area:)`：标准使用`standardArea`，极限使用`deflatedArea*(maxLambdaFraction*law.lambdaMax)^2`。

| 命令 | 初始水量（L） | 最终水量（L） | 目标几何容量（L） | 最终/几何容量 |
|---|---:|---:|---:|---:|
| 标准充气 | 14.982039 | 15.633902 | 14.981805 | 1.043526 |
| 完全充气 | 14.982039 | 76.247110 | 36.251649 | 2.103273 |

最终水量逐位跟随候选计算的`targetMoles*RT/p_env`，而不是目标几何容量。`standardMolesPerChamber`和`maxMolesPerChamber`是带膜平衡压差的气体目标摩尔数；再除以单独的环境压强会把膜压对应的气体量也当成液体体积。标准态多4.35%，极限态多110.33%，后者会直接越过该命令声明的极限几何。

该错误位于候选`GasNetwork.swift:663-715`。`equivalentVolumeRoom`和自动充气也用相同的`standardMoles*RT/p_env`容量（候选`GasNetwork.swift:423-456、833-859`），所以「禁止过充」与纯水自动充气的停止点不能由现有测试证明正确。README所称「`GasMixture.replace`早就是同一口径」也不准确：更换介质实际传入当前平衡几何的`currentGasVolume`（候选`GasNetwork.swift:733-740`），没有用`nRT/p_env`定义目标液体容量。

## 现有测试与日志核对

新增`LiquidCommandTests`最终共有12个用例。改前日志实际运行11个：10个失败，`testDryGasSinglePuffAndDeflateStillWork`是唯一未失败用例；七形状内容物烟雾用例当时尚未加入。改后日志运行12个并全部通过。因此准确写法应是「改前11项，10红1绿；改后增加七形状用例，共12绿」，不能写成「改前12项中10项红」。

改后12项和相关49项日志的进度计数、退出码与README列出的套件数量一致。相关49项为`GasNetworkTests`11、`LiquidOutflowTests`8、`WaterGrabTests`2、`HydrostaticsTests`3、`ReferenceExperimentTests`7、`WorldTests`13、`LegacyPhysicsWorldTests`5，合计49。

测试中的命令动作都通过`world.step(...commands:)`进入真实`WorldCommand`分发。唯一例外是混合内容物用例的准备阶段直接调用`gas.setMixture`造50%气、50%水（`LiquidCommandTests.swift:148-161`），随后被测的单次放气仍是真实命令。因此文件头与README的「不直接调GasNetwork」表述不准确，但不影响该用例对混合放气动作的验证。

现有覆盖边界如下：

- 位置只直接覆盖默认气嘴位置和均匀充水；没有覆盖光标位置，也没有直接覆盖均匀放水。
- 平滑直接覆盖单次充水的中间量和最终量。
- 混合放气、完全放空、七形状单次充放水均有真实命令断言。
- 水推力用例断言水量减少和反作用方向，但没有断言推力大小，因此不能支持README中「推力来自真实排出的水质量」的定量结论。
- `allowOverInflation=false`、欠量纯水自动充气和纯水完全充气没有直接行为回归。现有标准充气与自动充气用例只断言介质或错误的环境等效容量，没有验证正确的目标几何容量、极限容量或禁止过充停止点。原标准充气用例的实际水量14.982L低于错误定义的15.634L容量，因此确实进入补水分支，不能写成没有进入。

干气正确路径有直接回归，且改前就是绿。A到E参考记录为68项通过，相关49项通过。`KeyframeGenerator.swift:71`的两行差异只是给新增`env`参数传入函数内原本已有的`GasEnvironment.standardAir`。该调用使用`.air`且无液体，`rampTotal`明确进入原干气分支，所以这两行不改变关键帧目标或资产行为。

## 修正后必须补的直接检查

1. 待生效充水斜坡与完全放空同批输入，最终气体和液体都归零；另用局部有水的多腔球确认排空期间收水的原空腔也归零。失败说明完全放空仍没有覆盖pending或后来转入的液体。
2. 纯水round从欠量状态执行标准充气和完全充气，最终液量分别等于标准与极限`Region.volume(area:)`，且不混入气体。失败说明液体目标仍沿用气体的环境等效摩尔容量。
3. 纯水欠量时的自动充气和`allowOverInflation=false`单次充水分别在标准几何容量停止。失败说明共享容量判断仍会把水装到带膜压的气体等效体积。

这些检查只覆盖本次确认的正常命令路径。光标位置和推力定量可以在对应语义要合入时补，但不需要为本次两个已确认缺陷扩展新的框架或参数矩阵。

## 复现命令

```bash
git archive 0579b26 | tar -x -C /private/tmp/balloon-liquid-command-review

cd /private/tmp/balloon-liquid-command-review
python3 scripts/dev/amalgamate.py \
  --harness ~/Documents/Dev/BalloonSpace/data/investigations/liquid-command-and-throat-accounting/integration-review/liquid_command_integration_probe.swift \
  -o /private/tmp/balloon-liquid-command-review-build/integration_probe.swift

CLANG_MODULE_CACHE_PATH=/private/tmp/balloon-liquid-command-review-build/module-cache \
SWIFT_MODULE_CACHE_PATH=/private/tmp/balloon-liquid-command-review-build/module-cache \
swiftc -O /private/tmp/balloon-liquid-command-review-build/integration_probe.swift \
  -o /private/tmp/balloon-liquid-command-review-build/integration_probe

/private/tmp/balloon-liquid-command-review-build/integration_probe \
  --head 0579b26969b8800256cbc3bde5e4a97e6c4430db \
  > ~/Documents/Dev/BalloonSpace/data/investigations/liquid-command-and-throat-accounting/integration-review/results.json \
  2> ~/Documents/Dev/BalloonSpace/data/investigations/liquid-command-and-throat-accounting/integration-review/probe.stderr
```

## 修正候选`d5029a4`与`f642c58`复核及main集成

后续修正候选已经覆盖本页确认的两个阻塞，代码和已有定向证据可以进入main集成验证。本节只复核`0579b26..f642c58`的新差异，没有重新审查第一轮未变代码，也没有重复运行已有套件。

| 检查 | 可能失败及处理 | 复核结果 |
|---|---|---|
| 待生效充水后完全放空 | 若旧正液体斜坡仍继续，阻止合入 | `.empty`先移除命令前已排队的正液体斜坡，再为全部腔建立清空段；对应真实命令测试改前残留771.120mL，改后通过 |
| 原空腔在排空期间收水 | 若只有命令时有水的腔被清空，阻止合入 | 清空段不再按当前液量筛腔，所有腔都建立；donut局部有水测试改前残留378.075mL，改后通过 |
| 标准与极限液体目标 | 若仍用`n_goal*RT/p_env`，阻止合入 | `targetVolume`直接取目标面积的`Region.volume(area:)`；round标准与极限测试均以独立几何公式断言±1%，改前失败、改后通过 |
| 自动充水与禁止过充 | 若停止点仍是错误环境等效容量，阻止合入 | 两者共用按目标几何容量计价的标准占用率；新增两个欠量纯水测试改前失败、改后通过 |
| 气嘴主腔无水时普通放水 | 若介质判断只看主腔而`drawDown`实际会取其他腔，阻止合入 | 库存判断改看全部`chamberIndices`，与既有`drawDown`和`drawDownLiquid`的主腔优先、余量向其他腔分摊语义一致；改前扣水0，改后通过 |
| 干气路径 | 若液体容量改动进入无液体`.air`分支，要求回退 | 干气仍走原摩尔数分支；新增提交没有改变该分支，49项相关套件与A到E参考均通过 |

完全放空修正位于候选`GasNetwork.swift:769-791`。它只取消命令当时已经排队的正液体斜坡；完全放空后再发送的新充水仍生效，并有独立绿测。`update`在`GasNetwork.swift:885-895`识别零初始量的`drainsLiquidToEmpty`段，所以原空腔后来收到水时也会被清空。

目标几何容量修正位于候选`GasNetwork.swift:451-510、714-768、900-944`。标准使用`lambdaStd`，极限使用`maxLambdaFraction*law.lambdaMax`，与既有气体目标几何一致。混合内容物以`n/n_goal+V_liq/V_goal=1`共用一份容量。无液体且介质为`.air`时`usesVolume=false`，继续执行原`standardMolesPerChamber/maxMolesPerChamber`分支。

源线索库存范围修正位于候选`GasNetwork.swift:518-577`。`.nozzleRemove`、`.cursor`和`.uniform`最终都可能由既有`drawDown`方法从主腔以外取库存，因此介质比例查看全部腔与实际扣减范围一致。`.nozzleVent`仍由唇口浸没决定介质，没有被改成从远端腔直接放水，边界正确。

新增9项的红绿记录自洽：改前21项中新增测试有7项红、2项绿；修正后21项全绿。`round2-red-before.log`列出的7个失败用例和README一致，汇总中的「隔离重跑合计失败=8」是因为禁止过充用例含2个失败断言，不是多出第8个失败用例。`round2-related-suites.log`记录49项、0失败；A到E留档仍为68项、0失败，数值表未变化，只把输入文件名从`ref-after.json`更新为`ref-after2.json`。

候选按`79cecaa`、`0579b26`、`d5029a4`、`f642c58`进入main，集成结果为`ed0c06a9af328dc4b950e626c26e10ff151d9938`。合入后定向验证70/70通过，A到E参考68/68通过，两种JSON口径md5分别为`5f3d81379cfd2a76207b7d702f27de96`和`bdcf5a12deee0385682f45ed7305dacd`，与门禁要求一致。

```bash
scripts/dev/test_fast.sh \
  --scratch-path .build-liquid-merge \
  --filter LiquidCommandTests

scripts/dev/test_fast.sh \
  --scratch-path .build-liquid-merge \
  --filter GasNetworkTests \
  --filter LiquidOutflowTests \
  --filter WaterGrabTests \
  --filter HydrostaticsTests \
  --filter ReferenceExperimentTests \
  --filter WorldTests \
  --filter LegacyPhysicsWorldTests
```

上述验证确认命令记账修正已进入main。A2液体输送、C8水模型与真实动态、B11非气嘴附肢库存仍未完成；下一批液体输送任务包仅已准备转发，尚未启动。本轮不把命令层验证扩大为A2或C8完成。
