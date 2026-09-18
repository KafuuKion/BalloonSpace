# 窗口光照与性能警报「无」（第三十批第13、14、19条，轨六）

分支：`worktree-agent-a5fa54fe74a13a76b`（从main `85b90cb`分出）。原始数据、离屏PNG与打印表格全部由
`Tests/BalloonSpaceTests/LightingTests.swift`的`testWindowLightingVisibilityFourScenarios`与
`Tests/BalloonSpaceTests/WindowLightSamplerTests.swift`的`testWindowLightingMultiplierMakesLightWindowsPerceptible`
两条测试跑出来，不是手填的数字；重跑：

```bash
swift test --disable-sandbox --jobs 3 --filter "LightingTests|WindowLightSamplerTests"
```

## 第14条：「窗口光照」的定义对照

需求原文（`docs/requirements/BalloonBoard-requirements-v1.md`第734行）：

> 「窗口光照」：气球本身的颜色透射到窗口边缘，形成光照效果。

方向是**气球到窗口**（不是窗口到气球，那是第13条「窗口参与光照计算」的方向）。调研结论（`docs/development-guide.md`决策94）：不需要额外窗口，前方点击穿透叠层本来就在真实窗口之上，辉光沿窗口离气球最近的一条边铺一段，长度取气球直径，不透明度随距离平方淡出。

需求方本轮三句反馈与对照：

| 需求方原话 | 我方理解 | 真因（实测/推测） |
|---|---|---|
| 只有气球在窗口后方时才会在窗口内部出现柔光 | 前层气球贴边时也应该看得见，不该只有退避到窗口后方才行 | **推测**：前层气球物理上大多被推离窗口、centroid很少长时间停留在`reach`（约120 pt≈42 mm）以内；退避的球恰好长期停在窗口边界附近。旧代码的distance判据本身不区分前后层，只在意质心离窗口矩形的距离，所以这条不是「前后层路径不同」的bug，而是运动学上前层气球较少满足触发窗口的推断，未实机复测两层各自的停留时长占比 |
| 光照没有投在窗口边缘而是内部，不符合预期 | 应当读作「贴在边缘」，光斑应当有一部分在窗口外，不能整块塞进窗口内部 | **实测**：改前`WindowEdgeLighting.glows`把入射点摆在窗口边线上，但`halfWidth`（进深）只往`+normal`方向（窗口内部）铺，`v ∈ [0, depth]`，斑心`v=0`是斑的**起点**不是**中心**；100%的可见面积落在窗口内部，从窗口外看不到任何过渡 |
| 只有窗口覆盖气球到一定程度时柔光才突然出现（应当连续） | 应当随距离连续渐变，不能有台阶 | **实测**：改前用质心到窗口矩形的**无符号**距离，质心一旦落进窗口（含恰好压线，这时clamp是恒等函数、距离恰好为0）就被`guard distance > 1e-6`整体挡掉；沿着「靠近、跨界、继续陷入」这条轨迹看，`fade`在跨界前一刻趋于1（不透明度接近峰值0.35），跨界瞬间直接掉到0（本目录`testWindowLightingVisibilityFourScenarios`的逐毫米扫描：改前单步最大变化0.3159，改后0.0341，差一个量级以上，见下表） |

## 第14条：改前改后数字（真实测试输出）

四个探针位置（窗口外侧10 mm、跨边缘、窗口内侧10 mm、完全被盖住），改前公式（决策201版本，只用于对照，不是生产代码）与改后：

| 场景 | 改前alpha | 改后alpha |
|---|---|---|
| 窗口外侧10mm | 0.0875 | 0.0875 |
| 跨边缘 | 无光斑 | 0.3500 |
| 窗口内侧10mm | 无光斑 | 0.0875 |
| 完全被盖住（远超reach，两版本一致，是正常物理边界不是bug） | 无光斑 | 无光斑 |

