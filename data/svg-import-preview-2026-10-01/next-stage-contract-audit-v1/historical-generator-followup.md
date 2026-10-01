# 历史v3关键帧生成入口补查

日期：2026-10-01。本报告补正同目录`README.md`关于历史v3生成器的范围：只读搜索包含隐藏及忽略文件，排除`.git`、`.build*`、`build`和`.claude/worktrees`，随后只读查看所列源码。没有执行任何Python脚本，没有生成、认证、benchmark或App操作。报告原版保留，SHA见本报告附带的`historical-generator-sha256.txt`。

## 结论修正

仓库忽略研究目录中确有历史v3真实入口`data/investigations/rehaul-2026-09/behavior-prototype/round-neck-v3-2026-09-25/scripts/ssf_generator_rn3.py:1142`的`generate(normal_path, params=None, cache=None)`。它不是只消费已有三态：输入是balloonc已编译normal/standard `.balloonmesh`，读取`keyframes.standard`和mesh中的循环、网格、腔室、喉部、喷嘴元数据；先用颈部坐标映射生成deflated，再从normal边界运行source-flow到max端点，随后加入Q67颈部`Delta`，重建areaTables并写`maxNeckDisplacement`和deflated rest-edge长度。故「现有真实v3入口不能从standard生成deflated/max」不成立，应以上述历史入口为准。

这个生成器声明「No shape names, no per-shape constants」，也确实不是固定round点行号生成器。`CylNeckMap`从standard网格中的喷嘴lip midpoint与axis建立局部(u,w)，依据`throats[].isNozzle`取root pair，在outer loop上从两侧root沿有序边界分别行走，以角度/宽度门找到管和收口地标，再按带宽比、面积、弧形参数建立D/M变换。可移植规则的输入合同因而是带已标注喷嘴/结扎/腔室/喉部的normal BalloonSpace mesh及其boundary order，不是裸SVG outline。几何复杂时会以`cylinder_not_found`、`level_not_found`、`neck_order`、`neck_flanked`等异常拒绝。

它不是不依赖拓扑的任意轮廓算法。真实约束是：一个明确`outer` loop及有序顶点，两侧从root pair出发可以稳定地走到neck/body地标，喷嘴lip/knot/vertices/axis语义字段一致，且三角、MVC interior weights、chambers/throats和areaTables能沿同一vertex ID结构解释。`NormalInput`还会把每个hole按`loops`分段并扣除其面积；`SourceFlow`在默认`hole_flow='neumann'`下用`HoleSystem`处理孔边界，sidecar记录hole ratios。故历史v3存在有孔normal态输入的生成规则，并非只支持无孔round；但这只是代码的合同和规则，不证明所有任意孔形/任意接入口均通过认证。cylneck的`interior_rule='rows'`会在`nm.holes`非空时保留编译器原MVC weights，不应用无孔的行权重替换。

round固定行索引确实不属于这个入口；不过v3闭合不是随便拼接颈部模板。`CylNeckMap`使用round配置族的默认常数(`sigma_ax`、`sigma_lat`、`beta_c`、`beta_u`、`beta_Jc`、`beta_Bc`、`c_b`、`r_a`、`p_l`、`c_H`、`eta_R`、`ramp_*`等)，并围绕normal编译网格中已有的喷嘴和连通边界寻找地标。v3配置定义的是通用参数化变换，不替代对任意新颈结构的语义识别或颈的standard-state构造。

## 通用与round专用层

- 可迁移的历史通用规则：`ssf_generator_rn3.generate`由standard边界映射到D/M；max source-flow积分及按hole的Neumann边界；`rho_tube`的孔面积比例规则；Q67`maxNeckDisplacement`；基于mesh现有chambers/throats/areaTables的数据更新；sidecar参数和生成记录。历史文件头声明不依赖shape名称或逐shape常数。
- 需带着前置字段迁移：`NormalInput`需要mesh合同，不能只给`CustomShapeGeometryInput.outer/holes`。它读取`vertexCount`、normal keyframe、ordered `loops`、`interior.meanValueWeights`、`interior.triangles`、含`isNozzle` throat元数据（代码取列表首项）、`nozzle.lips/knot/vertices/axis`、`chambers[].lambdaStd`、global`lambdaMax`、`areaTables`、`unstretchedEdgeLength`。生成后按已有`chambers`/`throats` IDs重算areas。
- round专用的上游构造：`outlines_v3.outline`由`DESIGN`和硬编码B0 body、颈管/fillet/taper轮廓拼装右半外环，`write_svg`后由`build_v3.compile_normal`调用patched balloonc，构造round normal mesh；`build_v3.build`还按结扎pair midpoint至肩部`TARGET_MM=170`迭代调`L_cyl`。这条是round资产的standard-state/网格构造，不是任意SVG neck-insertion入口，也不是将用户轮廓自动转换成完整balloonc mesh的实现。
- 历史v3结果只对其round normal输入有已留存资产/认证证据。生成器形状无关的设计声明及有孔规则不能当成任意body或任意hole shape已经实际运行、通过认证。

## 对本地下一步的影响

在用户切口之后，确实需要先为裁切body构造并标注一个normal/standard态颈和mesh所需语义字段，或定义新的无mesh几何中间格式并替代`NormalInput`对已有mesh的要求。标准态颈接入几何仍是最小缺项：旧生成器从一个已经有`nozzle.lips/knot/vertices/axis`且root/throat已定义的standard mesh开始，不会识别selection点、替换主体cap、生成这个standard neck，也不会构造chambers/throats/interior mesh。完成该前置输入后，历史v3的`generate`才是可研究迁移的standard→deflated/max候选；迁移需单独审查ID映射、holes、areaTables、SSF/Delta以及认证红控，不能把它直接称作可用任意SVG生成器。

## 可定位函数

`ssf_generator_rn3.py:215-253`为`NormalInput`输入字段和holes；`:289-338`为source-flow及Neumann孔场；`:380-507`为`NeckFrameMap`局部坐标、junction/root/nozzle合同；`:705-1017`为`CylNeckMap`从外环寻找cylinder、收口和body band；`:1025-1075`为Q67颈部位移；`:1142-1248`为standard→D/M、Delta、areaTables和mesh字段更新。`build_v3.py:35-52,65-105`编normal、L_cyl拟合和round输出；`outlines_v3.py:232-253`是B0专用轮廓拼装。原设计入口`candidate-tri-state-reference-ssf-2026-09-23/scripts/ssf_generator.py`已有同类`generate`和Neumann孔处理，RN3是在其上更换cylneck框架并新增v3关键帧规则。
