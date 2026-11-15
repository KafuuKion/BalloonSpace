# 源码与实验条件保全准则

日期：2026-11-15。此准则用于从现有C、D、E候选载荷中提取作者源码、实验配置和结论。收集器只复制到本专题`preservation/pool/`并建立来源映射；不改写或移动源文件，不执行Git写操作、不压缩载体。归档压缩和独立恢复由主agent后续负责。

## 扫描范围和基准

只读取本专题已有5份`scan.ndjson`及其原始根列表，不重新遍历磁盘：

- C：`review-batches.csv`标记为C的主库工作树与Codex/Gemini实体。
- D：`review-batches.csv`标记为D的`Documents/Codex`载体及`codex-additional-worktree-roots.json`中的工作树。
- E：主树`data/investigations/`、`data/exports/`、`data/archives/`、`data/source-candidates/`和`data/build-evidence/`。

排除`data/investigations/project-cleanup-audit-20261115/`自身。主树当前`Sources/`、`Tests/`、`Resources/`和升级期间的dirty内容不从早期scan复制；主agent单独提供pre-promotion源码manifest，本收集记录与该manifest建立引用。依赖现有`worktrees-review.json`、`codex-carrier-git-review.json`记录来源树HEAD、分支及tracked/dirty/untracked状态，不再运行Git状态扫描。

## 收集规则

|类别|处理|选择依据|
|---|---|---|
|作者源码、测试源码、脚本、patch/diff、Package.swift、Package.resolved、shader和配置源|保留完整文件字节；按SHA256写一份内容，所有原路径分别映射到同一pool对象|源扩展名、`Sources/`、`Tests/`、`scripts/`、`packaging/`、专题`source/`等路径；排除自动生成代码目录|
|README、实验报告、输入说明、结果摘要、关键回执和决策文字|保留全文并进入独立document索引|文件名或专题路径标识为README、报告、summary、result、receipt、decision、结论或阶段说明；Markdown正文即使与其他树重复也只保存一份内容|
|实验配置和输入条件|小型条件数组、显式fixture和生成fixture按原字节保留；JSON/YAML/PLIST/XML/TOML等检查文件名、路径和结构后分类|profile、settings、parameters、input、initial、baseline、fixture、seed、source-pins、manifest等标识支持条件用途。配置文件不能仅因体积大而跳过|
|整段轨迹、重复frame或大规模原始状态数组|只提取可解释条件字段、字段名、数组维度/数量、输入身份及结果摘要；完整raw不进入pool|依据文件名、路径和数据结构共同判定为trajectory、重复帧、history、trace或raw。初态/边界条件/fixture数组不按轨迹规则处理|
|未能判明用途的配置或输入|列入`unknown-configs.jsonl`并保持原位，等待主agent裁定|无法安全区分配置与raw、结构无法解析、文件自scan后变化或来源身份不足时，不纳入删除依据|
|压缩归档成员|先读相邻SHA/manifest索引；已在pool或主agent提供的Git/源码manifest中命中的内容跳过。缺失且判定为源码、配置或报告的成员才流式选择提取并校验SHA|不整包解压、不复制整个旧checkout；tar、tar.xz、tar.gz、zip和单文件gz采用精确成员路径。没有可用manifest且无法确认成员身份的归档进入`unknown-archives.jsonl`，不自动展开|

明确排除`.git/`对象库、SwiftPM/编译缓存、vendor、`GeneratedSources`、`discoveredtest`、DerivedData、自动构建产品、日志全文、二进制和重复raw载荷。测试fixture是实验输入，保留其条件数据；自动生成的测试/源代码是构建物，跳过。大raw若可能承载条件或结论，必须先抽取条件摘要并列出原件路径与原因，不能只按扩展名或字节大小决定。

## 身份、清单和运行方式

主池采用`preservation/pool/sha256/<hash>`内容寻址；代码、文档、配置、条件摘要、未知对象和归档成员分别建索引。每条来源映射记录组别、原绝对路径、scan文件/root/相对路径、SHA256、字节数、mtime、mode、device/inode、Git状态/HEAD/branch、pool路径或排除/摘要原因。重复内容只占一个pool对象，保留所有原路径映射。归档成员额外记录归档原路径、member路径、manifest身份和member SHA。

`collect_source_evidence.py`默认`--dry-run`，只输出候选统计和变化/未知清单，不创建pool。`--collect`才写新pool和索引；逐文件用no-follow方式读取，复制前重核scan中的device/inode/size/mtime_ns；已有差异进入`changed-since-scan.jsonl`并跳过。pool对象原子写入，SHA已存在时核验并复用。运行期间每100个对象或10秒更新`progress.json`与计数。估算超过30分钟时先停止并汇报预计时间，再由主agent决定是否继续。任何步骤都不删除、移动或覆盖原件。

## 现有metadata dry-run上限

下面是按现有scan记录、C/D/E路径组和device/inode去重后的扩展名/路径分类，未读取源文件正文，未计算内容SHA；“结构待审配置”和“archive候选”不是保留量。后续结构核查、内容SHA去重、已在Git/manifest中的内容复用后，pool会更小。

|组别|文件/逻辑字节总量|源码候选|patch/diff|文本候选|结构待审配置|archive候选|
|---|---:|---:|---:|---:|---:|---:|
|C|130,096 / 8,660,959,651B|16,296 / 397,401,377B|11,198 / 36,305,491B|13,021 / 114,558,732B|15,860 / 3,441,970,692B|3,396 / 415,024,192B|
|D|206,869 / 13,548,987,130B|29,659 / 762,850,108B|14,229 / 42,364,081B|9,605 / 96,996,782B|21,479 / 4,198,096,493B|4,088 / 597,765,779B|
|E|64,274 / 10,602,909,849B|16,950 / 978,817,281B|1,684 / 48,816,785B|5,186 / 70,825,336B|20,065 / 2,383,479,541B|892 / 3,601,766,006B|

统计中的text候选仍含需识别的raw文本，config候选含JSONL/NDJSON/CSV和数组轨迹，archive候选尚未读成员目录。源码数含跨副本重复；最终字节数以pool内容SHA去重回执为准。C的工作树记录至少包含H1 dirty源、Codex外部重复CSV及Oct03 dirty/untracked源码；D包含27棵Codex实体树/源码载体；E包含历史investigations下作者code与条件来源。已有Codex Git核对报告指出Oct03 patch-readback等12项dirty/untracked文件共143,622B；收集器须按当前路径manifest再次映射，不以旧恢复包替代现件身份。
