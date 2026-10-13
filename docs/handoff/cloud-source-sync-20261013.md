# 2026-10-13云端源码同步

## 当前已落地批次

- cloud修复实验提交`d3308cb52412bde859306a2859635699ca3c4d42`；source identity为`f72f25bf3fc9ed57b09187c399312e79b45346acf6ff2b1f0f19929234d09f2c`，455非生成pins、3生成叶、九profile配对一致。五个实际off/raw/mixed/192语法组合解析通过，不等于全module typecheck或physical运行。三份dirty项目文档保持原样。
- C1仅提交到`data/source-candidates/notes-c1-20261013/`的inactive asset/index与精确绑定patch，完整候选身份7150a5f2…及Drive恢复引用保留。静态批准有效，dynamic未接受，Root `Resources/NC7/assets/notes.nc7geometry.json`仍80b96e…，不继承旧物理验收、不启用C1。
- 四棵旧worktree的refs全部保留。9e的唯一窗口确认缺口已窄补回实际工程；三个旧legacy分支的完整source-only delta/commit列表存入`data/source-candidates/legacy-backport-20261002/`供后续逐语义核对，不整叶覆盖当前cloud restore体系。b633明确拒绝的prototype源码/recipe/有限摘要保存到`data/source-candidates/boundary-local-projection-20261002/frozen/`，不接Package或产品target；binary/raw日志/cache不入Git。注册worktree与近期dirty native-baseline没有移动/删除，移除仍需另行用户审批。
- 正常编译源提交均直接推进原分支。实际逐提交receipt与source pin验证在`exports/quota-window-20261013/cloud-local-divergence/git-sync/COMMIT-RECEIPT.json`，不再以压缩包代替root Git结果。完成时Git工作区仅原三个dirty文档；不把这轮集成当作完整App、candidate Notes、C1、七形态或GPU发行验收。

- 窗口恢复提交`97a8a332a88bd997896bb223b0cd6bad8f9f0460`：真实sampler源码Swift5 Release叶编译及15项synthetic断言通过，WindowTracker实际源码语法解析通过，无真实AX/UI调用；完整App typecheck和交互验收没有执行。
- cloud Core/App实验批次：同步已审查的`WORLD_SMALL_QP_192_FALLBACK_EXPERIMENT`两Core叶和Donut certified/raw与mixed fallback App叶，三份原XCTest源进入工程。均显式默认关闭，streamed75M/600k/300k/10k/4 attempts及world+UV证书不放松；未新增Treble全正乘子直接接受分支。两个gas profile及Core/App capability guard明确禁止混入这些实验flag，七份历史profile原样。
- 实验来源：[World120/192 packet](<redacted-private-drive-link>)，47884B/SHA256`5516fed215f539514d36803bcc810d3a52343bb00232adccca58719965501e4f`；[Donut128 r2 packet](<redacted-private-drive-link>)，4481260B/SHA256`2fa10512ee006f31b79edcdce198151b48dd2712d749126d666ff9e55724ef96`。本轮fresh readback匹配，精确前像匹配当前Root；当前Root实验组合并未重跑physical/native/GPU，也没有沿用cloud子集source identity冒称root整体身份。
- 后续产物收据必须绑定实际嵌入的`toolchainPinsJSON.profileId`、Core/App source/profile配对及capability状态，不能仅凭`profileIdentifier`文本。历史daily标签可能产品化而实际capability仍关闭。本轮只提交源码，未生成或验收App产物。

- 从旧9e9428f旁支补回唯一丢失的窗口身份确认功能，窄改`WindowTracker.refresh`，新增MinimizedWindowSampler及纯synthetic测试；AppDelegate和现有ObstacleSnapshot事件消费不改。仅在完整CG/AX身份唯一、权限已有且known/offscreen匹配时确认最小化；未知/歧义/权限不足走原retained/unconfirmed/closed路径。AX读取异步运行，不请求授权、不操作UI。完整App lifecycle测试仍待native；本轮只运行synthetic helper并解析tracker。
- Core terminal endpoint-scan优化已随`6ad6a92`进入四个条件分支及真实gas产品消费路径，无需重新覆盖SoftBalloon。最终r22-r2证据为31真实pose、356差分、57caller、41负例、baseline/candidate public18与1921状态对照；历史工具计时的14.9%差异只适用于其harness，未称产品FPS或shipping收益。World2 SparseRefactor与当前gas产品无运行收益关系。

- 第二批提交`cf4cfddcf190bd9b9a15be7f7cef101e0af4cec5`，第三批打包提交`407f722d39d2402389eb299d4eb565a025e9485a`，均直接位于当前checkout。
- SparseRefactor v2独立实验批次：两个World2叶精确采用已审查postimage，五份原测试精确复制，保留13组successor World delta。`sparseNumericRefactorEnabled=false`，observer=nil，普通DAILY不构造World2；无新App开关或性能收益声明。原21门是历史执行范围，本次移植未获得新的native21门通过。
- 实验修改后重算Core/App/manifest source identity；九份profile与activation/mechanical=false保持。`scripts/dev/refresh_nc7_source_identity.py`仅按现有manifest及显式新增Source/Test叶更新身份，支持`--check`核对，不扫描exports/缓存/用户数据、不授予激活。本工具使后续小批同步能在同一checkout维护一致身份。

