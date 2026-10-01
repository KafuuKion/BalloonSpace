# 自定义SVG真实生成与认证实施计划

日期：2026-10-01；对应审查基线69e44db。这是尚未实施的具体计划，所有拟议接口与字段均标为拟议，不代表当前生产已有。当前结论和原始定位见README.md及source-evidence.json。

## 1. 先冻结接口和输入

拟议CustomShapeGenerationRequest输入为id、expectedRevision、sourceSVG bytes、sourceSHA256、完整requested options、parse document、versioned size policy及标准颈参考。构造时先验证来源SHA、options及frame；手选frame须与本次Reader解析得到的frame/basis一致，否则报过期选择并重新预览，不能套用新frame静默移动选择。自动模式无frame时允许从同一源本次解析frame；一旦生成应将实际frame纳入生成配方。

拟议ConversionRecipe包括preview frame、米制比例、中心/原点、反y映射、实际锚点、向外单位轴、轮廓切口、各环拓扑及选择识别日志。xSVG=minX+width×px，yUp=-(minY+height×py)，directionUp=normalize(width×dx,-height×dy)。先处理归一化frame比例再翻y。不要归一化错误方向后拿整体缩放补救。解析后的坐标已应用SVG变换。颈局部轴的向外定义和研究u轴/侧A侧B定义分开记录，转换时以数学旋转建立正交框架，不根据「向下」硬编码。

米制比例是必需输入。待Root明确是否沿用旧CLI的净材料面积归一到π×0.1524²m²；若沿用，应明确净面积是在颈部替换前还是后测量、主体还是全轮廓，并固定在policyRevision，不能每个生成分支自行选择。已有草稿schema没有该口径，未确认前可完成转换接口，真实生成维持未就绪。整体尺寸倍率由运行时统一physicalScale处理，资产生成不预乘用户单球倍率。

可独立实施：request/recipe结构、坐标转换、来源/frame漂移拒绝、版本与摘要。依赖：新米制口径的明确选择。验收样例必须含非方形viewBox、非零minX/minY、resolvedDrawingBounds、group scale/rotate、保存重开及两种预览大小，正向预览和反向选择需相互一致。

## 2. 固定真实参考并建立生成runner

拟议SSFGenerationRunner独立于App主线程，先返回GeneratedCandidateBundle或结构化失败，暂不注册。输出应包含mesh、SSF sidecar、Δ、材料/局部映射来源、实际配方及原始诊断。它不能调用旧MeshPipeline后改名称冒充SSF。

冻结neckchain.ROUND_FINAL及round-final资产、ncasset、nc_cert、v3生成器、closing模块、面积表和网格模块的实际依赖SHA。将研究依赖复制或移植到未来受控目录需要另一个实施任务；本轮不搬动或修改研究目录。任何历史生成main不可执行，因为它可能写入原研究输出。移植函数按输入/输出调用，输出全在新revision staging目录，禁止覆盖研究资产。

可独立准备：runner边界、资源上限、依赖清单、取消/冲突处理、报告格式。等价准入先比较已冻结round及七形状三态、Δ、面积表、nozzle、loops、sidecar及三角/MVC。不同实现的数值容差从既有门定义取，逐项说明，不用「差不多」代替。科研shape配置仍只适用其原轮廓，不接受重命名任意输入。

## 3. 分模式转换真实轮廓

|请求|生成步骤|失败处理|
|---|---|---|
|自动标准气嘴|从同一SVG Reader取得位置建议，确认外环上的切口和向外方向；切除旧颈，接入固定标准结口、收口、颈管及重建腰|建议不能形成有效切口则给明确原因；若另一个候选存在，必须记录选择策略，不隐式认定最低点必可接|
|自选气嘴|反变换保存base及direction，验证base位于真实外环附近、方向向外且切口两侧可连接；标准链刚体放置|用户点落在留白、孔边或内部时拒绝并提示重新选择，不能强贴到任意边|
|保留SVG原颈|反变换region，验证简单闭合区域，寻找外环交点、轴、结口/收口/颈管/腰和连接球身处；使用同一前沿合同|没有唯一合法颈框架或适用颈认证失败时重建标准链，保存失败原因及原region；标准版也失败则不注册|

