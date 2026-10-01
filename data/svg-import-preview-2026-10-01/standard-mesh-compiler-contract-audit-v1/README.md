# 历史balloonc标准态编译路径审计

审计日期：2026-10-01。审计HEAD：`07b68f7365a21155ff9acc07d1cc747baffa8bd6`。历史RN3编译源码来自分支`claude/v2-round-neck3-2026-09-25`，提交`ef8180f0633ea8699fd3e99e77a3af94878e1e48`。本目录只包含本次审计报告和机器可读来源清单；没有运行编译器、生成器、认证器或App，没有安装、联网、benchmark、生产改动或旧资产改写。

## 结论

历史上确有真实的`balloonc`标准态编译路径。`build_v3.py`先用round专用轮廓和override生成SVG及JSON，调用临时构建的patched`balloonc`得到完整normal mesh，再把该mesh传给`ssf_generator_rn3.generate`生成deflated/max。这里的standard输入不是裸SVG，也不是现有round成品mesh伪装成normal。历史编译过程使用过独立normal，但其文件位于临时目录且未保留。标准态编译依赖已标注的颈几何、分区、MVC和三角网格，历史生成器本身不从任意SVG识别并接入颈部。

来源：`data/investigations/rehaul-2026-09/behavior-prototype/round-neck-v3-2026-09-25/scripts/build_v3.py:35-53,65-108`。冻结包说明normal缺失及其原因：`data/svg-import-preview-2026-10-01/standard-ssf-reference-freeze-v1/README.md:9-13`。所有被冻结文件的路径、SHA-256、字节数及冻结时Git跟踪状态见`source-manifest.json`的`frozenHistoricalArtifacts`；历史SwiftPM源文件来自RN3分支提交，含历史提交SHA、SHA-256、字节数、审计HEAD对应SHA和审计HEAD跟踪状态，见`historicalSwiftTargets.files`。

## 标准态编译的实际链路

1. `build_v3.compile_normal()`调用`outlines_v3.outline()`、`spacing_profile()`、`vertex_count()`和`overrides()`，写临时SVG与override，再运行patched`balloonc round`。输入和输出路径都在本轮临时目录。源码：`build_v3.py:35-53`。
2. round输入专用构造器把`DESIGN`中的圆形body轮廓、taper、cylinder、band拼在一起。`outline()`将固定round body profile接入右半轮廓，`write_svg()`委托round 1.x的`outlines.py`写SVG。源码：`outlines_v3.py:1-29,232-251,375-390`；body依赖是冻结包中的`round-neck-2026-09-25/scripts/outlines.py`。
3. `build_balloonc_rn3.py`将历史分支的`Sources/BalloonCore`、`Sources/BalloonMeshKit`和`Sources/balloonc`复制到临时SwiftPM包，对副本增加neck spacing、area-table容差及内部Steiner配置，再执行`swift build -c release --product balloonc`。它不改工作树源文件。源码：`build_balloonc_rn3.py:1-23,46-125`。本次审计未执行它，也没有历史临时可执行文件的SHA或编译日志。
4. `balloonc`读SVG、解override、将主体坐标缩放为米，调用`NozzleSynthesis.insertNeck()`构造颈和`NozzleHint`，再调用`Partitioner.partition()`识别chambers/throats、生成三帧，计算areaTables和内部网格，最后序列化`BalloonMeshAsset`。历史RN3分支入口在`Sources/balloonc/main.swift:148-221,240-259`。相关实现见`Sources/BalloonMeshKit/NozzleSynthesis.swift:35-90`、`Partitioner.swift:84-107,148-159,162-213,276-339`、`KeyframeGenerator.swift:396-430`及`Triangulator.swift:154-255`。
5. build脚本从同一次调用生成的normal mesh调用`GEN.generate(normal, gen_params)`；最终只把mesh和sidecar持久化。normal被拷到另一临时文件后随临时目录删除。源码：`build_v3.py:65-108`。因此冻结的`round.balloonmesh`是生成结果，不是原normal输入；不能用它替代缺失normal去声称重现编译输入。

