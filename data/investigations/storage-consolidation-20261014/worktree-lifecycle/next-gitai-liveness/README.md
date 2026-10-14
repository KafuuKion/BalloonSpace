# GitAI当前消费者与冷保全提案

**最新入口（2026-10-14T14:55UTC）：** 父owner已把只读classification扩展到全部剩余namespace，完整当前分类见[ALL-NAMESPACE-CLASSIFICATION.md](ALL-NAMESPACE-CLASSIFICATION.md)。713 physical log paths/646 distinct base IDs、174 admin namespaces已逐项映射；705 log候选和10个inactive empty admin组成271个unit、6bounded batch。保护2个current plain log、5个current reset context及7个managed共享controls；父owner正在独立捕获的74262不重复入batch。用户条件性许可允许完整保全/实际恢复后的historical payload移ROOTDep，带future HEAD/worktree/reset前exact rehydration gate；不能把缺少自动cold archive读取协议写成永久blanket禁止。下文largest-only段落保留其日期化研究过程，当前动作集合以新入口和batch JSON为准。

第一次核对区间：2026-10-14T13:44:15至13:47:38UTC，当时只读metadata、未调用GitAI。2026-10-14T14:01至14:09的协调者授权续查允许bounded installed help/version及选定historical74262的微量control字段；已执行两次8秒上限的help/version（均即时exit0），读取INITIAL前64B及两份JSONL的192B/64B前缀，仅输出结构key/type及已知kind，未解析或输出prompt/transcript正文。所有写入仍仅在本目录。未修改`.git/`、计算GitAI载荷正文hash、读取外部transcript/session目标，或操作全局服务、配置、锁及其它项目。实际回收量为0B。本目录是提案及只读证据，不是冷退役完成回执。

当前结论：后续只选2509352410B的historical74262 namespace作独立完整保全，两个current linked HEAD namespace继续保护，不扩大成全5.33GB捕获。安装客户端现在有精确版本、binary SHA及静态consumer证据；仍未证明writer/队列静止或当前全正文/元数据恢复，也未找到supported per-namespace relocation/export协议。旧main HEAD已不是当前HEAD，但不能仅凭此判定所有原始状态cold。后续owner可以按既有用户保全授权安排下面的独立保全阶段，无需把技术门禁误写成笼统待用户再批准。

## 当前元数据

原生`/usr/bin/git`、`GIT_OPTIONAL_LOCKS=0`读取的main HEAD为`afc8c31be3cf166845c12ae7e6e1caac813c9fd8`。两次登记快照均为34项：8项可原生解析HEAD（含main），26项由Git登记为prunable。本报告不处置登记；历史worktree封存及生命周期由父owner负责。

|范围|项目/文件数|正文逻辑字节|分配字节|
|---|---:|---:|---:|
|`.git/ai/working_logs`|66根，4747 regular files|2957949827|2969456640|
|`.git/ai/worktrees`|174目录及1个`.DS_Store`，29823 regular files|2369557936|2446274560|
|全部`.git/ai`|37189 regular files，0 symlink|5327543700|5421125632|

目录及名字角色统计为：32438个`blobs/`载荷，672个`checkpoints.jsonl`，42个`INITIAL`，21个`CARRYOVER_CHECKPOINTS.jsonl`，617个`.archived_at`，605个`.committed_as`，175个`rewrite_log`。这些角色按文件名识别，未读取其内容。主目录另有1309个0字节lock文件及1308个post-commit标记；名字/大小不能证明锁owner、后台队列或消费者状态。

最大main工作日志`working_logs/74262c55adc76cdf6784121e9a0f834c40e51fee`为2509352410B，匹配仍在登记表中的historical native-baseline HEAD，其登记此刻为prunable。当前main `afc8c31...`对应的普通和`old-`工作日志路径均不存在。当前linked HEAD中仍存在两项对应路径：

- `worktrees/BalloonSpace4/working_logs/e9a6fbc7f6b36b8000525e826197a1bd56e879d4`，q71-world2-port。
- `worktrees/BalloonSpace3/working_logs/54dc3587914eb44700b18d8eed6c373c5f2307f4`，v2-c2g-ccd-opt。

8个可解析HEAD、原生administrative git-dir及全部匹配结果在[namespace-head-and-object-comparison.json](namespace-head-and-object-comparison.json)。646个不同的commit形状working-log目录名（去掉可选`old-`前缀）通过原生`cat-file --batch-check`全部解析为共享Git对象库中的commit，未读取对象正文。这证明命名身份依赖共享库；不是对opaque controls内部全部引用的穷尽扫描。恢复GitAI目录不能替代父owner的原生对象保全包。

