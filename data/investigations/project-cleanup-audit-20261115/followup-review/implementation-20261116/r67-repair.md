# r67来源及平台入口核对

2026-11-16：确认r67 RECOVERY原件历史路径、3,128,848字节和SHA256 `7318c566c5b9c695e013405a9b5ff6413f86f8aac901eacd8d0ad25ae34da5ff`；原有载体路径当前缺失，正常保全reader按完整文件名和SHA均返回0条。来源清单和已查命令见[定位记录](../../../current-document-handoff-20261014/r67-recovery-locator.md)。现行需求链接改为准确的定位说明，历史副本原文保持不变。原件可读性待后续定位。

`confirmed-current.md`变更前原字节已存`docs/handoff/entry-history-20261116/docs/requirements/confirmed-current.md`，SHA、原HEAD、原标题/锚点和行范围登记在`data/indexes/document-history-map.json`。顶部加入用户批准的本轮整理状态及历史阶段适用范围，保留产品需求原文。

平台只读核对：Claude可执行路径`~/.local/bin/claude`指向本地版本`2.1.318`，项目`.claude/settings.local.json`仅有权限及MCP设置；项目根无`CLAUDE.md`。PATH未找到`gemini`，项目无`.gemini`与`GEMINI.md`。本轮未启动CLI或验证会话实际加载，Claude是否加载AGENTS与Gemini安装及使用方式待实际会话核实；条件性适配尚无充分依据，先保持现有项目入口和配置。平台能力与适配依据见[平台说明](../PLATFORM-ENTRY.md)。

## 11月15日退役范围核对

E退役计划明确列出r67原路径、3,128,848字节及inode 34488221，理由为「已提炼条件的历史原始数组」；E-moves.jsonl第61301至61302行记录同一文件移入回收目录完成。用户批准记录覆盖A-G及历史大型原始数据退役。原件的现行后继包括condition-summaries.jsonl.xz第17278条，内容范围按摘要本身解释。完整原字节当前正常保全reader未返回；此次未确认其Git blob SHA1及711个大blob批次归属。详见[定位记录](../../../current-document-handoff-20261014/r67-recovery-locator.md)。