历史builder实际编译Swift依赖不是冻结包中的副本。它们取自RN3分支的三个`Sources`目录。历史RN3编译涉及43个Swift源文件；审计HEAD对应三个Sources目录有45个文件。完整历史文件清单、历史版本和审计HEAD的文件摘要列在`source-manifest.json`。涉及的SwiftPM target关系见历史分支`Package.swift:1-36`；临时builder另外只创建`BalloonCore`、`BalloonMeshKit`、`balloonc`三个target。builder临时补丁明确影响`main.swift`、`Partitioner.swift`、`Resampler.swift`和`Triangulator.swift`，具体字段及行为见机器清单`temporaryBuilderPatches`。

## 网格字段与接口含义

历史RN3生成器的`NormalInput`读取`vertexCount`、`keyframes.standard`、按`start/count`有序的`loops`、`interior.meanValueWeights`、`interior.triangles`、`nozzle.lips/knot/vertices/axis`、`throats[].isNozzle/vertexIDs`、chambers、孔、`areaTables`及`lambdaMax`：冻结版`ssf_generator_rn3.py:215-244`。其中MVC权重展开为边界顶点权重矩阵，三角形用于source-flow面积质心，孔环交给Neumann边界元路径。入口是`generate(normal_path, params, cache)`，从normal边界得到deflated/max，叠加Q67颈位移，重算areaTables，并按配置更新rest边长；它复制输入mesh后只替换deflated/max等派生字段，保留standard：`ssf_generator_rn3.py:1142-1224`。

目前的纯bytes接口`generate_standard_mesh(standard_mesh_bytes, expected_input_sha256, source_id, recipe_id, params, limits)`接受完整standard mesh bytes，输出状态`generatedUncertified`。结构校验覆盖有序loop分段、MVC、三角形、颈ID、root throat、区域、65点areaTables、rest边长和材料常量：`scripts/ssf_standard/api.py:76-140,145-174`。它明确只是结构边界，不做语义几何校验或认证：`api.py:76-78,150-152`。`scripts/ssf_standard/`的wrapper、recipe和生成器依赖摘要列在`source-manifest.json:standardSSFCurrentSource`。该接口从已经完成的standard mesh开始，不构造standard mesh，也不等价于通用SVG颈接入器。

## 绕向、起点及颈部索引约定

- 编译入口先由`NozzleSynthesis.insertNeck()`把outer整理为逆时针；`Partitioner.partition()`再次确保outer逆时针、holes顺时针，并按outer后接holes的顺序连续编号。源码：`NozzleSynthesis.swift:35-40`、`Partitioner.swift:87-97`。所以输入SVG原始绕向和起点不是输出索引约定。颈提示点是重采样anchor，重采样把anchor放在ID`n-1`和`0`之间：`Resampler.swift:42-48,93-107`。
- 编译器按固定局部约定标记6个气嘴顶点：`vertices=[n-3,n-2,n-1,0,1,2]`，`lips=[n-1,0]`，`knot=[n-2,1]`；气嘴throat的`vertexIDs`沿outer顺序跨过0，首末ID为`n-3`和`2`。源码：`Partitioner.swift:101-107`。这不是对任意mesh自动成立的输入事实，而是历史compiler输出规则。下一步若独立构造standard mesh，须先选择稳定的outer规范绕向和编号，再一致地产生这些ID和region顺序。
- `scripts/ssf_standard/api.py`只要求outer loop从0开始、有序loops覆盖所有边界ID、一个nozzle throat，以及有效且互相归属的lip/knot/nozzle ID；root由nozzle throat的`vertexIDs`首末项推得。它不检查outer绕向，也不几何核验lip、knot或root是否落在真实对应位置：`api.py:85-98,112-140`。
- 历史`CylNeckMap`将上述首末项作为root pair，从两端沿相反outer索引方向行走，依据`nozzle.axis`与lip midpoint建立局部坐标，然后找cylinder、band和neck顺序；缺地标会报`cylinder_not_found`、`level_not_found`、`neck_order`或`neck_flanked`等失败。源码：冻结版`ssf_generator_rn3.py:231-240,705-805`。它不是根据裸SVG的颈接合点生成这些语义标签。

## 3.9mm口唇与11.7mm设计口唇的差别

