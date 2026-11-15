# G隔离事务准备

2026-11-15。此目录只准备新库、核对工具和隔离事务；主库`.git`与任何现有工作树均保持只读。最终切换由主agent独占执行。正式独立候选已通过守恒核对；主agent随后完成主库安装，新HEAD为`3a8b386afbd4023933ee13fd1de07ddda8268a10`。本child未写主库。

## 正式候选状态

`run-final/READY.json`为实际候选回执：新HEAD为`3a8b386afbd4023933ee13fd1de07ddda8268a10`，711批准OID已移出新库，其他90603blob与3197commit完整保全，34479个tree有真实映射，其中8474个tree因批准blob变化。128096个新物理OID与refs可达集合完全一致；1625refs、242个普通commit refs有效tree、两个348项发布fingerprint均通过。246份reflog共681条记录均有实际映射，无未映射OID；macOS的`.git/logs/.DS_Store`6148B单独保存原字节，不作为reflog解析。

最初filter/tree阶段约456秒，后续独立重新delta压缩及最终核对约2046秒，墙钟另含修正与接续间隔。中途仅在隔离库因`.DS_Store`严格解析停止，原错误回执保留；经同源snapshot校验从已验证filter checkpoint接续。脚本新增`--resume-filtered`，仅用于result.git尚未创建的同源已过滤checkpoint。主库写入、checkout写入、原载荷purge均为0。

安装plan在仍有多棵登记worktree时保持阻断；`--allow-pending-worktrees`仅输出标记`installable=false`的只读草案。全部附属worktree由主owner退役后，须不带此参数重新输出最终plan。

## 安装后的保留与旧源码读取

主agent已确认完成主库安装。正常保留本目录方法源码、精确commit/tree/ref/inverse/reflog映射、发布输入核对及事务回执。`STOPPED-PAYLOADS-RETIREMENT.json`给出停止中间库、空余候选壳、重复packing清单、原日志副本和5个自有tmp fixture的精确退役路径及字节，由主agent移入`__deprecated`，用户最后清空。原日志全部字节已经以Base64嵌入`run-final/reflog-map.json`，并与原SHA256核对，raw日志副本可以退役。

读取普通旧源码时，先从`run-final/commit-map.json`查旧commit对应的新commit，再用`git show <new-commit>:Sources/...`。旧replace别名通过`ref-map.json`查其目标。普通源码blob字节保持原OID。

额外保留`run-final/original-changed-git-metadata.jsonl.xz`，仅包含1414个受改写旧commit及8474个受改写旧tree的原始字节，共9888成员；没有任何blob载荷。51,301,708B JSONL以xz的9级参数压为1,481,412B，载体SHA256为`2ed5eb8c28121f6cc418418b84786b85596e96c6e9e1c6ebdd88b5b3624bd180`。已独立解压、解Base64、重建每个Git对象头并核对9888个原Git OID，整流SHA256也一致，见对应metadata receipt。

若要按旧Git OID检查精确旧树/父图，将这些metadata通过原生`git hash-object -t <type> -w --stdin`恢复到一个新建的独立bare仓库，并将当前主库objects设为该独立仓库的只读alternates。每次返回OID必须等于载体记录OID。普通旧源码可在该隔离仓库以旧commit读取。该恢复只用于隔离检查，旧metadata与旧refs不注入已清理主库；711个批准大blob字节不在该载体内。更早已无物理对象的replace旧key仍按项目既有历史恢复入口处理。

安装前plan及READY为形成时的回执，保留其原路径和旧状态文字；安装后objects/refs/index的实际位置由主agent安装回执与当前本节解释。

## 已核事实