原options.validate只验区域点数和非零面积，不验自交或和主体连接，几何runner必须补这些检查。区域覆盖两个候选、仅孔环、穿过主体、多条切口、短颈、细环、贴颈U形、多孔不能被默认为识别成功。标准气嘴替换必须保留主体/孔的语义，不能通过删除孔或套圆球保证PASS。

颈部框架与切口提取尚未实现。内置build_shape的A/B索引、SHAPES特例、cone/round_end方案不能直接泛化；需要在任意轮廓上从真实几何生成侧链，确认侧链之间位于主体内、自由区域简单、孔不穿过链或腰。该部分是新几何工作，可与物理代码分离，但不能声称只需接UI。

## 4. 颈长只修改颈管

拟议length transformer输入真实分段框架及倍率，输出每态相同顶点序的颈管轴向变化与腰重建。将结口与收口当固定子结构，颈宽保持定稿值；D/N颈管长度一起改变并保持同长，极限颈管轴向尺度按同一配方重新生成。腰按颈管端与球身当前关键态平滑连接重新求出，不把腰全体拉长。原颈若无法分段就进入标准回退，不用整区域stretch替代。

以倍率0.6、1.0、1.5及至少一个中间值作为有限验证矩阵；比较结口两点距离、收口局部曲线、各态管宽、D/N长度关系、连接处连续性、拓扑和全部适用认证。极限颈长约17cm来自结口到肩部整体量度，不等于纯颈管参数，倍率不是把0.17m全段直接相乘。README中提到的MAX_SCALE=0.99也要进入预期量度。

可独立实施：参数、分段合同和几何断言。依赖：真实任意轮廓标准链/原颈框架生成器。不要通过调颈宽、物理柔软度或Notes参数凑长度认证。

## 5. 三类认证明确分开

拟议静态report保留C1至C12原始项、适用性及v3.2替代条目，不把C2原本只报告的语义或manual mode的较少门当作完整generator认证。逐点三态与路径检查覆盖边界、内点MVC、正向三角、面积表、孔目标及位置、气嘴身份/顺序/轴、D/N颈管关系、源流极限M_SSF=M-Δ、Δ闭式或参考规则、颈管/结口/收口及腰的适用门。已有certifier的shape-name ref_stretch或round bbox标定依赖必须审查，未知custom ID不能填成既有shape以获得参考。所有不适用项要说明几何依据和策略定义；缺依赖应标pending/failed，不能省略后通过。

拟议独立颈部运动学report使用既有前沿/腰规则、四档关键路线及故障红控，保留「运动学示意」身份。其作用是检验生成几何能否呈现获批形态，不证明真实气量驱动次序或能量。形状特例的门替代必须有依据和审批记录，不能自动用弱门覆盖失败。Notes/treble历史肩部接受与原门失败要同时可见。

拟议local-fill mapping report首先使用P3LFAssetAdapter的严格索引/MVC/拓扑验证，之后使用与外部候选同版本的分区和material mapping接口。验证同一bundle与同一physicalScale下的Kernel及map一致，不给旧生产178粒子Notes接入267边界sidecar，不补零Δ、不裁剪颈索引。

拟议local-fill physical report属于外部Notes闭合后阶段：真实充气/停止/放气，气嘴及光标位置，Q71低/默认/高/global0，Q74动态腰，Q77实际顺序，完整事件功/能量/输运与回滚、静置、尺寸重建、保存恢复及产品画面。具体LF门使用外部最终批准策略，不在本地复制算法或虚构新阈值。静态通过的candidate只提供审阅，不开放出生；认证策略requiredGates同时要求上述真实适用门。

可独立实施：真实静态runner及报告转换、失败保留、map同源验证。依赖外部：局部真实行为、能量、Notes最终API与资产方案、性能和产品准入。本轮均未运行。

## 6. 标准回退是第二次真实生成