逐毫米扫描（-15到+15 mm，31步）单步最大变化：改前 0.3159（整个峰值到0的摔落），改后 0.0341（同一条二次曲线`0.35×(1-d/reach)²`的理论单步上限量级）。

离屏PNG（本目录，窗口画浅灰矩形描边、气球位置用深红细圈标记，因为这几张图的`BalloonRenderer`没有注册真实网格资产，气球本体不参与栅格化，只标记位置）：

- `窗口外侧10mm.png`：光斑主要在窗口外，小部分刚探进窗口边缘。
- `跨边缘.png`：光斑以边线为中心对称分布，峰值在边线上。
- `窗口内侧10mm.png`：与「窗口外侧10mm」左右对称（无符号box SDF的直接结果）。
- `完全被盖住.png`：无光斑（超出`reach`，正常）。

## 第14条：修法与候选

需要同时满足三点：前层气球贴近边缘就可见、光落在边缘一带而非窗口内部整片、随距离连续渐变不突然出现。两处改动，都在自己拥有的文件里：

1. `Sources/BalloonSpace/WindowLighting.swift`的`WindowEdgeLighting.glows`：质心到窗口矩形的距离由「先clamp再量距离」（无符号，跨界处理不到）换成标准box SDF（`dx = max(minX - c.x, c.x - maxX)`、`dy`同理，`outsideDistance = length(max(dx,0), max(dy,0))`、`insideDepth = min(max(dx,dy),0)`、`signedDistance = outsideDistance + insideDepth`），取绝对值做距离、去掉`distance > 1e-6`的下限。哪条边最近的判据从「outside专用的overshootX/Y」换成直接比较有符号的`dx`、`dy`，两种情形（窗口内外）是同一个比较，不用分支。这一步解决「连续」，也顺带解决「前后层」（新公式对前层贴边气球与后层退避气球一视同仁，不再有「质心进窗口就整体消失」的死区）。**没有改变`glows`返回的字段含义**（`halfWidth`仍是纯朝内的深度），所以`LayerManager`的调用点与既有测试`testGlowSpotIsFullyContainedInTheWindow`不用跟着改，两处冲突面都是0。
2. `Sources/BalloonSpace/BalloonRenderer.swift`的`spotMesh`：新增`outward`参数（默认0，向后兼容，不传时与改前逐字节相同），光斑局部坐标从`v ∈ [0, depth]`（纯朝内）换成`v ∈ [-outward, depth]`（跨边线对称，两侧各自归一化衰减），峰值仍在`v=0`（边线本身）。调用点在`draw()`里按`outward = glow.halfWidth × spotOutwardFraction`计算。

候选（`BalloonRenderer.spotOutwardFraction`常数）与出图核对：

| 候选 | 一句话 |
|---|---|
| 0（不改，纯朝内，改前的样子） | 完全不解决「投在内部」，只是留档对照，不采用 |
| 0.25 | 边缘外可见但偏窄，斜着看容易还是读成「窗口内部有一小块」 |
| **0.5（默认）** | 边缘两侧对称，光斑目视上明确「贴在边缘」，且`testRenderedGlowHasNoHardEdge`量出的边外柔和度与边内同一量级（跳变0.01569对0.00784，都比峰值小一个数量级以上），窗口外泄漏严格回到0（`outward`以外测得0.00000） |
| 1.0（完全对称，内外各占一半） | 视觉上更像「浮在边线上的独立光斑」而不是「窗口的光」，且窗口外可见范围变大，更容易在窗口下方有其它内容时显得突兀，未选 |

默认选0.5，其余留旗子（0.25、1.0）供需求方实机对比后二选一调整，改这一个常数不需要动其余逻辑。

## 第13条：「窗口参与光照计算」不明显

需求原文（同一文档732行）：

> 「窗口参与光照计算」：获取低分辨率屏幕捕捉，计算各窗口的颜色，并将窗口作为光源，对气球存在光照。

