# 标准态颈接合纯几何候选

基线07b68f7365a21155ff9acc07d1cc747baffa8bd6，日期2026-10-01。仅本目录拥有权。最终待Root集成/实测候选在revision-v2/candidate/，三个文件为FrozenRoundStandardNeckProfile.swift、CustomShapeStandardNeckBoundary.swift、CustomShapeStandardNeckBoundaryTests.swift。原candidate/是v1，保留真实跨侧刚体错误，禁止集成。v2有14个独立XCTest方法，尚未执行Swift编译、语法解析或测试；静态文本/API/定界符核对不是编译通过。

## 依据与固定参考

用户决策见docs/requirements-open-questions.md:350-356：所有形状和导入SVG默认同一个标准气嘴，颈宽、结口、收口沿用round定稿，倍率0.6到1.5仅改管长，腰按主体重建。SVG可选位置/保留颈与延期见同文件:358-361；expanded-backlog-decisions-2026-10-01.md:32仍规定完整流程与认证失败提示/回退，不把本边界候选视作完成。当前切口合同和局限见docs/handoff/svg-neck-cut-geometry-2026-10-01.md；标准态语义网格生成合同见svg-standard-ssf-port-2026-10-01.md。

真实读取过历史data/investigations/rehaul-2026-09/behavior-prototype/round-neck-v3-2026-09-25/scripts/outlines_v3.py:50-64,83-93,143-176,232-255,339-351,384-389及build_v3.py:28,35-52,55-62,65-105。历史设计的合成口唇宽11.7mm、收腰7.5mm和根宽13mm不是final语义点对实测。outlines_v3.py:143-176的腰只在B0专用轮廓求解，不能作为任意body已存在的通用标准态腰接合；本候选不把它硬套新主体。

实际输入是data/svg-import-preview-2026-10-01/static-reference-port-v1/frozen/references/round-final/round.balloonmesh，SHA256为719c32043bfbc8c777c28e6caf27145a50c3c11e05dc4f760e5e48ed895c9eb3。只读取keyframes.standard和nozzle语义，禁止从D/M推新参数。scripts/ssf_reference/build_round_final.py:18-35更新max和interior；仍不能只凭这条构建链把历史设计尺寸当final语义坐标。

最终标准口唇宽3.913518291412066mm，语义knot宽11.687219716268674mm，语义nozzle root宽9.212105324034523mm。几何最窄收腰与语义knot不同，不更改历史字段来对齐。Sources/BalloonMeshKit/Partitioner.swift:87,101-107说明按重采样后的六个索引标记嘴部，Sources/BalloonMeshKit/Resampler.swift:47-107说明弧长重采样及半间距锚定。此代码给出错位机制，但没有执行历史构建，不宣称逐步复现了所有尺寸差值。实际final坐标直接冻结为唯一标准嘴部参考，不开放新的嘴宽/结口参数。

参考冻结程序scripts/freeze_standard_profile.py只用Python标准库读JSON，不导入生成器或求解器。几何识别：从真实nozzle.vertices首尾root，分别沿原ordered外环远离嘴部行走，找第一段朝主体且连续恒x的垂直管；x差<=1e-14m，y严格增大，遇首个非垂直边停止。该1e-14m只是SHA绑定参考文件的浮点核对容差，不是产品选择/物理门。实测管底reference IDs157与8，管顶144与21，分别14.276298897546114mm与14.27963388169573mm，均值14.277966389620922mm。这些ID只属于固定参考提取，不作为任意SVG索引或root/body join参数。v3.2的k_e=17是max重建行号，与standard几何恒宽管底8不等同。

reference origin为管顶两点中点，world参考坐标x=0.2m、y=-0.4829345723395724m（全精度以evidence/reference-profile.json为准）。局部+x为世界+x，局部+y朝主体，即世界+y；outward=(0,-1)。标准管顶左右y偏移分别约-36.430293759937um与+36.430293759992um；左右口唇中点相对管轴有约16.958568159531um横向偏移，直接保留，不重造对称。固定参考只含每侧22个标准点，共44点及来源ID，包含嘴部/收口/真实管段，完全不复制body/holes、D/M、Delta或interior。

17cm是build_v3.py:28,55-85的max态结扎点对中点到certifier肩部目标，且当前mesh独立量度与旧sidecar声明已知不同。它不能换算为本标准管长，也不作为任意SVG输入。

## 纯边界接口和工程参数

CustomShapeStandardNeckBoundary.prepare(cut:recipe:)先重新调用真实CustomShapeNeckCutGeometry.prepare，完全相等后才接受cut；源hash/frame/selection失败原样透传，重构cut漂移为cutDrift。输入来自Sources/BalloonSpace/CustomShapeGeometryInput.swift:41-42,49-76,94-169的既有12英寸净面积米制策略，本候选不再次整体缩放主体或孔。cut使用Sources/BalloonSpace/CustomShapeNeckCutGeometry.swift:17-28,61-76,141-174的实际left/right、cutCenter与det=+1frame。

recipe固定referenceRecipeID与referenceSHA256，caller显式提供transitionHeightMeters与transitionSegments。前者是新工程腰轴长，后者是新腰折线采样预算，两者都没有产品默认值。测试中0.02m、12段只属于测试输入，不是产品标准。嘴部/收口宽度及长度已经绑定final参考，不让caller任意变更。几何策略revision为actual-cut-monotone-hermite-shared-mouth-translation-v2-2026-10-01，与固定参考recipe身份分开。未来整体尺寸变化应按已有资产尺寸合同处理，不在本函数修改原主体。