两次元数据签名相同，HEAD与登记快照相同；仅证明这两个有界观察未检测到metadata变化。两次精确作用于项目`.git/ai`的`lsof -nP -Fpcfan +D`均exit1、stdout/stderr为空，未观察到匹配打开句柄。这不证明后台服务已停止、没有待处理命令或未来消费者。没有停止任何进程。

## 消费者来源及限制

本机installed executable为`~/.git-ai/bin/git-ai`，18359584B regular file；授权后的`--version`实测为`1.4.49-trip`，`--help`也exit0，未复现早先daemon lock失败。两次使用8秒timeout，无需终止进程，无escalation。binary SHA-256为`e404a2b5152cf42d32d63e30722ed612ebf3efb37c64851ff7a63f468e86775a`；该hash只读取installed program code，未hash GitAI载荷。精确build source/attestation尚未取得；官方`v1.4.49`及`v1.4.49-trip`源码URL不可用，不能用较新源码冒充本机实现。

installed `nm`及`otool -tvV`静态代码补齐了实际contract：[installed-code-evidence.json](installed-code-evidence.json)保存9个storage函数的machine code及直接callsite；[contract摘要](installed-control-contract-summary.json)记录地址与判断边界。

- `working_log_for_base_commit`在`0x100539e94`把指定base SHA拼到storage的working_logs路径，并调用`DirBuilder::_create`及`PersistedWorkingLog::new`。因此所谓status类读取也不能假定绝对不创建缺失目录；本轮没有运行status。
- installed `handle_status`在`0x100077a90`调用`Repository::head`，`0x100077ad4`调用`Reference::target`，`0x100077b14`用该target选择working log，随后`0x100077cd8`/`0x100077d08`读checkpoints/INITIAL；直接序列在[installed-status-code-evidence.json](installed-status-code-evidence.json)。这补齐main HEAD消费者的installed证据。linked storage administrative路径选择的完整静态dataflow尚未证明；两条匹配路径继续按保护策略保留，不借此扩大cold分类。
- `PersistedWorkingLog::new`拼`INITIAL`；`read_initial_attributions`调用`fs::read_to_string`及serde JSON，读取/parse失败返回empty default。`get_file_version`拼`blobs/<identifier>`并读UTF8正文。`read_all_checkpoints`读取JSONL并比较16字节`checkpoint/1.0.0`；ARM64两组8字节little-endian常数及`0x10053d460`长度比较、`0x10053d470`至`478`值比较直接证明这个installed API版本合同。选定源control的实际api_version不在所读前缀内，未冒称已验证所有记录compatibility；opaque完整保全不依赖省略未知control。
- `archived_working_log_for_commit`在`0x10053a9bc`构造`old-<base>`，检查目录，读`.committed_as`、trim后和commit参数比较；缺目录/缺marker或marker不匹配返回无匹配。它有真实历史reset消费者：`load_archived_checkpoints_for_reset`在`0x10049070`直接调用该函数。`post_commit_with_final_state_and_runtime_config`在`0x10002eb74`调用`archive_working_log_for_commit`；后者消费现有base-log，再写old目录的committed marker。`delete_working_log_for_base_commit`在`0x10053b1e0`直接调用expiry prune。没有执行这些函数或native reset/checkout/commit/GC。

这纠正并缩小第一次上游-only调查：**installed build确实有old目录的历史reset读取路径**，不能把上游tag未找到fallback外推到本机。具体不支持的是任意`data/archives` cold包重定位/自动读取协议，不能扩大成所有历史目录永远不可退役。installed help没有专用GC/archive/export/restore/namespace relocation命令；未调用不受该help声明支持的`gc --help`代理路径。program code还确认`_GITAI_INTERNAL_DISABLE_WRAPPER_DAEMON_AUTOSPAWN`符号名；未改变global config，help/version无需此开关就已成功。配置字段名`disable_auto_updates`不是已证明的per-invocation开关，未写配置。

选定`.git/ai/working_logs/74262c55adc76cdf6784121e9a0f834c40e51fee`实有INITIAL1459086B、CARRYOVER2746999B、checkpoints432273B及blobs；`.committed_as`与`.archived_at`均不存在。INITIAL微量magic为JSON object、首key`files`值type object；两份JSONL微量前缀均为known kind`AiAgent`，见key`kind/diff/entries/file`，其它值未输出。这只能把它归为普通historical working-log合同，不能叫已consumed/committed/archived。其`post-commit-74262c55adc76cdf6784121e9a0f834c40e51fee.lock`文件存在、0B；14:05:22UTC对该namespace scoped lsof无匹配。0B lock或mtime不证明owner/锁已释放。14:07UTC登记表仍有该retired baseline HEAD一项；移除登记仍由父owner阶段负责，不能提前宣称已无registered consumer。

