# 决策182实施：右键不再发 grabBegin —— 原始测试输出

日期：2026-09-17
构建命令：swift build --disable-sandbox --scratch-path .build-agent-e --jobs 3（成功，仅有RenderPreview.swift既有未用变量警告，与本次改动无关）
测试命令：swift test --disable-sandbox --scratch-path .build-agent-e --jobs 3 --filter BalloonSpaceTests
结果：Executed 139 tests, with 0 failures (0 unexpected) in 213.436 秒

```
[0/1] Planning build
Building for debugging...
[0/9] Write sources
[0/9] ~/Documents/Dev/BalloonSpace/.build-agent-e/arm64-apple-macosx/debug/BalloonSpacePackageTests.derived/runner.swift
[3/17] Write sources
[5/17] Copying Fixtures
[6/17] Write swift-version--58304C5D6DBC2206.txt
[8/38] Emitting module BalloonSpaceTests
[9/42] Compiling BalloonCoreTests AttachmentTests.swift
[10/42] Compiling BalloonCoreTests CollapseResistanceTests.swift
[11/42] Emitting module BalloonMeshKitTests
[12/42] Compiling BalloonMeshKitTests PatternUVStabilityTests.swift
[13/43] Compiling BalloonCoreTests HitTestTests.swift
[14/43] Compiling BalloonCoreTests HydrostaticsTests.swift
[15/43] Compiling BalloonSpaceTests RenderSurfaceTests.swift
[16/43] Compiling BalloonSpaceTests SelectionOutlineTests.swift
[17/43] Compiling BalloonSpaceTests SettingsTests.swift
[18/43] Compiling BalloonSpaceTests StartupDisplayScaleTests.swift
[19/43] Compiling BalloonCoreTests ReferenceExperimentTests.swift
~/Documents/Dev/BalloonSpace/Tests/BalloonSpaceTests/ContextMenuTests.swift:204:24: warning: result of call to function returning 'Unmanaged<AnyObject>?' is unused [#no-usage]
202 |         func fire(_ title: String) {
203 |             let it = try! XCTUnwrap(colour.items.first { $0.title == title })
204 |             it.target?.perform(it.action, with: it)
    |                        `- warning: result of call to function returning 'Unmanaged<AnyObject>?' is unused [#no-usage]
205 |         }
206 |         fire("玛瑙")