新腰策略是待审查的单调三次Hermite：每侧从真实reference管顶连接实际cut endpoint，管端切线为轴向，主体端切向取cut保留弧上相邻原边。终点须朝主体，侧向须向外或不动；端点斜率乘轴向距离须在0到3倍该侧宽度增长之间，否则明确unsupportedBodyTangent或transitionNotMonotone，不钳斜率、不抹原角点。这是新增纯几何接合策略，不是历史通用腰规则已复现。解析曲线端点切向匹配，输出是折线近似，不能声称折线每个顶点G1/G2连续或已过曲率认证。

轴始终穿过cut.frame.cutCenter，朝向不变。actualCutMidpoint和cutMidpointLateralOffsetMeters记录实际切口中点与轴的横向偏移，两侧分别接合，不能把切口中点当轴或平移用户位置。须left.x<reference左管x且right.x>reference右管x，窄口明确cutTooNarrow，不缩颈宽、不移主体。cutDepth/tolerance保持既有显式合同。

v2长度倍率读取真实input.conversionRecipe.neckLengthMultiplier。令Lmean为两侧原管轴长均值，整个嘴部和收口共同沿轴平移(1-m)*Lmean；每侧管内点在共同平移基础上增加(m-1)*(原y-该侧管底y)。于是两侧管长分别严格乘m，所有mouth/closing跨侧相对坐标不变，管顶中点固定。因左右真实管长不同，单侧管顶轴向偏移随m略变，腰据实际管顶重建，不能假称各侧管顶同时固定。m=1时44点完全是原参考刚体放置。

有序语义标记随新boundary ID映射：lips/knot/root沿用参考对应的真实semantic字段，不将最窄收腰重标记为knot；nozzleVertices为保留绕向上的六点连续路径，nozzleRoots为该路径首尾，且与bodyJoin分开。另记录左右tubeBottom/tubeTop/bodyJoin。输出保留remainingOuter原顺序、全部原顶点和来源边索引及fraction，holes逐点/绕向不变并保留原局部顶点/边索引，原SVG/source/cut完整附在结果。

仅成功到standardBoundaryPrepared。该结构不是balloonmesh，不创建三角、MVC、chambers/throats、areaTables、rest lengths、材料或三态。scripts/ssf_standard/api.py:76-140明确需要完整standard语义网格；ssf_generator_rn3.py:215-247,707-799从nozzle与root寻找neck地标，顺序/形状不满足时真实失败。本候选尚未证明兼容这个入口，禁止导出不完整.balloonmesh冒充可生成输入。

只读复核../standard-mesh-compiler-contract-audit-v1/README.md后确认：历史patched resampler的局部间距以3.9mm左右锚定语义lip，但原合成几何lip仍是11.7mm；此报告明确分清历史RN3分支与当前源码，不将当前源码冒充原patched编译实测。balloonc规范outer为CCW、holes为CW，按anchor重新采样并按[n-1,0]邻近索引赋lip/knot/root。本候选保留原绕向和现有语义ID，故不是可直接喂现有compiler而无损通过的输入。后续标准网格构造必须明确绕向/起点、重采样对应和语义ID映射，保护已经生成的nozzle/tube/body landmarks，不能静默重采样导致它们丢失或错位。ssf_standard结构检查并不验证几何绕向/真实角色；本轮不修改旧编译器，也不重新采样嘴部。

## 边界、资源和真实失败

recipe须有限正高度、height²有限（避免面积/叉积算术溢出，不是物理高度上限），至少2段。预分配前限制总主体/孔/参考/新腰顶点<=4096，极大Int采样先拒绝，预算与当前cut一致。全边界span²须有限，roundoff guard为max(cutGuard,span*Double.ulpOfOne*128)。检查非有限、重复/倒退边、自交/接触、绕向与全部孔严格包含；不删除点/孔来通过。复杂合法主体可能被此保守策略拒绝，Root需真实执行验证。

v1真实错误由Root静态审查发现：左右分别用自己的管长计算刚体平移，m!=1会改变跨侧嘴部/收口相对坐标。candidate/原文件保留，evidence/v1-known-failure.json记录独立reference量度与具体差值。revision-v2保留整段mouth的共同平移，新增全部18个mouth/closing点两两相对坐标独立断言；预期值来自冻结原JSON，不调用被测候选生成预期。大有限H的拒绝类别只有在明确height²有限guard加入后才有依据，测试与字段已静态核对。

## 本轮检查与待完成

实际执行：标准库参考提取、原JSON独立量度、输入SHA留档、Python AST核对、Swift文本/API/定界符核对与14个test方法点名。没有启动Swift编译器/解析器、历史main、任何App、SSF、完整网格、认证、局部物理、动态目录、Notes或benchmark。静态检查记录在evidence/static-review.json，input-manifest.json记录来源路径/大小/SHA，candidate-manifest.json记录v1/v2各文件摘要和测试方法。

Root接续统一排程4路Release build-tests与9路skip-build，使用revision-v2三个文件，避免同时编译v1同名类型。相关范围为14项新测试、21项真实cut、12项坐标输入、15项Reader。仍需真实编译/执行、Root独立几何/来源复核，再决定是否集成；不得将本目录静态核对或Root之前成功门当本候选已通过。后续完整mesh/孔材料映射、SSF三态、失败回退和物理认证另项推进。

所有权已交还Root，候选文件与留档写入到此结束。未修改既有Source/Tests/docs、Git或其他data目录。