- 打包防错批次：实际通用builder使用plist bundle身份签名，精确预检/复制mesh、AppIcon、菜单栏资源，验证source→bundle字节一致，并记录release input digest和source tree state。通用builder在编译前拒绝专用DAILY source profile，避免把新DAILY源码装进root普通bundle。该拒绝不改变独立source compile计划；完整产品打包仍待正确专用入口/native验收。
- gas冻结包已保存至[Drive 11UaJy2I3xUS9kItX7QeuQ90oSr4nRAl-](<redacted-private-drive-link>)，原任务远端逐字节读回532文件通过。来源本机冻结project，不等待或重做上传。

- 第一批提交`6ad6a921939a472f5ee0bc456aab2312524b5d7f`：完整cf9d联合源直接安装在现有checkout，437叶一致。
- 第二批安装冻结gas后继`91973a7cec420647015719e8069e37dc88e49227c2361fb5f61aa9e7da4cb1b6`：ordinary fresh/zero/reset/resume routing、严格cold envelope诊断和实际DAILY Release产品/测试profile，共19个差异叶、448个完整project叶，445非生成pins与三份生成身份一致。它吸收了已审查ordinary/cold依赖，未接入仍在实施的hole Swift adapter。
- 产品profile以`BALLOONSPACE_BUILD_PROFILE=nc7-ordinary1x-gas-product`显式选择；无变量仍不启用。完整actual main/Core/MeshKit/World2/App Release声明进入工程，Core/App source/profile配对及五family catalog生效。原包版本和namespace保持，hole、新numerical fix及七family shipping仍拒绝/未接受。
- 继承并核对47个native profile/compiler/manifest/syntax检查、25个真实Swift lifecycle断言及8个closure检查，不能替代尚未执行的完整module compile/link、18项physical cold XCTest、Notes候选native/GPU或七shape发行门。

按需求方要求在当前主checkout分批提交实际源码。基点为`f04659ef0478252c3b70817821f16287c2f2aecb`，分支`codex/v2-c2-g-integration-2026-09-27`；不新建长期分叉，不重写历史。原有`.gitignore`、`PROJECT_MAP.md`、`PROJECT_STATUS.md`未提交修改保持原样。编译产物、视频、缓存、压缩包及大原始日志不进入Git。

第一批实际安装完整World91+Notes联合源，source identity为`cf9d713d280f4b1137e7f70006eb860ddff782786c4d91c9eb4f26316c475e90`，434个非生成pin、3个生成叶，437叶逐项精确匹配。父源为World91 `ab906a248634beba6b5c9030f00117a3e3987fcb03754f9087620594abeb26dd`与Notes生产后继`8b4d644434593492135ad0a14ec4a4fd2c79e7d39b9754a0758ff8b16445c953`。定稿既有资源字节不变，新添的是已认证NC7 catalog及五family JSON；工程范围外的root脚本、图标、packaging配置保留。具体before/after映射保存在`exports/quota-window-20261013/cloud-local-divergence/git-sync/BATCH1-INSTALL.json`。

默认普通构建继续既有backend选择。selected、projection、signed predictor及Notes固定gain仍受原profile/编译条件控制。联合源具备可重算的Core/App/packaging身份和七份历史控制/fixture声明，尚不等于已接受shipping profile或生产激活。后续ordinary/cold/gas profile、打包防错及默认关闭SparseRefactor按依赖单独提交，不能把测试子集结果改称完整产品通过。

恢复入口：[当前handoff](<redacted-private-drive-link>)、[当前inventory](<redacted-private-drive-link>)。本轮基于r35及其后明确用户更正。原World91 reviewed packet为[1wGdoRCxvcs2_NT6Tb1BtGbmwRcgtpxNM](<redacted-private-drive-link>)，6421700B，SHA256`3457c55b10ed4ba71fc34f8131a1682e3d0575ba1bdd0741802733535dfb6053`。

已知接受边界：Donut最新物理/App128通过，129仍在growthBudget修复调度；Treble120第二QP虽全正乘子，精确原始解异常巨大，不能仅新增完成分支就接受。两条cloud修复保持实验身份，本批未擅自合入。Notes原生主任务已经结束：旧资产对照1920帧物理/GPU/轨迹/视频通过，候选Core因actual critical pressure停止，候选没有native验收。证据[1NXTh8UZBxT72gL9tVA3qel6VDsiH2b7w](<redacted-private-drive-link>)，53223831B，SHA256`76bbbe80f28bc7a006b2a3c61f2bc9083b3ff7edb34e420421fa70b40988c348`。C1 flow仅获静态视觉批准，动态测试待验；本轮不替换定稿资产。

gas-product-profile任务只写其isolated project，hole-product-ownership只写其Swift adapter产物；当前checkout安装及Git index由本同步任务负责。适用纯source/patch检查通过后才提交；正常离屏编译按真实resource与native任务所有权调度，不宣称未经执行的native通过。后续同一task持续同步实际已冻结源，不再以重复孤立压缩包代替项目集成。
