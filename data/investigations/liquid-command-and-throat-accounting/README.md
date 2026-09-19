# 液体放气命令与末端附肢记账核查

## 范围与结论

本次只读核查main的`0a1689fdabe71cd58679126be8d9e6c96fe25f22`，没有运行测试或新探针，也没有修改产品源码和既有留档。核查覆盖用户可操作入口、`WorldCommand`、`PhysicsWorld`、`GasNetwork`、当前资产区域分类及直接相关测试。

原计划「放气命令只扣摩尔数不扣液体」不能整体成立：

- 「完全放气」存在液体清空路径，不是只扣摩尔数。`.inflate(mode:.toEmpty)`从`PhysicsWorld.swift:1869-1872`进入`GasNetwork.rampTotal(to:.empty)`，除把各腔摩尔数过渡到0外，还在`GasNetwork.swift:501-507`为每个有水的腔建立`deltaLiquid=-liquidVolume`斜坡。该逻辑从最初引入`GasNetwork`的提交`15ff5fb2`起就存在，旧`liquid-water-outflow/README.md:278`把`.toEmpty`也写成只扣摩尔数，是历史记录错误。单腔会按代码精确清空；多腔排空期间液体转移可能与逐腔斜坡交错，当前没有液体行为测试，本文不把多腔最终为0写成已实测。
- 「放气一次」和长按放气仍有真实缺陷。两者都调用`GasNetwork.removePuff`，该函数把设定体积换算成摩尔数，再由`drawDown`只按`totalMoles`建立`deltaMoles`斜坡，`deltaLiquid`固定为0（`GasNetwork.swift:421-477`）。纯水球的`totalMoles=0`，所以命令无任何效果；混合内容物先扣气体，气体耗尽后即停，剩余液体不变。
- 「更换气体」是等体积替换，不是放气。`.setGas`经`PhysicsWorld.swift:326-329`调用`replaceGas`；`GasMixture.replace`在气体换水时把当前气体体积加入`liquidVolume`并清空摩尔数，水换气体时按环境压强把液体体积换算成摩尔数并清空液体（`GasNetwork.swift:106-121、516-526`）。`GasNetworkTests.testReplaceGasKeepsMolesAndEqualVolumeLiquid`覆盖气体间替换及气体换水。
- 「解开气嘴」是独立的物理排水路径。`.openNozzle`只撤销打结，随后`GasNetwork.update`按喷口几何、膜压和液柱头逐子步排出内容物（`PhysicsWorld.swift:343-346`、`GasNetwork.swift:644-704`）。`LiquidOutflowTests.testOpenNozzleDrainsLiquid`已覆盖水量下降与水喷流。这不能替代用户明确执行的单次或长按放气。

## 用户入口到命令的实际映射

| 用户入口 | 命令 | 当前液体行为 |
|---|---|---|
| 气球右键菜单「放气」 | `.inflate(.deflateOnce)`，`ContextMenuController.swift:164-167` | 纯水无效；混合内容物只扣气体 |
| 菜单栏「全部放气一次」 | 每只球`.inflate(.deflateOnce)`，`AppDelegate.swift:1351-1353、2403` | 同上 |
| 快捷键「随机气球放气一次」「选中气球放气一次」 | `.inflate(.deflateOnce)`，`AppDelegate.swift:1916-1919` | 同上 |
| 按住气球并使用修饰键 | 默认option为持续充气、shift+option为持续放气；`InputRouter.swift:227-238`发`.inflateHoldBegin`，`PhysicsWorld.swift:270-290`每帧调用`removePuff`或加入内容物 | 持续充水有效，持续放水无效，方向不对称 |
| 气球右键菜单「完全放气」 | `.inflate(.toEmpty)`，`ContextMenuController.swift:168-172` | 气体和液体都有清空斜坡；自动充气启用时菜单禁用。多腔液体末态未实测 |
| 菜单栏「全部完全放气」 | 每只球`.inflate(.toEmpty)`，`AppDelegate.swift:1355-1357、2404` | 同上 |
| 右键「更换气体」、菜单栏「全部更换气体」、IPC`gas` | `.setGas`，`ContextMenuController.swift:180-183`、`AppDelegate.swift:1367-1370`、`IPCCommands.swift:233-240` | 等体积替换现有内容物 |
| 右键「更换充气气体」 | `.setNextGas`，`ContextMenuController.swift:184-186` | 只改变以后加入的介质，不替换当前内容物 |
| IPC`deflate` | 默认`.deflateOnce`；显式`mode=toEmpty`才完全放空，`IPCCommands.swift:226-231` | 默认仍有单次放气缺陷；`toEmpty`正确 |
| 「解开气嘴」及IPC`nozzle --tie false` | `.openNozzle` | 走实际喷口出流，不走`removePuff` |

单次与长按放气的缺陷可由完整产品入口到达：先用「更换气体」把任一球换成液态水，再点「放气」或按shift+option拖住该球。预期行为应与反向的充水操作一致，按「单次放气量」减少内容物；实际水量和形态不变。这里不需要假设罕见输入。

