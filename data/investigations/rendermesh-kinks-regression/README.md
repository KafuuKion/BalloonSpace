# RenderMeshTests.testSmoothingReducesKinks 回归排查（2026-09-18）

## 结论（先说结果）

`testSmoothingReducesKinks` 里失败的是第二条断言（`RenderMeshTests.swift:65`，`r1 / r0` 相对 `1.0` 容差 `0.01`），
量的是「预平滑前后、donut 放气态轮廓上离质心最远的那个点，半径缩小了多少」。这个最远点**在改动前后都
落在气嘴/结口区**（`nozzle.vertices = [93,94,95,0,1,2]`，最远点是 `knot`(94) 或 `lip`(95)），不是主体圆周上的点。

引入回归的提交是 **`26a0db3`**（决策193：逐形状颈宽颈长与气嘴粗细，重算 `.balloonmesh`）。它把 donut 的
`neckLength` 从 14.3mm 改到 34.0mm（约2.4倍）、`neckWidth` 从 17.2mm 改到 21.0mm，并据此重新生成了
`Resources/meshes/donut.balloonmesh`。预平滑算法（`BalloonRenderMesh.smoothBoundary`，拉普拉斯平滑）本身
在整个 `5623c52..9ea0bd5` 区间**完全没有改动**——`git log` 按路径过滤，`5623c52..9ea0bd5` 范围内唯一改过
`Resources/meshes/`、`Sources/BalloonMeshKit/KeyframeGenerator.swift`、`balloon-assets/overrides/`、
`Sources/balloonc/` 的提交就是 `26a0db3`。

这道预平滑测试用例本身**没有**传 `skipping` 参数（对比生产路径决策154之后会跳过气嘴顶点），所以气嘴/结口那
几个顶点也一起被拉普拉斯平滑。该处正是平滑要削掉的「颈根带末端的宽度折角」（见
`BalloonRenderMesh.swift:105-110` 注释），平滑把它往内拉是**设计如此**。因为 donut 的最远点恰好一直是气嘴
顶点，这条本该衡量「气球整体没被平滑削小」的断言，实际上量的是「气嘴结口的折角被削了多少」——颈越长/折角
越明显，这个比值天然离 1.0 越远。决策193前，这个比值的偏离量是 0.85%（在 1% 容差内擦边通过）；决策193把
donut 颈拉长变宽之后，偏离量变成 1.09%，刚好越过硬编码的 1% 门槛。

**判定：(a) 资产驱动的判据老化，不是代码回归。** 建议详见文末。

## 二分表（全部为 swift test 实测，`scratch-path` 独立、`--jobs 3`）

| 提交 | 决策 | testSmoothingReducesKinks | r0（平滑前最远点半径） | r1（平滑后） | r1/r0 | 偏离 |
|---|---|---|---|---|---|---|
| `5623c52`（2026-09-17白天基线） | — | **PASS** | （未打印，仅确认通过） | — | — | — |
| `ba19a18` = `26a0db3^`（决策192，26a0db3 的直接父提交） | 决策192 节能第二批 | **PASS** | 0.0589284710586071 | 0.058429986238479614 | 0.9915408492504121 | 0.846% |
| `26a0db3` | 决策193 逐形状颈宽颈长 | **FAIL** | 0.057644717395305634 | 0.05701689049601555 | **0.989108682847993** | 1.089% |
| `9ea0bd5`（main HEAD，任务给出的失败点） | 决策195 | **FAIL**（数值与上一行逐位相同） | 同上 | 同上 | 0.989108682847993 | 1.089% |

`5623c52` 到 `26a0db3^`（即 `ba19a18`）之间的全部提交——`4c8e488`（决策190）、`4855767`（决策191）、
`ab468a0`（决策181）、`e56ef29`、`5c833d8`（决策180）等——都只碰 `Sources/BalloonCore/{ContactSolver,
SoftBalloon,PhysicsWorld,RetreatStateMachine}.swift` 或测试/文档/脚本，不碰 `Resources/meshes`、
`BalloonMeshKit`、`balloon-assets`。由于 `ba19a18` 已经包含了它们全部的改动且仍是 PASS，不需要逐个单独构建
即可排除；这是**推理**（基于路径过滤 + 提交拓扑），而不是逐一实测，但 `ba19a18` 本身是**实测**的。
`26a0db3` 之后到 `9ea0bd5` 之间没有任何提交再碰这几个路径（已用同样的路径过滤核实），`9ea0bd5` 的实测值也
与 `26a0db3` 逐位相同，是**实测**确认，不是外推。

## 诊断细节（在 26a0db3 与 26a0db3^ 快照里临时加的 debug 用例，仅存在于 scratchpad 快照，未改动工作树）

