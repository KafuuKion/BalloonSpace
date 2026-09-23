# 旧版绘图错误留档

本目录保留提交`f14c201b3aacf24e1e008297b2d4096e708d4e90`中的`analyze-keyframes.py`及其两张PNG。旧脚本把`positions[:vertexCount]`一次闭合；treble资产有外环和孔两个独立`loops`，这种画法引入外环到孔的虚假斜线。两张旧图仅用于追溯错误，不应用于几何判读。正式图在上级目录，逐环闭合，并保留世界坐标与同一mm比例。原始物理JSON和`keyframe-analysis.json`未因本次修图修改。
