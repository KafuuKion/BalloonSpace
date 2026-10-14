# GitAI历史namespace本地保全完成：2026-10-14

六批271个单元覆盖705个历史日志上下文：32,872个普通文件、1,900个目录、2,815,607,532逻辑字节。xz -9 carrier合计404,607,328字节，全部完成真实全文件恢复、独立SHA/完整Mac metadata/UID/GID/private inode/纳秒时间检查，以及移动后的独立复核。原始单元和六个可复现恢复图像已通过独占同卷rename进入项目根deprecated；Root于17:43:41UTC完成Stage14，精确12边界原件+图像5,631,215,064逻辑字节已删除；完成凭据为任务`root/release-conserved-gitai-six-stage14-20261014.completed.json`。移动归因释放为0，不从全局free-space波动推导实际回收。

当前持久恢复入口是[data/archives/gitai-current-preservation-20261014/README.md](../../../../archives/gitai-current-preservation-20261014/README.md)。`all-six-local-conservation-ready.json`绑定六个carrier、manifest、原真实恢复和移动/独立凭据。完整原始路径、namespace、commit上下文、archive member及手动重载映射在持久包的`historical-namespace-index.json`。未来使用相关历史HEAD/worktree/GitAI reset前必须在新目录完整恢复并检查冲突，然后重载精确原namespace；没有自动GitAI archive/restore API或全局queue-clear声明。

| 批次 | 单元 | 原始普通文件字节 | xz carrier字节 |
|---|---:|---:|---:|
| 001 | 2 | 387,073,691 | 72,467,316 |
| 002 | 3 | 501,710,038 | 45,056,396 |
| 003 | 5 | 526,423,198 | 137,923,672 |
| 004 | 14 | 528,353,588 | 75,214,852 |
| 005 | 44 | 535,226,273 | 57,196,688 |
| 006 | 203 | 336,820,744 | 16,748,404 |

最大74262 namespace另已封存174,769,308字节carrier，其原件/重建副本由Root Stage12完成删除，未混入本表。全部七个捕获时当前/reset上下文、共享控制、零字节持久锁和原生Git历史/refs/admin/index保留。17:31完整metadata census记录`.git/ai`仅余2,693个普通文件/2,583,758逻辑字节。17:29:10UTC本owner解除阶段Git冻结；后续正常文档/存储提交可推进HEAD，与冻结保全证明分开。

005原运行中断的完整attempt控制及首次pre-body metadata保留在`attempts/`；新恢复捕获只重跑005–006，001–004未覆盖。21,318,508字节不完整carrier经3,503个完整member及最后部分member前缀共239,549,089字节与sealed005值一致的证明后，移入Root deprecated。独有816,514字节首次metadata原件仍保留，不能以重读后的atime替换。`interrupted-005-payload-subset-proof.json`和`interrupted-005-retirement-proof.json`绑定此处置。

002第一次move在两个rename之后停止；原journal完整保存，显式reconciliation验证已移动值/完整metadata/inode，再完成剩余单元和图像。v2仅允许最多三次已观察到atime变化且其它stat完全不变的metadata观察重试；所有原正文/完整metadata/ctime/CAS门禁保持。003/004及portable-v1独立checker的初始false FAIL按attempt保留，canonical当前review明确引用闭合凭据，不删除或默改旧结果。

最终portable wrapper SHA`3160949fed2f954dbbc94faf27578598722dbdcba8ee6c989a50ce0eceb4e2e2`通过静态复核与实际完整001恢复。三次真实测试图像各387,073,691字节均独立PASS，随后仅可复现图像移入Root deprecated；完整输入/命令/owner及独立凭据保留。辅助最终post-move独立凭据为`independent-review/auxiliary-retirement-current.json`，SHA`b20685af82f76d3e0125096a49a9b71ebe90154ad2c5e824be01caf8b2241c75`。

持久包中的约49MB raw manifests经逐类审阅仍为冻结恢复consumer与删除pin所需控制，明确保留；carrier已xz -9，plan/program/recipes保障单包独立恢复。没有新增decode facade或冗余payload备份。完整raw inventories保持ignored，小型当前入口与可复用recipe保留。

`storage-check-final.json`记录2026-10-14T17:33:13Z完整exit0/`ok=true`；仅七个管理方工作树生命周期warning，GitAI低于1GiB审阅线。复发预防的installed静态证明、Root九条精确叶子规则和writer修复在`../gitai-recurrence-proof/README.md`；没有runtime checkpoint/capture fixture，不能推广到所有linked checkout/自选输出目录。

GitAI敏感不透明载荷的可选Drive上传及相同重试被自动审批拒绝；没有remote payload，等待准确人类授权，不尝试其它路线。本地保全和已授权本地退役不受此可选异地备份阻塞影响。

八个archive recipe缓存目录另保守保存为81,788字节xz -9 bytecode history包，17文件644,484字节真实完整恢复PASS；从缓存读取/执行的runtime依赖已释放，所需Python source/固定control均保留。完整恢复入口、carrier SHA和原metadata在持久包README。
