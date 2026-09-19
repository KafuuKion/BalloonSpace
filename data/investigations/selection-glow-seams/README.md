# B17选中态凹角辉光接缝

## 改前复现

冻结快照的实际选择绘制入口在`data/investigations/deflated-render-smoothing/after/treble-after-selected.png`和`notes-after-selected.png`。两张图都在锐凹角附近出现灰蓝三角，treble还在孔内与气嘴附近出现同类扇形。它们沿选中外发光的三角边界，不是球皮平滑或物理轮廓。

## 量具

`selectionBand`对超过miter门限的角返回圆角方向扇形。外侧带在凸角需要这个扇形补齐两条偏移边之间的缺口，凹角的偏移边已经相交，继续铺扇形会重复混合半透明辉光。回归构造一个只有一个超过门限锐凹角的闭环，检查其外侧带是否保留额外扇形三角。改前应失败，修复后应只有每边的基础两个三角形。

改前`testOuterSelectionGlowDoesNotAddRoundFanAtAConcaveCorner`实际得到60个顶点，不是基础42个：多出的18个顶点正是3段圆角扇形的6个三角形。`formal-red.log`记录该失败。

同一批7形状图进一步确认孔内的主要残留不是球皮网格：未选中图没有它，外侧蓝带和辉光却被铺进顺时针孔环。`testInnerBandCoversEveryLoopButOuterBandLeavesTheHoleEmpty`改前得到48个外侧带顶点，不是外环应有的24个，见`hole-red.log`。

## 修复与结果

`selectionBand`现在只在目标侧为凸角时补圆角扇形，并在`side:-1`时跳过顺时针孔环。内层白带仍沿所有轮廓画在球皮侧，外层本色带和外发光只沿外环，因此不会把蓝色半透明层填进孔内或窄凹部。

`regression-green.log`：`OutlineCornerJoinTests`与`SelectionOutlineTests`共15项通过。`seven-shapes-green.log`：冻结7形状实际选中渲染入口通过并写入`seven-shapes/`。人工核对`treble-after-selected.png`和`notes-after-selected.png`：孔内蓝色外层已消失，凹部保留白色球皮侧轮廓，外轮廓辉光连续。未做真实桌面验收，正式bundle未更新。
