# 下一阶段生成合同审查

日期：2026-10-01。只读检查基线HEAD `084f36bf6c528f1c9f71ec9dce808d293faf30bc`。新增切口源码与其48项执行读回来自Root交接；本次没有重新编译或运行检查，没有调用生成器、认证、benchmark、App或求解器，也没有改动既有源码、测试、资源、Package、Git状态或全局文档。本目录仅新增本审查和来源SHA清单。

## 结论和最小下一步

需要先补一个纯几何的「标准态颈接入合同」，再谈三态轮廓生成。现在的`CustomShapeNeckCutGeometry.prepare`是输入轮廓裁切准备：重解析并核对原始输入，验证用户/建议的边界点和外向轴，沿显式深度切出唯一cap，返回保留主体、切口交点、局部frame、原顶点索引和原样holes。结果状态只有`cutPrepared`。它没有颈轮廓、颈口宽度、过渡曲线、标准态完整外环或颈网格。因此最小可实现后续是定义并构造一个与实际切口两端吻合的标准态 neck-interface 几何值，明确颈口截面及其过渡到颈部链的控制点/曲线和边界对应关系；先保持几何层纯函数，输入切口结果及显式颈参数，输出可核对的标准态外环/接口点和拓扑映射。该项不需要Notes求解器或性能实验，但颈宽、连接长度/形状和所需拓扑若无既有用户口径，不应从round模板或历史17cm自行推定。

标准态接口应按语义标记和显式对应关系描述颈口、结扎/收腰、管段末端、主体连接边界；不能以主体点号等于round行号，也不能假定主体两侧总能组成`(k, vertexCount-1-k)`配对。允许任意主体轮廓进入生成流程的前提是这一步能从实际轮廓和切口生成稳定的局部颈边界，并明确失败条件。随后再建立deflated/max相对标准态的纯几何生成入口，以及标准态到完整网格/sidecar的映射合同。当前切口的`Frame`可作接入姿态输入，`left/right`保留原边索引和边内fraction；可用它们绑定切口边界，不能据此推导颈部的其余尺寸。

## 已有真实合同

- `CustomShapeGeometryInput.prepare`重新读源SVG，主体外环扣除holes后归一净材料面积到`π×0.1524²m²`；平移原点是主体外环bounds中心，转换为米制x右/y上。它保留`automaticStandard(suggestion:)`、`nozzle(request:)`、`preserveSVGNeck(region:)`三种选择。建议不等于颈识别或方向认证；`neckLengthMultiplier`当前只记录，不修改几何。
- `CustomShapeNeckCutGeometry.prepare(input:cutDepthMeters:boundaryToleranceMeters:)`只接受前两类选择，`preserveSVGNeck`明确返回`needsRecognition`。结果给出`Frame(anchor,outwardAxis,rightAxis,cutCenter,left,right)`、`remainingOuter`、`removedCap`、原顶点/边关系和逐点原样保留的holes。首版明确拒绝相切、多于两个交点、触孔或复杂拓扑。frame已使用`right=(-outward.y,outward.x)`，与`inward=-outward`构成正向刚体旋转；这解决了镜像方向问题，但它仍只是裁切frame，不是颈的standard态。
- `scripts/ssf_reference.api.generate_round`要求SHA绑定的六份冻结round参考bytes；`_round`硬性要求shape为round、单一无孔166点外环以及真实`maxNeckDisplacement`。`build_round_final.build`从已有v3资产调用`ncasset.apply_v32_max`，再调用`ncmesh.ladder`。其SSF sidecar从冻结round-final原样复制，明确标为reference-copy，不是新生成。
- `closing_nc.dome(K,theta0,q,k_e,...,nrow)`注释允许不同顶点数，但实现按每行`(k,nv-1-k)`抽取两侧；保留的free点只在既有max坐标中缩放。它接收已有`deflated`和`max`，只重建max局部闭合段，不从任意body的standard态生成deflated/max。`closing_v32.dome`进一步使用round行区间、结扎点及整体0.99缩放。较宽泛的`neckchain.ShapeSpec`可按shape提供`k_e`等landmark，且描述free vertices，但它仍把轮廓编码成镜像行对加中间free顶点，并要求D/N/M三个keyframe已存在；这不是已实现的任意轮廓standard到deflated/max入口。

## 17cm与当前mesh测量

历史材料必须分开读：round参考注释写「结扎到shoulder」在最终0.99缩放前保持17cm；sidecar另有`candidate.shoulderLength_mm=169.9936419495977`、目标170.0mm。现有材料未追溯sidecar字段精确采用哪个几何原点。故这两个历史声明不能改写为纯管长或任意body的长度默认值。

当前冻结round-final mesh独立量测则是：max态唇中点到round编码row48肩带顶中点171.26855048930693mm；结扎点中点到同一点171.24328500377715mm。两者都是最终mesh距离，既不是上述缩放前声明的复述，也不等于17cm纯颈管。标准态同一唇中点到row48为84.006mm，deflated为45.303mm。row48是此166点round网格定义的位置，不能作为任意SVG自动识别出的肩点。精确输入SHA、逐点量测和计算脚本见引用文件清单。

## 真正缺失条件

1. 标准态颈如何与经裁切主体的两端连接：颈口宽度/曲线、过渡段、切口到颈链首个语义节点的映射及失败策略。
2. 不依赖固定点序的主体/颈边界表示。至少需要显式的有序边界弧、标记点及邻接拓扑；如采用左右链采样，须由切口frame和body几何构造并保存映射，不能猜index配对。
3. 在上述标准态形状上构造deflated与max的确定性几何规则及全部参数。现有实现只消费已提供的三个关键帧，局部max重建不是生成器。
4. 孔、材料区域、三态顶点对应、interior mesh、SSF sidecar以及`Delta`的真实生成合同。现有round认证依赖真实`maxNeckDisplacement`和round专属面积表/网格；禁止缺项补零、复制round模板、伪造SSF或宣称通过。
5. preserveSVGNeck的识别与失败后标准颈回退链尚不存在；当前切口函数有意停止在`needsRecognition`并保留原请求。

因此可操作顺序是：先基于当前切口frame实现纯标准态颈接入几何及语义边界映射，再审查是否存在足够的用户尺寸/拓扑口径，然后另立任意主体的三态与mesh/SSF生成合同。不要把现有round完整模板嵌入任意主体，也不要从17cm声明直接定参。

## 可核实来源

路径及本次读取内容的SHA-256列于同目录`source-sha256.txt`。关键定位：`CustomShapeGeometryInput.swift:7-43,49-100,140-170`；`CustomShapeNeckCutGeometry.swift:1-58,63-121,122-196`；`scripts/ssf_reference/api.py:38-57,67-124`；`build_round_final.py:18-37`；`closing_nc.py:17-75`；`closing_v32.py:54-119`；`neckchain.py:1-19,169-219`；几何量测与round限制见`neck-attachment-reference-audit-v1/README.md`及`measurements.json`。
