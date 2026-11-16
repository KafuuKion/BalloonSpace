# 全项目当前入口与历史引用补充审计

2026-11-16。只读检查根入口、隐藏平台配置、`scripts/`、`packaging/`、资源目录及特定历史回执；静态字面搜索，未运行构建、产品、GitAI或全历史对象验证。当前暂停及旧记录的时效以`PROJECT_STATUS.md:1-5`和最终清理报告为准。

## 九个checkpoint引用

`data/investigations/storage-consolidation-20261014/git-maintenance/approved-cleanup-execution-20261030/git-preflight-paths-20261030.json`的UTC `2026-10-30T03:28:41.070902`快照中，九个名字和当时旧tree OID均存在；10/30 041459Z映射记录了九条，060601Z映射继续记录其中六条的tree变化。11/15正式事务的`run-final/ref-map.json`、11/15前置原始refs与本次当前refs快照均无这九个名字。六条可经060601Z再接11/15，三条直接接11/15；9个最终tree逐一用关闭replace的`git cat-file -e <OID>^{tree}`通过，故可凭保存映射找到该历史内容。引用名称的消失发生在所述最近已知存在快照之后、11/15事务前置快照之前；检查了10/30两次映射、10/30 preflight、11/15事务README/refs及maintenance目录现存小型JSON、Markdown、文本，未找到特定删除/改名动作或时间。无法据此归因于自动回收、某个维护批次或正常生命周期；建议索引保留原名、各轮OID、最后见到的回执与当前tree，供未来定位，不自动重建refs。

## 根级及跨平台配置

- `AGENTS.md`是Codex项目约定。项目内`.claude/settings.local.json:1-10`只定义`swift test`权限及禁用某MCP；`.kiro/settings/cli.json:1-5`只配置工具搜索；`.swiftpm/xcode/package.xcworkspace/contents.xcworkspacedata:1-4`为空workspace容器。根目录无`CLAUDE.md`或`GEMINI.md`，无项目内Gemini指令目录。现有文件未建立其他平台自动读取统一规范的桥接，具体平台是否在外部另有自动规则未检查。应在本项目为实际需要的平台提供轻量指向`AGENTS.md`及状态入口的桥接，避免复制规范造成漂移。
- `.git-ai-ignore:1-19`列明大数据、历史归档、构建和具体旧日志排除项；此检查只读其文本，未调用GitAI，无法从文本单独证明实际采集范围或历史引用语义。不要把该文件当Git忽略规则或自动修复GitAI历史的映射。
- `PROJECT_LAYOUT.md:12`合并称资源和原画来源；实际`Sources/balloonc/main.swift:6-10,51-57`从`balloon-assets`的SVG及overrides生成`Resources/meshes`，默认会写入该运行资源目录。`scripts/package_resources.sh:26-43,51-76,91-116`消费`Resources/meshes`、图标、菜单栏图像以及按profile选择的NC7/R141Owned目录；七个mesh、图标层及overrides目前存在。应在layout写清源艺术、生成物、运行包资源的关系与生成命令会修改产品输入；资源存在性检查不证明所有profile或资源语义已通过产品验证。

## 当前脚本路径

扫描项目`scripts/`的84个普通文件，并检索`scripts/`与`packaging/`中的字面绝对用户路径、`/tmp/`、`/private/tmp/`、`data/worktrees`、`.claude/worktrees`及版本化App名。非JSON脚本10个文件命中：4个Swift历史示例使用tmp作输出；4个测试/存储策略相关文件含规则或测试路径；`test_output_paths.py`的tmp策略冲突已由主审计单列；1个是下述实际过时默认。字面扫描未发现这些目录内运行脚本硬编码指向已退役外部工作树；动态拼接、环境变量、专题数据目录下的历史脚本以及产品运行时行为未穷举，因此不将其推广为所有历史脚本无旧路径。

- `scripts/dev/sample_red_resources.py:111-114,119-144`将`/private/tmp/balloon-red-full-20260930-29b328d`设为job默认，该路径当前不存在；省略参数仍采样并写固定`data/investigations/island-parallel-2026-09-30/red-resource-sample.json`。这是历史专项工具，应要求显式目标与输出，或标为冻结历史工具并引导新任务使用临时输出；避免静默生成无目标样本或覆盖既有报告。未执行脚本。
- `scripts/dev/compose_icon.py:9-19,30-33,266-269`直接读现存`Resources/AppIcon/layers`，并写AppIcon及MenuBar资源。当前输入层存在，运行是对产品资源的主动修改，目录说明应标注，不把它当纯检查。
- `scripts/`两处符号链接均位于`dev/fixtures/storage-growth-guard-r2`的测试夹具，其中一个刻意指向夹具外层目标；它们属于测试输入，不是根目录迁移转发链接。

本报告未重复主审计已记录的`run_app.sh`版本/profile、根README版本、Package测试目标及tmp helper问题。对旧CURRENT文档、错误语义链接和跨轮Git映射的建议见`history-mapping-review.md`。

待确认：九个历史checkpoint名称具体消失原因；字面扫描之外动态生成的路径及专题历史脚本按未来实际调用再定向审阅。
