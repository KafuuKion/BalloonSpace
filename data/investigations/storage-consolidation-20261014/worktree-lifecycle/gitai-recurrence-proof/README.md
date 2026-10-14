# Installed GitAI复发预防复核：2026-10-14

结论：本机`1.4.49-trip`安装程序的静态实现支持当前`.git-ai-ignore`中的相对路径`/**`规则，direct checkpoint与bash snapshot两条已查路径均消费这些规则。实际项目文件没有leading `/`；direct路径先剥离workdir再匹配，不存在把相对规则直接拿去匹配绝对路径的已发现错误。此结论是精确installed code证明，未运行checkpoint/capture夹具，不宣称今后GitAI增长为0或已有数据已被清除。

## 身份与复核范围

程序为`~/.git-ai/bin/git-ai`，18,359,584B，fresh SHA-256为`e404a2b5152cf42d32d63e30722ed612ebf3efb37c64851ff7a63f468e86775a`，与[先前installed版本/帮助回执](../next-gitai-liveness/installed-version-attempt.json)同一code hash；`git-ai1.4.49-trip`是路径与版本的连写，不是另一实际文件。本轮未执行GitAI命令，未读取全局config/session/daemon状态或项目GitAIopaque正文。未取得精确build源码attestation，不能冒称当前upstream源码就是此binary。

原始选择函数反汇编、argv、当前规则文本/SHA及producer源码节录/SHA保存在[installed-static-evidence.json](installed-static-evidence.json)。[collect_static_evidence.py](collect_static_evidence.py)仅对已指定installed program做hash、11个选择函数反汇编和一个14Bcode literal读取，并记录列出的项目producer源码；不运行GitAI，不扫opaque payload。生成JSON作为ignored取证证据；本说明与收集脚本是小型恢复/复核入口。

规则快照SHA为`307f98f3a0b641d9c640ec77ac16a02ac0119dd72cdd9ef0620f57873a2517a2`。原NDJSON叶子及以下9个规则都无leading `/`：`data/build-cache/**`、`data/build-evidence/**`、`data/exports/**`、`data/worktrees/**`、`data/archives/**`、`data/investigations/storage-consolidation-20261014/**`、`__deprecated/**`、`build/**`、`.build*/**`。父owner后续规则修改必须以新SHA重新识别，不覆盖此原始快照。

## Installed实现证据

| 环节 | 精确地址/行为 |
|---|---|
| Root文件加载 | `load_git_ai_ignore_patterns_from_path`在`0x100256b84–94`构造root加14Bliteral`.git-ai-ignore`；`0x100256ba4`读取文本。`0x100256d1c–30`trim，跳过空行和首字符`#`，其余整行保留。没有剥离规则leading `/`的步骤。Repository loader同样读取root文件。 |
| 相对glob匹配 | `IgnoreMatcher::is_ignored`于`0x10025552c`提取basename；`0x1002555e8`对完整输入path调用`glob::Pattern::matches`，`0x1002555fc`再对basename调用；任一命中在`0x100255604`返回true。不是完整Gitignore目录语义。 |
| Terminal `/**`编译 | `glob::Pattern::new`在`0x100986674–6a8`识别连续`*`；`0x10098679c`要求递归组前字符为`/`（或组位于开始），`0x1009867bc–7c0`接受组处于pattern末尾；`0x100986810–814`写recursive token3。`prefix/**`可走这条正常分支，不会回退exact。 |
| 跨层递归匹配 | `matches_from`在`0x100986224–238`识别token3，并继续消费路径字符、在slash后尝试剩余pattern；`0x100986178–180`推进至输入末尾。终端递归组没有后续literal，能够消费任意深度后代。 |
| Direct checkpoint过滤 | `apply_checkpoint_side_effect`在`0x100288bd0`加载effective patterns；`0x100288f54/f6c/f80/f98`依次尝试剥离canonical/original workdir前缀，成功后`0x100288fa4`转为relative path text；`0x100289120`调用上述matcher，`0x100289124–134`命中走skip分支。因此main checkout的`data/build-cache/...`等相对后代可匹配当前规则。 |
| Bash snapshot过滤 | `build_gitignore`在`0x100509cd4`加载root`.git-ai-ignore`，`0x100509db0`将规则交给`GitignoreBuilder::add_line`，`0x100509e88`build。snapshot在`0x10050eb58`调用此builder；entry filter在`0x1001e2cfc`strip root prefix，再于`0x1001e2da0`调用`matched_path_or_any_parents`，`0x1001e2da4–8`拒绝ignore命中。 |

这些地址可证明当前规则的正常语法与两条已查consumer的过滤关系；不是任意hook、其它linked checkout、服务队列或所有特殊命令的穷尽证明。bash的GitIgnore规则语义与direct的`glob::Pattern`语义不同；当前相对`/**`写法同时满足已查两者。不要改成`/data/build-cache/`：direct matcher没有相应规则标准化，且它拿到的是relative file path。

## 具体producer路径与定向建议

以下只读取live脚本源码，未运行producer、未读取生成payload、未证明当前有活跃写入。规则缺失仅表示上述explicit SourceIgnore层没有对应排除，不等同于已经观察到runtime捕获或可回收字节。

