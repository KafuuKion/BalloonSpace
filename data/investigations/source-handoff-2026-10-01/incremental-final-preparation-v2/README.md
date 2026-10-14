# 最终增量交付准备流程

状态：本目录已准备可用于本轮最终交付的新构建脚本和验证清单模板。本次没有运行Git审计、构建bundle或生成压缩包。准备时观察到的HEAD `5cd6526f3c6ebf2a5c3d6c4e4a028e88f60c6192` 不是最终tip，SVG标准网格候选也尚未收回；不得据此宣称交付已完成。

## 已交付基线

上次已真实交付 `859bb58f965f0530d722a805c1bdc365942a095f` 到 `02e4f209f3375ad50918e42b2364acb6ec4ec112` 的7提交增量。归档 `data/source-handoff-2026-10-01/exports/BalloonSpace-incremental-859bb58-02e4f20.tar.xz` 为687228字节，SHA256为`90c058ebffb0a6bcdd6f688c10201b435e890761965d64652ed68c0db50a24f7`。记录显示479条逐提交blob记录、404个唯一blob、425个导入pack blob均无匹配；540个必需增量对象均在导入pack，tip和tree一致。Git传输对象551个，其中基线复用对象11个，thin-pack修复借入基线对象38个。原来把传输对象数必须等于增量对象数的断言已改为按实际pack覆盖和借入对象分别核对。

下一增量建议从已交付终点 `02e4f209f3375ad50918e42b2364acb6ec4ec112` 开始。若接收方仍只有`859bb58f965f0530d722a805c1bdc365942a095f`，必须先导入并确认上次交付包，之后才能接收以`02e4f20`为基线的新包；如果不能导入，则最终包必须选接收方已拥有的兼容基线，并重新审计整个范围。

## 最终执行条件与次序

只有在独立SVG标准网格构造工作完成、独立范围已完成且其余依赖外部候选的工作明确列为等待后，才执行本流程。外部性能或Notes状态未知也不阻塞本地增量包。先记录不可变的完整最终tip SHA、基线SHA及其祖先关系。不要用工作树内容代表交付内容。

1. 对固定的`base..tip`逐提交扫描每次提交变更blob，包括后续被替换的中间版本。复用`audit_incremental_blobs.py`及`scripts/dev/export_source_handoff.py`的凭据文件名、凭据签名和二进制魔数规则。检查`settings.original`、`world.original`等私有运行态路径，以及编译产物、`.app`、DerivedData、构建目录和本地缓存路径。记录仅保留路径、分类、对象ID及脱敏标记，不写出敏感匹配内容。任一命中均停止打包并人工处置。
2. 仅从提交对象生成Git bundle。排除未提交工作树、App缓存和密钥；不要将工作树或临时研究overlay塞入bundle。先确认现有`build_incremental_bundle.py`的`--tip`等于当前HEAD，因为它创建bundle时使用`HEAD`。若最终tip不是HEAD，先使交付脚本显式用固定tip创建bundle，再复核改动；不能静默把HEAD当作tip。
3. 生成对象覆盖报告：检查bundle声明唯一tip和基线前置条件，在隔离的独立接收仓库实际导入bundle，确认全部`base..tip`所需对象存在、接收tip/tree分别等于固定tip/tree。报告应分别记传输对象数、所需增量对象数、接收pack对象数、复用的基线对象数和thin-pack修复借入对象数。不得要求这些计数相等；以实际pack对象集合覆盖所需对象集合为准。扫描导入pack中的全部blob，包括thin-pack修复对象。
4. 打包前后分别记录bundle、README、manifest的字节数与SHA256。归档只包含这三个常规文件，逐成员解包并比对SHA256和字节数。最终归档和对外交付文件放在`data/source-handoff-2026-10-01/exports/`，不要放在`build/`。
5. 压缩使用`xz -9e`。按主机可用内存和线程预算设定最多9个线程及压缩内存限制；例如在确认有至少3GiB可用压缩内存时可采用`-T4 --memlimit-compress=3GiB`，若内存充足再提高线程，不能仅因上限允许9线程就默认占满。Git pack压缩可沿用`pack.compression=9`、`pack.window=128`、`pack.depth=128`、`pack.threads=8`。编译与高压缩归档错峰执行，避免同时争用内存。
6. 所有审计、导入、成员校验均通过后，保存最终README、机器清单、执行日志、逐提交blob审计、接收仓库对象覆盖和归档校验报告。记录本次实际最终tip、基线、提交数、文件SHA与所有未执行或未覆盖的验收项。

新脚本为`build_final_incremental_bundle.py`，默认基线是已交付终点`02e4f209f3375ad50918e42b2364acb6ec4ec112`，强制要求传入的完整tip SHA与HEAD相同。它运行时实际调用现有逐提交blob审计，使用`export_source_handoff.py`原凭据/构建排除规则，创建新bare接收仓库并单独导入base和bundle，核对全部增量对象在新导入PACK中的覆盖、额外对象属于所选base、接收tip/tree匹配，并扫描所有新导入pack blob。bundle、README、manifest、原始验证清单和清单引用的逐项证据文件会逐成员记录字节数/SHA256并归档回读。所有验证证据源必须在固定tip提交树中且SHA一致，避免将未提交工作树文件误当最终证据。压缩默认`xz -9e -T4 --memlimit-compress=3GiB`，线程上限9，须按当前可用内存调整；编译和压缩错峰执行。

以`validation-checklist.template.json`为结构模板，补齐真实最终App身份、每项里程碑状态、证据路径与SHA256，再显式传给脚本。模板的`milestones`为空且不能直接用于打包，不预造成功结果。脚本会把原始JSON和其引用的提交内证据文件一起归档。build22的准确历史身份保留为2.1.0build22、来源commit `7ed2f5ea48576882919da803c0829e79c6d17e42`、16项包装检查；它仅是准备时已知快照，不替代最终tip对应的App验证。最终交付指南会明确记录完整SVG生成、完整物理认证、动态注册和正式发布尚未完成，EDR与菜单栏调查暂停，背景模糊仅低优先级评估公开API原型且不采用屏幕捕获后自行模糊。该脚本不等待外部候选返回。

最终运行命令形式：`python3 data/source-handoff-2026-10-01/incremental-final-preparation-v2/build_final_incremental_bundle.py --base 02e4f209f3375ad50918e42b2364acb6ec4ec112 --tip <最终完整tip SHA> --validation <已填写并核对的清单JSON> --threads 4 --memlimit 3GiB`。必须错峰停止编译任务后再运行；脚本会把交付文件放入`data/source-handoff-2026-10-01/exports/`，本次并未执行该命令。

本次没有导出实际最终包，也没有执行最终tip的blob审计；当前`5cd6526f3c6ebf2a5c3d6c4e4a028e88f60c6192`仅作为准备时观察到的HEAD，不是最终交付承诺。此目录只保存流程文件。
