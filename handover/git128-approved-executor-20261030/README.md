# 最后一步：已批准 128 个历史数据内容清理

用户具体批准：Sentinel_51227d1b1e2c81919b765a5e04b6c404，回复明确说明 125 份 NC7 原始日志 + 3 份旧系统快照永久不可恢复删除的请求。此次只处理 scope.json 的 128 个 blob 内容；与此前已执行 139 个数据对象完全不重叠。精简结论、代表、全部模板定位已保存在本包 PRESERVED-NC7-CONCLUSIONS.zip。不是删除 NC7 功能/源码/当前状态。

**执行器原样复用**此前实际成功、独立审查的 cleanup.py；本轮仅换 scope 和说明。既有独立审查针对执行器机制，不代表本轮已在 Mac 预检或执行。本包不安装软件、不运行应用、不改真实 hooks/config、不重置/checkout用户工作区；独立 replacement 构建隔离 hooks/fsmonitor，真实 Git 审计若有额外强制要求应先具体解决。

## 顺序
1. 等其他本机 Git writer、IDE自动Git和构建/清理写入自然收尾。云端交接文档可并行。
2. 把整个本包留在项目 handover/git128-approved-executor-20261030（不要只复制脚本；结论包与前轮映射也要留下）。运行校验及只读 preflight。
3. 阅读 preflight：128 身份/类型、冲突索引隔离、既有缺失链接和实际新 refs 以当下为准。不把旧统计1380commit/223refs沿用为本轮影响。若有 STOP/partial，保留报告，不擅自删除旧事务库。
4. 用户本人在独占维护窗口执行 apply，云端可以同时组交接包，但最终交接须补本轮新 HEAD、映射和实际完成/未完成结果。

在项目根执行（已安装可信 Python3 与 /usr/bin/git；无新安装）：

```bash
PKG="$PWD/handover/git128-approved-executor-20261030"
python3 "$PKG/verify-package.py"
PREFLIGHT="$(mktemp -d "${TMPDIR:-/tmp}/balloon-git128-preflight.XXXXXX")"
bash "$PKG/run.sh" preflight --repo "$PWD" --scope "$PKG/scope.json" --work-dir "$PREFLIGHT"
```

预检仅读取 Git，写报告到新临时目录。若临时目录不与 .git 同卷，执行器安全停止；改用项目所在卷的一个新空目录，不覆盖已有文件。

**用户最后执行（先确认唯一 Git 写入窗口）**：

```bash
python3 "$PKG/verify-package.py"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/balloon-git128-apply.XXXXXX")"
bash "$PKG/run.sh" apply --repo "$PWD" --scope "$PKG/scope.json" --work-dir "$WORK" \
  --confirm a29898d582ca95c4d9bacf3130b2a17c1ac57de0b72f7d926b40588e6fae3522 \
  --exclusive-writers-stopped
```

## 映射与不可恢复性
此前 2e929372f0067f2fbe210bafdd84fd3292d93856 → dd249e94dda60e103bb8ffed643163961dca45b5 的完整映射是本包 PREVIOUS-ID-MAPPINGS.json，原事务 handover/git-cleanup-20261030T041459Z 仍保留。新执行器保留/迁移既有 replace 语义，并输出新的 ID-MAPPINGS.json；把两个映射串接，不能覆盖前一份。当前HEAD若已正常前进，不强制退回dd249。

非目标 blob 内容及OID全部保留；相关tree/commit/ref身份随重写改变，变化对象旧签名不能保有效会记录剥离。原始日志/快照删除后不能靠ID映射恢复。压缩存储931,289,344B是历史对象统计，不保证净回收。

## 中断
不要手工rm .git/旧库。使用实际输出 handover 事务路径中的 TRANSACTION.json：
`bash "$PKG/run.sh" recover --journal "/实际路径/TRANSACTION.json"`

如果报告已激活但旧库退休中断，按事务提示核验后才使用 `--finish-retirement`；会核验旧库剩余文件没有新用户数据，拒绝时不要绕过。新任务结果以 completed 且 remaining_approved_data_oids=[] 为完整完成依据，不能只看应用启动正常。
