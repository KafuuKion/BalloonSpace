# 展开Dock AX背景边界审阅：2026-09-30

范围：只修改`Sources/BalloonSpace/WindowTracker.swift`和`Tests/BalloonSpaceTests/DockGeometryTests.swift`，并记录本次展开态几何证据。未编译、未运行测试、未操作应用界面、未修改其他源码、未提交。

## 原生只读证据

主执行者提供的`data/investigations/startup-2026-09-30/resume-runtime/ax-dock-expanded.json`记录于2026-09-30T11:23:00Z，`accessTrusted=true`。Dock的AXList位置为CG坐标`(-17,1043)`、尺寸`1744×59`。同一采样的屏幕尺寸为`1710×1112`。`data/investigations/startup-2026-09-30/resume-runtime/cg-dock-expanded.json`记录CG窗口ID18、名称Dock、PID1119、onScreen=true，其bounds正好是全屏容器`(0,0,1710,1112)`。这些原始JSON是主执行者提供的采集结果，本agent未重新操作或采集原生窗口。

CG到AppKit点坐标转换后，AX候选为`(-17,10,1744,59)`。既有`DockGeometry.backgroundRect`按当前边缘识别栏体并裁到屏内，可见背景为`(0,10,1710,59)`。再将这个已裁剪背景转回CG坐标得到`(0,1043,1710,59)`，它完整包含于ID18全屏容器内。旧判断要求容器包含未裁剪AX候选，因此因左右越出屏幕各一段而错误拒绝；拒绝依据与实际可见Dock背景无关。

## 修改与测试边界

`dockAXBackgrounds`现在先以AX矩形调用既有`DockGeometry.backgroundRect`，再把返回的可见裁剪矩形转换回CG坐标，并以该矩形查找唯一owner。owner仍须同PID、当前onScreen、窗口名称为Dock或缺失且唯一包含完整可见矩形。几何候选仍须通过现有背景栏识别，因此完整屏幕AX候选、错误边缘和过窄隐藏条仍不能制造背景。缺PID、offscreen、非Dock名称、多个container都匹配、一个CG ID对应多个不同AX背景等现有拒绝路径未放宽。

`DockGeometryTests`新增参数化边界：1000×800、1512×982、1710×1112三种屏幕尺寸下的底、左、右边AX候选都向屏幕边界外延，验证原候选不在CG容器内但屏幕裁剪后的可见背景可以唯一绑定；对不足以完整包含可见背景的container继续拒绝；另以负X起点的上方显示器验证跨屏布局中的裁剪矩形可映回唯一CG容器。原隐藏、PID、全屏、错误名称及含混ID测试保留。

静态检查可证明映射规则与合成几何测试覆盖对应边界，但本次没有编译或执行测试，也没有在BalloonSpace原生进程读取同一AX/CG采样后验证发布障碍物。因此不能据此宣称Dock nativeApp验收通过。仍需主执行者在释放编译门后构建，再以App身份确认AX矩形、可见背景、CGID归属、展开/收起状态和实际点击/物理行为。
