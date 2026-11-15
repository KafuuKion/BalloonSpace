# C/D工作树退役脚本

脚本默认只读并输出JSON计划；它使用现有两份工作树清单核对40棵实体、28条无实体登记、HEAD、工作区状态、顶层inode/mtime/size和嵌套关系。计划时只观察进程；执行时必须能再次完成`ps`及`lsof`只读查询且没有目标工作树上的实际构建或运行写者；编辑器与索引的只读句柄记录为观察，不作为阻止退役的理由。进程和打开文件查询仍受系统权限与可见范围约束。

```bash
python3 data/investigations/project-cleanup-audit-20261115/execution/worktree-retirement/retire_worktrees.py > /tmp/balloon-worktree-retirement-plan.json
```

执行前先确认本专题根目录的`PRESERVATION-GATES.json`中`source_1517_verified`与`historical_experiments_preserved`均为JSON true，并检查最新计划。以下命令仅供前置条件满足后使用；本次编写没有执行：

```bash
python3 data/investigations/project-cleanup-audit-20261115/execution/worktree-retirement/retire_worktrees.py --execute --plan-file /tmp/balloon-worktree-retirement-plan.json
```

执行时先逐树保存HEAD、gitfile、dirty清单与顶层metadata，并把28条失效登记和39棵关联树的Git管理目录复制到目标下作为管理收据。六棵已搬迁的Codex树先精确`git worktree repair`，每棵通过macOS `renamex_np(RENAME_EXCL)`将除`.git`外的顶层项目载荷原子迁入`__deprecated/project-cleanup-20261115/worktree-retirement/payloads/`，然后仅对只剩`.git`的薄壳使用`git worktree remove --force`。所有附属树退役后，独立candidate主树源码载荷和`.git`库分开迁入回收目录；patch-readback先移载荷并移除薄壳，其bare库整体迁入。最后核对失效登记集合，使用Git prune收口。

每次迁移核对相同设备、inode、模式、mtime和size，使用无覆盖原子rename；日志逐项落`journal.jsonl`并fsync。工作区dirty状态比对是路径和状态摘要，不是全文件内容哈希，必要源码和输入须事先在保全门中完成。需保证同一文件系统；跨卷、目标已存在、计划过时、进程查询不可用或目标上仍有实际构建/运行写者时停止。中途中断后停止并人工检查日志与实际目录，不支持自动重跑或清理。

该脚本需对Gemini、Codex外部目录及主库`.git`拥有写权限，受当前沙盒限制，执行时需合法提权或由用户在自身终端运行。不要绕过系统权限、用`rm -rf`代替Git生命周期、删除大型数据或清空回收站。目录移动不释放物理空间。脚本不处理主树以外的其他待清理专题。
