# 源码与恢复入口

## 当前状态
**已发现实际构建恢复缺口**：原Package.swift引用缺失的packaging/liquid/build-profile.json；World2/Orientation对象构建步骤亦待补。详见 BUILD-RECOVERY-GAPS.md，不能称包内当前入口已可独立构建。
用户已亲自提供完整stage源包，云端已从用户附件安全解包并逐核1709文件哈希；**不能把163 Core或31叶union当完整App**。用户可从本机repo直接取现成源包与本说明一起转交，不需要Dot工具；本方不会换owner/路径重试被拒的同payload。

本机源包：`data/tmp/test-data/r16-union-20261029/hotfix/BalloonSpace-stage-handoff-20261030.tar.gz`，SHA256 `6ad4ef161c4f36a455a7f364f1f0997fd2bc77bab632ba9f64a5f71cc309f9f3`。46,015,060字节，已核1709manifest成员，顶层`handoff/`；含`HANDOFF.md`、`SOURCE-MANIFEST.json`、`build-recipe/`以及HEAD+本批31叶、必要资源/argv及指定用户需求文件，无用户CP。该原stage的base是 `f76b666b32473c43b72248cb4da118aeb14481ed` 加当时31暂存源叶；00:32本机已提交 `2e929372f0067f2fbe210bafdd84fd3292d93856`，tree `81feb1621466dcf3c3f6c7ec4b11f80abee540e7`，本机已核31源码与原stage逐SHA一致，版本plist补充字节待输入；不能把原stage本身说成该commit完整精确归档。独立干净重建未验。

**163是本lane可移植物理编译清单，不是当前native总源数要求。** 本机还保留R23 `MaterialCurveJSON`、`MaterialCurveEditorDraft`、`MonotoneMaterialCurve`三个纯库叶。不能按云端163裁剪本机源；所有未列union叶须保留，以完整本机快照为准。

## 已封存的可核材料
- `source/cloud-core-current/`：实际 union 163 Core Swift 源，只有 PhysicsWorld 被已冻结 closing hotfix 替换。`CLOUD-CORE-SOURCE-MAP.json` 给出来源和逐叶 hash；这不是猜测的新混合 App donor。
- `source/cloud-native-support/`：真实 OrientationEnvironment C/header/modulemap。
- `evidence/cloud-Core-union-compile-argv.json` / `cloud-Core-union-link-argv.json`：原环境完整已执行参数供复现参考。包含原机绝对路径，不能原样在新机运行，也不是可安装软件授权。
- Core union 已构建 163 ABI；closing hotfix 在原环境仅重编 World 并 relink，本机1.5.12/build38完整构建已有实际回执，但独立干净重建未验。

## 最小退场失败复现
`repro/` 内含：实际539checkpoint、原tail-main.swift、InputRouter及Support适配、ConnectionInteractionRequest、基线失败/修复日志、检查结果、已看过的连图/短视频、全部所需场景几何与最小设置/窗口输入。无当前用户私人存档；`simulation-settings.json` 从已有测试fixture只保实际PhysicsSettings，unused worldState置空，真正模拟状态由539checkpoint提供，见INPUT-PROVENANCE。

1. 在接收环境用最终源树/原始相同编译 defines 构建 `BalloonCore`。macOS 用实际 Apple SDK/CryptoKit；Linux 用匹配 Swift6.4 及其官方 swift-crypto/CryptoKit 构建依赖。原机器没有附带可移植的 SDK/已安装二进制；安装/运行由接收环境本身权限决定。
2. 运行 `python3 repro/prepare_tail.py --output /tmp/balloonspace-external-retirement-repro`，生成只改路径的main.swift和所需编译输入清单。该移植适配已静态检查，**尚未在全新外部环境执行**。
3. 与打印的三个源文件及对应 BalloonCore module/library 编译；运行参数为包内 custom-generated.balloonmesh。原始完整 argv 保留作defines和link参考，路径按接收环境重定位。
4. 修复版本预期至600并正常结束；基线World需反向应用精确 `evidence/PhysicsWorld.patch`，预期554后同body5/phase/reason失败。不要覆盖当前修复源测试基线；使用独立输出/工作副本。
5. 输出默认tmp。保有用结果/必要最小失败输入，按用户测试生命周期和清理规则收尾。

这不是完整App交互/可见性能测试，也不声称新环境已经通过。不得为了沿用旧测试把绝对路径、缓存、样本数或资源调度变成用户约束。

## 原始恢复来源（补充溯源，不作为唯一接手依赖）
- union：Drive `19sU2K2g6tDcWYTrB-UcnmwSX2iN59RJN`，1,640,976字节，SHA256 `3a282f861ea05f66864837b5993bc986a9a8abb945cc5a593402157352bd3bfb`。
- World closing fix：Drive `1SJc4MVyJWuGBg6-3rlcizc-ex_7uGij9`，523,167字节，SHA256 `7167a9acf89fc58dc2f66bfb8121f59237ace60b75ebd381e03197d9d458329b`，fresh整体/10成员已由协调者核验。


## 本机完整源包中的用户原件
- `handoff/docs/requirements/source/BalloonBoard-requirements-v1-2026-09-14.docx`
- `handoff/docs/requirements/BalloonBoard-requirements-v1.md`
- `handoff/docs/requirements-open-questions.md`
- `handoff/docs/requirements/input-interaction-long-term-2026-10-14.md`

云端现已实际全文读取原DOCX文本、v1 Markdown和Q1–87，见 requirements/ORIGINAL-REQUIREMENTS-INDEX.md。旧原件与最新用户覆盖关系一起看，原文内助手建议不能自动升为用户约束。

## notes-only 合成本地包的区别
本说明的cloud-core/repro路径指云端准备工作树；**30KB notes-only传输不含这些源码或测试字节**。本机本地成套包以`source/`内46MB完整stage为源，另纳入现成本机hotfix zip（SHA7167…，523167字节）作为最小539复现证据。没有附入的cloud辅助材料不宣称已包含。接手主路径是原包`handoff/HANDOFF.md`与`build-recipe/`，不是云端绝对路径。

## 用户亲自提供的源输入
消息 Sentinel_96682d8c86708191ab649e8b4def6c77；原三分片 Library IDs：libfile_d0a477a49e188191ba19d3c15b41d1d2、libfile_88ff0a5053e48191bbc0c4082640aaff、libfile_6388185c0ae88191abca46294024a1a3。拼出原 stage tar SHA与本机一致；没有重试被拒的agent源上传。当前本地读回 /tmp/balloonspace-native-stage-readback/handoff。最终完整交接包将包含原stage本体，不要求接收者能访问这些Library ID。

## 当前恢复与最后身份链
本机配置v2实际存在，可由唯一owner装配并核；云端未取得字节不阻本地交接。原stage只是上述旧base/源叶快照，不把它重标成新commit完整归档。

第一轮实际HEAD已为 `dd249e94dda60e103bb8ffed643163961dca45b5`，原 `2e929372f0067f2fbe210bafdd84fd3292d93856` 的映射在 `handover/git-cleanup-20261030T041459Z/ID-MAPPINGS.json`。最后已准Git128尚未执行，最终本地装配须同时纳入第一轮映射和第二轮实际映射/最终HEAD，不能预填或用映射冒数据备份。

部分高价值旧源码已可恢复冷存至 `data/archives/cold-source-20261030/README.md` 导航的 archive/member；先按索引恢复需要的小集合，不因原展开路径不存在就称数据已丢失，更不要求恢复整个旧实验环境。当前有效源、正式App和最小539复现保护范围保持。最终包的实际成员manifest决定交付内容，本notes-only增量不携源码本体。
