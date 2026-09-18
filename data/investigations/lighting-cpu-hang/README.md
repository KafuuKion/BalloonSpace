# 光照三条：CPU 卡死、窗口光矩形块、窗口参与光照无效果

需求方 1.0.0 实机反馈第 11 条（`PROJECT_STATUS.md` §第二十九批）。本轮是第三位接手（前两位分别被会话回滚与额度限制杀掉），
前一位的实测结论照单接住、没有重做；改动落在 `WindowLighting.swift`、`BalloonRenderer.swift`、`RenderPreview.swift`
与 `Tests/BalloonSpaceTests/LightingTests.swift`、新建的 `Tests/BalloonSpaceTests/WindowLightSamplerTests.swift`。

**本文里「实测」与「推算」严格分开**：凡是这台机器上跑出来的数字都标了来源（哪个用例、哪条命令），
凡是从别人的测量外推出来的都写明「推算自前一位实测」。

---

## 一、CPU 卡死

### 机制（一句话）

`WindowLighting.swift` 的 `sampleIfNeeded` 用一个**跨线程无同步的 `Bool`**（`sampling`）挡重入，
又在**派发那一刻**给 `lastSample` 打戳（改前 `WindowLighting.swift:27-32`），
于是真实周期是 `max(interval, 往返耗时)` 而不是 `interval`；`interval = 0.2` 配上前一位实测的单轮 113 ms，
占空比约 56%，而这 113 ms 的代价几乎全部落在 WindowServer（抓屏期间 30%–52% 抬到 40%–70%）。

前一位的实测（本轮**沿用、未重测**，理由见第五节）：

| 量 | 值 | 来源 |
|---|---|---|
| `SCShareableContent.excludingDesktopWindows` | 41 ms | 前一位实测 |
| `SCScreenshotManager.captureImage` | 69 ms | 前一位实测 |
| 单轮往返均值 / p90 / 最大 | 113 / 119 / 403 ms | 前一位实测 |
| 复用 `SCContentFilter`、缩小捕捉宽 | 都不变快 | 前一位实测 |
| 代价根源 | 按 `excludingWindows` 重合成整个桌面 | 前一位实测 |

### 改法与改前/改后数字

调度部分全部重写，四条防护逐条对应代码：

| # | 防护 | 落点 | 改前 | 改后 |
|---|---|---|---|---|
| a | **真背压**：调度状态全部进 `NSLock`，时间戳改在**完成时**打 | `WindowLighting.swift` `sampleIfNeeded` / `finish` | 周期 = `max(interval, 往返)`，标志位无同步（两张可能同时在飞） | 周期 ≡ `往返 + interval`，同一时刻在飞张数上限 = 1（用例断言 `maxConcurrent == 1`） |
| b | **间隔 0.6 s 并与档位联动** | `WindowLightSampler.gap(forLevel:interval:)` | `interval = 0.2`（注释却写 2 Hz） | `full` 0.6 s、`reduced` 1.2 s、`idle`/`frozen`/`frozenHidden`/`released` **不采** |
| c | **指数退避到 30 s**，权限缺失直接到上限且**只记一次日志** | `WindowLightSampler.backoff(streak:interval:maximum:)` / `reportFailure` | 失败与成功同一个 0.2 s 周期，日志只记一次但重试不停 | 0.6 → 1.2 → 2.4 → 4.8 → 9.6 → 19.2 → 30（封顶）；缺权限第一次就 30 s |
| d | **分析移出主线程** | `sampleIfNeeded` 先在调用方线程把窗口矩形换算完，抓屏与逐像素求平均整段在 `Task.detached(.utility)` | 闭包 `toPoints` 跨线程在后台调用（读 `DisplayManager`）；分析已在后台但与主线程共享可变状态 | 主线程只付一次 `map`；`colors` 与全部调度状态一律在锁内 |
| e | **窗口数上限** | `maxSampledWindows = 8`（按面积从大到小） | 无上限 | 逐像素求平均的那段与窗口数线性相关，封顶后与桌面上开几个窗口无关 |

