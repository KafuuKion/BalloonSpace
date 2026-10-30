# 已批准 Git 清理执行包（等待最终独立验收）

范围仅为 scope.json：5 个旧数据/载体 blob、831 个对应无提交引用历史树，以及 134 个获批大数据 blob 的历史内容。其余全部 blob 内容与 OID 保留，包括普通代码和无引用的非目标对象。当前 HEAD、关联树/提交/ref 身份会改变。不是无差别 GC/prune，也不含尚未批准的 274 个候选。

## 用户运行前
- 这是本人明确执行的 Git 维护窗口；先让 Codex/GitAI/IDE/后台 Git 写入暂时静止。不是要求整个项目长期停工。文件清理和外部交接协调好，避免期间制造新 Git 状态。
- 使用项目主目录（真实 `.git`，非 linked worktree）和同磁盘全新空工作目录。需要暂时容纳完整替换 Git 对象库；收口后旧事务副本明确删除，不长期保留全部旧历史。
- 不使用 sudo、不更改权限、不安装软件。原 hooks/config 不改。仅隔离构造的替换库命令关闭 hooks/fsmonitor，防止复制来的 hook 写真实 GitAI；原库仅必要只读。若实际存在必须执行的安全/审计 hook，先告知执行 owner，不以此脚本绕过。
- 已存在的 17,616 个工作区差异不 reset/checkout/stash/clean。旧 worktree index 中若含明确获批数据，删除那些索引项，其余 mode/OID/stage/path 保留；冲突阶段的目标数据单独隔离并报告 partial。
- 改写后的旧签名不再有效；只对实际变化的签名提交/标签移除无效签名元数据，并在映射中列明。未改变的签名对象原样保留。

## 先只读预检

```bash
bash /path/to/package/run.sh preflight --repo /path/to/BalloonSpace --scope /path/to/package/scope.json --work-dir /path/to/fresh-preflight
```

预检输出准确 scope SHA256、实际在场目标、局部隔离原因。不会修改 `.git`。保存的旧小源必须逐 SHA256 匹配，否则仅对应载体隔离；其他获准部分可以继续。

## 明确执行

```bash
bash /path/to/package/run.sh apply --repo /path/to/BalloonSpace --scope /path/to/package/scope.json --work-dir /path/to/different-fresh-apply --confirm ACTUAL_SCOPE_SHA256 --exclusive-writers-stopped
```

脚本先构造独立完整 pack，验证所有非目标 blob OID、完整对象图、主/linked-worktree refs、索引，再对原库元数据及对象集合做最终比较。保存映射后激活替换库；文件与目录 fsync、再验证后精确退休旧事务库。实际变化/未知 live 依赖只隔离相关风险，不扩大删除范围。

`completed` 表示本次全部批准对象均已不存在；`partial` 会列 **remaining_approved_oids**，不能当全部完成。`STOPPED` 不等于从未修改：读 TRANSACTION.json 判断是否已激活或仍留旧库。报告包含 `.git` 前后 allocated 差分，不把历史对象 storage 或目录标称大小当净回收。

## 崩溃恢复

不要手动 `rm -rf .git*`。在同一无人写 Git 的窗口读取 `handover/git-cleanup-*/TRANSACTION.json`。

回滚到原 Git（只在原备份与已激活替换库均未被修改时）：
```bash
bash /path/to/package/run.sh recover --journal /path/to/TRANSACTION.json --exclusive-writers-stopped
```

若替换库已验证，旧库退休中断，可以验证其剩余每个文件仍是原清单内容后继续退休：
```bash
bash /path/to/package/run.sh recover --journal /path/to/TRANSACTION.json --finish-retirement --confirm ACTUAL_SCOPE_SHA256 --exclusive-writers-stopped
```
新增/变化文件会阻止自动退休。恢复保留非目标工作，不凭旧阶段文字盲删。原数据彻底退休后无法回滚已删除数据。

## 身份与交接

`handover/git-cleanup-时间/ID-MAPPINGS.json` 保存实际 commit/tree/tag/ref 映射、索引变更、局部隔离、签名变化。native `refs/replace` 提供旧提交导航；已删除数据无法靠映射恢复，依赖它们的旧完整重放不再支持。任意未知 GitAI 内部格式不做无证文本替换。实际完成后由协调 owner 更新统一入口、CURRENT-RECOVERY 和外部 handover 到这些映射，不能只说脚本已自动更新 Drive。

运行只涉及安装的 Python 标准库及可信系统 Git。`PYTHON_BIN`/`GIT_BIN` 可显式指定现有安装版本。不能指向来历不明程序。
