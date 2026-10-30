# GitAI历史日志完整冷保存（2026-10-14）

当前本地保全已完成：最大74262日志及其余六批历史命名空间均已按xz -9不透明保存，并完成真实逐文件恢复、独立正文SHA/完整Mac metadata/owner/private-inode/纳秒时间审阅。六批保存32,872个普通文件、1,900个目录、2,815,607,532逻辑字节，carrier合计404,607,328字节；最大carrier另为174,769,308字节。271个归档单元覆盖705个历史日志上下文，全部原始路径已通过独占同卷rename移入项目根deprecated，并有独立post-move PASS。最大原件及重建副本已由Root Stage12删除；其余12个明确边界已由Root于2026-10-14T17:43:41.200995Z完成Stage14删除，精确回执`data/investigations/storage-consolidation-20261014/root/release-conserved-gitai-six-stage14-20261014.completed.json`记录5,631,215,064逻辑字节。全局free由107,938,283,520升至110,752,866,304字节；+2,814,582,784字节是APFS共享和并行活动影响下的观察值，不与逻辑字节等同。此处的目录移动归因释放为0。

当前精确恢复映射见[historical-namespace-index](historical-namespace-index.json)，六批完成及独立凭据见`data/investigations/storage-consolidation-20261014/worktree-lifecycle/gitai-historical-batches/all-six-local-conservation-ready.json`。2026-10-14T17:31UTC元数据扫描`.git/ai`仅余2,693个普通文件、2,583,758逻辑字节；七个捕获时当前/reset上下文及共享控制保留。原生Git历史、分支、admin/index没有因这些命名空间移动而改写；本owner于17:29:10UTC解除本阶段Git写入冻结，后续正常文档/存储提交另行推进HEAD，不回写本冻结证明。

源路径为项目`.git/ai/working_logs/74262c55adc76cdf6784121e9a0f834c40e51fee`。此历史HEAD已无现存注册工作目录。该日志没有`.committed_as`或`.archived_at`标记，不能称为GitAI已消费或已提交的归档。保存范围包含INITIAL、CARRYOVER_CHECKPOINTS.jsonl、checkpoints.jsonl及1621个内容寻址blob，共1624个普通文件、2,509,352,410字节。保存过程只按字节处理正文，不解释prompt、外部逐字稿或配置，不跟随其他项目数据。

安装的GitAI1.4.49-trip没有经确认的单命名空间export/restore命令。当前两个存在的linked-worktree HEAD日志及当前HEAD reset上下文保留。此包采用文件系统冷保存及显式历史重载门禁；不得把这套门禁描述为GitAI自动兼容层。

## 完整恢复方法

保留`preserve_and_restore.py`、`recovery-recipes/`、归档和对应manifest。先比对capture-proof记录的manifest SHA及archive SHA，再验证recovery-recipes/scripts-manifest.json列出的helper SHA。归档生成完毕后，调用：

```bash
python3 data/archives/gitai-current-preservation-20261014/preserve_and_restore.py restore --destination ~/Documents/Dev/BalloonSpace/data/investigations/gitai-history-rehydrate-74262-new
```

目标必须是不存在的新项目data目录，其父目录须已建立。恢复会从tar.xz实际提取每个正文，验证所有SHA256、字节数、完整路径集合、mode、UID/GID、birthtime、mtime、flags、ACL、xattrs及逐项即时atime/mtime纳秒值，并确认新私有inode。源UID504/GID20必须可恢复；若新机器权限不能复原，保留原包并解决具体权限条件，不能改写原始metadata来伪造通过。

## 再使用历史HEAD前的门禁

在未来checkout/build历史74262 HEAD、重新使用相应历史worktree或执行可能读取它的`git-ai reset`之前，先按上述方法在新目录恢复并取得完整PASS。然后检查所有当前注册HEAD、目标历史日志路径及相关进程/文件句柄。只有原始`.git/ai/working_logs/74262...`路径不存在、没有冲突新日志、没有相关writer或当前消费者时，才可由已授权操作者将验证后的完整新目录同卷移回精确原路径。路径已有内容时停止，不覆盖、不合并。所有不透明控制文件及完整macOS metadata一起恢复；不得制造消费标记。

不运行GitAI GC、expiry、checkpoint或全局服务操作。历史Git提交仍保留在原生Git已保护的pack与工作树bundle中，这个包另行保留GitAI独有的日志及正文。文件系统移动不会即时释放磁盘块；最终只由父任务在用户批准的项目根`__deprecated/`边界内执行删除。