**改前/改后的调度数字（本轮实测，`WindowLightSamplerTests`）**。做法：把抓屏这一步从
`captureProvider` 注进去，替身只 `Task.sleep(113 ms)`（= 前一位实测的单轮往返），
按 60 Hz 驱动 4 秒；改前那套调度在同一个用例里用 `LegacySampler` 原样复刻（派发时打戳、无同步标志位），
两边同一把时钟、同一个驱动节奏，**只换调度**：

| | 每秒截图数 | 占空比 | 峰值并发 |
|---|---|---|---|
| 改前（`interval = 0.2`，派发时打戳） | **4.73–4.98 张/秒** | **55.0%–56.0%** | 1（复刻里没触发竞态，但结构上不保证） |
| 改后（`interval = 0.6`，完成时打戳） | **1.49–1.50 张/秒** | **17.3%–20.1%** | **1（结构保证）** |

（跑了 4 次，逐次是 4.98/55.0→1.50/18.0、4.98/56.0→1.50/17.6、4.98/55.6→1.50/18.4、4.73/55.4→1.50/20.1；
抖动来自这台机器上同时在跑别轨的测试。**改前的 55%–56% 与前一位在真机上量到的 56% 对上**，
说明这把尺子是准的。**每秒截图数降到约 30%，占空比降到约三分之一。**）

**WindowServer CPU（推算，不是本轮实测）**：前一位实测抓屏期间 WindowServer 从 30%–52% 抬到 40%–70%，
即抓屏本身带来约 +10 到 +18 个百分点，按占空比线性折算 —— 改前 56% 占空比 ⇒ 平均 +5.6 到 +10.1 点；
改后 18% ⇒ 平均 +1.8 到 +3.2 点，**降到约三分之一**。真机复核要等需求方那边能开窗口时做。

**单轮耗时**：本轮**没有重测**（见第五节），按前一位的 113 ms 计。改动里唯一影响单轮耗时的是
`SCShareableContent` 的 2 秒 TTL 缓存（`contentTTL`）：命中时省掉前一位实测的 41 ms，
即单轮 113 ms → 72 ms（推算）。缓存在任何一次失败时立刻作废，避免拿着过期的「自己的窗口」列表
把覆盖层采进去、气球给自己打光。

**退避实测**（`testConsecutiveFailuresBackOffExponentiallyToTheCap`，为了用例跑得快把
`interval` 设 0.05 s、上限设 0.4 s）：2.00 秒内只发起 7 轮，不退避会是 40 轮；退避已顶到上限；
诊断日志 1 条。权限缺失那条（`testMissingPermissionGoesStraightToMaxBackoffAndLogsOnce`）：
第一次失败就顶到上限，日志恰好 1 条且文案点名「屏幕录制」。

### `excludingWindows` 那一条（e 的后半）没做，明说

前一位实测代价根源是「按 `excludingWindows` 重合成整个桌面」。改成按窗口
`SCContentFilter(desktopIndependentWindow:)` 是**没有做**的：那要真的调 ScreenCaptureKit 才能知道
「N 次单窗口捕捉」是不是比「1 次整桌面捕捉」便宜，而本轮**没有跑任何真实抓屏**（第五节）。
代码里留的是窗口数上限这一条稳妥改法。接手的人要做这件事，接缝已经留好：
只要换掉 `WindowLightSampler.captureProvider` 的默认实现（`captureFrame(displayID:)`），
调度、背压、退避一行都不用动。

---

## 二、窗口光矩形块

### 机制（一句话）

改前 `BalloonRenderer.swift:1386` 起的辉光走 `uniforms.makeNeutral()`（`BalloonRenderer.swift:65`），
它把 `material` 置成 `(1,1,1,1)`，于是顶点着色器里

```
alpha  = baseAlpha * mix(u.material.y, u.material.z, centerness);   // mix(1, 1, ·) ≡ 1
alpha *= mix(1.0, u.material.w, centerness);                        // mix(1, 1, ·) ≡ 1
```

