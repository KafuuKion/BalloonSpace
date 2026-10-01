# 自定义SVG生成与认证边界审查

审查日期：2026-10-01。基线：69e44db68b7b2a70f2aac1dab8559eeb57bddc54，分支codex/v2-c2-g-integration-2026-09-27。只读取源码及已有研究数据，未运行生成器、认证器、Swift构建、物理、性能或App。本目录三个文件为本次全部产出；没有修改Sources、Tests、Package.swift、资源或既有文档。所有历史研究结论均保留日期，不能作为本轮执行结果。

结论：当前没有可直接调用、满足Q75/Q76且接受任意SVG的生产SSF生成接口。现有草稿模型、共享Reader、选择坐标和Store完整性门可复用；旧MeshPipeline及balloonc不能替代定稿round颈链。研究生成器、独立静态认证器和局部充盈适配器可作为分阶段移植与一致性核验参考，不能通过包装旧入口宣布生成/认证完成。

证据索引见[source-evidence.json](source-evidence.json)，包含基线、逐文件SHA-256、定位行号、原文片段和七份真实生产资源的大小字段。具体计划见[implementation-plan.md](implementation-plan.md)。文中E引用对应JSON的evidence.id，可据path和lineStart/lineEnd定位，不依赖旧handoff里已变动的行号。

## 当前实际接口与资产路由

|接口|当前实际能力|生成边界|证据|
|---|---|---|---|
|SVGOutlineReader.read(data/fileURL)|有界解析SVG并同时给出y向上的原始用户坐标和y向下的预览坐标；支持子集路径及组变换|可直接复用；不是全SVG渲染器，不负责米制缩放、SSF生成或认证|E:shared-reader|
|CustomShapeImportOptions/Generation/Certification|保存请求模式、精确frame、倍率、实际使用颈部及失败回退原因；要求明确认证策略|可复用合同；没有生成器或认证器实现|E:draft-contract|
|CustomShapeStore.save/loadEligible|真实SHA绑定原SVG、单个mesh与配方，按revision保存并回读；检查必需门名、重复、状态、时效|可保存真实生成结果，但目前只存一份generated.balloonmesh，没有sidecar或局部映射的绑定存储|E:store-bindings、store-registration-policy|
|MeshPipeline.build|Partitioner→KeyframeGenerator→AreaTableBuilder→Triangulator→BalloonMeshAsset|旧生成链，没有SSF源流、定稿round颈链、C1至C12及局部认证；不得当新生成入口|E:legacy-pipeline|
|balloonc|共享Reader取主体，面积归一到12英寸圆，合成短颈，再走旧KeyframeGenerator|无装饰的短颈为21.5mm×1.5，且sourceSHA256写bytes=长度。它不是约17cm极限颈长的定稿标准气嘴|E:legacy-cli|
|AppDelegate.loadMeshAssets|从bundle或开发路径Resources/meshes读取.balloonmesh|注册形状仍依赖固定BalloonShape；world后端跳过未知shape，不能通过放入文件新增custom形状|E:app-route、enum-catalog|
|P3LFAssetAdapter.make|读取同源mesh、SSF sidecar、maxNeckDisplacement，严格核对顶点、三角、MVC、气嘴/颈/腰索引|是已有局部充盈桥接，不是认证成功证明；当前产品资产加载器不加载sidecar|E:local-fill-adapter|
|World.enableLocalFill|实际Kernel与局部映射的粒子数、标准位置、三角及面积一致性门|显式opt-in，源码说明产品等待真实物理门；不代表当前App已开放局部生成|E:local-fill-runtime|

当前七份生产资源逐份解析：round为96边界/228内点/550三角，heart为96/204/502，bunny为96/108/310，rabbit-cookie为96/141/376，notes为96/82/258，treble为144/238/620，donut为144/341/826。七份均没有maxNeckDisplacement，没有同名.ssf.json，sourceSHA256全部是bytes=长度。文件SHA见JSON的builtinResourceAssets。这是2026-10-01当前文件读取结果，不能把独立研究目录资产视作这些生产资源。

## 已有SSF研究能复用到哪里

2026-09-23的独立三态certifier针对实际三态线性路径及MVC重建内点认证，之后追加了Q67位移项Δ及C11/C12。该版本的颈部放气缩放律仍有旧sigma_neck，不应覆盖Q72「放气态/标准态颈管同长」。E:tri-state-certifier。

2026-09-25round-v3.2及2026-09-26七形状颈链在研究目录实现了定稿连接方式。neckchain的ShapeSpec有成对行、自由轮廓点、颈管顶、腰端等；ncasset重建v3.2极限收口与Δ、面积表；nc_cert保留v3原始检查并记录v3.2替代规则。最终round收口参数为80°、q=1.2、k_e=17、W_rule=top、sm_pow=6，极限关键帧再绕结口缩放0.99。17cm是缩放前约定，故不能把0.17m强行写成每个最终资产都精确相等的门。E:final-neck-reference、final-max-law、final-certification、round-length-scale。

研究不是通用接口：build_shape的bunny/rabbit-cookie/notes/donut/treble使用固定A/B侧翼索引和形状配置；Notes、treble采用有专门记录的圆端肩部方式。有孔网格还要专门处理。不能将未知SVG伪装成notes以绕过SHAPES列表，也不能复制既有sidecar到新拓扑。E:shape-specific-generation。