第一次保留原颈候选与失败报告按attempt保存；不要只把appliedNeck改成standard而继续使用第一次bytes。第二次从原source和相同neckLengthMultiplier生成标准链，使用新的attempt ID、SHA和全门报告。requested region保留不覆盖；CustomShapeGeneration记录appliedNeck及具体原因，UI说明「原颈部未通过，已改用标准气嘴」。成功报告只绑定第二次的最终bundle。

保留原颈失败属于自动标准回退的约定；手选位置无效目前没有同样的自动改位授权合同，应让用户修正，不把用户选定位置悄悄改成自动位置。一般SVG错误和局部能量失败分开报告。标准链无法认证则终止，草稿可保存且仍未就绪。不得换成内置round、删除孔、降低认证门、跳过local-fill或静默退uniform。

## 7. 补齐bundle持久化与SHA绑定

当前schema1只存source.svg、generated.balloonmesh和manifest，assetSHA256严格表示mesh bytes，不应悄悄改成另一种摘要。拟议schema2增加bundleManifest，列mesh、ssf.json、局部mapping或其确定性重建配方、material regions及每份文件SHA；保留mesh SHA字段，另加bundleSHA256。bundle摘要取sortedKeys编码的相对路径/bytes SHA/角色/版本表，编码规范固定；不包含变化的时间戳。最终认证加bundleSHA256绑定。来源SHA和recipeSHA仍保留真实现有含义。

pipelineRevision不能只有随意文本：包含可核对的实现版本，配方追加generator dependency digest、standard-neck reference digest、size policy revision、实际坐标转换与适用certifier revision。现有options+generation摘要会自动涵盖这些字段的版本化编码，迁移需单独设计；不能只换字符串借旧report。

同一个staging revision保存全部生成文件，逐份回读bytes/hash并解码结构，最后原子更新current pointer，expectedRevision冲突不得覆盖。schema1草稿仍可读；schema1生成报告不能凭缺附属文件自动升级成可注册。源SVG缺失、mesh/sidecar/map任一改变、报告缺门/重复门/过时、pipeline变化均不注册。旧revision完整保留，删除需求依既有约定先移到__deprecated。

可独立实施：schema、摘要、迁移与原子回读。必须先有真实bundle接口；本轮未改Store。需要有意义的篡改测试：sidecar替换、Δ变化、map旧拓扑、recipe倍率变化、参考颈更新、冲突取消、部分写入失败及重新打开，均保留原草稿。

## 8. 后续生产目录与接线

动态custom ID跨菜单、WorldCommand、后端catalog、配置和存档保持同一身份，不能沿用BalloonShape(rawValue:)未知即跳过/回退。恢复需要相同bundle revision和认证，源/资产缺失给出可定位提示，不能把球静默换成当前第一形状。只在全部真实门通过后原子注册并开放使用；生成/认证进行中的revision不污染当前已就绪版本。

此阶段需改生产接口，独立产品部分可规划，但必须等外部Notes路线及注册合同一致。性能、EDR、菜单栏仍暂停；不在本计划恢复。主App验收及出包是随后有明确准入证据的执行任务，本轮不启动App或请求权限。

## 9. 推荐下一项与验收产物

下一项为「坐标转换与bundle合同准备」：冻结尺寸口径、request/result schema、direction反变换、配方和附属文件SHA，建立pending状态和完整失败报告。它不要求修改物理或Notes，也不需要调用旧生成器。本项结束时交付可审阅的合同与真正执行的转换/摘要测试结果，仍明确「未生成、未认证、不可使用」。随后才启动真实SSF静态移植，完成等价证据和通用颈连接；最后在外部Notes闭合后串完整局部门及产品目录。

未来每次实际运行保存command/实际输入SHA/依赖SHA/开始结束时间/exit status/原始stdout stderr/全部门逐项结果/失败样例/产物SHA，输出在新任务目录。重放时输入漂移即拒绝引用旧结果。任何exit0都不能单独作为认证成功，所有未来测试现在均为未执行。
