# bunny与donut旋转下的水位出图

需求方2026-09-20提出：bunny预览里水未进入颈部与耳朵腔体，要求旋转各形态的bunny与donut，观察水能否顺利无阻碍地在各腔体之间流动。

本目录是**渲染侧**的观察：四档旋转（0°、90°、180°、270°），液面在世界里水平、取在球的垂直中点，各腔都给满输入。物理侧的腔间流动另见`../core-evidence/`。

## 资产结构（`Resources/meshes/*.balloonmesh`）

| 形状 | 腔 | 喉道 |
|---|---|---|
| bunny | 1个：`c1` | 3个：`t0`、`t1`、`nozzle` |
| donut | 6个：`s0`到`s5` | 1个：`nozzle` |
| round、heart、treble、notes | 1个 | 1个 |
| rabbit-cookie | 1个：`c1` | 2个：`t0`、`nozzle` |

bunny标准态各区的坐标范围：`c1`是y从-0.472到-0.185（下半的身体），`t0`是x从0.324到0.409、y从-0.203到-0.048（右耳），`t1`是x从0.187到0.272、y从-0.186到-0.048（左耳），`nozzle`在y约-0.475（底部结口）。整只球y从-0.479到-0.048。

**bunny的两只耳朵是喉道，不是腔**，各占21与20个顶点，占了球高的上三成。

## 观察结果

`bunny-rot180.png`把球转到耳朵朝下：**两只耳朵已经是整只球最低的部位，却完全没有水**，水在耳根处齐齐截断。其余三档同理，耳朵与颈部在任何姿态下都不着水。

`donut-rot0/90/180/270.png`：水位横穿六个扇区连续无缝，扇区边界上看不出接缝，渲染侧跨腔没有问题。

## 定位

不是渲染缺陷，也不是流动被阻挡，而是**耳朵与颈部在当前模型里根本不是液体承载区**。三处彼此一致地这样规定：

1. 资产：bunny只有`c1`一个腔，耳朵是喉道`t0`、`t1`。
2. 物理：开发指引3.2第3条「喉道区不记气体、不施加面积约束」；`PhysicsWorld.liquidSurfaces`按`where !region.isThroat`跳过喉道，喉道永远拿不到液面。
3. 渲染：`BalloonRenderer.liquidRegionTexture`只按`asset.chambers`建掩码，喉道恒为0号（无腔），并且既有测试`testLiquidMaskLeavesDonutHoleAndBunnyThroatUnpainted`明确锁定「bunny喉道不属于c1，满水也不能被邻腔染蓝」。

要让水进耳朵和颈部，必须改资产（把耳朵升级为腔）或改Core（让喉道承载液体），两者都在本任务包的文件边界之外，交回编排者。

顺带核对过一处渲染侧真会出问题的地方，结论是没有问题：`LiquidSurfaceSnapshot.region`取自`SoftBalloon.regions`的下标，而`liquidRegionTexture`的编号取自`asset.chambers`的次序，两者必须一致才不会串腔。`MeshInstantiation.makeRegions`先`append`全部腔再`append`全部喉道，所以腔的下标与`asset.chambers`逐一对应。donut六个腔正好用满`liquidOrigins[6]`与`chambers.prefix(6)`的上限，没有越界，但**上限就是6，再多的腔会被静默丢掉**，这一条登记为已知限制。