- 读取本轮审计G、`git-large-object-candidates.json`、`git-audit.json`、`raw/objects.tsv`及现存refs；711个批准OID无重复，清单SHA256为`eb8668f7871ec57a223eb2ca7fe83fa206ce10227b5447efae8a866758e56209`。
- 主库只读预演时为128990个物理OID，其中91314blob、34479tree、3197commit；1624refs，其中1380个replace。最终执行以新snapshot为准。
- 1380个replace旧key均已无物理对象，目标为现存commit。全部现存commit的raw父对象存在。旧key保留为文本兼容别名，目标映射到新commit；这些ref名字不会保有已经不存在的旧对象。
- 主树HEAD`c3df95ef744bf1d7206fb28b5f2c0d83893c0c4b`与独立版本`f175e8d15e709a3cd3a952e0e000af1b58335e35`分别按348项release inputs逐文件SHA256核对，均为`e9489f57b35c30e50c21d94e38fc2acedc1d162be2065a3c793188be2aa2eb5a`。未运行构建或物理验证。
- `preview.json`记录实际读取结果及refs；它是准备快照，正式候选必须在主agent保全其他工作树源之后重新生成。

## 工具及参数

固定官方[git-filter-repo v2.47.0源码](https://raw.githubusercontent.com/newren/git-filter-repo/v2.47.0/git-filter-repo)与[同版本手册源码](https://raw.githubusercontent.com/newren/git-filter-repo/v2.47.0/Documentation/git-filter-repo.txt)，下载在本目录`tools/`，没有全局安装。

- 可执行源码SHA256：`67447413e273fc76809289111748870b6f6072f08b17efe94863a92d810b7d94`。
- 手册源码SHA256：`49fc9e0ad86d0b44f83e4e7c564f91ac7fdc621b00fe65fe1d76d989fc968268`。
- 本机Git：`2.50.1 (Apple Git-155)`。
- 同版本手册将replace默认值写作`update-no-add`，该下载源码实际默认`delete-no-add`。本脚本显式指定所有相关选项，并禁用原replace解析后独立映射，避免依赖此默认差异。

实际改写只在新建bare库中运行：

```text
python3 tools/git-filter-repo-v2.47.0
  --force --no-gc
  --strip-blobs-with-ids <本次711个精确OID文件>
  --prune-empty never --prune-degenerate never
  --preserve-commit-hashes --preserve-commit-encoding
  --replace-refs delete-no-add
```

环境显式`GIT_NO_REPLACE_OBJECTS=1`。`--force`只作用于本脚本新建的隔离bare库；源码库只通过只读alternates提供对象，不运行原库gc、reset、update-ref、checkout或工作树生命周期命令。正式结果库没有alternates，使用原生`pack-objects`和`index-pack`形成独立对象池。

## 守恒方法

1. 完整列举现存物理commit/tree/blob，批准711个OID仅须是blob。未批准blob全部保留，包括未映射路径、不可达与reflog来源的对象。不会以「不可达」判定其价值。
2. 为每个物理commit在隔离库临时建ref，让官方filter-repo处理全部现存code history。禁止裁剪空提交或退化合并，逐commit核对父图、作者、提交者、日期、encoding和消息字节。
3. 对每个原物理tree，以原生`git mktree`独立计算仅移除批准blob后的期望tree。逐commit根tree必须与该映射一致。原路径同名但OID不同的版本保留；未参与任何commit的tree也有确切映射。新空目录遵循Git提交树语义。
4. 原普通refs映射到新OID；tree型refs也恢复到对应tree。replace的两端有物理对象时分别映射；旧key已缺失时保留其原ref名称。原reflog保存原文和映射清单，不把原reflog作为旧图保留根安装进新库。
5. 新增单一`refs/conservation/git-cleanup-20261115/nonapproved-physical-objects`。其原生inventory tree可达全部未批准blob及映射tree；其父图可达全部现存物理commit的映射。由此常规gc也不会顺手丢掉其他不可达原始输入或源码历史。
6. 最终新pack的物理OID集合必须精确等于保留集合，且711个OID全部不在其中；refs可达OID集合必须与该物理集合完全一致。再检查所有普通commit refs的有效tree，单独启用replace核对语义。
7. 主HEAD和指定release refs按已确认manifest逐项验348个SHA256；之后再列原库物理对象、refs、HEAD和index，任一变化即标记候选过期。只做一次`fsck --connectivity-only --no-reflogs`检查新库连接。

主要输出为`commit-map.json`、`tree-map.json`、`inverse-map.json`、`ref-map.json`、`reflog-map.json`、`protected-release-checks.json`、`source-physical-objects.json`、`pack-keep-oids.json`、`READY.json`及原生filter-repo映射。旧code/tree映射按实际OID保存，未伪造缺失旧对象的内容。

## 主agent操作入口

下面命令默认只预演；`--build`才在新目录中生成候选。输出目录必须不存在。主agent须先完成源保全并建立Git writer静止窗口。

```bash
python3 data/investigations/project-cleanup-audit-20261115/execution/git-transaction/prepare_transaction.py \
  --source ~/Documents/Dev/BalloonSpace \
  --approved data/investigations/project-cleanup-audit-20261115/git-large-object-candidates.json \
  --protect-manifest data/investigations/project-cleanup-audit-20261115/preservation/active-release-inputs.json \
  --protect-ref HEAD \
  --protect-ref f175e8d15e709a3cd3a952e0e000af1b58335e35 \
  --output data/investigations/project-cleanup-audit-20261115/execution/git-transaction/run-final \
  --build
```

得到`READY.json`后，生成只读切换清单：

```bash
python3 data/investigations/project-cleanup-audit-20261115/execution/git-transaction/plan_installation.py \
  --candidate data/investigations/project-cleanup-audit-20261115/execution/git-transaction/run-final \
  --retired __deprecated/project-cleanup-20261115-git-original
```

该脚本再次验证refs/HEAD/index/物理对象集合、候选index和独立对象池，要求只剩1棵登记工作树、无进行中的Git操作和事务锁；它只输出精确旧admin退役、新objects/refs/index安装路径和逆序回退安排，完全不执行移动。

主owner实际切换时，将原`objects`、`refs`、`packed-refs`、`logs`、`index`、`ORIG_HEAD`与`FETCH_HEAD`的现存项，逐项无覆盖移动到新建`__deprecated/.../original-git/`。保留主`.git/HEAD`分支名、`.git/config`与hooks原位。把独立候选的objects/refs及准备好的candidate-index无覆盖移入原路径，逐步记journal；失败按相反顺序移回。只接受本轮已确认的空stage，checkout全部字节保持原位。原Git材料、停止的rewrite库和旧测试载荷最终都交用户从`__deprecated`自行清空；脚本没有purge步骤。同卷移动物理回收为0B。

正式运行预计需数GiB临时空间；至少保持10GiB可用空间。脚本在多个阶段核查余量，原库不缩减，重写中间库和最终结果会暂时并存。若30分钟仍未返回应由主agent检查进程及log并报告，不把部分结果视为完成。

## 小型验证与剩余边界

`smoke_test.py`在系统tmp目录创建自有fixture，实测：同路径其他blob版本保留、code字节保留、不可达commit/孤立blob/tree保全、tree型ref、存在与缺失两种replace key、旧hash消息保留、新pack完全独立、所有物理对象有conservation根、candidate-index及只读安装plan。结果见ignored的`smoke-result.json`。fixture仅验证事务工具语义，主库正式候选须另行执行。

当前脚本遇annotated-tag对象、签名/mergetag等扩展commit头、shallow主库、非空stage会直接停止；本次主库实查没有这些对象/头，stage为空。以后若新增，先扩展相应守恒核对。历史notes叶路径保持字节不改，旧commit引用通过实际映射查询。工作树dirty/untracked值由主agent的工作树保全流程负责，此工具在任何阶段都不写checkout文件。

本目录产物的增量字节结算与临时fixture清单见`PREPARATION-RECEIPT.json`；最终storage_check由主agent在完整清理里程碑统一运行。