round设计里的半根宽`r_root=6.5mm`，override将颈根宽设为`2*r_root=13mm`、`nozzleLipWidthRatio=0.9`，故`NozzleSynthesis`构造的原始几何lip边长度是`13*0.9=11.7mm`。依据：冻结版`outlines_v3.py:53-60,290-303,384-390`、`NozzleSynthesis.swift:45-62`。但mesh中的`nozzle.lips`不是原始SVG节点ID。RN3的spacing profile围绕唇中点anchor把局部目标间距设成`lip_half/1.5=5.85/1.5=3.9mm`；patched resampler重新采样边界后，compiler将离anchor最近的一对边界ID`[n-1,0]`登记为lips。依据：`outlines_v3.py:290-315`、`build_balloonc_rn3.py:93-112`、`Resampler.swift:42-48,79-107`、`Partitioner.swift:101-107`。

只读解析冻结round-v3生成mesh的standard坐标，测得`nozzle.lips=[165,0]`间距3.9135mm，`nozzle.knot=[164,1]`间距11.6872mm，nozzle throat首末ID`[163,2]`间距9.2121mm。对应索引和坐标来自`standard-ssf-reference-freeze-v1/payload/.../assets/round-v3/round.balloonmesh`。这解释了11.7mm是原始合成轮廓lip、3.9mm是重采样后metadata指定的相邻唇顶点间距，两者测量对象不同。这里没有重跑round编译，也没有把3.9mm推广为任意shape的口唇宽规则。当前`ssf_standard`结构校验亦不验证几何lip宽。

## 可复用与需受控移植

| 范围 | 审计判断 | 下一步用途 |
|---|---|---|
| 通用编译机制 | SVG解析后的outer/holes定向、边界重采样、按局部宽度和显式override分区、喷嘴语义赋值、三态关键帧、areaTables、约束三角化及MVC权重由BalloonSpace模块实现。 | 可研究复用模块及数据合同。新的outer仍须在插入颈后走一致的重采样和重新编号。 |
| round专用构造 | `outlines_v3.py`的round B0 body profile、round `DESIGN`常量、cylinder/band/taper合成、按round颈参数调spacing和Steiner种子、`L_cyl`迭代拟合170mm肩长。 | 只作为round例子。不得把固定round参数或round索引当作任意主体规则。 |
| 受控移植 | `build_balloonc_rn3.py`的spacing profile和显式Steiner增强是针对RN3窄颈分辨率；SSF生成器要求带已标注semantic mesh。轮廓/mesh索引、hole ID、chamber/throat拓扑、材料常量和三帧映射必须同一vertex结构。 | 迁移前为任意主体定义颈根两端、两侧连续边界、唇/结/轴、区域邻接及hole映射；构造standard mesh后再尝试历史standard→D/M规则，并分别评估几何失败和认证。 |
| 尚缺的通用能力 | 没有找到能从任意SVG neck-cut候选直接生成semantic standard neck、完整区域拓扑和内网格的历史入口。历史`build_v3`构造器是round-specific。 | 这是后续工作输入缺口；本审计没有提出或实现几何候选。 |

## 依赖与未决边界

历史patched balloonc的完整SwiftPM源文件清单、源码SHA-256、大小、RN3源提交、与审计HEAD对比、HEAD跟踪状态及builder补丁点见`source-manifest.json`。冻结的RN3 Python源、`outlines_v3.py`及B0 outline依赖、原始round SVG、override、最终mesh/sidecar、hole BEM和area-table实现也分别记录在同一manifest。wrapper使用Python标准库和NumPy；历史Swift package标明Swift tools 5.10及macOS 14。历史RN3有一个`Sources/balloonc/SVGOutline.swift`在审计HEAD已移除；当前解析器位于`Sources/BalloonMeshKit/SVGOutline.swift`，另有两个后加Swift源文件。准确的Swift编译器/Python/NumPy版本未锁定，历史临时`balloonc`二进制不存在于冻结包中。

当前纯bytes wrapper拒绝材料参数偏离固定`LSTD/LMAX`的输入；无孔规则也不意味着任意孔几何已通过认证。RN3生成器含holes的Neumann处理代码和hole ratios输出，但本报告没有对任意SVG、任意孔、任意颈接合执行生成或认证。wrapper的结构验收通过不构成生成通过，更不构成认证。