本次临时剩余空间门禁为用户批准的5GiB，加512MiB另行任务预留，即5.5GiB；项目常规10GiB门禁仍为会话外默认。

## 已执行的最大命名空间移动

移动时的源历史命名空间位于`__deprecated/storage-consolidation-20261014/gitai-cold-manual-gate/largest-74262/74262c55adc76cdf6784121e9a0f834c40e51fee`，移动时的实际恢复副本位于`__deprecated/storage-consolidation-20261014/gitai-restoration-tests/largest-74262/74262c55adc76cdf6784121e9a0f834c40e51fee`。两者都是父任务可审阅的明确边界，持久归档不在其中。当前Source全inode/device/nlink及正文/完整可恢复metadata与冻结manifest一致；同卷移动保留inode与字节。根目录ctime的原生rename变化和atime读取变化单独记录，未伪称不变。精确post-commit lock保持0字节和零打开句柄；此证据不宣称读取了全局队列或保证未来没有排队任务。

capture、真实restore、独立review、当前保护上下文before/after及move凭据在`data/investigations/storage-consolidation-20261014/worktree-lifecycle/gitai-preservation-74262/`。原始失败/拒绝版本明确保留，当前review指向执行的script SHA。完整历史重载门禁仍然适用，未来重载必须先从本持久包恢复，不能依赖deprecated目录。

## 最大命名空间的最终本地处置

父任务于2026-10-14T16:10:55.589Z完成Stage12，对已经完整归档/恢复/独立复核的最大历史命名空间原件及可复现恢复副本执行批准边界内删除。本topic的174,769,308字节持久carrier、完整manifest、recipes和全部独立凭据仍保留；旧`.git/ai/working_logs/74262...`路径已为空缺，未来历史使用仍须先显式完整重载。精确完成凭据：`data/investigations/storage-consolidation-20261014/root/release-conserved-gitai-forensic-stage12-20261014.completed.json`。

此包的异地Drive备份现已由独立云端回读验证为byte-identical multipart backup。完成索引为Drive ID `15zlaQC6IvkSiiYaywADtbRnBR4gtQJMS`，11,201字节，SHA256 `a5d76c502670bcda369efffbbccded2543d3bde4ee7a8a44f0d8d3327c8b4cee`；它绑定两段、原始manifest和完整重组SHA。云端验证通过part/manifest哈希与顺序、完整重组SHA、strict XZ、1625个tar成员、1624个payload成员及metadata wrapper。来源manifest中的历史inventory digest仍因序列化定义不完整而未独立复现，不声称该历史digest通过；新定义的canonical inventory由云端独立核验。早先自动审批拒绝与HTTP 413记录保持历史原样，见`data/investigations/storage-consolidation-20261014/report/drive-backup/gitai-upload-blocker-20261014.json`；它们不覆盖其后经精确授权完成并验证的multipart备份。常规工作树历史/metadata包的Drive备份仍是另一项。

## 六批历史单元的恢复与使用门禁

先在`historical-namespace-index.json`按原始路径、namespace ID或base/committed-as commit ID找到所属packet。它分别记录原始单元、归档member前缀、carrier字节数/SHA、manifest SHA和独立移动凭据。只从持久packet恢复，不能依赖deprecated原件或旧测试目录。对选中批次执行，例如：

```bash
python3 data/archives/gitai-current-preservation-20261014/restore_historical_packet.py --project-root ~/Documents/Dev/BalloonSpace --packet ~/Documents/Dev/BalloonSpace/data/archives/gitai-current-preservation-20261014/historical-remainder-001 --manifest-sha256 76a096fde9850d7b9ce5c7444a2870a9f96278b5822fed204031d0444657c1c0 --destination ~/Documents/Dev/BalloonSpace/data/investigations/gitai-history-rehydrate-batch001-new
```

目标必须全新，父目录已存在。其它批次使用索引中的精确packet与manifest SHA。wrapper验证外部manifest/program pin、全祖先no-follow FD及重读一致性，随后只调用冻结packet的archive-only恢复函数；不会调用capture、读取原Source或当前Git/GitAI registry。显式project-root支持恢复在重建的项目位置，frozen文件内容不变；正常10GiB余量要求、源UID504/GID20与Mac metadata复原能力仍需满足。最终wrapper SHA `3160949fed2f954dbbc94faf27578598722dbdcba8ee6c989a50ce0eceb4e2e2`通过独立静态复核及实际完整001恢复，证明在本Mac执行，不宣称在其它权限/文件系统上的runtime验收。