最小修改面是`GasNetwork.removePuff`及其斜坡记账，不需要新增`WorldCommand`、设置项或功能开关。纯液体腔没有可扣摩尔数时，应按请求的m³体积从相同目标腔扣`liquidVolume`；`.cursor`与`.uniform`沿用现有腔选择规则，`.nozzleRemove`沿用气嘴腔优先及其余腔补足规则。`.nozzleVent`还需要把实际扣除的液体体积交给现有水喷流推力口径，不能把水量伪装成摩尔数。混合内容物的先后顺序应由一次真实交互试验定案，不能仅凭函数名猜是先气后水还是按唇口液面选择。修复时至少需要同一`WorldCommand`入口的纯水单次放气、长按放气和现有完全放气对照；当前测试只覆盖气体单次放气、气体大幅过渡、等体积换水和解开气嘴排水，没有覆盖这三个液体命令行为。

## 喉道区是否应记账内容物

当前实现把所有`.throat`统一当作无内容物区域：

1. `GasNetwork.chamberIndices`只包含`!isThroat`区域，初始化、充放气、介质替换、气体流动和液体转移都只遍历这些腔（`GasNetwork.swift:327-345`）。
2. `syncRegions`对喉道强制`moles=0`，不从混合物同步内容物（`GasNetwork.swift:381-391`）。光标选腔也明确跳过喉道（`PhysicsWorld.swift:1887-1892`）。
3. 气嘴和两腔间细颈只使用相邻腔压差决定几何，或作为气液流动的截面与堰，不作为库存节点（`GasNetwork.swift:716-743、760-819`）。这一部分与`physics-algorithm-design.md:75-89`一致，也避免在很小的区域上新增独立压力和面积约束。
4. 水位快照同样排除所有喉道（`PhysicsWorld.swift:2925-2952`），所以渲染不会把任何喉道画成有水。

「所有喉道都不记账」对气嘴和真正连接两个腔的细颈是正确的，但对当前资产中的末端附肢不正确。资产生成器会把面积小于主腔8%、只连接一个喉道的耳尖小腔并入喉道，并明确记录为`end throat (appendage)`（`Partitioner.swift:296-327`）。当前实际资产中：

| 形状 | 末端附肢区域 | 资产邻腔 | 当前后果 |
|---|---|---|---|
| bunny | `t0`、`t1`两只耳朵，各21和20个顶点 | 都只邻接`c1`，且`isNozzle=false` | 耳朵没有气体或液体库存、没有液面和静压力 |
| rabbit-cookie | `t0`末端脚，25个顶点 | 只邻接`c1`，且`isNozzle=false` | 脚没有气体或液体库存、没有液面和静压力 |
| 气嘴 | 七形状的`nozzle` | 单邻腔但`isNozzle=true` | 作为出口和受压膜段，不应独立存储内容物 |
| 两腔间细颈 | 两个邻腔 | 作为导管 | 不应独立存储内容物 |

这不是理论角落。`data/assets/balloonc-report.md:10、14`记录了bunny耳朵与rabbit-cookie脚由末端小腔合并为附肢；`liquid-water-outflow/README.md:120、157`的现有半水结果已显示bunny与rabbit-cookie附肢只有轮廓、没有水色或液体静压力。把水球旋转到耳朵或脚朝下时，水仍只能留在主体腔，违反水应随重力进入可见封闭附肢的3D观感。因此「喉道不记账」虽与旧P1设计一致，产品行为仍有缺陷。

气嘴与所有喉道不能继续共享一个笼统的记账规则。最小分类已经存在于资产数据，不需要新框架：

- `isNozzle=true`继续无库存，由相邻腔供给喷流。
- 非气嘴且有两个邻腔的喉道继续无库存，只做导通截面。
- 非气嘴且只有一个邻腔的末端附肢应归该邻腔所有，共享同一份混合物和压力，不重新建立独立小腔压力。液面求解应在主体腔与其末端附肢的组合几何上分配同一份水，静压力和水位快照覆盖实际被淹没的附肢膜。

这种「附肢归父腔」做法保留了当初合并小腔以避免独立小腔失稳的原因，也避免把气嘴误装满水。修改面会涉及资产实例化时保留附肢归属、液面与静压力的组合几何、液体快照的区域归属；不需要改变气嘴喷流或两腔导通的库存模型。实施前应只做一个真实行为红测：半水bunny正立与倒立后，较低耳朵获得液体静压力且总液量守恒，同时气嘴区域和一个两腔细颈的库存仍为0。若组合几何不能在不破坏柔软回弹和耳朵形变的情况下稳定求液面，应停止该候选并改资产分区，不应把所有喉道直接加入`chamberIndices`重现已知小腔失稳。

## 最终判断

- 普通单次放气与长按放气：缺陷成立，纯水无效，混合内容物最终停在剩余液体。
- 完全放气：当前实现会同时调度摩尔数和液体清空，旧调查对此表述错误；单腔路径明确，多腔与腔间转移交错后的最终余量尚无测试证据。
- 更换介质：当前等体积记账正确；「更换充气气体」只是未来介质选择，不能与替换混淆。
- 气嘴与两腔间细颈不独立记账：正确。
- bunny耳朵与rabbit-cookie末端脚不参与液体分布：真实可达缺陷。它们应作为父腔的储液几何，而不是独立压力腔，也不应与气嘴共享无库存规则。