~/Documents/Dev/BalloonSpace/Tests/BalloonSpaceTests/ContextMenuTests.swift:233:60: warning: result of call to function returning 'Unmanaged<AnyObject>?' is unused [#no-usage]
231 |         XCTAssertEqual(item("移动到所有窗口前面", menu)?.state, .off)
232 | 
233 |         item("移动到所有窗口后面", menu)?.target?.perform(item("移动到所有窗口后面", menu)?.action,
    |                                          `- warning: result of call to function returning 'Unmanaged<AnyObject>?' is unused [#no-usage]
234 |                                                           with: item("移动到所有窗口后面", menu))
235 |         guard case let .setLayer(ids, layer)? = sent.last else { return XCTFail("没发出setLayer") }

~/Documents/Dev/BalloonSpace/Tests/BalloonSpaceTests/ContextMenuTests.swift:247:60: warning: result of call to function returning 'Unmanaged<AnyObject>?' is unused [#no-usage]
245 |         XCTAssertEqual(item("移动到所有窗口后面", menu)?.state, .on, "当前在后方层，该项要勾上")
246 |         XCTAssertEqual(item("移动到所有窗口前面", menu)?.state, .off)
247 |         item("移动到所有窗口后面", menu)?.target?.perform(item("移动到所有窗口后面", menu)?.action,
    |                                          `- warning: result of call to function returning 'Unmanaged<AnyObject>?' is unused [#no-usage]
248 |                                                           with: item("移动到所有窗口后面", menu))
249 |         guard case let .setLayer(_, back)? = sent.last else { return XCTFail("没发出setLayer") }
~/Documents/Dev/BalloonSpace/Tests/BalloonSpaceTests/ContextMenuTests.swift:204:24: warning: result of call to function returning 'Unmanaged<AnyObject>?' is unused [#no-usage]
202 |         func fire(_ title: String) {
203 |             let it = try! XCTUnwrap(colour.items.first { $0.title == title })
204 |             it.target?.perform(it.action, with: it)
    |                        `- warning: result of call to function returning 'Unmanaged<AnyObject>?' is unused [#no-usage]
205 |         }
206 |         fire("玛瑙")

~/Documents/Dev/BalloonSpace/Tests/BalloonSpaceTests/ContextMenuTests.swift:233:60: warning: result of call to function returning 'Unmanaged<AnyObject>?' is unused [#no-usage]
231 |         XCTAssertEqual(item("移动到所有窗口前面", menu)?.state, .off)
232 | 
233 |         item("移动到所有窗口后面", menu)?.target?.perform(item("移动到所有窗口后面", menu)?.action,
    |                                          `- warning: result of call to function returning 'Unmanaged<AnyObject>?' is unused [#no-usage]
234 |                                                           with: item("移动到所有窗口后面", menu))
235 |         guard case let .setLayer(ids, layer)? = sent.last else { return XCTFail("没发出setLayer") }

~/Documents/Dev/BalloonSpace/Tests/BalloonSpaceTests/ContextMenuTests.swift:247:60: warning: result of call to function returning 'Unmanaged<AnyObject>?' is unused [#no-usage]
245 |         XCTAssertEqual(item("移动到所有窗口后面", menu)?.state, .on, "当前在后方层，该项要勾上")
246 |         XCTAssertEqual(item("移动到所有窗口前面", menu)?.state, .off)
247 |         item("移动到所有窗口后面", menu)?.target?.perform(item("移动到所有窗口后面", menu)?.action,
    |                                          `- warning: result of call to function returning 'Unmanaged<AnyObject>?' is unused [#no-usage]
248 |                                                           with: item("移动到所有窗口后面", menu))
249 |         guard case let .setLayer(_, back)? = sent.last else { return XCTFail("没发出setLayer") }
[22/50] Compiling BalloonCoreTests ContactTests.swift
~/Documents/Dev/BalloonSpace/Tests/BalloonSpaceTests/ContextMenuTests.swift:204:24: warning: result of call to function returning 'Unmanaged<AnyObject>?' is unused [#no-usage]
202 |         func fire(_ title: String) {
203 |             let it = try! XCTUnwrap(colour.items.first { $0.title == title })
204 |             it.target?.perform(it.action, with: it)
    |                        `- warning: result of call to function returning 'Unmanaged<AnyObject>?' is unused [#no-usage]
205 |         }
206 |         fire("玛瑙")

~/Documents/Dev/BalloonSpace/Tests/BalloonSpaceTests/ContextMenuTests.swift:233:60: warning: result of call to function returning 'Unmanaged<AnyObject>?' is unused [#no-usage]
231 |         XCTAssertEqual(item("移动到所有窗口前面", menu)?.state, .off)
232 | 
233 |         item("移动到所有窗口后面", menu)?.target?.perform(item("移动到所有窗口后面", menu)?.action,
    |                                          `- warning: result of call to function returning 'Unmanaged<AnyObject>?' is unused [#no-usage]
234 |                                                           with: item("移动到所有窗口后面", menu))
235 |         guard case let .setLayer(ids, layer)? = sent.last else { return XCTFail("没发出setLayer") }

~/Documents/Dev/BalloonSpace/Tests/BalloonSpaceTests/ContextMenuTests.swift:247:60: warning: result of call to function returning 'Unmanaged<AnyObject>?' is unused [#no-usage]
245 |         XCTAssertEqual(item("移动到所有窗口后面", menu)?.state, .on, "当前在后方层，该项要勾上")
246 |         XCTAssertEqual(item("移动到所有窗口前面", menu)?.state, .off)
247 |         item("移动到所有窗口后面", menu)?.target?.perform(item("移动到所有窗口后面", menu)?.action,
    |                                          `- warning: result of call to function returning 'Unmanaged<AnyObject>?' is unused [#no-usage]
248 |                                                           with: item("移动到所有窗口后面", menu))
249 |         guard case let .setLayer(_, back)? = sent.last else { return XCTFail("没发出setLayer") }
[23/50] Compiling BalloonCoreTests CoveredScreenTests.swift
~/Documents/Dev/BalloonSpace/Tests/BalloonSpaceTests/ContextMenuTests.swift:204:24: warning: result of call to function returning 'Unmanaged<AnyObject>?' is unused [#no-usage]
202 |         func fire(_ title: String) {
203 |             let it = try! XCTUnwrap(colour.items.first { $0.title == title })
204 |             it.target?.perform(it.action, with: it)
    |                        `- warning: result of call to function returning 'Unmanaged<AnyObject>?' is unused [#no-usage]
205 |         }
206 |         fire("玛瑙")

~/Documents/Dev/BalloonSpace/Tests/BalloonSpaceTests/ContextMenuTests.swift:233:60: warning: result of call to function returning 'Unmanaged<AnyObject>?' is unused [#no-usage]
231 |         XCTAssertEqual(item("移动到所有窗口前面", menu)?.state, .off)
232 | 
233 |         item("移动到所有窗口后面", menu)?.target?.perform(item("移动到所有窗口后面", menu)?.action,
    |                                          `- warning: result of call to function returning 'Unmanaged<AnyObject>?' is unused [#no-usage]
234 |                                                           with: item("移动到所有窗口后面", menu))
235 |         guard case let .setLayer(ids, layer)? = sent.last else { return XCTFail("没发出setLayer") }

~/Documents/Dev/BalloonSpace/Tests/BalloonSpaceTests/ContextMenuTests.swift:247:60: warning: result of call to function returning 'Unmanaged<AnyObject>?' is unused [#no-usage]
245 |         XCTAssertEqual(item("移动到所有窗口后面", menu)?.state, .on, "当前在后方层，该项要勾上")
246 |         XCTAssertEqual(item("移动到所有窗口前面", menu)?.state, .off)
247 |         item("移动到所有窗口后面", menu)?.target?.perform(item("移动到所有窗口后面", menu)?.action,
    |                                          `- warning: result of call to function returning 'Unmanaged<AnyObject>?' is unused [#no-usage]
248 |                                                           with: item("移动到所有窗口后面", menu))
249 |         guard case let .setLayer(_, back)? = sent.last else { return XCTFail("没发出setLayer") }
[24/50] Compiling BalloonCoreTests DragBrakeOrientationTests.swift
~/Documents/Dev/BalloonSpace/Tests/BalloonSpaceTests/ContextMenuTests.swift:204:24: warning: result of call to function returning 'Unmanaged<AnyObject>?' is unused [#no-usage]
202 |         func fire(_ title: String) {
203 |             let it = try! XCTUnwrap(colour.items.first { $0.title == title })
204 |             it.target?.perform(it.action, with: it)
    |                        `- warning: result of call to function returning 'Unmanaged<AnyObject>?' is unused [#no-usage]
205 |         }
206 |         fire("玛瑙")

~/Documents/Dev/BalloonSpace/Tests/BalloonSpaceTests/ContextMenuTests.swift:233:60: warning: result of call to function returning 'Unmanaged<AnyObject>?' is unused [#no-usage]
231 |         XCTAssertEqual(item("移动到所有窗口前面", menu)?.state, .off)
232 | 
233 |         item("移动到所有窗口后面", menu)?.target?.perform(item("移动到所有窗口后面", menu)?.action,
    |                                          `- warning: result of call to function returning 'Unmanaged<AnyObject>?' is unused [#no-usage]
234 |                                                           with: item("移动到所有窗口后面", menu))
235 |         guard case let .setLayer(ids, layer)? = sent.last else { return XCTFail("没发出setLayer") }

~/Documents/Dev/BalloonSpace/Tests/BalloonSpaceTests/ContextMenuTests.swift:247:60: warning: result of call to function returning 'Unmanaged<AnyObject>?' is unused [#no-usage]
245 |         XCTAssertEqual(item("移动到所有窗口后面", menu)?.state, .on, "当前在后方层，该项要勾上")
246 |         XCTAssertEqual(item("移动到所有窗口前面", menu)?.state, .off)
247 |         item("移动到所有窗口后面", menu)?.target?.perform(item("移动到所有窗口后面", menu)?.action,
    |                                          `- warning: result of call to function returning 'Unmanaged<AnyObject>?' is unused [#no-usage]
248 |                                                           with: item("移动到所有窗口后面", menu))
249 |         guard case let .setLayer(_, back)? = sent.last else { return XCTFail("没发出setLayer") }
[25/50] Compiling BalloonCoreTests GasNetworkTests.swift
[26/50] Compiling BalloonCoreTests GrabAnchorTests.swift
[33/50] Compiling BalloonMeshKitTests WorldMeshTests.swift
[34/50] Emitting module BalloonCoreTests
[42/50] Compiling BalloonCoreTests RenderMeshTests.swift
~/Documents/Dev/BalloonSpace/Tests/BalloonCoreTests/RotationInvariantWidthReportTests.swift:43:13: warning: no calls to throwing functions occur within 'try' expression
 41 |         let limit = Swift.max(PhysicsSettings().surfaceForceMaxDepthFraction, 0.05)
 42 |         for on in [false, true] {
 43 |             try withFlag(on) {
    |             `- warning: no calls to throwing functions occur within 'try' expression
 44 |                 print("### rotationInvariantWidthEnabled = \(on)（\(on ? "改后" : "改前")），limit = \(limit)")
 45 |                 print("| 形状 | 濒危度0度 | 濒危度90度 | 刹车0度 | 刹车90度 |")

~/Documents/Dev/BalloonSpace/Tests/BalloonCoreTests/RotationInvariantWidthReportTests.swift:65:13: warning: no calls to throwing functions occur within 'try' expression
 63 |         let limit = Swift.max(PhysicsSettings().surfaceForceMaxDepthFraction, 0.05)
 64 |         for on in [false, true] {
 65 |             try withFlag(on) {
    |             `- warning: no calls to throwing functions occur within 'try' expression
 66 |                 print("### 刹车逐15度扫描 rotationInvariantWidthEnabled = \(on)")
 67 |                 for name in RotationInvariantWidthReportTests.shapes {

~/Documents/Dev/BalloonSpace/Tests/BalloonCoreTests/RotationInvariantWidthReportTests.swift:86:13: warning: no calls to throwing functions occur within 'try' expression
 84 |         let threshold = 0.50
 85 |         for on in [false, true] {
 86 |             try withFlag(on) {
    |             `- warning: no calls to throwing functions occur within 'try' expression
 87 |                 print("### 纯刚体旋转下 worstSqueezeFraction() 最大值，rotationInvariantWidthEnabled = \(on)")
 88 |                 // 两档网格：15度是`PROJECT_STATUS`第七节第1条那组数用的网格（用来核对本测试与那次量法一致），
[43/50] Compiling BalloonCoreTests RetreatTests.swift
~/Documents/Dev/BalloonSpace/Tests/BalloonCoreTests/RotationInvariantWidthReportTests.swift:43:13: warning: no calls to throwing functions occur within 'try' expression
 41 |         let limit = Swift.max(PhysicsSettings().surfaceForceMaxDepthFraction, 0.05)
 42 |         for on in [false, true] {
 43 |             try withFlag(on) {
    |             `- warning: no calls to throwing functions occur within 'try' expression
 44 |                 print("### rotationInvariantWidthEnabled = \(on)（\(on ? "改后" : "改前")），limit = \(limit)")
 45 |                 print("| 形状 | 濒危度0度 | 濒危度90度 | 刹车0度 | 刹车90度 |")

~/Documents/Dev/BalloonSpace/Tests/BalloonCoreTests/RotationInvariantWidthReportTests.swift:65:13: warning: no calls to throwing functions occur within 'try' expression
 63 |         let limit = Swift.max(PhysicsSettings().surfaceForceMaxDepthFraction, 0.05)
 64 |         for on in [false, true] {
 65 |             try withFlag(on) {
    |             `- warning: no calls to throwing functions occur within 'try' expression
 66 |                 print("### 刹车逐15度扫描 rotationInvariantWidthEnabled = \(on)")
 67 |                 for name in RotationInvariantWidthReportTests.shapes {

~/Documents/Dev/BalloonSpace/Tests/BalloonCoreTests/RotationInvariantWidthReportTests.swift:86:13: warning: no calls to throwing functions occur within 'try' expression
 84 |         let threshold = 0.50
 85 |         for on in [false, true] {
 86 |             try withFlag(on) {
    |             `- warning: no calls to throwing functions occur within 'try' expression
 87 |                 print("### 纯刚体旋转下 worstSqueezeFraction() 最大值，rotationInvariantWidthEnabled = \(on)")
 88 |                 // 两档网格：15度是`PROJECT_STATUS`第七节第1条那组数用的网格（用来核对本测试与那次量法一致），
[44/50] Compiling BalloonCoreTests RotationInvariantWidthReportTests.swift
~/Documents/Dev/BalloonSpace/Tests/BalloonCoreTests/RotationInvariantWidthReportTests.swift:43:13: warning: no calls to throwing functions occur within 'try' expression
 41 |         let limit = Swift.max(PhysicsSettings().surfaceForceMaxDepthFraction, 0.05)
 42 |         for on in [false, true] {
 43 |             try withFlag(on) {
    |             `- warning: no calls to throwing functions occur within 'try' expression
 44 |                 print("### rotationInvariantWidthEnabled = \(on)（\(on ? "改后" : "改前")），limit = \(limit)")
 45 |                 print("| 形状 | 濒危度0度 | 濒危度90度 | 刹车0度 | 刹车90度 |")

~/Documents/Dev/BalloonSpace/Tests/BalloonCoreTests/RotationInvariantWidthReportTests.swift:65:13: warning: no calls to throwing functions occur within 'try' expression
 63 |         let limit = Swift.max(PhysicsSettings().surfaceForceMaxDepthFraction, 0.05)
 64 |         for on in [false, true] {
 65 |             try withFlag(on) {
    |             `- warning: no calls to throwing functions occur within 'try' expression
 66 |                 print("### 刹车逐15度扫描 rotationInvariantWidthEnabled = \(on)")
 67 |                 for name in RotationInvariantWidthReportTests.shapes {

~/Documents/Dev/BalloonSpace/Tests/BalloonCoreTests/RotationInvariantWidthReportTests.swift:86:13: warning: no calls to throwing functions occur within 'try' expression
 84 |         let threshold = 0.50
 85 |         for on in [false, true] {
 86 |             try withFlag(on) {
    |             `- warning: no calls to throwing functions occur within 'try' expression
 87 |                 print("### 纯刚体旋转下 worstSqueezeFraction() 最大值，rotationInvariantWidthEnabled = \(on)")
 88 |                 // 两档网格：15度是`PROJECT_STATUS`第七节第1条那组数用的网格（用来核对本测试与那次量法一致），
[45/50] Compiling BalloonCoreTests ShapeBuilderTests.swift
~/Documents/Dev/BalloonSpace/Tests/BalloonCoreTests/RotationInvariantWidthReportTests.swift:43:13: warning: no calls to throwing functions occur within 'try' expression
 41 |         let limit = Swift.max(PhysicsSettings().surfaceForceMaxDepthFraction, 0.05)
 42 |         for on in [false, true] {
 43 |             try withFlag(on) {
    |             `- warning: no calls to throwing functions occur within 'try' expression
 44 |                 print("### rotationInvariantWidthEnabled = \(on)（\(on ? "改后" : "改前")），limit = \(limit)")
 45 |                 print("| 形状 | 濒危度0度 | 濒危度90度 | 刹车0度 | 刹车90度 |")

~/Documents/Dev/BalloonSpace/Tests/BalloonCoreTests/RotationInvariantWidthReportTests.swift:65:13: warning: no calls to throwing functions occur within 'try' expression
 63 |         let limit = Swift.max(PhysicsSettings().surfaceForceMaxDepthFraction, 0.05)
 64 |         for on in [false, true] {
 65 |             try withFlag(on) {
    |             `- warning: no calls to throwing functions occur within 'try' expression
 66 |                 print("### 刹车逐15度扫描 rotationInvariantWidthEnabled = \(on)")
 67 |                 for name in RotationInvariantWidthReportTests.shapes {

~/Documents/Dev/BalloonSpace/Tests/BalloonCoreTests/RotationInvariantWidthReportTests.swift:86:13: warning: no calls to throwing functions occur within 'try' expression
 84 |         let threshold = 0.50
 85 |         for on in [false, true] {
 86 |             try withFlag(on) {
    |             `- warning: no calls to throwing functions occur within 'try' expression
 87 |                 print("### 纯刚体旋转下 worstSqueezeFraction() 最大值，rotationInvariantWidthEnabled = \(on)")
 88 |                 // 两档网格：15度是`PROJECT_STATUS`第七节第1条那组数用的网格（用来核对本测试与那次量法一致），
[46/50] Compiling BalloonCoreTests SurfaceForceTests.swift
~/Documents/Dev/BalloonSpace/Tests/BalloonCoreTests/RotationInvariantWidthReportTests.swift:43:13: warning: no calls to throwing functions occur within 'try' expression
 41 |         let limit = Swift.max(PhysicsSettings().surfaceForceMaxDepthFraction, 0.05)
 42 |         for on in [false, true] {
 43 |             try withFlag(on) {
    |             `- warning: no calls to throwing functions occur within 'try' expression
 44 |                 print("### rotationInvariantWidthEnabled = \(on)（\(on ? "改后" : "改前")），limit = \(limit)")
 45 |                 print("| 形状 | 濒危度0度 | 濒危度90度 | 刹车0度 | 刹车90度 |")

~/Documents/Dev/BalloonSpace/Tests/BalloonCoreTests/RotationInvariantWidthReportTests.swift:65:13: warning: no calls to throwing functions occur within 'try' expression
 63 |         let limit = Swift.max(PhysicsSettings().surfaceForceMaxDepthFraction, 0.05)
 64 |         for on in [false, true] {
 65 |             try withFlag(on) {
    |             `- warning: no calls to throwing functions occur within 'try' expression
 66 |                 print("### 刹车逐15度扫描 rotationInvariantWidthEnabled = \(on)")
 67 |                 for name in RotationInvariantWidthReportTests.shapes {

~/Documents/Dev/BalloonSpace/Tests/BalloonCoreTests/RotationInvariantWidthReportTests.swift:86:13: warning: no calls to throwing functions occur within 'try' expression
 84 |         let threshold = 0.50
 85 |         for on in [false, true] {
 86 |             try withFlag(on) {
    |             `- warning: no calls to throwing functions occur within 'try' expression
 87 |                 print("### 纯刚体旋转下 worstSqueezeFraction() 最大值，rotationInvariantWidthEnabled = \(on)")
 88 |                 // 两档网格：15度是`PROJECT_STATUS`第七节第1条那组数用的网格（用来核对本测试与那次量法一致），
[47/50] Compiling BalloonCoreTests WorldTests.swift
~/Documents/Dev/BalloonSpace/Tests/BalloonCoreTests/RotationInvariantWidthReportTests.swift:43:13: warning: no calls to throwing functions occur within 'try' expression
 41 |         let limit = Swift.max(PhysicsSettings().surfaceForceMaxDepthFraction, 0.05)
 42 |         for on in [false, true] {
 43 |             try withFlag(on) {
    |             `- warning: no calls to throwing functions occur within 'try' expression
 44 |                 print("### rotationInvariantWidthEnabled = \(on)（\(on ? "改后" : "改前")），limit = \(limit)")
 45 |                 print("| 形状 | 濒危度0度 | 濒危度90度 | 刹车0度 | 刹车90度 |")

~/Documents/Dev/BalloonSpace/Tests/BalloonCoreTests/RotationInvariantWidthReportTests.swift:65:13: warning: no calls to throwing functions occur within 'try' expression
 63 |         let limit = Swift.max(PhysicsSettings().surfaceForceMaxDepthFraction, 0.05)
 64 |         for on in [false, true] {
 65 |             try withFlag(on) {
    |             `- warning: no calls to throwing functions occur within 'try' expression
 66 |                 print("### 刹车逐15度扫描 rotationInvariantWidthEnabled = \(on)")
 67 |                 for name in RotationInvariantWidthReportTests.shapes {

~/Documents/Dev/BalloonSpace/Tests/BalloonCoreTests/RotationInvariantWidthReportTests.swift:86:13: warning: no calls to throwing functions occur within 'try' expression
 84 |         let threshold = 0.50
 85 |         for on in [false, true] {
 86 |             try withFlag(on) {
    |             `- warning: no calls to throwing functions occur within 'try' expression
 87 |                 print("### 纯刚体旋转下 worstSqueezeFraction() 最大值，rotationInvariantWidthEnabled = \(on)")
 88 |                 // 两档网格：15度是`PROJECT_STATUS`第七节第1条那组数用的网格（用来核对本测试与那次量法一致），
[48/50] Compiling BalloonCoreTests resource_bundle_accessor.swift
~/Documents/Dev/BalloonSpace/Tests/BalloonCoreTests/RotationInvariantWidthReportTests.swift:43:13: warning: no calls to throwing functions occur within 'try' expression
 41 |         let limit = Swift.max(PhysicsSettings().surfaceForceMaxDepthFraction, 0.05)
 42 |         for on in [false, true] {
 43 |             try withFlag(on) {
    |             `- warning: no calls to throwing functions occur within 'try' expression
 44 |                 print("### rotationInvariantWidthEnabled = \(on)（\(on ? "改后" : "改前")），limit = \(limit)")
 45 |                 print("| 形状 | 濒危度0度 | 濒危度90度 | 刹车0度 | 刹车90度 |")

~/Documents/Dev/BalloonSpace/Tests/BalloonCoreTests/RotationInvariantWidthReportTests.swift:65:13: warning: no calls to throwing functions occur within 'try' expression
 63 |         let limit = Swift.max(PhysicsSettings().surfaceForceMaxDepthFraction, 0.05)
 64 |         for on in [false, true] {
 65 |             try withFlag(on) {
    |             `- warning: no calls to throwing functions occur within 'try' expression
 66 |                 print("### 刹车逐15度扫描 rotationInvariantWidthEnabled = \(on)")
 67 |                 for name in RotationInvariantWidthReportTests.shapes {

~/Documents/Dev/BalloonSpace/Tests/BalloonCoreTests/RotationInvariantWidthReportTests.swift:86:13: warning: no calls to throwing functions occur within 'try' expression
 84 |         let threshold = 0.50
 85 |         for on in [false, true] {
 86 |             try withFlag(on) {
    |             `- warning: no calls to throwing functions occur within 'try' expression
 87 |                 print("### 纯刚体旋转下 worstSqueezeFraction() 最大值，rotationInvariantWidthEnabled = \(on)")
 88 |                 // 两档网格：15度是`PROJECT_STATUS`第七节第1条那组数用的网格（用来核对本测试与那次量法一致），
[49/52] Emitting module BalloonSpacePackageTests
[50/52] Compiling BalloonSpacePackageTests runner.swift
[50/52] Write Objects.LinkFileList
[51/52] Linking BalloonSpacePackageTests
Build complete! (9.42s)
Test Suite 'Selected tests' started at 2026-09-17 21:39:09.707.
Test Suite 'BalloonSpacePackageTests.xctest' started at 2026-09-17 21:39:09.708.
Test Suite 'ConnectionBandTests' started at 2026-09-17 21:39:09.708.
Test Case '-[BalloonSpaceTests.ConnectionBandTests testAlphaScaleIsApplied]' started.
Test Case '-[BalloonSpaceTests.ConnectionBandTests testAlphaScaleIsApplied]' passed (0.001 seconds).
Test Case '-[BalloonSpaceTests.ConnectionBandTests testBandIsCentredWithMitreCorner]' started.
Test Case '-[BalloonSpaceTests.ConnectionBandTests testBandIsCentredWithMitreCorner]' passed (0.000 seconds).
Test Case '-[BalloonSpaceTests.ConnectionBandTests testGradientParameterFollowsArcLength]' started.
Test Case '-[BalloonSpaceTests.ConnectionBandTests testGradientParameterFollowsArcLength]' passed (0.000 seconds).
Test Case '-[BalloonSpaceTests.ConnectionBandTests testVertexCount]' started.
Test Case '-[BalloonSpaceTests.ConnectionBandTests testVertexCount]' passed (0.000 seconds).
Test Suite 'ConnectionBandTests' passed at 2026-09-17 21:39:09.710.
	 Executed 4 tests, with 0 failures (0 unexpected) in 0.001 (0.002) seconds
Test Suite 'ContextMenuTests' started at 2026-09-17 21:39:09.710.
Test Case '-[BalloonSpaceTests.ContextMenuTests testAddBalloonHasShapeThenColourThenPattern]' started.
Test Case '-[BalloonSpaceTests.ContextMenuTests testAddBalloonHasShapeThenColourThenPattern]' passed (0.215 seconds).
Test Case '-[BalloonSpaceTests.ContextMenuTests testAutoInflateRenamesAndDisablesFullDeflate]' started.
Test Case '-[BalloonSpaceTests.ContextMenuTests testAutoInflateRenamesAndDisablesFullDeflate]' passed (0.004 seconds).
Test Case '-[BalloonSpaceTests.ContextMenuTests testConnectFansOutToTheWholeSelection]' started.
Test Case '-[BalloonSpaceTests.ContextMenuTests testConnectFansOutToTheWholeSelection]' passed (0.005 seconds).
Test Case '-[BalloonSpaceTests.ContextMenuTests testDisconnectAllCoversWholeSelection]' started.
Test Case '-[BalloonSpaceTests.ContextMenuTests testDisconnectAllCoversWholeSelection]' passed (0.005 seconds).
Test Case '-[BalloonSpaceTests.ContextMenuTests testItemsDisabledWithoutBalloon]' started.
Test Case '-[BalloonSpaceTests.ContextMenuTests testItemsDisabledWithoutBalloon]' passed (0.003 seconds).
Test Case '-[BalloonSpaceTests.ContextMenuTests testLayerItemsAreCheckableAndToggleBackToNormal]' started.
Test Case '-[BalloonSpaceTests.ContextMenuTests testLayerItemsAreCheckableAndToggleBackToNormal]' passed (0.004 seconds).
Test Case '-[BalloonSpaceTests.ContextMenuTests testMenuItemsMatchRequirement]' started.
Test Case '-[BalloonSpaceTests.ContextMenuTests testMenuItemsMatchRequirement]' passed (0.002 seconds).
Test Case '-[BalloonSpaceTests.ContextMenuTests testMultiSelectAndConnectionGating]' started.
Test Case '-[BalloonSpaceTests.ContextMenuTests testMultiSelectAndConnectionGating]' passed (0.004 seconds).
Test Case '-[BalloonSpaceTests.ContextMenuTests testNozzleItemFlips]' started.
Test Case '-[BalloonSpaceTests.ContextMenuTests testNozzleItemFlips]' passed (0.003 seconds).
Test Case '-[BalloonSpaceTests.ContextMenuTests testPatternChoiceOverridesThePresetPattern]' started.
Test Case '-[BalloonSpaceTests.ContextMenuTests testPatternChoiceOverridesThePresetPattern]' passed (0.002 seconds).
Test Case '-[BalloonSpaceTests.ContextMenuTests testPauseItemFlips]' started.
Test Case '-[BalloonSpaceTests.ContextMenuTests testPauseItemFlips]' passed (0.002 seconds).
Test Case '-[BalloonSpaceTests.ContextMenuTests testRetreatedBalloonMenuReflectsTrueLayerAfterDecision182]' started.
Test Case '-[BalloonSpaceTests.ContextMenuTests testRetreatedBalloonMenuReflectsTrueLayerAfterDecision182]' passed (0.002 seconds).
Test Case '-[BalloonSpaceTests.ContextMenuTests testSubmenus]' started.
Test Case '-[BalloonSpaceTests.ContextMenuTests testSubmenus]' passed (0.002 seconds).
Test Suite 'ContextMenuTests' passed at 2026-09-17 21:39:09.963.
	 Executed 13 tests, with 0 failures (0 unexpected) in 0.252 (0.253) seconds
Test Suite 'DisplayRebuildTests' started at 2026-09-17 21:39:09.963.
Test Case '-[BalloonSpaceTests.DisplayRebuildTests testRebuildKeepsSurfacesAcrossDisplaySelection]' started.
Test Case '-[BalloonSpaceTests.DisplayRebuildTests testRebuildKeepsSurfacesAcrossDisplaySelection]' passed (0.130 seconds).
Test Case '-[BalloonSpaceTests.DisplayRebuildTests testRenderRebuildsWhenSurfacesVanish]' started.
Test Case '-[BalloonSpaceTests.DisplayRebuildTests testRenderRebuildsWhenSurfacesVanish]' passed (0.021 seconds).
Test Case '-[BalloonSpaceTests.DisplayRebuildTests testRepeatedRebuildIsStable]' started.
Test Case '-[BalloonSpaceTests.DisplayRebuildTests testRepeatedRebuildIsStable]' passed (0.137 seconds).
Test Case '-[BalloonSpaceTests.DisplayRebuildTests testSurfaceProbesReflectTheRealSurfaces]' started.
Test Case '-[BalloonSpaceTests.DisplayRebuildTests testSurfaceProbesReflectTheRealSurfaces]' passed (0.018 seconds).
Test Suite 'DisplayRebuildTests' passed at 2026-09-17 21:39:10.270.
	 Executed 4 tests, with 0 failures (0 unexpected) in 0.306 (0.307) seconds
Test Suite 'InputRouterTests' started at 2026-09-17 21:39:10.270.
Test Case '-[BalloonSpaceTests.InputRouterTests testBackgroundClickClearsSelection]' started.
Test Case '-[BalloonSpaceTests.InputRouterTests testBackgroundClickClearsSelection]' passed (0.000 seconds).
Test Case '-[BalloonSpaceTests.InputRouterTests testBackgroundClickIgnoredOnBalloonOrDuringGesture]' started.
Test Case '-[BalloonSpaceTests.InputRouterTests testBackgroundClickIgnoredOnBalloonOrDuringGesture]' passed (0.000 seconds).
Test Case '-[BalloonSpaceTests.InputRouterTests testBackgroundClickWithoutSelectionSendsNothing]' started.
Test Case '-[BalloonSpaceTests.InputRouterTests testBackgroundClickWithoutSelectionSendsNothing]' passed (0.000 seconds).
Test Case '-[BalloonSpaceTests.InputRouterTests testLeftClickDuringMarqueeStillHidesTheRect]' started.
Test Case '-[BalloonSpaceTests.InputRouterTests testLeftClickDuringMarqueeStillHidesTheRect]' passed (0.000 seconds).
Test Case '-[BalloonSpaceTests.InputRouterTests testLeftClickOnSelectedBalloonKeepsSelection]' started.
Test Case '-[BalloonSpaceTests.InputRouterTests testLeftClickOnSelectedBalloonKeepsSelection]' passed (0.000 seconds).
Test Case '-[BalloonSpaceTests.InputRouterTests testLeftClickOnUnselectedBalloonClearsSelection]' started.
Test Case '-[BalloonSpaceTests.InputRouterTests testLeftClickOnUnselectedBalloonClearsSelection]' passed (0.000 seconds).
Test Case '-[BalloonSpaceTests.InputRouterTests testReconcileHidesAnOrphanedRect]' started.
Test Case '-[BalloonSpaceTests.InputRouterTests testReconcileHidesAnOrphanedRect]' passed (0.000 seconds).
Test Case '-[BalloonSpaceTests.InputRouterTests testRightClickNeverClearsSelection]' started.
Test Case '-[BalloonSpaceTests.InputRouterTests testRightClickNeverClearsSelection]' passed (0.000 seconds).
Test Case '-[BalloonSpaceTests.InputRouterTests testRightClickOnRetreatedBalloonDoesNotSendGrabBegin]' started.
Test Case '-[BalloonSpaceTests.InputRouterTests testRightClickOnRetreatedBalloonDoesNotSendGrabBegin]' passed (0.000 seconds).
Test Case '-[BalloonSpaceTests.InputRouterTests testRightClickWithoutDragOpensMenu]' started.
Test Case '-[BalloonSpaceTests.InputRouterTests testRightClickWithoutDragOpensMenu]' passed (0.000 seconds).
Test Case '-[BalloonSpaceTests.InputRouterTests testRightDragFromBalloonBecomesMarquee]' started.
Test Case '-[BalloonSpaceTests.InputRouterTests testRightDragFromBalloonBecomesMarquee]' passed (0.000 seconds).
Test Case '-[BalloonSpaceTests.InputRouterTests testStaleMenuCloseDoesNotKillTheNextMarquee]' started.
Test Case '-[BalloonSpaceTests.InputRouterTests testStaleMenuCloseDoesNotKillTheNextMarquee]' passed (0.000 seconds).
Test Case '-[BalloonSpaceTests.InputRouterTests testTinyJitterStillOpensMenu]' started.
Test Case '-[BalloonSpaceTests.InputRouterTests testTinyJitterStillOpensMenu]' passed (0.000 seconds).
Test Suite 'InputRouterTests' passed at 2026-09-17 21:39:10.274.
	 Executed 13 tests, with 0 failures (0 unexpected) in 0.003 (0.004) seconds
Test Suite 'LightingTests' started at 2026-09-17 21:39:10.274.
Test Case '-[BalloonSpaceTests.LightingTests testEquivalentRadius]' started.
Test Case '-[BalloonSpaceTests.LightingTests testEquivalentRadius]' passed (0.000 seconds).
Test Case '-[BalloonSpaceTests.LightingTests testExtraLightsJoinTheList]' started.
Test Case '-[BalloonSpaceTests.LightingTests testExtraLightsJoinTheList]' passed (0.001 seconds).
Test Case '-[BalloonSpaceTests.LightingTests testGlowAppearsOnNearestEdge]' started.
Test Case '-[BalloonSpaceTests.LightingTests testGlowAppearsOnNearestEdge]' passed (0.000 seconds).
Test Case '-[BalloonSpaceTests.LightingTests testGlowClampsToWindowEdge]' started.
Test Case '-[BalloonSpaceTests.LightingTests testGlowClampsToWindowEdge]' passed (0.000 seconds).
Test Case '-[BalloonSpaceTests.LightingTests testGlowFadesWithDistanceAndDisappearsBeyondReach]' started.
Test Case '-[BalloonSpaceTests.LightingTests testGlowFadesWithDistanceAndDisappearsBeyondReach]' passed (0.000 seconds).
Test Case '-[BalloonSpaceTests.LightingTests testLightingDisabledYieldsNoLights]' started.
Test Case '-[BalloonSpaceTests.LightingTests testLightingDisabledYieldsNoLights]' passed (0.001 seconds).
Test Case '-[BalloonSpaceTests.LightingTests testLightSelectionPrefersNearestAndRespectsCap]' started.
Test Case '-[BalloonSpaceTests.LightingTests testLightSelectionPrefersNearestAndRespectsCap]' passed (0.001 seconds).
Test Suite 'LightingTests' passed at 2026-09-17 21:39:10.278.
	 Executed 7 tests, with 0 failures (0 unexpected) in 0.004 (0.004) seconds
Test Suite 'MaterialTests' started at 2026-09-17 21:39:10.278.
Test Case '-[BalloonSpaceTests.MaterialTests testAgateAndCloudAreDistinctKinds]' started.
Test Case '-[BalloonSpaceTests.MaterialTests testAgateAndCloudAreDistinctKinds]' passed (0.000 seconds).
Test Case '-[BalloonSpaceTests.MaterialTests testAgateTintsShareTheHue]' started.
Test Case '-[BalloonSpaceTests.MaterialTests testAgateTintsShareTheHue]' passed (0.000 seconds).
Test Case '-[BalloonSpaceTests.MaterialTests testBalloonColorDecodesWithoutThePatternKey]' started.
Test Case '-[BalloonSpaceTests.MaterialTests testBalloonColorDecodesWithoutThePatternKey]' passed (0.000 seconds).
Test Case '-[BalloonSpaceTests.MaterialTests testCloudTintsSpreadTheHueButStayInFamily]' started.
Test Case '-[BalloonSpaceTests.MaterialTests testCloudTintsSpreadTheHueButStayInFamily]' passed (0.000 seconds).
Test Case '-[BalloonSpaceTests.MaterialTests testColorPresetDecodesWithoutThePatternKeyAndNeedsNoMigration]' started.
Test Case '-[BalloonSpaceTests.MaterialTests testColorPresetDecodesWithoutThePatternKeyAndNeedsNoMigration]' passed (0.000 seconds).
Test Case '-[BalloonSpaceTests.MaterialTests testCrystalIsUnchanged]' started.
Test Case '-[BalloonSpaceTests.MaterialTests testCrystalIsUnchanged]' passed (0.001 seconds).
Test Case '-[BalloonSpaceTests.MaterialTests testEveryKindIsSelectable]' started.
Test Case '-[BalloonSpaceTests.MaterialTests testEveryKindIsSelectable]' passed (0.000 seconds).
Test Case '-[BalloonSpaceTests.MaterialTests testInkCoefficientDefaults]' started.
Test Case '-[BalloonSpaceTests.MaterialTests testInkCoefficientDefaults]' passed (0.000 seconds).
Test Case '-[BalloonSpaceTests.MaterialTests testLegacyParametersStillReturnOpacityOnly]' started.
Test Case '-[BalloonSpaceTests.MaterialTests testLegacyParametersStillReturnOpacityOnly]' passed (0.000 seconds).
Test Case '-[BalloonSpaceTests.MaterialTests testMatteDimsAndWidensTogetherButKeepsRimLight]' started.
Test Case '-[BalloonSpaceTests.MaterialTests testMatteDimsAndWidensTogetherButKeepsRimLight]' passed (0.000 seconds).
Test Case '-[BalloonSpaceTests.MaterialTests testMetalIsTheTightestAndBrightest]' started.
Test Case '-[BalloonSpaceTests.MaterialTests testMetalIsTheTightestAndBrightest]' passed (0.001 seconds).
Test Case '-[BalloonSpaceTests.MaterialTests testNoPatternMeansNoPattern]' started.
Test Case '-[BalloonSpaceTests.MaterialTests testNoPatternMeansNoPattern]' passed (0.000 seconds).
Test Case '-[BalloonSpaceTests.MaterialTests testOpaqueMaterialsFlattenTheEdgeToCentreGap]' started.
Test Case '-[BalloonSpaceTests.MaterialTests testOpaqueMaterialsFlattenTheEdgeToCentreGap]' passed (0.000 seconds).
Test Case '-[BalloonSpaceTests.MaterialTests testPatternAndMaterialAreOrthogonal]' started.
Test Case '-[BalloonSpaceTests.MaterialTests testPatternAndMaterialAreOrthogonal]' passed (0.000 seconds).
Test Case '-[BalloonSpaceTests.MaterialTests testPatternCIsFilledEvenWithoutAPattern]' started.
Test Case '-[BalloonSpaceTests.MaterialTests testPatternCIsFilledEvenWithoutAPattern]' passed (0.000 seconds).
Test Case '-[BalloonSpaceTests.MaterialTests testPearlLeadsWithTheWideLobeAndOnlyAWhisperOfIridescence]' started.
Test Case '-[BalloonSpaceTests.MaterialTests testPearlLeadsWithTheWideLobeAndOnlyAWhisperOfIridescence]' passed (0.000 seconds).
Test Case '-[BalloonSpaceTests.MaterialTests testPresetCarriesBothAxesToTheWorld]' started.
Test Case '-[BalloonSpaceTests.MaterialTests testPresetCarriesBothAxesToTheWorld]' passed (0.000 seconds).
Test Case '-[BalloonSpaceTests.MaterialTests testSeedIsPerBalloonAndDeterministic]' started.
Test Case '-[BalloonSpaceTests.MaterialTests testSeedIsPerBalloonAndDeterministic]' passed (0.000 seconds).
Test Case '-[BalloonSpaceTests.MaterialTests testUserAlphaPassesThroughUntouched]' started.
Test Case '-[BalloonSpaceTests.MaterialTests testUserAlphaPassesThroughUntouched]' passed (0.000 seconds).
Test Suite 'MaterialTests' passed at 2026-09-17 21:39:10.284.
	 Executed 19 tests, with 0 failures (0 unexpected) in 0.005 (0.006) seconds
Test Suite 'MultiDisplayTests' started at 2026-09-17 21:39:10.284.
Test Case '-[BalloonSpaceTests.MultiDisplayTests testBalloonsStayInsideSomeRegionForEveryArrangementAndMode]' started.
Test Case '-[BalloonSpaceTests.MultiDisplayTests testBalloonsStayInsideSomeRegionForEveryArrangementAndMode]' passed (18.684 seconds).
Test Case '-[BalloonSpaceTests.MultiDisplayTests testBoundingBoxDeadZonePerArrangement]' started.
Test Case '-[BalloonSpaceTests.MultiDisplayTests testBoundingBoxDeadZonePerArrangement]' passed (0.001 seconds).
Test Case '-[BalloonSpaceTests.MultiDisplayTests testDisplayScaleJumpMovesBalloonsOnScreen]' started.
Test Case '-[BalloonSpaceTests.MultiDisplayTests testDisplayScaleJumpMovesBalloonsOnScreen]' passed (2.478 seconds).
Test Case '-[BalloonSpaceTests.MultiDisplayTests testFallbackSurfaceIsReportedAsAnomaly]' started.
Test Case '-[BalloonSpaceTests.MultiDisplayTests testFallbackSurfaceIsReportedAsAnomaly]' passed (0.000 seconds).
Test Case '-[BalloonSpaceTests.MultiDisplayTests testMainOnlySelectsTheOriginScreen]' started.
Test Case '-[BalloonSpaceTests.MultiDisplayTests testMainOnlySelectsTheOriginScreen]' passed (0.000 seconds).
Test Case '-[BalloonSpaceTests.MultiDisplayTests testNoSurfacesWithBalloonsIsFatal]' started.
Test Case '-[BalloonSpaceTests.MultiDisplayTests testNoSurfacesWithBalloonsIsFatal]' passed (0.000 seconds).
Test Case '-[BalloonSpaceTests.MultiDisplayTests testRegionsAndSurfacesMatchScreensInEveryArrangement]' started.
Test Case '-[BalloonSpaceTests.MultiDisplayTests testRegionsAndSurfacesMatchScreensInEveryArrangement]' passed (0.000 seconds).
Test Case '-[BalloonSpaceTests.MultiDisplayTests testRegionsGoEmptyThenComeBack]' started.
Test Case '-[BalloonSpaceTests.MultiDisplayTests testRegionsGoEmptyThenComeBack]' passed (66.963 seconds).
Test Case '-[BalloonSpaceTests.MultiDisplayTests testReportWritesToFile]' started.
Test Case '-[BalloonSpaceTests.MultiDisplayTests testReportWritesToFile]' passed (0.003 seconds).
Test Case '-[BalloonSpaceTests.MultiDisplayTests testSpawnIntoDeadZone]' started.
Test Case '-[BalloonSpaceTests.MultiDisplayTests testSpawnIntoDeadZone]' passed (32.383 seconds).
Test Case '-[BalloonSpaceTests.MultiDisplayTests testSurfaceHealthAnomalies]' started.
Test Case '-[BalloonSpaceTests.MultiDisplayTests testSurfaceHealthAnomalies]' passed (0.000 seconds).
Test Case '-[BalloonSpaceTests.MultiDisplayTests testTogglingMainOnlyKeepsEveryBalloonInsideSomeRegion]' started.
Test Case '-[BalloonSpaceTests.MultiDisplayTests testTogglingMainOnlyKeepsEveryBalloonInsideSomeRegion]' passed (30.798 seconds).
Test Case '-[BalloonSpaceTests.MultiDisplayTests testWideAreaLeavesBalloonsInTheDeadZone]' started.
Test Case '-[BalloonSpaceTests.MultiDisplayTests testWideAreaLeavesBalloonsInTheDeadZone]' passed (47.698 seconds).
Test Suite 'MultiDisplayTests' passed at 2026-09-17 21:42:29.296.
	 Executed 13 tests, with 0 failures (0 unexpected) in 199.010 (199.012) seconds
Test Suite 'PatternImageTests' started at 2026-09-17 21:42:29.296.
Test Case '-[BalloonSpaceTests.PatternImageTests testAspectIsWidthOverHeight]' started.
Test Case '-[BalloonSpaceTests.PatternImageTests testAspectIsWidthOverHeight]' passed (0.001 seconds).
Test Case '-[BalloonSpaceTests.PatternImageTests testDecodesWithMissingKeys]' started.
Test Case '-[BalloonSpaceTests.PatternImageTests testDecodesWithMissingKeys]' passed (0.011 seconds).
Test Case '-[BalloonSpaceTests.PatternImageTests testGreyscaleCountsAsMonochrome]' started.
Test Case '-[BalloonSpaceTests.PatternImageTests testGreyscaleCountsAsMonochrome]' passed (0.003 seconds).
Test Case '-[BalloonSpaceTests.PatternImageTests testHueWrapAroundDoesNotBreakTheJudgement]' started.
Test Case '-[BalloonSpaceTests.PatternImageTests testHueWrapAroundDoesNotBreakTheJudgement]' passed (0.001 seconds).
Test Case '-[BalloonSpaceTests.PatternImageTests testImportRefusesWhenLibraryIsFull]' started.
Test Case '-[BalloonSpaceTests.PatternImageTests testImportRefusesWhenLibraryIsFull]' passed (0.007 seconds).
Test Case '-[BalloonSpaceTests.PatternImageTests testImportRejectsNonImageAndDetectsDuplicates]' started.
Test Case '-[BalloonSpaceTests.PatternImageTests testImportRejectsNonImageAndDetectsDuplicates]' passed (0.056 seconds).
Test Case '-[BalloonSpaceTests.PatternImageTests testOpaqueImageIsDetected]' started.
Test Case '-[BalloonSpaceTests.PatternImageTests testOpaqueImageIsDetected]' passed (0.001 seconds).
Test Case '-[BalloonSpaceTests.PatternImageTests testOppositeHuesAreNotMonochrome]' started.
Test Case '-[BalloonSpaceTests.PatternImageTests testOppositeHuesAreNotMonochrome]' passed (0.001 seconds).
Test Case '-[BalloonSpaceTests.PatternImageTests testSHA256MatchesKnownVectors]' started.
Test Case '-[BalloonSpaceTests.PatternImageTests testSHA256MatchesKnownVectors]' passed (0.000 seconds).
Test Case '-[BalloonSpaceTests.PatternImageTests testSingleHueCountsAsMonochrome]' started.
Test Case '-[BalloonSpaceTests.PatternImageTests testSingleHueCountsAsMonochrome]' passed (0.001 seconds).
Test Case '-[BalloonSpaceTests.PatternImageTests testSliceSideFollowsTheLargestImage]' started.
Test Case '-[BalloonSpaceTests.PatternImageTests testSliceSideFollowsTheLargestImage]' passed (0.000 seconds).
Test Case '-[BalloonSpaceTests.PatternImageTests testTextureBytesIsReported]' started.
Test Case '-[BalloonSpaceTests.PatternImageTests testTextureBytesIsReported]' passed (0.000 seconds).
Test Suite 'PatternImageTests' passed at 2026-09-17 21:42:29.381.
	 Executed 12 tests, with 0 failures (0 unexpected) in 0.083 (0.085) seconds
Test Suite 'PersistenceAndIPCTests' started at 2026-09-17 21:42:29.381.
Test Case '-[BalloonSpaceTests.PersistenceAndIPCTests testHotkeyDisplayString]' started.
Test Case '-[BalloonSpaceTests.PersistenceAndIPCTests testHotkeyDisplayString]' passed (0.025 seconds).
Test Case '-[BalloonSpaceTests.PersistenceAndIPCTests testIPCValueCoding]' started.
Test Case '-[BalloonSpaceTests.PersistenceAndIPCTests testIPCValueCoding]' passed (0.002 seconds).
Test Case '-[BalloonSpaceTests.PersistenceAndIPCTests testIPCValueCoercion]' started.
Test Case '-[BalloonSpaceTests.PersistenceAndIPCTests testIPCValueCoercion]' passed (0.000 seconds).
Test Case '-[BalloonSpaceTests.PersistenceAndIPCTests testLocalizationFallsBackToChinese]' started.
Test Case '-[BalloonSpaceTests.PersistenceAndIPCTests testLocalizationFallsBackToChinese]' passed (0.001 seconds).
Test Case '-[BalloonSpaceTests.PersistenceAndIPCTests testLocalizationTablesCoverSameKeys]' started.
Test Case '-[BalloonSpaceTests.PersistenceAndIPCTests testLocalizationTablesCoverSameKeys]' passed (0.000 seconds).
Test Case '-[BalloonSpaceTests.PersistenceAndIPCTests testRestoreFallsBackForMissingShape]' started.
Test Case '-[BalloonSpaceTests.PersistenceAndIPCTests testRestoreFallsBackForMissingShape]' passed (0.000 seconds).
Test Case '-[BalloonSpaceTests.PersistenceAndIPCTests testRestoreKeepsFillRatio]' started.
Test Case '-[BalloonSpaceTests.PersistenceAndIPCTests testRestoreKeepsFillRatio]' passed (2.081 seconds).
Test Case '-[BalloonSpaceTests.PersistenceAndIPCTests testRestoreRespectsLimit]' started.
Test Case '-[BalloonSpaceTests.PersistenceAndIPCTests testRestoreRespectsLimit]' passed (0.000 seconds).
Test Case '-[BalloonSpaceTests.PersistenceAndIPCTests testSettingsSurviveIPCEncoding]' started.
Test Case '-[BalloonSpaceTests.PersistenceAndIPCTests testSettingsSurviveIPCEncoding]' passed (0.004 seconds).
Test Case '-[BalloonSpaceTests.PersistenceAndIPCTests testWorldStateRoundTrip]' started.
Test Case '-[BalloonSpaceTests.PersistenceAndIPCTests testWorldStateRoundTrip]' passed (3.655 seconds).
Test Suite 'PersistenceAndIPCTests' passed at 2026-09-17 21:42:35.152.
	 Executed 10 tests, with 0 failures (0 unexpected) in 5.770 (5.771) seconds
Test Suite 'RenderSurfaceTests' started at 2026-09-17 21:42:35.152.
Test Case '-[BalloonSpaceTests.RenderSurfaceTests testLayerProducesDrawable]' started.
Test Case '-[BalloonSpaceTests.RenderSurfaceTests testLayerProducesDrawable]' passed (0.018 seconds).
Test Case '-[BalloonSpaceTests.RenderSurfaceTests testLayerWithoutDeviceHasNoDrawable]' started.
Test Case '-[BalloonSpaceTests.RenderSurfaceTests testLayerWithoutDeviceHasNoDrawable]' passed (0.000 seconds).
Test Case '-[BalloonSpaceTests.RenderSurfaceTests testMetalLayerFactoryBindsDevice]' started.
Test Case '-[BalloonSpaceTests.RenderSurfaceTests testMetalLayerFactoryBindsDevice]' passed (0.001 seconds).
Test Case '-[BalloonSpaceTests.RenderSurfaceTests testMetalLayerFactoryFallsBackToSystemDevice]' started.
Test Case '-[BalloonSpaceTests.RenderSurfaceTests testMetalLayerFactoryFallsBackToSystemDevice]' passed (0.001 seconds).
Test Case '-[BalloonSpaceTests.RenderSurfaceTests testRendererExposesDevice]' started.
Test Case '-[BalloonSpaceTests.RenderSurfaceTests testRendererExposesDevice]' passed (0.001 seconds).
Test Suite 'RenderSurfaceTests' passed at 2026-09-17 21:42:35.173.
	 Executed 5 tests, with 0 failures (0 unexpected) in 0.021 (0.021) seconds
Test Suite 'SelectionOutlineTests' started at 2026-09-17 21:42:35.173.
Test Case '-[BalloonSpaceTests.SelectionOutlineTests testAlphaIsUsedVerbatim]' started.
Test Case '-[BalloonSpaceTests.SelectionOutlineTests testAlphaIsUsedVerbatim]' passed (0.000 seconds).
Test Case '-[BalloonSpaceTests.SelectionOutlineTests testBandCoversEveryEdgeOfEveryLoop]' started.
Test Case '-[BalloonSpaceTests.SelectionOutlineTests testBandCoversEveryEdgeOfEveryLoop]' passed (0.000 seconds).
Test Case '-[BalloonSpaceTests.SelectionOutlineTests testGlowSitsOutsideTheSolidBandAndFadesOutward]' started.
Test Case '-[BalloonSpaceTests.SelectionOutlineTests testGlowSitsOutsideTheSolidBandAndFadesOutward]' passed (0.001 seconds).
Test Case '-[BalloonSpaceTests.SelectionOutlineTests testInnerBandIsWiderThanOuterButTotalStaysUnderTheOldStroke]' started.
Test Case '-[BalloonSpaceTests.SelectionOutlineTests testInnerBandIsWiderThanOuterButTotalStaysUnderTheOldStroke]' passed (0.000 seconds).
Test Case '-[BalloonSpaceTests.SelectionOutlineTests testInnerGoesInwardAndOuterGoesOutward]' started.
Test Case '-[BalloonSpaceTests.SelectionOutlineTests testInnerGoesInwardAndOuterGoesOutward]' passed (0.001 seconds).
Test Suite 'SelectionOutlineTests' passed at 2026-09-17 21:42:35.175.
	 Executed 5 tests, with 0 failures (0 unexpected) in 0.002 (0.002) seconds
Test Suite 'SettingsTests' started at 2026-09-17 21:42:35.175.
Test Case '-[BalloonSpaceTests.SettingsTests testAutomaticColourNameFollowsTheValue]' started.
Test Case '-[BalloonSpaceTests.SettingsTests testAutomaticColourNameFollowsTheValue]' passed (0.001 seconds).
Test Case '-[BalloonSpaceTests.SettingsTests testClampingAndRetreatCoupling]' started.
Test Case '-[BalloonSpaceTests.SettingsTests testClampingAndRetreatCoupling]' passed (0.000 seconds).
Test Case '-[BalloonSpaceTests.SettingsTests testColorNaming]' started.
Test Case '-[BalloonSpaceTests.SettingsTests testColorNaming]' passed (0.000 seconds).
Test Case '-[BalloonSpaceTests.SettingsTests testColorPresetDecodesWithoutTheCustomNameFlag]' started.
Test Case '-[BalloonSpaceTests.SettingsTests testColorPresetDecodesWithoutTheCustomNameFlag]' passed (0.000 seconds).
Test Case '-[BalloonSpaceTests.SettingsTests testColorValueParsesFunctions]' started.
Test Case '-[BalloonSpaceTests.SettingsTests testColorValueParsesFunctions]' passed (0.000 seconds).
Test Case '-[BalloonSpaceTests.SettingsTests testColorValueParsesHex]' started.
Test Case '-[BalloonSpaceTests.SettingsTests testColorValueParsesHex]' passed (0.000 seconds).
Test Case '-[BalloonSpaceTests.SettingsTests testColorValueRoundTrip]' started.
Test Case '-[BalloonSpaceTests.SettingsTests testColorValueRoundTrip]' passed (0.000 seconds).
Test Case '-[BalloonSpaceTests.SettingsTests testCustomColorsSurviveMigration]' started.
Test Case '-[BalloonSpaceTests.SettingsTests testCustomColorsSurviveMigration]' passed (0.002 seconds).
Test Case '-[BalloonSpaceTests.SettingsTests testDecodingToleratesMissingFields]' started.
Test Case '-[BalloonSpaceTests.SettingsTests testDecodingToleratesMissingFields]' passed (0.000 seconds).
Test Case '-[BalloonSpaceTests.SettingsTests testDefaultBalloonSizePercent]' started.
Test Case '-[BalloonSpaceTests.SettingsTests testDefaultBalloonSizePercent]' passed (0.000 seconds).
Test Case '-[BalloonSpaceTests.SettingsTests testEmptyListsFallBackToDefaults]' started.
Test Case '-[BalloonSpaceTests.SettingsTests testEmptyListsFallBackToDefaults]' passed (0.000 seconds).
Test Case '-[BalloonSpaceTests.SettingsTests testGlobalSizeScaleMultipliesPerShape]' started.
Test Case '-[BalloonSpaceTests.SettingsTests testGlobalSizeScaleMultipliesPerShape]' passed (0.000 seconds).
Test Case '-[BalloonSpaceTests.SettingsTests testIntegerInputAcceptsFullWidthDigits]' started.
Test Case '-[BalloonSpaceTests.SettingsTests testIntegerInputAcceptsFullWidthDigits]' passed (0.000 seconds).
Test Case '-[BalloonSpaceTests.SettingsTests testIntegerInputRejectsInvalid]' started.
Test Case '-[BalloonSpaceTests.SettingsTests testIntegerInputRejectsInvalid]' passed (0.000 seconds).
Test Case '-[BalloonSpaceTests.SettingsTests testLegacyColorsAreMigrated]' started.
Test Case '-[BalloonSpaceTests.SettingsTests testLegacyColorsAreMigrated]' passed (0.001 seconds).
Test Case '-[BalloonSpaceTests.SettingsTests testMainDisplayOnlyIsDefault]' started.
Test Case '-[BalloonSpaceTests.SettingsTests testMainDisplayOnlyIsDefault]' passed (0.001 seconds).
Test Case '-[BalloonSpaceTests.SettingsTests testNumberInputHandlesFullWidthPunctuation]' started.
Test Case '-[BalloonSpaceTests.SettingsTests testNumberInputHandlesFullWidthPunctuation]' passed (0.000 seconds).
Test Case '-[BalloonSpaceTests.SettingsTests testObstacleFilterDecodesWithoutTheDockKey]' started.
Test Case '-[BalloonSpaceTests.SettingsTests testObstacleFilterDecodesWithoutTheDockKey]' passed (0.000 seconds).
Test Case '-[BalloonSpaceTests.SettingsTests testOldSettingsAreMigrated]' started.
Test Case '-[BalloonSpaceTests.SettingsTests testOldSettingsAreMigrated]' passed (0.001 seconds).
Test Case '-[BalloonSpaceTests.SettingsTests testPhysicsMapping]' started.
Test Case '-[BalloonSpaceTests.SettingsTests testPhysicsMapping]' passed (0.001 seconds).
Test Case '-[BalloonSpaceTests.SettingsTests testSchema4KeepsUserTunedDepthFraction]' started.
Test Case '-[BalloonSpaceTests.SettingsTests testSchema4KeepsUserTunedDepthFraction]' passed (0.000 seconds).
Test Case '-[BalloonSpaceTests.SettingsTests testSchema4MigratesDepthFraction]' started.
Test Case '-[BalloonSpaceTests.SettingsTests testSchema4MigratesDepthFraction]' passed (0.000 seconds).
Test Case '-[BalloonSpaceTests.SettingsTests testSchema5GivesEveryoneTheNewGestureDefault]' started.
Test Case '-[BalloonSpaceTests.SettingsTests testSchema5GivesEveryoneTheNewGestureDefault]' passed (0.000 seconds).
Test Case '-[BalloonSpaceTests.SettingsTests testSchema5KeepsAnExplicitLegacyChoice]' started.
Test Case '-[BalloonSpaceTests.SettingsTests testSchema5KeepsAnExplicitLegacyChoice]' passed (0.000 seconds).
Test Case '-[BalloonSpaceTests.SettingsTests testSchema6ExtendsTheFactoryPalette]' started.
Test Case '-[BalloonSpaceTests.SettingsTests testSchema6ExtendsTheFactoryPalette]' passed (0.000 seconds).
Test Case '-[BalloonSpaceTests.SettingsTests testSchema6KeepsAUserEditedPalette]' started.
Test Case '-[BalloonSpaceTests.SettingsTests testSchema6KeepsAUserEditedPalette]' passed (0.000 seconds).
Test Case '-[BalloonSpaceTests.SettingsTests testSchema7KeepsANonZeroRecoveryTime]' started.
Test Case '-[BalloonSpaceTests.SettingsTests testSchema7KeepsANonZeroRecoveryTime]' passed (0.000 seconds).
Test Case '-[BalloonSpaceTests.SettingsTests testSchema7SplitsOverInflationRecoveryToggle]' started.
Test Case '-[BalloonSpaceTests.SettingsTests testSchema7SplitsOverInflationRecoveryToggle]' passed (0.000 seconds).
Test Case '-[BalloonSpaceTests.SettingsTests testSettingsSurviveReload]' started.
Test Case '-[BalloonSpaceTests.SettingsTests testSettingsSurviveReload]' passed (0.031 seconds).
Test Suite 'SettingsTests' passed at 2026-09-17 21:42:35.218.
	 Executed 29 tests, with 0 failures (0 unexpected) in 0.041 (0.042) seconds
Test Suite 'StartupDisplayScaleTests' started at 2026-09-17 21:42:35.218.
Test Case '-[BalloonSpaceTests.StartupDisplayScaleTests testBackfillWaitsForPhysicalScreenSize]' started.
Test Case '-[BalloonSpaceTests.StartupDisplayScaleTests testBackfillWaitsForPhysicalScreenSize]' passed (0.000 seconds).
Test Case '-[BalloonSpaceTests.StartupDisplayScaleTests testLegacySettingsStartupKeepsBalloonsVisible]' started.
Test Case '-[BalloonSpaceTests.StartupDisplayScaleTests testLegacySettingsStartupKeepsBalloonsVisible]' passed (4.727 seconds).
Test Case '-[BalloonSpaceTests.StartupDisplayScaleTests testLegacySettingsStillTriggerBackfill]' started.
Test Case '-[BalloonSpaceTests.StartupDisplayScaleTests testLegacySettingsStillTriggerBackfill]' passed (0.005 seconds).
Test Case '-[BalloonSpaceTests.StartupDisplayScaleTests testMeasureScaleJumpOnFirstSettingsChange]' started.
Test Case '-[BalloonSpaceTests.StartupDisplayScaleTests testMeasureScaleJumpOnFirstSettingsChange]' passed (3.205 seconds).
Test Case '-[BalloonSpaceTests.StartupDisplayScaleTests testStartupAndSettingsChangeAgreeOnScale]' started.
Test Case '-[BalloonSpaceTests.StartupDisplayScaleTests testStartupAndSettingsChangeAgreeOnScale]' passed (0.002 seconds).
Test Suite 'StartupDisplayScaleTests' passed at 2026-09-17 21:42:43.158.
	 Executed 5 tests, with 0 failures (0 unexpected) in 7.939 (7.940) seconds
Test Suite 'BalloonSpacePackageTests.xctest' passed at 2026-09-17 21:42:43.158.
	 Executed 139 tests, with 0 failures (0 unexpected) in 213.436 (213.449) seconds
Test Suite 'Selected tests' passed at 2026-09-17 21:42:43.158.
	 Executed 139 tests, with 0 failures (0 unexpected) in 213.436 (213.452) seconds
􀟈  Test run started.
􀄵  Testing Library Version: 1902
􀄵  Target Platform: arm64e-apple-macos14.0
􁁛  Test run with 0 tests in 0 suites passed after 0.001 seconds.
```
