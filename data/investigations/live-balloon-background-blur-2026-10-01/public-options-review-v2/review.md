# 公开配置复核：实时背景模糊

日期：2026-10-01

## 结论

现有公开资料没有证据支持一个能同时满足「保留桌面/其他窗口模糊、消除系统材质tint、并可调模糊强度」的新配置组合。已有原型用`NSVisualEffectView.blendingMode = .behindWindow`、`.underWindowBackground`材质、active状态和气球alpha遮罩；用户实屏反馈确认它能模糊，但深色/浅色外观对应dark/light tint。改用`CALayer.backgroundFilters`后，用户看到完全透明且没有可见模糊，半径选项没有可见差异。

基于文档，不建议仅为换一个材质而开展穷举。Apple要求按材质语义选取，并明确材料外观随系统设置变化、材料透明能力不一；文档没有承诺任何材质可消除tint或保留用户指定的背景色。若以后仍值得做一个低优先级原型，唯一有明确语义差异、可用来判定范围的对照是把同一遮罩分别用于`.behindWindow`与`.withinWindow`：后者采样本窗口内容，不能满足其他App/桌面背景目标，只能核对现有behind-window选择，不是候选解决方案。对于目标功能，目前没有文档支持的下一项有效配置实验。

## 配置对照

| 配置 | 当前证据 | 与目标的关系 | 判断 |
|---|---|---|---|
| `NSVisualEffectView.material` | 已用`.underWindowBackground` | 影响系统材质观感；用户观察到外观相关tint。官方不保证材质可消除tint，也未公开数值模糊半径。 | 换材质可能改变观感、透明程度和色调，不能据此称为去tint或调blur。未做其他材质穷举。 |
| `blendingMode` | 已用`.behindWindow` | 官方定义为取窗口背后的桌面/其他窗口内容，是与目标背景来源相符的模式。 | 保留此模式有依据。`.withinWindow`取本窗口内容，不符合目标。 |
| `maskImage` alpha | 已用气球主体加透明孔洞形状；官方定义alpha用于遮蔽材质 | 控制材质效果出现的区域，可表示轮廓与孔洞。 | alpha边缘/覆盖比例可改变效果可见范围和混合观感；没有证据表明它改变实际blur radius，或能独立去除tint。 |
| `opacity` / `alphaValue` | 当前源码没有显式设置NSVisualEffectView或filter layer opacity | 降低整体不透明度理论上会减弱整个合成效果的可见程度。 | 属于混合强度变化，不等同于修改模糊半径；也没有官方证据证明只会削弱tint而保留目标模糊。 |
| `isEmphasized` | 当前未显式设置 | 官方列为视觉效果外观设置。 | 文档没有把它定义为tint开关或数值模糊控制，因此不足以支持下一轮目标性实验。 |
| `CALayer.backgroundFilters` | 已在显式子layer挂`CIGaussianBlur`，layer有mask、`masksToBounds=true` | Apple说明它滤镜处理透过layer显示的后方内容，通常属于superlayer；示例是同一layer树内的重叠文本。 | 既有窗口原型的滤镜layer位于overlay自身layer树中；官方资料不承诺它采样其他窗口/桌面或跨窗口持续刷新。用户看到透明不能推广到所有公开配置，但调半径也不能创造不存在的输入像素来源。 |
| `layerUsesCoreImageFilters` | 已设为`true` | 官方示例在AppKit view接入Core Image layer滤镜时设置此项。 | 已覆盖文档给出的必要配置，没有依据仅通过重复设置它解决跨窗口取样。 |
| Core Image `CIGaussianBlur`半径 | 已提供0、6px、18px；用户报告半径选项没有可见效果 | radius控制滤镜输入图像的模糊尺度。 | 参数变化不等于有有效输入图像，也不等于NSVisualEffectView的系统模糊半径。不能把混合或遮罩强度变化说成radius变化。 |

## 对下一步的判断

当前没有一组官方文档支持的新公开参数，可以合理预期满足完整目标。`NSVisualEffectView`已经证明能取背窗并模糊，但系统tint与系统材质绑定，公开接口没有独立tint透明度或blur radius控制。mask alpha和opacity能改变显示/混合权重，不会据此改变实际空间模糊尺度。`CALayer.backgroundFilters`有Core Image半径，但官方示例与说明不能证明独立overlay能取得其他窗口像素；本轮用户结果也没有看到滤镜结果。

因此本轮结论是「公开接口尚无证据支持满足目标」，不是「所有公开配置都已实测失败」。如果后续仍要投入一次有界工作，应先出现新的公开文档或可复现证据说明跨窗口输入来源如何接入，并确认系统材质是否提供符合目标的语义选项；否则不建议做不同material的无目标枚举。不会声称任何性能保证。

`NSGlassEffectView`与SwiftUI`glass`仅作为文档背景：既有Apple资料列出玻璃样式/tint等外观入口，没有给出满足本目标的数值blur radius或独立去tint能力；本次不将其扩展为实施范围。屏幕捕获后自行模糊已由用户排除，本复核不把它列为后备方案。

## 可复核来源

官方Apple Markdown原文已在同一调查的`official-recheck-2026-10-01/`保存。本轮未重复下载。URL、原文SHA-256、原型源码SHA-256和本地SDK头文件摘录索引见同目录[evidence.json](evidence.json)。
