# 自定义SVG导入预览与选择组件

日期：2026-10-01。本阶段补充可复用的预览与草稿选择组件，不改菜单、设置入口、世界或物理，不生成资产或执行认证，也不增加2.1发布条件。共享轮廓由BalloonMeshKit的SVGOutlineReader提供，预览主体与孔使用同一份解析结果，没有另写SVG解析器。

Root最新统一验证：4路Release构建、9路测试，Preview7项、Reader15项、Store13项和静态几何5项，40/40全部通过；29条三语言查询沿用此前实际通过结果。独立AppKit宿主的两轮真实输入已观察到原Canvas手势入口、向外方向和颈区保存、零长度/留白/颈区拖拽拒绝、窗口缩放与颈长保存，4份草稿只写测试目录，2个child均exit0。未接App入口或真实生成认证，不构成完整SVG导入。原始证据见[data记录](../../data/investigations/svg-import-preview-2026-10-01/README.md)和[原生复核](../../data/investigations/svg-import-preview-2026-10-01/gesture-review-2026-10-01/native-review.json)。

## 接口与调用

`CustomShapeImportPreviewDocument.read(data:originalFilename:)`和`read(fileURL:)`返回保留原SVG字节、文件名、原坐标范围、主体、孔与自动建议的文档值。文件读取限制为共享Reader公开的输入上限，解析失败由Reader原错误向外抛出。只支持共享Reader已有的SVG子集，不宣称可渲染所有SVG绘图元素。孔使用偶奇填充显示。

`CustomShapeImportPreviewView(document:restoredOptions:onOptionsChange:)`是可嵌入的SwiftUI组件，构造时可能抛出无效恢复选项或坐标范围不一致的错误。回调参数为可选CustomShapeImportOptions。合法完整选择时返回选项，手选或区域尚未完成时返回nil；调用方应据此禁用保存。视图本身没有库目录、保存、生成或注册副作用。切换到新的SVG应创建新的视图身份，避免SwiftUI复用旧State；同一SVG的窗口缩放只重算布局。

`CustomShapeImportPreviewSession(document:restoredOptions:)`支持非UI调用。`selectMode`切换三种选择，`setNozzle(base:end:)`用归一点间的向量指定朝向；`appendRegionPoint`、`completeRegion`、`undoRegionPoint`、`resetRegion`维护区域多边形；`setNeckLength`保留0.6至1.5之间的连续值，默认1.0。`options()`在不完整选择时抛错。`saveDraft(store:id:expectedRevision:displayName:now:)`显式保存原SVG和当前选项，永远不传生成资产或认证报告。已有ID的编辑必须沿用此前revision，冲突由Store拒绝。

调用方若只使用View，可缓存回调的完整选项，再将`document.sourceSVG`、原文件名和选项传给CustomShapeStore.save。恢复时从库内原SVG字节调用`read(data:originalFilename:)`，原文件名沿用记录信息，再传入record.options。不要依赖外部原文件继续存在。

## 用户选择与坐标

自动模式显示Reader真实返回的建议基点与朝向，保存语义仍是自动标准气嘴。点击「采用建议位置并手动调整」才把建议明确变成手选。建议基点超出预览范围或方向无效时不绘制或采用该建议，用户仍可手选。建议不代表已验证的标准气嘴连接。

手选模式从基点向外拖拽，实时箭头显示朝向，松开后保存。基点限于原SVG范围，方向终点可以拖入留白，保存的是基点和方向向量。无长度、非有限位置或范围外基点不覆盖已有有效选择；颈区选点仍必须在原SVG范围内。区域模式逐点点击后显式闭合，可撤销上一点或重新选择。三种模式各自保留已完成的手选内容，切换及屏幕重新适配不会用自动建议覆盖手选。

保存坐标沿用第一阶段合同：原SVG范围中的归一点，x向右、y向下。CustomShapeImportPreviewLayout按SVG宽高等比缩放，再居中留白。反转换先减去实际绘图区域原点，再除以绘图区域宽高；点击留白区域明确拒绝。屏幕箭头先将保存方向分别乘实际宽高，再确定朝向，从而保留非正方形SVG中的真实方向。主体、孔、手选、区域使用同一布局。

界面显示原SVG的x/y范围并标明viewBox或绘图边界。颈长滑块为连续0.6至1.5倍，默认1.0。标准气嘴仍为默认，保留原颈部区域只是请求。当前没有连接几何、边界归属、区域自交、颈部可用性或生成认证；这些结果必须由后续真实生成及认证返回，不能把草稿视为可注册形状。显示的SVG轮廓也没有根据颈长生成新的颈部几何。

## 验证与交接

初版5个测试方法覆盖留白反转换、带变换主体和孔、缩放与模式切换后手选保持、非法/未完成选择不覆盖或输出、真实Store草稿保存及恢复(气嘴与区域)。测试SVG只是坐标及草稿夹具，没有合成passed报告或生成资产。

初交接时仅完成Swift语法parse；该段为历史状态，当前编译、40项测试和原生检查结果见本文顶部。统一构建与测试由Root执行，结果应追加到[data记录](../../data/investigations/svg-import-preview-2026-10-01/README.md)。Root接手以下文件所有权：Sources/BalloonSpace/CustomShapeImportPreviewModel.swift、Sources/BalloonSpace/CustomShapeImportPreviewView.swift、Tests/BalloonSpaceTests/CustomShapeImportPreviewTests.swift以及本主题docs/data目录。PROJECT_STATUS和PROJECT_MAP由Root统一更新。