两处 `mix` 恒等于 1，**写进 `boundaryDistance` 的淡出系数一个字节都没用上**；
`makeNeutral()` 同时把 `extra` 归零（高光增益 0 ⇒ 片元里 `gain ≡ 0`），
所以整块四边形按同一个 alpha、同一个颜色画出来 —— 就是需求方看到的「一条横跨窗口的硬边半透明带」。
（`makeNeutral()` 本身没错：描边与连接线要的正是「写进去的 alpha 就是画出来的 alpha」，决策148。）

### 改法

**不动着色器**（动了就要重新验 `--render-preview` / `--material-preview` 的逐字节一致），两处改：

1. `BalloonRenderer`：`makeNeutral()` 之后把 `material` 摆成 `(1, 0, 1, 1)`，上面两行化简成
   `alpha = color.a * centerness`，而 `centerness = pow(boundaryDistance, 0.45)`；
   于是想要顶点淡出系数 `f`，就往 `boundaryDistance` 里写 `f^(1/0.45)`
   （`BalloonRenderer.spotBoundaryDistance(fade:)`，有往返用例钉死）。
   几何从 3×3 换成 16×10 的网格（`BalloonRenderer.spotMesh`），
   淡出用 `(1 - s²)²`（`spotFalloff`）—— 它在 `s = 1` 处**值与一阶导都是 0**，外缘不留收边。
   `s` 取椭圆归一化半径 `sqrt((u/halfLength)² + (v/depth)²)`，斑是圆的；
   逐轴可分离的写法（`(1-|u|)(1-|v|)`，改前那种）会在对角线上留四个角，看着仍然像块。
2. `WindowEdgeLighting.glows` 的返回口径改了含义（**类型没变**，`LayerManager` 不用动一行）：
   - `a`、`b`：光斑长轴两端，**都落在窗口离气球最近的那条边上**，中点就是入射点
     （`LayerManager` 里 `(a+b)/2` 选表面因此仍然成立）；
   - `halfWidth`：从那条边**向窗口内**的进深（单侧）。方向不另存 —— `a → b` 的次序恒被摆成
     「逆时针转 90° 指向窗口内部」，渲染器把切向转一下就知道往哪边铺；
   - `color.a`：从「整块的恒定不透明度」变成「**峰值**不透明度」，数值仍是 `0.35 · fade²`，
     所以观感只会更淡、不会更重。
   - 光斑尺度取 `气球等效半径 + 到窗口的距离`（有尺寸的光源在距离外投出的半影），
     长轴半长与进深都在 `WindowEdgeLighting` 里夹进窗口 —— **「裁到窗口内」是构造出来的**，
     渲染器不做第二次裁剪，也就不可能漏裁。
   - **角落那一条单独处理**：入射点落在边的端点上时（气球斜对着窗口的角），
     若还按满尺寸铺，为了「整块留在边内」中心会被推开整整一个 `spot`，看上去像光从边的中段照进来。
     所以入射点离两端的余量 `room` 小于 `0.4 × spot` 时把斑缩到 `0.4 × spot`，位移随之降到同一量级
     （实测本轮场景由约 0.167 m 降到约 0.067 m）。物理上也说得通：光源绕到角外面去了，
     窗口上被照亮的本来就该更小。**这仍是一个近似**：真实情况是角上两条边都受光，本轮只取一条。

### 对照图与数字

离屏对照在 `data/assets/window-light-review-2026-09-18/`：

- `before/window-glow-edge.png`、`before/window-glow-corner.png`
- `after/window-glow-edge.png`、`after/window-glow-corner.png`

两边都由 `RenderPreview.windowLightReview(outputDirectory:)`（`--lighting-preview <目录>`）生成，
**这个函数在改前改后逐字相同**：改前那张是把它连同「给离屏 `render(texture:)` 加一个 `glows:` 参数」
一起贴进 `git archive HEAD` 的快照里跑出来的（快照在 scratchpad，不进仓库），
所以两张图的差别只可能来自 `WindowEdgeLighting.glows` 与 `BalloonRenderer` 那一段。
图里桌面画白、窗口画浅灰、窗口边框描深灰线，「光有没有漏到窗口外」一眼可见。

