2026-10-01更新：本准备已完成候选与实际统一验证，详情见svg-standard-neck-boundary-2026-10-01.md。原准备过程保留如下。

# 标准颈接合的独立几何准备

日期：2026-10-01。当前基线07b68f7365a21155ff9acc07d1cc747baffa8bd6，标准态语义网格三态生成移植已提交，156个提交路径逐文件摘要读回通过，429项最终验证输入未变。之前的颈切口组件已提交262577eaf0e7a3e762e20d182bc61cf3488749ba。本文件记录下一阶段准备，尚不代表实现或验证完成。

用户既有决定：所有形状与导入SVG默认使用相同标准气嘴，颈管宽度、结口和收口弧线沿用round定稿；腰由各主体尾部按共同规则生成。颈长倍率0.6到1.5，只作用颈管，不能同时缩放颈宽或结口。依据为docs/requirements-open-questions.md的Q75。17cm是历史极限态结口到肩部的量度，不能当成标准管长或复制为新几何尺寸。保留原SVG颈部的认证与真实回退仍待后续，完整SVG不作为2.1发布卡点。

本批次的几何接口只消费cutPrepared，保留真实left/right、保留主体顶点与原来源索引、未受影响孔及det=+1局部框架。用户轴以原cutCenter为基准，若切口中点存在横向偏移必须记录，不能平移主体或选择位置以制造对称。只有无自交、无碰撞、拓扑一致的标准边界可返回standardBoundaryPrepared；不能冒充完整standard网格、SSF、认证或注册。肩部几何的工程参数没有确认的产品默认值，只能显式传入并留档。

Sol代理仅拥有data/svg-import-preview-2026-10-01/standard-neck-attachment-preparation-v1/，负责候选纯几何及测试准备，使用GPT-6.1Sol。Luna代理仅拥有data/svg-import-preview-2026-10-01/standard-mesh-compiler-contract-audit-v1/，负责只读追踪真实balloonc标准网格语义、依赖和源码依据，使用GPT-6Luna。两者不写既有生产或测试、不提交Git、不运行高RAM编译、旧main、认证、App或性能测试。Root先核对合同与测试有效性，再统一真实检查。

需要核实的差异：冻结round-final标准口唇量度约3.9mm，与outlines_v3注释中NozzleSynthesis的root宽13mm及lip ratio0.9不能直接等同。需要追踪实际编译后的嘴部布局与定稿参数，不能仅以构建链声明尺寸相同。需要核实编译器及CylNeckMap是否要求特定外环绕向、起点和左右唇排序，不能由单个round样例推断任意SVG可用。

外部性能和Notes的既有分工保持。本地不重复算法探索、FPS、性能或Notes测试，不恢复EDR或菜单栏排查。当前可体验App仍是2.1.0build22，来源7ed2f5e，本批次不重新包装或启动App。公开背景模糊目前未发现满足保色及可调半径目标的新配置，不恢复捕获方案或私有API。28分钟保活保持，液体水条件未满足。
