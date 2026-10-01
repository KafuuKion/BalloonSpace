# 标准颈接合边界接续

日期：2026-10-01。执行基线07b68f7365a21155ff9acc07d1cc747baffa8bd6。本批只新增FrozenRoundStandardNeckProfile.swift、CustomShapeStandardNeckBoundary.swift及14项测试，不改既有Source/Test/资源/Package，也不接产品或物理。实际提交由Root逐路径核对后完成，具体新提交以Git为准。

完整证据在data/svg-import-preview-2026-10-01/standard-neck-attachment-root-v1/与integration-release-v13-standard-neck-boundary/。4路Release build-tests实际成功61.991759秒，随后9路skip-build3.196446秒，真实XCTest62项全部通过，0失败/错误/跳过/重复/遗漏。范围为14项新接合、21项切口、12项坐标输入、15项SVG读取。Root独立XML和当前344项输入SHA读回通过，上一批341项输入原样保留，只新增3个文件。之前的三态35案例及候选包成功检查复用未变输入记录，不重复运行；没有App、性能、物理、Notes或认证测试。

用户Q75决定约束保持：所有形状与导入SVG默认同一个标准气嘴，颈宽、结口与收口沿用round定稿，0.6到1.5倍率只作用管段。新profile从SHA719c32043bfbc8c777c28e6caf27145a50c3c11e05dc4f760e5e48ed895c9eb3的实际final standard提取每侧22点，共44点。Root逐点Double位模式与真实JSON重算完全相同，真实口唇/knot/root角色映射已核对；只含局部标准气嘴、收口、恒宽管段，未复制主体、D/M或Delta。

历史设计原始合成口唇宽11.7mm，与最终metadata指定的相邻口唇点距3.913518mm测量对象不同。语义knot点距11.687220mm，root点距9.212105mm，几何最窄收腰另有位置。Luna只读追踪显示patched重采样以局部约3.9mm间距锚定到唇中点，compiler再按邻近ID赋角色；本轮未重跑历史编译，不宣称逐阶段数值复现。没有修历史字段或使用注释替代实际定稿。

prepare(cut:recipe:)重新验证真实cut，保留所有原主体点、原绕向、孔、来源边/顶点索引与插值比例。frame为det=+1，轴仍穿过原cutCenter，实际切口中点横向偏移记录，不移用户位置或主体。接入口不对称时分别接两侧，窄口或不支持的切向明确拒绝。

新腰使用显式高度与采样数的单调三次Hermite策略，匹配管端轴向切线及主体端真实原边切向。此为新的工程几何策略，不是历史通用腰法已复现，0.02m/12段仅是测试输入，无产品默认值。保守斜率条件失败、非有限/退化/面积算术溢出、自交/接触、孔受影响和资源超限有明确拒绝；4096总环顶点预算在分配及两两边检查前执行。输出为离散轮廓，不声称逐点G1/G2或曲率认证。

Root审查发现v1逐侧独立平移会改变跨侧嘴部/收口相对形状，原v1保留。v2用两侧真实管长均值Lmean共同平移整个嘴部/收口，再逐侧只伸缩管段。两侧管长各严格乘倍率，管顶中点固定，个别管顶轴向偏移按真实左右管长差异变化。新跨侧18点及全部相对坐标、0.6/1.5倍率、非对称切口、旋转、两种绕向和孔保留已实际通过。Root仅修正准备测试中rotate(90)的浮点插值比例位级相等假设：语义/边/顶点ID仍严格相等，数值比例用1e-12精度，生产候选不改；原v2及Root审查版本完整保留。

最高状态仅standardBoundaryPrepared，不是完整standard mesh或生成认证。新边界给出嘴、结、root、管端与主体接入ID，但没有chambers/throats、MVC、三角、areaTables、rest或材料映射。历史balloonc会规范outer为CCW、holes为CW，并重采样和重新编号，这可能改变新参考嘴部的语义ID。完整standard网格构造必须定义稳定的方向/起点、landmark保留或完整重采样映射，不能将裸边界直接写成.balloonmesh。scripts/ssf_standard结构通过也不证明真实颈角色、孔或认证。

编译语义审计在data/svg-import-preview-2026-10-01/standard-mesh-compiler-contract-audit-v1/。Root独立读回43份历史Swift、42份当前对应源、3份新增源、13份冻结原件和7份当前三态模块的摘要/大小/版本，全部一致。原normal临时输出仍缺失，历史完整编译及二进制未复现；不把生成成品假装原normal。verify_reference_and_compiler.py可复算当前保存的来源与口唇量度。

下一项是基于真实新边界构造完整standard语义网格，明确区域/孔/材料及ID映射，再调用实际三态生成和静态认证。保留原SVG颈识别及真实失败后的标准回退、长度倍率的资产持久化、动态目录/存档接线与局部物理认证仍未完成，需要协调外部Notes的最终接口。完整SVG仍不是2.1发布卡点。

最新可体验App仍是2.1.0build22，来源7ed2f5e，16项包装检查已通过；本批没有重新包装、启动App或改用户设置/存档。所有代理及测试过程已结束。正式2.0/2.1仍等待外部性能候选和后续Mac验收；EDR、菜单栏和本地性能/Notes重复探索保持暂停，公开模糊没有满足保色及可调半径目标的新配置。28分钟保活不变，液体水启动条件未满足。