仅作为明确标注的上游消费模型，官方tag`v1.7.5`的[status.rs](https://raw.githubusercontent.com/git-ai-project/git-ai/v1.7.5/src/commands/status.rs)第59至63行由HEAD选择working log并读取checkpoints与INITIAL；[repository.rs](https://raw.githubusercontent.com/git-ai-project/git-ai/v1.7.5/src/git/repository.rs)第1947至1987行选择main common/ai或linked common/ai/worktrees/administrative-name。本报告的linked匹配因此是上游模型推导，不是本机build行为接受。

同tag的[repo_storage.rs](https://raw.githubusercontent.com/git-ai-project/git-ai/v1.7.5/src/git/repo_storage.rs)按base SHA选`working_logs/<sha>`，直接读INITIAL、JSONL和本地blobs，包含消费后改名`old-`及expiry行为。它未包含本机静态代码中已证明的`archived_working_log_for_commit`，因此不能推广其负面发现。上游[virtual_attribution.rs](https://raw.githubusercontent.com/git-ai-project/git-ai/v1.7.5/src/authorship/virtual_attribution.rs)第167至236行通过authorship notes查历史归属；[repository.rs](https://raw.githubusercontent.com/git-ai-project/git-ai/v1.7.5/src/git/repository.rs)第1464至1504行依赖common Git object reader及Git fallback。以上仅为primary source对照，不授予本地expiry、checkpoint或status命令执行。

## 重复载荷机会

32438个blob文件有23798个不同basename；5978组重复名，未见同名异大小。按名字和大小估计，全部blob逻辑字节为5298874862B，单名份额为4707016866B，重复份额591857996B。正文SHA-256未验证，现有APFS克隆/物理共享未证明；不能把这约592MB写成可回收实测值，也不能按名字直接合并或hardlink live blobs。

可行CAS只用于独立冷保全包：未来owner对正文作opaque SHA-256，每个唯一body存一份，同时保留每条原始路径的完整metadata与hash映射；controls完整opaque保全，不能因为prompt/session不读而省掉正文。还原时独立实体化每个原始文件，保留原link组；不同原文件不得恢复成共用可写hardlink。这样内容去重不会改变live GitAI寻址或写入语义。

## 下一独立保全阶段

建议先保全，保持所有`.git/ai`原始文件原位。新包可使用`data/archives/gitai-current-preservation-20261014/historical74262-batch-001/`，**仅选择上述historical74262普通namespace**；此路径只是提案，本轮未创建。精确batch清单由父owner在worktree阶段解除后重新确认，当前两个linked HEAD namespace继续保护。INITIAL/checkpoint正文未知不等于不可保全：全部原始controls与载荷可按opaque bytes保全，不省略，不外传其内容；source敏感语义与外部targets保持明确未读边界。

1. 使用本轮installed-code consumer合同，记录选定路径的owner、阶段完成后的当前HEAD/registration与处理队列/写入证据。严格只读两次snapshot不是quiescence证明；不得为了取得证据停止全局服务或扩大到其它项目。记录与保留原生shared-object conservation身份。无需再次笼统等待全部上游source完备才开始opaque backup，但仍不能跳过writer/race和恢复证明。
2. 对选定正文opaque hash/copy；逐路径保存内容SHA-256、type、mode、uid/gid、mtime、birthtime、flags、原hardlink组、xattrs与ACL（值opaque），以及dev/inode/ctime观察值。使用支持PAX及macOS metadata的archive工具后`xz -9`；原始controls、可独立使用的manifest、来源身份及恢复程序都在可保留目录。dev/inode/ctime不能在新文件系统普通还原时逐值重建，须作为原始观察保全；birthtime或其它有价值metadata无法还原时明确阻塞，不能宣称metadata fidelity通过。
3. archive必须全部stream核验，并在fresh empty project-data目录实际还原**该batch所有路径和正文**，比较path sets、sizes、SHA-256、可还原metadata、ACL/xattr和link topology。外部transcript目标仍不跟随，其未备份边界保留。还原验证目录也不能靠`__deprecated`提供恢复保证。
4. 只有完整保全和supported consumer/lifecycle重定位均建立，owner才可制定后续精确处置。当前没有证明GitAI支持任意raw namespace relocation；不能用直接`.git`move/delete、blanket expiry或symlink替代这个缺口。用户仅允许直接删除根`__deprecated/tmp`的边界不扩大为`.git/ai`删除权限。

第一次13:47UTC review使用当时10GiB默认底线，free20605345792B（约19.19GiB）。协调者14:00续查明确当前用户phase reserve为5GiB加已登记512MiB，即5.5GiB/5905580032B；旧10GiB是日期化default，不能冒称当前授权阶段硬底线。14:09UTC free10290458624B（约9.58GiB），高于current5.5GiB，但其它stage写入/释放仍并行。owner必须逐batch预约archive最大增长、完全展开restoration、current reserve及其余并发reservation；只选2.509GB namespace也不能仅凭某次df判断预留已成立。全5.33GB捕获不在本阶段范围。空间波动符合用户说明，不能归因本轮metadata/小control review。此阶段不启动重body hashing、xz或展开I/O。

## 旧包边界与检查

[2026-10-08保全README](../../../../exports/storage-lifecycle-2026-10-08/gitai-preservation/README.md)覆盖94个旧root、25145路径及21942536090逻辑字节；依赖fixed19 baseline、94个canonical v2 supplement和authoritative maps。当前66个main root及174个linked namespace不是该包完整当前覆盖证明。91个旧root只做stream verification，3个root实际还原17文件/50220B；metadata fidelity及service恢复均未建立。fixed19本地4个chunks合计285400956B，拼接hash固定为`fe273ce873deecddad470ded939ed2ca5250952051ef093d1388edd5c48b534f`，原external archive未访问。

旧README的9/11 upload文字已被同目录`upload-payloads-v1/drive-upload-finalization-v1.json`较新14:20:23Z回执覆盖：11/11 objects uploaded，只有metadata-v4已比较remote SHA，其余10个remote body hash未核。8790条外部transcript references只opaque保全，不备份目标。旧回执原样保留。

本轮已运行`python3 scripts/dev/storage_check.py`，13:46:09UTC exit1：20个unindexed_data_purpose error；28个unindexed_archive warning；curve-native-acceptance pending生命周期1项；worktree pending disposition7项。219个current links无broken，根build和孤立输出均空，cache allocated1038794752B。完整结果在[storage-check.json](storage-check.json)，这些其它owner的活动整理项未在本子任务修改。

续查完成再运行同命令，14:12:13UTC exit1，见[storage-check-followup.json](storage-check-followup.json)：free10173353984B触发checker固定10GiB default；current user5.5GiB reserve仍满足。另有`invalid_data_lifecycle_index`：`data/indexes/data-lifecycle.json`读取`data/investigations/rope-native-successor-20261013/candidate-source/README.md`时文件缺失，及42个unindexed_archive warning。父owner的并行stage8迁移仍在执行，不能猜该错误已修复；本owner未改其索引或数据。checker没有per-invocation free-floor参数，本报告明确记录其default与当前用户phase reserve区别，不把exit1冒写PASS。

## 证据与复现

- [metadata_review.py](metadata_review.py)：严格no-body/no-GitAI/no-Git-mutation的元数据复现器；运行`python3 data/investigations/storage-consolidation-20261014/worktree-lifecycle/next-gitai-liveness/metadata_review.py`。
- [第一次snapshot](metadata-review-20261014T134415.json)与[第二次snapshot](metadata-review-20261014T134733.json)：metadata、HEAD、登记、native行政路径、scope lsof及installed executable metadata；signature不替代正文hash。
- [review-summary.json](review-summary.json)：两次观察对照、实际0B回收及storage checker摘要。
- [namespace-head-and-object-comparison.json](namespace-head-and-object-comparison.json)：opaque filename身份与shared native object metadata关系。此批metadata JSON被现有ignore规则覆盖；小型README与脚本可由父owner按显式路径整合。
- [installed-version-attempt.json](installed-version-attempt.json)、[installed-help-attempt.json](installed-help-attempt.json)：授权bounded实测；[installed-program-storage-contract.json](installed-program-storage-contract.json)、[installed-code-evidence.json](installed-code-evidence.json)、[installed-control-contract-summary.json](installed-control-contract-summary.json)：program code静态证据，未读global config/daemon state。
- [installed-status-code-evidence.json](installed-status-code-evidence.json)：installed main HEAD直接消费序列；[installed-namespace-code-evidence.json](installed-namespace-code-evidence.json)记录有限namespace静态调查，完整linked path dataflow未证明。
- [historical74262-small-control-evidence.json](historical74262-small-control-evidence.json)与[historical74262-prefix-and-registry-evidence.json](historical74262-prefix-and-registry-evidence.json)：选定路径的small safe字段、marker不存在、scope lock metadata/handles及新phase reserve。旧snapshot/proposal原始receipts保持不改。

无编译缓存创建，因此无临时cache ledger条目需要关闭。未stage/commit；未改产品source、参数、优先级或验收身份。