在未来使用匹配历史HEAD、重建历史worktree或执行可能读取该上下文的GitAI reset/replay前，先在新目录取得真实完整恢复PASS，验证原生Git对象可用，再检查当前消费者及目标原始路径无冲突。只有精确原始namespace不存在且无相关writer/current consumer时，由指定owner把对应完整恢复单元独占同卷移回原路径；已有内容时停止，不能覆盖、合并或制造消费标记。安装的1.4.49-trip未确认单namespace自动export/restore API；这是明确手动重载门禁。未消费的历史plain日志仍按原状态保存，不称为已消费。全局队列未检查，也不由零FD观察推断清空；七个保留上下文和所有共享锁/控制保持原状。

## 每类文件的保留与简化审阅

六个`values.tar.xz`和最大carrier是已验证的xz -9冷保存输入。原始packet的约49MB完整`manifest.json`是冻结程序、Root删除pin、完整metadata/路径/SHA复原所需的可读控制；本次明确保留，避免新增decoder facade、重复压缩或改变已验证接口。每包的plan/program/recipes保证单包可独立恢复，虽重复但体积小且属于必要恢复控制；pre-body gzip保存首次读前metadata，不能用后读状态替换。`capture-proof.json`、`preservation-proof.json`、独立凭据和当前索引是恢复/处置证明。所有carrier与完整forensic metadata stay ignored，不入普通源码提交；README与可复用恢复入口保留。

三次portable wrapper实际恢复的扩展测试图像经独立PASS后，仅可复现图像已移入`__deprecated/storage-consolidation-20261014/gitai-portable-restore-tests/`；正文与metadata从上述packet可完整重建，owner和独立凭据在任务`gitai-historical-batches`目录保留。005运行中断的21,318,508字节不完整carrier，经3,503个完整member及最后一个部分member前缀共239,549,089字节均与sealed005值一致的证明后，移入`gitai-interrupted-capture/005-attempt01/`。独有首次pre-body metadata、失败/中断journal、代码和小控制保留在任务attempt目录；不完整carrier本身不作为恢复输入。Root独占最终删除，并记录实际完成。

本包同时保留本地保全及已完成的Drive multipart异地备份；云端独立回读完成凭据为索引ID `15zlaQC6IvkSiiYaywADtbRnBR4gtQJMS`（SHA256 `a5d76c502670bcda369efffbbccded2543d3bde4ee7a8a44f0d8d3327c8b4cee`）。此前的自动审批拒绝、HTTP 413及原始inventory digest未复现的边界仍按历史记录保留；当前恢复映射见`data/investigations/storage-consolidation-20261014/archive-recovery-index.json`，仅本GitAI条目标记为已验证异地备份。

## 小型recipe bytecode历史

八个`__pycache__`目录的17个派生文件共644,484字节，含两个早期recipe版本cache。为避免把旧编译code误当作当前Source等同，本次将它们保守地作为不透明字节保存到`generated-recipe-bytecode-history.tar.xz`（xz -9，81,788字节，SHA256 `cf52d8ddac8584674eb6534e78d4ec7b48196fec2e91ad32ab27fa6c410a30f8`）；`generated-recipe-bytecode-history.json`完整保存原metadata与路径。已从该包实际复原17文件/8目录，并核对正文、完整Mac metadata、UID/GID、原始即时纳秒时间与新私有inode；Python bytecode没有执行。缓存目录已向Root释放作派生/可恢复内容，recipe `.py`及全部冻结control保留。

需要该旧code的取证字节时可运行：

```bash
PYTHONDONTWRITEBYTECODE=1 python3 data/archives/gitai-current-preservation-20261014/restore_generated_bytecode_history.py --destination ~/Documents/Dev/BalloonSpace/data/investigations/gitai-bytecode-history-new
```

目标必须是不存在的项目data目录、父目录已建立；本入口只读取carrier/metadata/已固定SHA的本地helper，不读取原缓存、Source Git或registry，不执行旧code。完整证明见任务`gitai-historical-batches/generated-bytecode-conservation-proof.json`和`generated-bytecode-portable-restoration-restoration-proof.json`；初始row-adapter失败没有改动源缓存，实际修正恢复已PASS。
