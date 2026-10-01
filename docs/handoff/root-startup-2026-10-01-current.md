# BalloonSpace当前接续入口

更新：2026-10-01。此页取代此前堆叠快照，历史原文完整移至__deprecated/docs/handoff/root-startup-2026-10-01-before-candidate-bundle.md，没有丢弃证据。最新详细交接为svg-candidate-bundle-and-storage-2026-10-01.md；发布范围与长期优先级仍以expanded-backlog-decisions-2026-10-01.md为准。

## 当前源码、产物与验证

分支codex/v2-c2-g-integration-2026-09-27。坐标输入检查点已提交9da6f288d4250f48c64f47198c5a37af50b52c72。该提交之后新增CustomShapeCandidateBundle.swift、CustomShapeCandidateStore.swift及两个测试文件，未改既有Sources/Tests/Resources/Package.swift，Root负责显式路径提交，具体新提交以git为准。

最新可体验App仍build/BalloonSpace-2.1.0.app，2.1.0build22，来源7ed2f5ea48576882919da803c0829e79c6d17e42。build17至21保留。build22已包含图案菜单控件裁切修正、deflated中心透明度修正和SVG草稿入口，16项包装检查通过；新增坐标及候选组件不在此包，未重复包装或启动完整App。正式2.0/2.1仍未发布。

最新统一执行为data/svg-import-preview-2026-10-01/integration-release-v11-candidate-bundle-storage/：4路Release构建56.027057秒，9路独立测试3.768848秒，真实XCTest86项，0失败/错误/跳过/遗漏/多项，输入无漂移。Root与v10及当前文件SHA逐项比对成功。24项新增均为synthetic byte-integrity/storage fixtures，不证明真实生成或三态/局部物理。原schema1草稿仍通过。

候选文件包绑定来源、真实请求与坐标配方、颈部生成声明、固定依赖和全部文件bytes SHA；assetSHA仍是mesh，另有bundleSHA。候选修订完整回读再原子更新current，旧修订和失败目录保留，sourceDraftRevision及expectedRevision分别核对。只接显式root，不写AppSupport、不迁移、不接菜单/物理注册、不接受passed。SSF/map/材料区域语义仍unvalidated。原候选语法检查与Root真实执行分开，存储测试一处self.fixture限定在首次目标编译前修正。

独立原生检查已验证实际AppDelegate设置入口、自身NSAccessibility生产草稿按钮动作、两个窗口先后关闭及Dock策略、复用窗口编号。13条记录含最终汇总全部通过，拥有子进程约7秒exit0，用户设置/世界/草稿目录不变。见data/svg-import-preview-2026-10-01/app-entry-native-flow-v2/。此前Cua超时及缓存编译失败保留，不盲目重试；这不是人工完整App或编辑器未保存提示验收。没有新权限或屏幕共享。

## 下一项独立工作

参考依赖清单及Root回读为data/svg-import-preview-2026-10-01/static-reference-dependencies-v1/。22份真实文件SHA/大小/Git跟踪与AST导入匹配，round生成最小本地闭包7个Python文件，静态认证追加两个模块；多数位于被Git忽略的旧工作树，不能从当前HEAD复现。缺少round-final/round.pycert.json为历史可选项，不当作生成缺件。没有导入或执行历史main。

下一任务把最小代码及必要冻结参考迁入新受控目录，保留原文件，改造纯输入/输出函数，避免历史固定路径覆盖。随后做真实静态等价核验、任意SVG气嘴切口/侧链/孔保护、原颈识别、只改变颈管的倍率及全部适用静态门。不把旧MeshPipeline包装成SSF，不伪造shape、Δ、passed或放宽门。真实局部充盈认证和动态目录/世界存档仍与外部Notes最终方案协调，完整SVG不加入2.1发布卡点。

## 外部分工与用户验收

外部已有完整Git，Linux上先性能后Notes，用户已发Notes交接排队。本地性能算法、benchmark和原生FPS暂停；候选返回后核对basecommit、Linux证据与真实改动，保留World/World2FixedScene原子重连、连接ID、缓存清理及势能记账，再做Mac性能、交互及最终数学/红控适用性复核。旧337项数学门不覆盖后续Kernel变化。持续低帧率仍阻塞发布，不能用少数偶发掉帧授权替代。

Notes26份缺件已核验并压缩交付，原件765724296字节，归档46046520字节，SHA85057c4d24ec77b227c29c178781f5e2e1973fb0f1c7e8e25c1326e0df392c2b；固定包及核验见data/source-handoff-2026-10-01/notes-missing-files/preparation/。只补证据，不重跑Notes。外部集成仍先2.1、后交错慢移，再局部充盈和颈部映射。

独立体验剩余：真实App的deflated透明度及round/treble/Notes材质观感，完整图案菜单与生成显示，指定App节能及单条绳断开、窗口端原子重连。已有逻辑和组件/原生检查不冒充用户验收。中段拖拽、绳张力/珠链/质量反作用、窗口绕角、局部唤醒、窗口让位/冻结重建及过载长期能量属物理或性能依赖，不自行恢复。更多见nonphysics-remaining-2026-10-01.md和task-queue-2026-10-01.md。

EDR启用不再变暗，但超paper white未确认，用户要求暂停；菜单栏1.x/2.x同样不可见，原因未知，按要求暂停，Luna指南已交付。背景模糊的系统材质有深浅色tint，CALayer当前配置无模糊或半径效果，公开配置复核未发现满足目标的新配置。维持不接产品，不盲目穷举，不恢复屏幕捕获方案或私有API。旧模型探索只在接近发布时核实。水需本会话全部完成且用户未返回，条件未满足。

## 执行约定

简单子任务用GPT-6Luna，复杂任务显式GPT-6.1Sol，不用GPT-6Sol。当前相关子代理产物已归还Root。10核机器：独立测试8至9路，高RAM编译4路且错峰，先编译再skip-build；窗口及Metal串行，性能测量独占。先检查旧测试假设，不为历史workaround修改当前合同。退出自己启动的测试进程，保留用户App及原文件，不新增其他App权限，不开启屏幕共享。

build仅放App产物，过程证据在data，缓存在.build系列；删除通过移动__deprecated。所有决策及最新状态写MD。Git只提交核对的明确路径，既有大量未跟踪数据和旧modified文件不得整批加入，编译对象/App/私有runtime不进提交。已交付增量包截止02e4f20，后续提交不可假定外部已收到。私有远程上次读回仍为空，用户首次push尚未完成，本地不做首次push；后续已验证里程碑可按既有授权private push，先核对PRIVATE与首次推送状态。既有28分钟保活继续，不建立重复自动化，不启用goal mode。