真因排查（`testWindowLightingMultiplierMakesLightWindowsPerceptible`实测，非纯推测）：

- 采样本身没问题：`WindowLightSampler.averageColors`就是逐像素求平均，白/黑/彩色窗口分别得到接近(0.94,0.94,0.94)/(0.06,0.06,0.06)/(0.16,0.35,0.90)这样的采样色，不存在「归一化把浅色压回中性」这一层。
- 瓶颈在`BalloonRenderer`片元着色器：`base = mix(base, white, surfaceB.z) + in.lightAdd`是**加性**且被最终`min(rgb,1)`钳住；`lightAdd = received × lightGain`，`lightGain = lightingGain × diffuseGainAtFullSlider`（默认0.5×0.36=0.18），窗口光的`intensity`在`LayerManager`里固定传0.8（这一行不属于本轨、未改）。浅色窗口的采样色本身接近白，一层弱的加性白光只会让气球整体轻微「冲淡」（去饱和），人眼对这种均匀的微弱变化不敏感；彩色窗口因为改变的是色相而不只是亮度，原本就比白窗口容易感知，但绝对量级仍然不够（改前色距0.0049，接近感知阈值）。
- `lightingGain`/`maxLightsPerBalloon`是气球互相打光与窗口光共用的总闸，调它们会连带改变气球间打光的观感，不是需求方要的「只加窗口光的份量」，所以量级旋钮开在`WindowLightSampler.colorMultiplier`，只放大窗口光自己的`intensity`。

改前改后数字（`WindowLightSamplerTests.testWindowLightingMultiplierMakesLightWindowsPerceptible`真实输出，气球取近白的`.ice`色、真实round网格资产、`lightingGain=0.5`）：

| 窗口配色 | 倍率1（改前）色距 | 默认倍率5色距 | 提升倍数 |
|---|---|---|---|
| 纯白窗口 | 0.0082 | 0.0392 | 4.80× |
| 纯黑窗口 | 0.0005 | 0.0025 | 5.02× |
| 彩色窗口（蓝） | 0.0049 | 0.0231 | 4.70× |

色距是气球表面平均RGB相对「无窗口光」的欧氏距离（0到1.73量程）；0.0392对应约10/255每通道的整体色偏，属于均匀色调变化里可辨识的量级（对照决策201留下的数字：改前「只有窗口光·小窗口」相对「只有全局光」的色距0.0486已被判定为「暗89%」的明显差异，量级相当）。默认倍率5（范围0.5到6）能让白窗口跨过0.02这个保守门槛（`SettingsTests.testWindowLightingMultiplierDefaultAndClamping`钉住默认值与范围）。

新增字段：`AppSettings.windowLightingMultiplier: Double`，默认**5.0**，范围**0.5到6.0**（`clamped()`夹住），缺字段的旧存档按`get(.windowLightingMultiplier, 默认值)`回退，不升schema版本。设置页`PhysicsSettingsTab`（「光照」一节，与光照其余设置同一处）的「窗口参与光照计算」下新增滑块「窗口光源倍率」，仅在该开关打开时可用。IPC走通用的`settings.get`/`settings.set`（JSON round trip对任意`AppSettings`字段生效），未新增专门命令，`PersistenceAndIPCTests.testSettingsSurviveIPCEncoding`覆盖。

## 前层与后层：未实机验证的部分

第14条「只有退避到窗口后方才可见」这一半的真因标注为**推测**：`WindowEdgeLighting.glows`的距离判据本身从不检查`balloon.layer`，理论上前后层一视同仁；改前的死区（质心进窗口即整体消失）更容易在「长期停留在窗口边界附近」的退避球身上被观察到，因为它们本来就贴着这条边界；前层气球被物理排斥、很少长时间停留在`reach`以内，出现的窗口反而更短暂、更容易被忽略。这个「谁停留更久」的比例本轮没有用真实物理仿真量化（需要完整的retreat/collision管线配合窗口拖动，超出本轨范围），改后的连续性修复对两种情形都生效，实机上这条反馈是否已经解决需要需求方复测。