| Producer与原始行号 | 实际生成位置 | 具体处理 |
|---|---|---|
| `scripts/dev/freeze_nc7_source.py:42,44–46` | 验证destination必须属于根`exports/`，随后写源码闭包。 | 这是live writer布局缺口；父source owner应将验证/现行调用改为`ROOT/data/exports`，复用已有`data/exports/**`。根`exports/`被普通`.gitignore:45`覆盖，不能因此断言direct SourceIgnore也覆盖。无需为已迁移历史引用增根新namespace。 |
| `scripts/dev/test_fast.sh:99–120,183–206` | `data/tests/test-fast-<date>.log`及build/layer1/layer2同名前缀日志。 | 可追加`data/tests/test-fast-*.log`，保留测试源码和小型当前结果说明。 |
| `scripts/dev/profile_world2_startup.py:24,30–37` | `data/investigations/startup-2026-09-30/profile-<label>-<frames>-workers-<workers>.log/.csv`。CSV实际writer见`Tests/BalloonSpaceTests/StartupRecoveryTests.swift:194,222–224`。 | 可追加精确topic的`profile-*.log`与`profile-*.csv`；不要排除整个startup topic。`profile-...-summary.json`是小型汇总，不据raw输出推导排除。 |
| `scripts/dev/sample_world2_startup.py:9,13–18` | 同topic的`profile-layout-energy-sample.csv`、`layout-energy-sample-test.log`、`layout-energy-sample.txt`。 | CSV被上条覆盖，另追加两个sample叶子。 |
| `Tests/BalloonSpaceTests/StartupRecoveryTests.swift:196–198,222–224` | 同topic的`profile-settings/settings.json`，以及无OUTPUT override时`startup-profile.csv`。 | 可追加这两个确切生成叶子，保留baseline输入和测试源码；非全局/个人设置读取。 |
| `scripts/dev/liquid_main.swift:572,628–631,660,732–735` | 默认`data/investigations/liquid-water-outflow/images/*-liquid-surface.png`与`vertex-pressure-map.png`，可由参数改变目录。 | 原规则无显式覆盖。PNG可能另被binary过滤拒绝，本轮未证明它实际被capture；如需明确默认生成路径的政策，可追加两条精确PNG规则，不能据此宣称所有自选目录都覆盖。 |

建议父owner采用的相对路径精确增量如下；本执行者未修改`.git-ai-ignore`或producer。PNG两条是明确默认输出范围的可选规则，不是runtime capture漏洞判定。

```text
data/tests/test-fast-*.log
data/investigations/startup-2026-09-30/profile-*.log
data/investigations/startup-2026-09-30/profile-*.csv
data/investigations/startup-2026-09-30/startup-profile.csv
data/investigations/startup-2026-09-30/layout-energy-sample-test.log
data/investigations/startup-2026-09-30/layout-energy-sample.txt
data/investigations/startup-2026-09-30/profile-settings/settings.json
data/investigations/liquid-water-outflow/images/*-liquid-surface.png
data/investigations/liquid-water-outflow/images/vertex-pressure-map.png
```

没有建议`data/**`、整个investigation、源码/资源或仓库级屏蔽。main root规则不自动替代其他linked worktree的root文件；那些checkout的策略未在本有界scope重验。既有`.git-ai-ignore`不会删除原log/blob/object，也不等于4GiBcache与1GiBlog review ceiling的自动生命周期控制。

## 验证与剩余边界

11个选择函数的fresh static collection成功，installed hash与先前版本receipt一致。先前top-level`--help`没有documented readonly ignore-check API；本轮没有造测试fixture，也未运行GitAI命令。当前正常relative `/**`规则可由精确binary静态实现支持；尚无runtime capture测试，未检查服务队列、global配置或opaque正文。

`python3 scripts/dev/storage_check.py`于`2026-10-14T16:19:17Z`完整返回exit1，完整结果保存在[storage-check.json](storage-check.json)。可用空间116,481,966,080B（约108.48GiB），cache scan complete=true、logical 1,013,137,889B，低于4GiB review ceiling。Findings为7个保留工作树disposition warning、`.git/ai`超过1GiB review ceiling的owner-review warning，以及当前总报告第37行到`report/final-hot-storage-audit/README.md`的broken-link error；均交父owner处理，不自动清理。没有编译缓存、临时cache租约、GitAI载荷变化、删除或空间回收；仅在本目录新增说明、复核脚本和ignored证据。父owner另负责规则/producer修改及最终整合回执。

## 后续已实施及最终本地检查

父source owner于2026-10-14T16:23UTC实施了上列九条精确generated叶子规则，并将`freeze_nc7_source.py`的destination验证改为`ROOT/data/exports`；当前`.git-ai-ignore` SHA256为`e2e6fe340aeffa12d7f66400516b4369fd1d07d4a57d72828d5dca5cac0fc51b`。具体修改、AST检查与来源见`data/investigations/storage-consolidation-20261014/prevention/gitai-producer-repair-20261014.json`，原静态收集与原规则SHA保留，不回写旧证明。新增规则使用同一已查installed matcher支持的相对glob语法；没有运行runtime checkpoint/capture测试，不能声称所有linked checkout或队列都已覆盖。

历史命名空间完整不透明保存与实际恢复/独立核验后，已同卷移入项目根deprecated；2026-10-14T17:31UTC元数据完整扫描记录`.git/ai`剩余2,693个普通文件、2,583,758逻辑字节，低于1GiB审阅线。七个捕获时当前/reset上下文、共享控制和零字节持久锁保留。`storage_check.py`随后完整返回exit0、`ok=true`；只有七个托管工作树待其管理方释放的warning，未发现新的GitAI ceiling错误。精确检查见`../gitai-historical-batches/storage-check-final.json`和`../gitai-historical-batches/remaining-gitai-footprint-20261014.json`。移动归因释放为0；Root最终删除有单独回执，不能从log足迹变化推断物理空闲增量。