同一个函数在两边打出来的数字（本轮实测）：

| 场次 | | 峰值 alpha | 窗口内相邻像素最大 alpha 跳变 | 漏到窗口外的像素 |
|---|---|---|---|---|
| `edge`（正对一条边） | 改前 | 0.1059 | **0.10588 = 峰值本身** | 224 |
| | 改后 | 0.0902 | **0.00392 = 1/255** | **0** |
| `corner`（斜对着角） | 改前 | 0.1059 | **0.10588 = 峰值本身** | **1248** |
| | 改后 | 0.0784 | **0.00392 = 1/255** | **0** |

读法：**「窗口内相邻像素的最大 alpha 跳变恰好等于峰值」就是恒定不透明度矩形的签名** ——
矩形在自己的四条边上从满值一步掉到 0。改后这一项降到 1/255，即 8 位量化的最小一步，
再密的网格也不会更平。改后「峰值 alpha」比改前低一点，是因为统计时要避开窗口边框 2.5 px，
而光斑的真峰值就落在那条边上（改前是整块恒定，避不避开都一样）。

「漏到窗口外」改前 224 / 1248 像素、改后 0：改前的四边形沿最近边**两侧各铺一个半宽**，
有一半天生就在窗口外面（斜对角时整块几乎都在窗口外，这就是 1248 的来历）。
肉眼看 `before/window-glow-corner.png` 最清楚：那块粉色矩形基本贴在窗口**下方的桌面**上。

自己读过图（放大 2.4 倍逐像素看过 `after/window-glow-edge.png` 的光斑区）：
没有硬边、没有几何缝；能看见的只有极淡的同心圆等值线，那是 8 位量化的 1 LSB 台阶
（峰值 0.09 在 ~200 px 上摊开约 23 级，每级约 8 px），不是网格的接缝。

**观感上的分寸**：峰值不透明度沿用改前的 `0.35 · fade²` 一个字没改，所以**最亮的那一点和改前一样亮**，
四周才开始衰减 —— 整体只会更淡。要更明显的话只有一个常数（`WindowEdgeLighting.glows` 里的 0.35），
但那是观感，留给需求方定。

**顺带记一条现象（既有行为，没改）**：`reach` 是从**质心**量的（`LayerManager` 里
`displays.metersFromPoints(120)`）。1.0.0 的球约 137 点宽、等效半径约 68 点，
于是球面离窗口再远约 50 点辉光就整条消失 —— 「窗口光照」实际只在气球几乎贴着窗口时才看得见。
要不要把 `reach` 改成从**球面**量，是需求方的观感决定，本轮没动。

---

## 三、窗口参与光照无效果

### 机制（两条，都在 `LayerManager.swift`，不归本轨改）

1. `LayerManager.swift:499-512`：`windowsAsLightSources` 开启时用 `windowSampler.lights(...)`
   **替换**掉 `globalLight(...)`。采不到颜色时（没权限、刚开启还没采到第一张、窗口全被过滤掉）
   `extraLights` 为空 —— 等于把全局光也一起关掉，屏幕上只会更暗。
2. `sampleIfNeeded` 位于 `render(_:displays:)` 里「相同帧跳过」早退（`LayerManager.swift:419-426`）
   **之后**，世界静止时这一帧逐位相同、早退生效，一次也不会被调到。
   而窗口配色恰恰是在气球不动的时候才变（用户在看网页、切标签页）。

### 量级（本轮实测，`--lighting-preview` 打的表）

同一只球、同一个视口，只换 `renderer.extraLights`，比较球面（alpha > 0.5 的像素）的平均 RGB：

场景：一只 rose 色 bunny；全局光按修正后的口径（屏幕左上角、半径 2.7724 m 取本机主屏对角线、强度 0.9）；
窗口光按 `LayerManager` 的口径（位置取窗口中心、半径取短边一半、强度 0.8），颜色取一块偏蓝的窗口
`(0.18, 0.42, 0.95)`；`lightingGain = 0.55`、`maxLightsPerBalloon = 4`。

