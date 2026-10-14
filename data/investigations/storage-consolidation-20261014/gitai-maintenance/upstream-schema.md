# GitAI本地working log上游格式与维护边界

调查时间：2026-10-14。范围仅为BalloonSpace的GitAI工作日志与工作树对应关系。除本报告外未修改项目文件，未调用GitAI、daemon、gc、prune或pack，未检查无关项目或全局服务资料。

## 来源身份与限制

- 主要实现比较基线为官方仓库commit `0670e7ef27590af0e8ff5409267f3f4b09b8fcb4`，其2026-09-09提交把Cargo版本改为`1.7.6`。[提交原件](https://github.com/git-ai-project/git-ai/commit/0670e7ef27590af0e8ff5409267f3f4b09b8fcb4)、[patch身份](https://github.com/git-ai-project/git-ai/commit/0670e7ef27590af0e8ff5409267f3f4b09b8fcb4.patch)。下文实现链接固定到该commit。
- 历史交叉比较为官方`v1.4.9`，发布页指向`ef8bc31`。[官方发布](https://github.com/git-ai-project/git-ai/releases/tag/v1.4.9)。它不是本机定制`1.4.49-trip`的身份。
- 本次直接查询`v1.4.49`发布页和raw源码ref未取得有效源码；不能据此证明该fork不存在，也不能确认其读写、保留期限、构建模式或维护命令与公开上游相同。安装版本由父任务提供，未另行执行本机GitAI确认。
- 官方说明把提交前working log与提交后attribution notes分开。[工作原理](https://usegitai.com/docs/get-started/how-git-ai-works)。公开文档可能跨版本；实现细节以下述固定源码为准。

## 路径和文件格式

| 项目 | 固定上游实现 |
|---|---|
| 主工作树 | common Git目录下`ai/working_logs/<base_commit>/`；未提交仓库可以使用`initial`这种非SHA基线。 |
| linked worktree | `.git/ai/worktrees/<administrative-worktree-relative-ID>/working_logs/<base_commit>/`。ID来自Git的worktree管理目录相对路径，异常路径有basename fallback；不是磁盘checkout路径哈希，也不是commit ID。 |
| `checkpoints.jsonl` | 一行一个JSON checkpoint。`checkpoint/1.0.0`记录kind、diff、author、entries、timestamp、agent信息、统计及可选版本/trace；entry含repo相对file、`blob_sha`、字符/行归属。 |
| `INITIAL` | JSON基线，含files、prompts、file_blobs及可选humans、sessions；`file_blobs`把文件映射到同一log的blob快照。 |
| `blobs/<64hex>` | SHA-256直接散列内容字节；文件本体是原始UTF-8文本，没有Git blob头、Git loose-object压缩或pack索引。 |
| `old-<base_commit>/.archived_at` | 已消费日志的归档标识；marker为Unix秒数字文本。 |

路径映射见[repository.rs#L1946](https://github.com/git-ai-project/git-ai/blob/0670e7ef27590af0e8ff5409267f3f4b09b8fcb4/src/git/repository.rs#L1946)；checkpoint schema见[working_log.rs#L8](https://github.com/git-ai-project/git-ai/blob/0670e7ef27590af0e8ff5409267f3f4b09b8fcb4/src/authorship/working_log.rs#L8)。`INITIAL`和blob持久化见[repo_storage.rs#L18](https://github.com/git-ai-project/git-ai/blob/0670e7ef27590af0e8ff5409267f3f4b09b8fcb4/src/git/repo_storage.rs#L18)、[v1.4.9存储比较#L269](https://github.com/git-ai-project/git-ai/blob/v1.4.9/src/git/repo_storage.rs#L269)。表中格式是这些公开实现的结论，尚不是本机fork的完整schema认证。

## 读写与原生维护

Checkpoint执行按resolved base_commit选择log，先读取旧checkpoint，再保存文件快照。实际快照writer每次对`blobs/<sha>`执行普通`fs::write`，没有exists检查或immutable标记；字符归属与前一快照比较时reader按完整blob路径读取文本，部分错误路径回退空内容。[checkpoint执行与快照writer#L259](https://github.com/git-ai-project/git-ai/blob/0670e7ef27590af0e8ff5409267f3f4b09b8fcb4/src/daemon/checkpoint.rs#L259)、[reader#L655](https://github.com/git-ai-project/git-ai/blob/0670e7ef27590af0e8ff5409267f3f4b09b8fcb4/src/daemon/checkpoint.rs#L655)。所读实现没有依赖inode或link count。

JSONL不是物理append-only：append会读集合、清除同一文件旧checkpoint的字符级归属，再重写全文件。当前实现读取大于1GiB的JSONL时也会删除并重建空文件，因此函数名为read不保证只读。`INITIAL`另用JSON写入，blob按路径读回。[JSONL读写及大小处理#L429](https://github.com/git-ai-project/git-ai/blob/0670e7ef27590af0e8ff5409267f3f4b09b8fcb4/src/git/repo_storage.rs#L429)。调查应直接解析文件，不能用未经核实的GitAI显示命令代替只读检查。

原生消费操作把log改名为`old-<sha>`并写marker；同名old目录会先删除。公开`v1.4.9`已有相同机制：release构建在此流程按7天保留期删除old目录，无marker按已过期处理；debug构建不自动调用这段清理。[v1.4.9归档/保留#L106](https://github.com/git-ai-project/git-ai/blob/v1.4.9/src/git/repo_storage.rs#L106)。该机制只覆盖old目录，不以所有普通SHA目录年龄判定退休。

所核读CLI dispatch没有working-log pack/prune独立命令；当前checkpoint走daemon请求。[命令dispatch#L122](https://github.com/git-ai-project/git-ai/blob/0670e7ef27590af0e8ff5409267f3f4b09b8fcb4/src/commands/git_ai_handlers.rs#L122)。这是所检版本的发现边界，不宣称所有fork都没有额外命令。

## Commit与工作树依赖

Post-commit按旧base读取log，写新commit的authorship note，并把未提交归属与对应文件内容写入新commit基线的`INITIAL`，然后退休旧log。[post_commit.rs#L800](https://github.com/git-ai-project/git-ai/blob/0670e7ef27590af0e8ff5409267f3f4b09b8fcb4/src/authorship/post_commit.rs#L800)。VirtualAttributions直接消费基线的INITIAL、checkpoints及blob引用，缺失blob有回退默认内容的分支。[virtual_attribution.rs#L548](https://github.com/git-ai-project/git-ai/blob/0670e7ef27590af0e8ff5409267f3f4b09b8fcb4/src/authorship/virtual_attribution.rs#L548)。成功退出不能代替引用完整性认证。

Backward reset用old_tip/new_tip之间的commit notes与Git tree内容重建新基线；处理可能晚于用户后续写入，因此实现明确保留已经到达的新checkpoint。[rewrite_reset.rs#L14](https://github.com/git-ai-project/git-ai/blob/0670e7ef27590af0e8ff5409267f3f4b09b8fcb4/src/authorship/rewrite_reset.rs#L14)。这证明commit tree/notes与working-log快照有不同依赖，不证明任意非HEAD目录都可清理；需要匹配每个注册工作树及待处理事件。所核读消费者按普通base目录查找，未发现把`old-*`作为正常基线读回的路径，未作全仓库穷尽证明。

Git-notes backend经`git fast-import`写真正的Git blob/tree/commit至`refs/notes/ai`。[refs.rs#L429](https://github.com/git-ai-project/git-ai/blob/0670e7ef27590af0e8ff5409267f3f4b09b8fcb4/src/git/refs.rs#L429)。较新上游另有HTTP backend，不能只备份notes ref就宣称全部attribution备份完成。[notes_api.rs#L18](https://github.com/git-ai-project/git-ai/blob/0670e7ef27590af0e8ff5409267f3f4b09b8fcb4/src/git/notes_api.rs#L18)。本次没有查询本机backend或全局数据库。

## 对本次维护的推论

1. `working_logs/*/blobs`是自定义内容寻址文件存储。Git object packing不直接收紧这些文件；把blob原位改为xz、迁入Git objects或删去被认为重复的路径会破坏所读reader合同。所检实现没有相应压缩/pack reader。
2. 内容寻址名称不保证文件不可变。普通writer可能截断/重写现有文件，故硬链接会引入写入别名。保持独立inode和原始路径的APFS COW clone在机制上更接近原合同，但本报告没有认证clone操作、本机fork或并发替换；必须另验内容、元数据、写入独立性及原子替换窗口。
3. 退休整根log须先保全JSONL、INITIAL、全部被引用快照、目录名/工作树映射和commit身份。当前工作树HEAD对应log、未归档普通SHA目录与身份未知namespace保留。上游保留策略不能自动转化为本项目删除授权。
4. 确认已经退休的old日志可作为离线冷归档候选，仍须遵守项目`xz -9`、inventory/hash验证和完整恢复测试，再讨论原件退役。本报告没有为任何本机目录完成这些前置条件。

## 验证与剩余门

`python3 scripts/dev/storage_check.py`完成后复核在`2026-10-14T07:37:06Z`返回`ok: true`、`issues: []`。可用空间`20,896,571,392`bytes(约19.46GiB)，高于10GiB；117个当前入口链接无broken，root build/output无孤立项，staged新增为0，归档无未索引项。本报告不把空间变化归因于维护，也不声明回收量。

剩余门：取得`1.4.49-trip`精确源码/补丁身份或相应文件操作证据；父任务的本机引用盘点、registered-worktree和活跃写入状态判断；COW实作/物理回收量验证；任何退休候选的独立恢复认证。本报告只提供公开实现比较与风险依据，没有实施GitAI存储维护。