2026-10-01当前Notes静态研究从真实生产标准轮廓重新构造，先强断言它与历史标准轮廓、loops、nozzle完全一致，才允许使用历史侧翼索引。601粒子/933三角候选已有适用v3.2静态认证的历史记录；原v3 C8/C11/C12失败仍保留，填零Δ红控失败。该目录明确未执行真实物理或替换生产。这是可复用的一致性与失败记录模式，不是自定义SVG或Notes物理已完成。E:current-notes-static、current-notes-generator。

2026-09-27七形状颈链短门只提交一个小进气段；原README明确不能证明鼓起顺序、持续充放气、自交、能量账本或画面，七形状未并入产品。E:historic-short-gate。

## 生成、缩放与认证合同

1. 选择先反变换到已解析SVG的用户坐标，再统一转换到米。归一化点p的预览坐标为(minX+p.x×width,minY+p.y×height)，生成坐标将y取负。方向是归一化frame内的向量，正确反变换为(width×dx,-height×dy)后单位化，不能在非方形frame内直接把(dx,-dy)当真实角度。区域逐点同变换。Reader已经应用组/元素transform，不能再重复应用。E:selection-transform、shared-reader。
2. 生成资产使用本次冻结的单一metersPerSVGUnit和统一中心/原点变换。米制默认口径目前只有旧CLI的等净面积12英寸圆可查，草稿schema没有生产生成的尺寸策略字段。将其用于新生成属于待定实施选择，不能写成用户已确认的新口径；需Root确认是否沿用并纳入版本化配方。尺寸滑块在生成后整体缩放，Kernel、气量、sidecar长度和局部map必须使用同一physicalScale，不能对颈部重复乘倍率。
3. automaticStandard只表示请求标准气嘴，不允许保留自动检测到的旧颈。可复用自动位置建议，必须记录实际锚点/方向及为何选择；移除旧颈、连接标准链仍是未实现的几何步骤。nozzle是用户指定标准气嘴锚点及向外方向；不能把气嘴点校验自动当作可连接的轮廓切口。preserveSVGNeck是指定识别区域，不是直接将点集认作认证颈部。
4. 颈长倍率0.6至1.5，以round定稿为1.0。只变化颈管的轴向长度，宽度、结口、收口弧线固定；重新接合腰，D/N颈管同长，资产保存倍率后随单球整体缩放。对保留原颈部的倍率应用也必须先分出颈管与结口/收口/腰；做不到则回退，不能将整个区域或三态所有坐标各向异性拉长。
5. 原颈区识别或颈部适用认证失败，保留原requested options，生成记录appliedNeck=standard并给具体fallbackReason，以相同倍率从原始输入重新生成标准链，再重跑全部适用静态与局部门。通用SVG无有效主体、破损来源或标准版本也失败时不注册。局部充盈能量/输运失败不能被命名为「原颈识别失败」；没有证据表明改颈能解决时应保留失败与等待外部闭合。
6. 原SVG SHA、最终mesh bytes SHA、options+generation recipe SHA必须真实计算，禁止bytes=值或占位。还需同源sidecar、局部映射/材料分区、生成器依赖和标准颈参考SHA，现有Store尚不支持这些附属文件。具体增量合同见计划。来源、倍率、选择、实现版本、标准链、Δ、拓扑或附属文件任一变化均重新生成/认证；不沿用旧成功报告。
7. 几何三态和颈部认证是独立静态对象，可在不改变求解器情况下准备和移植；局部充盈认证涉及区域划分、映射、注入、顺序、真实充停放、能量、柔软度、保存恢复及画面。前者通过不能填写后者passed。注册策略必须同时要求全部真实适用门，不存在宽松默认策略。

## 独立性与交接

|工作|能否独立实施|尚需条件|
|---|---|---|
|坐标转换、source/recipe/bundle摘要、状态及失败原因|可以，不改物理/Notes|米制默认口径需明确；附属文件schema及兼容策略需落地|
|标准参考冻结、研究源码依赖清单与独立静态runner接口|可以准备|真实移植后做等价核验，不运行历史main、不写历史目录|
|把旧MeshPipeline包装成SSF生成器|不可实施|必须采用实际SSF+定稿颈链合同|
|任意SVG标准气嘴连接、原颈识别、颈管倍率|仍未实现|这是新的几何生成工作，需通用切口、侧翼、孔与轴向框架，逐样例认证及目检|
|静态C1至C12与颈部认证|可独立移植和验证|匹配v3.2规则、原始失败与红控完整保留，不能临时降低门|
|局部映射的同源完整性验证|可以准备|与外部Notes最终bundle及API协调|
|真实局部充盈物理认证与产品开放|依赖外部Notes及性能后续|本轮暂停；不重复算法工作或恢复测试|
|自定义ID目录、出生、菜单、世界存档|产品改造仍未实现|认证bundle接口及动态身份必须统一；不静默改成内置形状|

审查文件已完成并归还Root所有权。未增加probe源码：现阶段无需运行新探针即可证明生产与研究的边界。计划只列未来执行及准入条件，不提供伪造shape、伪认证或可用入口。