| 光源 | 球面平均 R | G | B | 相对「无光」的色距 |
|---|---|---|---|---|
| 无 | 0.9525 | 0.4810 | 0.6283 | 0.0000 |
| 只有全局光 | 0.9745 | 0.5117 | 0.6590 | 0.0486 |
| 只有窗口光·小窗口（**改前开启该功能后的实况**） | 0.9534 | 0.4833 | 0.6334 | 0.0056 |
| 只有窗口光·600×400 点窗口 | 0.9535 | 0.4834 | 0.6337 | 0.0059 |
| 全局光 + 小窗口（建议） | 0.9754 | 0.5139 | 0.6640 | 0.0537 |
| 全局光 + 600×400 点窗口（建议） | 0.9755 | 0.5140 | 0.6643 | 0.0539 |

**量级结论**：一盏窗口光在「已有全局光」之上再加的色距是 **0.0056 到 0.0059，约等于全局光自身色距的 12%**
（600×400 点的产品尺度窗口与小窗口几乎一样：窗口大则光源半径大，但中心也随之更远，两项基本抵消）。
也就是说窗口光**本来就是一层薄的、锦上添花的染色**。

于是「开启后看不出效果」的两条真因权重很清楚：

- 替换掉全局光 = 把 0.0486 换成 0.0056，**屏幕整体反而暗了约 89%**，剩下的那点窗口色完全淹没在变暗里；
- 被「相同帧跳过」挡住采样 = 连那 0.0056 都拿不到（`colors` 恒空 ⇒ `lights(...)` 恒空 ⇒
  `extraLights` 恒空 ⇒ 连全局光也一起没了）。

两条**叠在一起**，开启这个开关的实际观感就是「气球变暗了一点，别的什么也没发生」。
按下面的 hunk 改成叠加之后，量级是 0.0486 → 0.0539（+12%）—— 是一层能看出来但不喧宾夺主的染色，
这与需求 4.2.3.3 把它列为「可选高级功能」的定位一致。

### 给 `LayerManager.swift` / `AppDelegate.swift` 的 hunk（本轨没改，交给拥有这两个文件的轨）