在两个快照的 `RenderMeshTests.swift` 里各加了一个 `testDebugKinksDiagnostic`，打印平滑前后「离质心最远点」的
下标与位置：

`26a0db3^`（决策192状态，PASS）：
```
DEBUG donut vertexCount=144 nozzle.vertices=[93, 94, 95, 0, 1, 2] knot=[94, 1] lips=[95, 0]
DEBUG before farthest idx=94 r=0.0589284710586071 pos=SIMD2<Float>(0.23164032, -0.3101265)
DEBUG after  farthest idx=95 r=0.058429986238479614 pos=SIMD2<Float>(0.23658927, -0.3100001)
DEBUG idx0 in nozzle? true idx1 in nozzle? true
```

`26a0db3`（决策193状态，FAIL）：
```
DEBUG donut vertexCount=144 nozzle.vertices=[93, 94, 95, 0, 1, 2] knot=[94, 1] lips=[95, 0]
DEBUG before farthest idx=94 r=0.057644717395305634 pos=SIMD2<Float>(0.22976433, -0.311134)
DEBUG after  farthest idx=95 r=0.05701689049601555 pos=SIMD2<Float>(0.2359385, -0.31111464)
DEBUG idx0 in nozzle? true idx1 in nozzle? true
```

两个版本里，平滑前后的「最远点」都是气嘴/结口顶点（94→95，knot→lip），不是主体圆周上的点。也就是说，即使在
决策193之前，这条断言测的就已经是气嘴折角的量，只是当时偏离量（0.846%）比容差（1%）留了一点余量；决策193
把颈拉长变宽后，同样的平滑算法对同一批气嘴顶点产生了更大的绝对位移，偏离量涨到 1.089%，超出容差。

## 原始输出

- `raw/5623c52.txt`：基线 swift test 全量输出（RenderMeshTests 全部3项 PASS）
- `raw/ba19a18.txt`（= `26a0db3^`）：swift test 输出（PASS，含以上 debug 打印）
- `raw/26a0db3.txt`：swift test 输出（FAIL，`r1/r0` 断言失败，数值 0.989108682847993；含 debug 打印）
- `raw/9ea0bd5.txt`：main HEAD 的 swift test 输出（FAIL，数值与 26a0db3 逐位相同）

commit 26a0db3 里 `balloon-assets/overrides/donut.json` 的实际 diff（决策193对 donut 的颈宽颈长改动）：

```diff
-  "note": "决策156：……"
-  "maxLambdaFraction": 0.985
-}
+  "maxLambdaFraction": 0.985,
+  "neckWidth": 0.021,
+  "neckLength": 0.034,
+  "note": "……颈长取34.0 mm（11.0%，区间中段）。颈宽取21.0 mm（6.4%）……"
+}
```
（原值：颈宽17.2mm/主体宽325.7mm=5.3%，颈长14.3mm/主体高309.0mm=4.6%；改后颈长34.0mm=11.0%，颈宽21.0mm=6.4%。）

## 给编排者的建议（不改测试判据、不改产品代码，仅供决策）

**判定为 (a)：资产按需求方要求改了几何形状（颈更长更粗），预平滑算法本身没变，是这条断言的固定容差
（1%）在新资产下失去了原本就很薄的安全边际（0.85%→1.089%），不是代码引入的回归。**

若要让测试转绿，建议两个选项二选一，均不改变 `smoothBoundary` 算法本身：

1. **最小改动**：把 `RenderMeshTests.swift:65` 的 `accuracy` 从 `0.01` 放宽到 `0.015`（1.5%）。
   依据：当前实测偏离 1.089%，1.5% 留出约 38% 的余量，且仍能捕捉到「平滑把气球缩掉一大截」量级
   （比如 5%+）的真实回归。如果后续还有形状要按同样方向调整颈部比例，值可能还会缓慢上升，
   1.5% 不是长期免维护的保证，只是针对当前资产的合理余量。
2. **更根本的改法**（不属于本次判据放宽范围，仅供参考）：这条断言原意是「平滑不应把气球整体缩小」，
   但由于 donut 的最远点恒落在气嘴区，实际验的是气嘴折角的削平幅度。如果测试意图确实是「主体不缩小」，
   可以考虑把 `radius()` 的采样范围从 `asset.vertexCount`（全部边界点）改成排除 `asset.nozzle.vertices`
   的主体点集，这样量的会是主体圆周而不是气嘴，语义更贴合注释里「预平滑把轮廓缩小了」的原意。这个改法
   改变了测试的验证对象，风险和收益需要编排者自己权衡，这里只指出该选项存在，不建议在本次直接采用。

以上两点都需要编排者拍板，我没有修改 `Tests/BalloonCoreTests/RenderMeshTests.swift` 或任何产品代码。
