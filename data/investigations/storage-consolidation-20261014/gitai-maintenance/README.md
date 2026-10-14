# GitAI历史blob的保值COW整理：2026-10-14

已完成4,209个精确重复blob的APFS copy-on-write替换。所有原路径、原始字节和目标文件元数据保留；未退休任何工作日志根、checkpoint、INITIAL、marker、rewrite记录、注册工作树或Git对象。此为存储保值核验，不是产品、GitAI运行时或发布验收。

## 授权、范围和身份

协调者转交的直接用户授权为：「如果已确认仍有价值的数据不会被不可逆破坏，且动作可追溯，那我批准你直接进行Git/GitAI 的历史对象整理。」协调者在核验clone能力和精确计划后批准执行。唯一GitAI mutation owner为本任务；主Git对象维护由另一个owner完成，文件集合分离。

最终计划SHA-256为`d20de9548d4ef228c567273a731a0e86e65feb74b6efcd186b430507b028ed4b`。限定集合是`.git/ai/worktrees/`中不属于33个当前Git administrative ID的namespace，且日志名为`old-<40hex>`、归档时间为已过24小时的合法Unix秒数。420个归档marker的hash与元数据冻结在计划中，并在执行前复核。主working_logs、注册namespace、符号链接、hardlink、格式未知或特殊flag文件均不纳入替换。

计划有3,565个重复组，4,209个目标路径，逻辑重复内容244,492,716bytes（233.17MiB）。每个canonical和目标payload均散列核对64hex文件名；不解释prompt、checkpoint、INITIAL、rewrite或transcript内容，也不跟随外部引用。

执行脚本[cow_dedup.py](cow_dedup.py) SHA-256为`8d042176d6091a49f12a019261375141f890de2810a6a9e71baae7341c0055a7`。完整复核脚本[verify_cow.py](verify_cow.py) SHA-256为`50f3b0efe29d28c6dca10a9183247017d1d1bc5ef2d1aa578bfc89fce687e416`。源码、紧凑摘要和恢复说明进入Git；完整计划、逐路径hash/元数据和原始journal留在本目录的ignored evidence中，未stage/commit或建立SwiftPM任务缓存。

## 文件操作与核验结果

原生`fclonefileat`保留独立inode和后续写入独立性；`fcopyfile(COPYFILE_METADATA)`复制目标的mode、uid/gid、mtime、flags、ACL和xattrs，另用Darwin`fgetattrlist/fsetattrlist(ATTR_CMN_CRTIME)`精确保留creation time至nanosecond。小型fixture验证目标元数据、独立写入和`RENAME_SWAP`保留原inode。

初次执行在第一项原子交换前因historical birthtime差173µs而停止，0个GitAI文件改变、0条intent。原始空journal、diagnostic及attempt-01回执保留；修复后以相同路径集合重新生成最终计划，增强fixture和实际第一对blob都通过。未绕过元数据失败。

执行在`2026-10-14T07:47:33.056497Z`写第一条intent，`07:47:46.536039Z`完成。每项先核验FD/path身份、hash和metadata，fsync intent，再以directory-FD相对的`RENAME_SWAP`原子交换。原target暂存保留至两侧hash/元数据、原inode和新文件fsync核验完成，再fsync complete，最后退休已被两个原路径完整代表的冗余原文件。失败/中断时原文件不会被自动删除，未完成项有明确暂存路径。

完整执行有12,627条journal记录：4,209 intent、4,209 complete、4,209 redundant_original_retired。所有API返回成功。完整post核验通过：

| 核验 | 结果 |
|---|---:|
| canonical payload SHA与源身份 | 3,565/3,565 |
| 目标payload SHA、独立inode和完整目标metadata | 4,209/4,209 |
| 全体blob路径及basic metadata集合 | 32,337/32,337一致 |
| 全体control的字节SHA、路径及basic metadata集合 | 4,741/4,741一致 |
| 未解决intent或暂存原件 | 0 |
| scoped GitAI open handles，执行前 | 0 |

[verification-summary.json](verification-summary.json)记录全量复核。完整control前后文件SHA均为`e31307629821758ff21d5e1f62de433ed5c8d58831a51683029dc876029b4d6b`；完整blob路径CSV前后SHA均为`631c590b2e79d5e78ae65c35ee492c3d367add00a8bec6d3a9566dd5897442d7`。journal SHA为`4d77d523d121c0aa15f64b6ad0c442aab1da68cbcbd02856661c19b74ed0594a`。完整hash入口为ignored `receipt-hashes.json`。

独立6 Luna审阅验证全部journal顺序/集合和20个确定性目标样本，内容与完整目标metadata均通过，最终无未解决问题：[independent-review.md](independent-review.md)。历史审阅问题及修复有原始回执，并未抹除失败证据。

## 空间口径与剩余边界

APFS原生clone成功证明本批副本共享源extent，继续保有私有写入语义。执行窗口可用空间从29,122,191,360增至29,357,068,288bytes（观察差+234,876,928bytes）。同机其他任务和主Git pack并行，既有APFS共享/snapshot也未穷尽盘点，因此**可归因的实际物理回收量为unknown**；233.17MiB是本批逻辑重复池上界，不能把`du`或这个free-space差当成精确回收。每个阶段都高于10GiB余量。

2,509,352,410bytes的主working_logs `74262c55adc76cdf6784121e9a0f834c40e51fee`仍对应注册baseline工作树HEAD，且无归档marker；已原位保留。先前fixed19和94根supplement保全不是当前完整GitAI服务备份，94根只有3根实际materialized restore，Drive上传也记为9/11部分完成；本任务没有据此退休原件或宣称冷恢复已经覆盖当前全体。

[upstream-schema.md](upstream-schema.md)核对官方v1.4.9及固定commit比较实现：这是自定义raw SHA256 blob store，普通Git pack不适用，writer能重写同名文件，不能使用hardlinks。安装的`1.4.49-trip`精确fork源码/运行行为仍未认证。COW保留普通文件原路径、内容、metadata和独立写入合同，不依赖上游版本的GC期限。没有调用GitAI、解除全局daemon锁、停止/改配服务或调查其他项目。

## 恢复与证据入口

完成后的原路径本身保有全部字节和元数据，无需reader解压或调整引用。冗余文件只改变物理表示，旧inode/ctime记入完整计划和journal；不能宣称原inode可恢复。中断时执行`python3 data/investigations/storage-consolidation-20261014/gitai-maintenance/cow_dedup.py reconcile`只报告各intent对应的live/staging路径、hash和metadata，不自动覆盖或删除。核对intent的before身份与两侧内容后才能决定交换回去；现有记录为0未解决。

完整raw receipts：`plan.json`、`apply-journal.jsonl`、`post-content-verification.jsonl`、`controls-before.json`/`controls-after.json`、`all-blob-paths-before.csv`/`all-blob-paths-after.csv`、`safe-marker-references.json`、`input-identity-final.json`、`receipt-hashes.json`、attempt-01及capability/diagnostic fixtures。603个`.committed_as`安全40hex ID及marker SHA交主Gitowner保全，全部在主Git对象inventory中存在；不解释包含prompt的其他控制文件。

任务结束已运行`python3 scripts/dev/storage_check.py`；[原始结果](storage-check.json)为`ok:true`、`issues:[]`，未进行自动清理、Git pruning或history rewrite。