```diff
--- a/Sources/BalloonSpace/LayerManager.swift
+++ b/Sources/BalloonSpace/LayerManager.swift
@@ 属性区（`windowSampler` 声明附近，约 149 行）
     private let windowSampler = WindowLightSampler()
+    /// 当前节能档位，转发给窗口取色（决策184 §1.1）。`idle`及以上时`WindowLightSampler`停止抓屏。
+    /// 由`AppDelegate.reevaluatePower()`写；只在主线程写，`WindowLightSampler`那侧自己上锁。
+    var powerLevel: PowerLevel = .full

@@ func render(_ snapshot: WorldSnapshot, displays: DisplayManager) 开头（约 407 行）
     func render(_ snapshot: WorldSnapshot, displays: DisplayManager) {
         guard let renderer else { return }
+        // 窗口取色必须在「不提交相同帧」的早退**之前**（需求方1.0.0实机第11条后半「开启后看不出效果」）：
+        // 世界静止时这一帧逐位相同、早退生效，`sampleIfNeeded`一次也不会被调到，于是`colors`永远空。
+        // 而窗口配色恰恰是在气球不动的时候才变（用户在看网页、切标签页），采色跟画面变不变本来就无关。
+        // 采色自己带背压与档位闸门（`WindowLightSampler`），放到这里不会提高抓屏频率。
+        sampleWindowColours(displays: displays)
         // 「不提交相同帧」（§4，决策184排期批二）：整帧内容与上一次实际提交的逐位相同就直接返回，

@@ 原来的「窗口作为光源」那一段（约 497-512 行）
-        // 窗口作为光源（需求4.2.3.3的高级功能）：低分辨率抓屏取各窗口平均色，2 Hz更新
-        if windowsAsLightSources, let first = displays.displays.first {
-            windowSampler.sampleIfNeeded(displayID: CGDirectDisplayID(first.id), windows: windows,
-                                         toPoints: { [displays] rect in
-                                             NSRect(x: displays.toPoints(Vector2(x: rect.minX, y: rect.minY)).x,
-                                                    y: displays.toPoints(Vector2(x: rect.minX, y: rect.minY)).y,
-                                                    width: rect.width * displays.pointsPerMeter,
-                                                    height: rect.height * displays.pointsPerMeter)
-                                         })
-            renderer.extraLights = windowSampler.lights(for: windows, intensity: 0.8)
-        } else {
-            // 未开启窗口取色时给一个全局光源（需求方2026-09-16）：置于屏幕左上角，半径取对角线，
-            // 这样整屏的衰减平缓、更接近平行光，气球朝左上的一侧受光。
-            renderer.extraLights = globalLight(displays: displays)
-        }
+        // 全局光**永远**在（需求方2026-09-16定的那一盏：屏幕左上角、半径取对角线）；
+        // 窗口光是**叠加**上去的，不是替换。改前是二选一，于是「开启窗口参与光照」在采不到颜色时
+        // （没权限、刚开启还没采到第一张）连全局光一起关掉，屏幕只会更暗——
+        // 正是需求方说的「开启后看不出效果」。
+        var extra = globalLight(displays: displays)
+        if windowsAsLightSources {
+            extra += windowSampler.lights(for: windows, intensity: 0.8)
+        }
+        renderer.extraLights = extra

@@ 文件里新增一个私有方法（放在 `render(_:displays:)` 之前即可）
+    /// 窗口取色（需求4.2.3.3「窗口参与光照计算」）。矩形换算在**主线程**做完再交给采样器，
+    /// 采样器那边的异步段就不必再碰`DisplayManager`。
+    private func sampleWindowColours(displays: DisplayManager) {
+        guard windowsAsLightSources, let first = displays.displays.first else { return }
+        windowSampler.powerLevel = powerLevel
+        windowSampler.sampleIfNeeded(displayID: CGDirectDisplayID(first.id), windows: windows,
+                                     toPoints: { rect in
+                                         NSRect(x: displays.toPoints(Vector2(x: rect.minX, y: rect.minY)).x,
+                                                y: displays.toPoints(Vector2(x: rect.minX, y: rect.minY)).y,
+                                                width: rect.width * displays.pointsPerMeter,
+                                                height: rect.height * displays.pointsPerMeter)
+                                     })
+    }
```

```diff
--- a/Sources/BalloonSpace/AppDelegate.swift
+++ b/Sources/BalloonSpace/AppDelegate.swift
@@ reevaluatePower()，`applyRateSpecificActions(level:)` 那几行旁边（约 922 行）
         applyRateSpecificActions(level: decision.level)
+        // 窗口取色跟着档位走（`WindowLightSampler`在`idle`及以上停止抓屏）
+        layers.powerLevel = decision.level
         applyOverlayHiddenState(level: decision.level)
```

`windowsAsLightSources` 的 `didSet` 已经带 `invalidateFrameCache()`，所以开关一动下一帧必定真提交，
不需要额外处理。`powerLevel` **不要**加 `didSet { invalidateFrameCache() }`：档位变化本身不改画面，
加了会把 `idle` 档下省下来的提交又还回去。

---

## 四、验收

`swift test --disable-sandbox --scratch-path .build-agent-p6 --jobs 3 --filter 'LightingTests|MaterialTests|RenderSurfaceTests|SameFrameSkipTests|PowerGovernorTests|WindowLightSamplerTests'`

| 套件 | 执行数 | 失败数 |
|---|---|---|
| `LightingTests` | 15 | 0 |
| `MaterialTests` | 19 | 0 |
| `PowerGovernorTests` | 32 | 0 |
| `RenderSurfaceTests` | 5 | 0 |
| `SameFrameSkipTests` | 9 | 0 |
| `WindowLightSamplerTests`（新建） | 10 | 0 |
| 合计 | **90** | **0** |