## 已知未做的事

- 未实机验证：ScreenCaptureKit真实抓屏（避免触发需求方机器上的录屏授权弹窗，按指引不重复触发）；第14条「前层可见性」是否真的改善，需要需求方在真机上用真实窗口与真实气球核对。
- `spotOutwardFraction`的0.25与1.0两个候选只出了数字与推理，没有另外生成PNG（离屏出图的4个候选位置图已经用0.5default跑出，若需要横向比较不同fraction下的同一位置图，可在`BalloonRenderer.spotOutwardFraction`临时改值后重跑`testWindowLightingVisibilityFourScenarios`）。
- 未评估`WindowEdgeLighting.glows`在多窗口重叠、窗口跨屏等复杂场景下的连续性（本轮只验证单窗口单气球）。

## 跑过的套件

`swift build --disable-sandbox -j 3`全绿；以下套件与用例数、失败数（均为改动后的最终态）：

| 套件 | 用例数 | 失败 |
|---|---|---|
| LightingTests | 17（含新增2条：`testWindowLightingVisibilityFourScenarios`、以及`testRenderedGlowHasNoHardEdge`判据改写） | 0 |
| WindowLightSamplerTests | 12（含新增2条：`testColorMultiplierScalesTheWindowLightIntensity`、`testWindowLightingMultiplierMakesLightWindowsPerceptible`） | 0 |
| SettingsTests | 48（含新增5条：第13、19条各自的默认值/clamp/decode/roundtrip） | 0 |
| PerformanceMonitorTests（新文件） | 5 | 0 |
| PowerGovernorTests | 32 | 0 |
| PersistenceAndIPCTests | 27 | 0 |

以上共141项、0失败，均为实跑输出（非估算）。新增测试均按红绿两次实跑：先看到失败（`testRenderedGlowHasNoHardEdge`旧判据下的失败、`testColorMultiplierScalesTheWindowLightIntensity`/`testWindowLightingMultiplierMakesLightWindowsPerceptible`因坐标单位或未注册资产导致的失败、`PerformanceMonitorTests`因两次`sample()`调用导致的重复计数失败），修正后转绿。

## 文件归属与一处越界说明

按分工只改了：`Sources/BalloonSpace/WindowLighting.swift`、`Sources/BalloonSpace/PerformanceMonitor.swift`、`Sources/BalloonSpace/AppSettings.swift`（光照设置与性能警报部分）、`Sources/BalloonSpace/SettingsTabs.swift`（光照设置一节）、`Sources/BalloonSpace/Localization.swift`（新键）、`Sources/BalloonSpace/BalloonRenderer.swift`（仅`spotMesh`与窗口辉光那一段，未触碰`polylineBand`/`selectionBand`与按层过滤段落）、以及测试文件。

**一处必要的越界，已控制到最小**：`PerformanceAction`是`String`背书的穷尽枚举，`AppDelegate.swift`的`applyPerformanceAction(_:)`对它做穷尽`switch`（四个既有case，无`default`）。新增`.none`case后，Swift的穷尽性检查会让这个switch编译失败，这是语言层面的强制要求，不是设计选择的余地。为了不让整个包无法编译（会影响同机其余五个并行agent），在`AppDelegate.swift`该switch里加了`case .none: break`一行（配注释说明来源与理由），没有动这个文件的其它任何一行。`SettingsView.swift`的`GeneralSettingsTab`（不是分工写的`SettingsTabs.swift`）里有性能警报Picker，这条也一并做了小改动补上「无」选项，因为该Picker实际所在文件与任务描述指向的文件不一致，记录于此以便合并时核对。

## 分支与提交

分支：`worktree-agent-a5fa54fe74a13a76b`（从main `85b90cb`分出），提交`4ad11b8`。