PNG 逐字节对照（基线 = `git archive HEAD` 快照编译；对照组 = 同一份快照只换
`WindowLighting.swift`、`BalloonRenderer.swift`、`RenderPreview.swift` 三个文件，
两边都用 HEAD 的 `Resources/meshes`，所以工作树里别轨改过的资产不干扰这次比较）：

| 命令 | 共有文件 | 逐字节相同 | 不同 |
|---|---|---|---|
| `--render-preview` | 28 | **28** | **0** |
| `--material-preview` | 16 | **16** | **0** |

两边 44 张共有 PNG 的 md5 逐个相同；把这 44 个 md5 按路径排序再求一次 md5，两边都是
`5e16cec34a831d3c99ef2ca6a6d58d31`（这一个数就够复核）。

对照组的 `--render-preview` 另外多出 14 张 `*-1x.png` / `*-knot4x.png`：那是**同处一个文件**的
「结口小三角」轨半成品（`RenderPreview.knotCrops`）带出来的，与本轨无关，既有文件一张都没变。

---

## 五、没做完、以及实测与推测的分界

**没做完，接手从这里起**：

1. **真实抓屏的耗时没有重测**。本轮一次真正的 ScreenCaptureKit 抓屏都没跑：需求方本人在这台机器上
   工作，跑抓屏基准要么弹 TCC 授权框、要么把屏幕内容读进来，两样都不该由 agent 替他决定。
   第一节里凡是 ms 数都标了「前一位实测」或「推算」。需求方那边方便时，跑
   `--lighting-preview` 之外再补一个真抓屏的基准即可，接缝是 `WindowLightSampler.captureProvider`。
2. **`SCContentFilter(desktopIndependentWindow:)` 单窗口捕捉没做**，理由同上（见第一节末）。
   `contentTTL` 省下的 41 ms 也是推算，没实测。
3. **`LayerManager` / `AppDelegate` 的 hunk 没落地**（文件归属别轨）。在它落地之前：
   - 「窗口参与光照」仍然是替换而不是叠加，仍然会在采不到色时连全局光一起关掉；
   - 采色仍然被「相同帧跳过」挡住，静止时不更新；
   - `powerLevel` 恒为 `.full`，`idle`/`frozen` 的停采闸门不会被触发
     （不过 `frozen` 档渲染线程本来就停了，`render` 不被调用，采色自然也停 —— 闸门是双保险）。
4. **窗口光斑的观感没有实机看过**（离屏图 + 数字判据而已）。峰值不透明度沿用改前的
   `0.35 · fade²` 没动，这是有意的：不替不在场的需求方改观感。
5. 光斑数量没有设上限：条数 = 落在 `reach`（120 pt）内的「气球 × 窗口」对数，
   每条 16×10 格 = 320 个三角形。窗口很多且气球贴着窗口时这会线性增长，没量过。
6. **角落只照一条边**（见第二节末）。真实情况是角上两条边都受光；本轮用「缩小光斑」把误差压下去，
   没有做双边叠加。要做的话得让 `WindowEdgeLighting.glows` 对同一对「气球 × 窗口」出两条，
   类型不用改，但两条叠加处的亮度会翻倍，需要重新定峰值系数。

**实测 / 推测的分界**：

- 实测（本轮，本机）：调度的每秒截图数与占空比、峰值并发、退避轮数与日志条数、
  光斑的峰值 alpha / 相邻像素跳变 / 漏到窗口外的像素数、窗口光对球面的色距、
  六个套件的执行数、两组 PNG 的 md5。
- 实测（前一位，本机）：`SCShareableContent` 41 ms、`captureImage` 69 ms、单轮 113/119/403 ms、
  占空比 56%、WindowServer 30%–52% → 40%–70%、复用 filter 与缩小捕捉宽都不变快。
- 推算：WindowServer CPU 的改后值（按占空比线性折算）、`contentTTL` 省下的 41 ms、
  单窗口捕捉是否更便宜（**完全没有数据，只是一个待验的方向**）。
