#!/usr/bin/env python3
"""Refresh concise current consolidation reporting from exact durable receipts.

Does not move, delete, write Git metadata, or infer unique physical reclamation.
Final acceptance is a separate, explicit coordinator receipt.
"""
import datetime
import hashlib
import json
import os
from pathlib import Path

BASE = Path(__file__).resolve().parents[4]
REPORT = BASE / "data/investigations/storage-consolidation-20261014"


def read(path):
    return json.loads(path.read_text())


def sha(path):
    h = hashlib.sha256()
    with path.open("rb") as f:
        for block in iter(lambda: f.read(8 * 1024**2), b""):
            h.update(block)
    return h.hexdigest()


def write(path, value):
    path.write_text(json.dumps(value, ensure_ascii=False, indent=2) + "\n")


now = datetime.datetime.now(datetime.timezone.utc).isoformat()
completed = []
for path in sorted((REPORT / "root").glob("*completed*.json")):
    try:
        value = read(path)
    except (ValueError, OSError):
        continue
    if (isinstance(value, dict)
            and value.get("state", "").startswith("deleted-authorized")
            and isinstance(value.get("logical_bytes_removed"), int)):
        completed.append(dict(receipt=str(path.relative_to(BASE)),
                              receipt_sha256=sha(path), **value))
before = read(REPORT / "storage-accounting.json").get("before", {})
free = os.statvfs(BASE).f_bavail * os.statvfs(BASE).f_frsize
accounting = dict(
    schema=3, measured_utc=now, before=before,
    after=dict(free_bytes=free, phase="Current exact-release receipt checkpoint"),
    observed_global_free_space_delta_bytes=free-before.get("free_bytes", free),
    attributable_freed_bytes=None, same_volume_moves_freed_bytes=0,
    deleted_path_logical_bytes=sum(row["logical_bytes_removed"] for row in completed),
    completed_exact_release_receipts=completed,
    accounting_scope="Removed regular-file path bytes include original retirements, duplicate carriers, generated builds, private/COW recovery images and actual restoration tests. They are not an estimate of original user-data size or unique physical blocks freed.",
    observed_fluctuation_reason="The user confirms unrelated local projects/tasks run concurrently. APFS clone/shared extents and hardlink aliases also affect volume-level free space; no global change is attributed wholly to this task.",
    native_git_maintenance=dict(evidence="git-maintenance/object-conservation-after.json",
        all_original_objects_preserved=61814, redundant_loose_ids_represented=61813,
        native_file_allocated_footprint_reduction_bytes=1423773696,
        actual_volume_physical_reclaimed_bytes=None),
    gitai_maintenance=dict(evidence="gitai-maintenance/verification-summary.json",
        cow_duplicate_targets=4209, duplicate_logical_pool_bytes=244492716,
        actual_volume_physical_reclaimed_bytes=None),
    measurement_limit="Point-in-time measurements; no continuous global monitoring. Main-pack hardlink aliases and clone-shared restoration images are explicitly recorded in individual deletion receipts.",
    remaining_disposition_entry="approval-only-actions.json")
write(REPORT / "storage-accounting.json", accounting)

acceptance_path = REPORT / "report/final-acceptance.json"
accepted = acceptance_path.is_file() and read(acceptance_path).get("accepted") is True
state = "最终本机整理验收通过；活动Donut主题、7个托管工作树及具体异地发布待办见下文。" if accepted else "本机文件处置已关闭：全归档1257文件逐项审阅、133个标准包真实恢复命令及GitAI守恒已通过；正常Git路径提交及最终独立身份核对正在收尾，异地发布阻断单列。"
gib = free/1024**3
removed = accounting["deleted_path_logical_bytes"]/1e9
old_report = REPORT / "root/README-before-final-closeout-20261014.md"
if not old_report.exists():
    old_report.write_bytes((REPORT / "README.md").read_bytes())
text = f"""# BalloonSpace 本机工作区整合 — 2026-10-14

{state}

已实际整理并释放空间。17个根 `.build*` 入口已消除；`.claude` 仅保留工具设置；`BalloonSpace-data` 已合入唯一 `data/`。23个散落任务目录进入 `data/investigations`，其内部构建、候选源码、重复材料与冷证据逐项保存或退役。26个普通历史Git工作目录经完整重建和身份核验后退役；7个托管原件由父任务明确保护。没有修改产品 `Sources/Tests`、强行合并实验分支、启动App或操作界面。

报告测量时可用空间 **{free:,} B（{gib:.2f} GiB）**。已完成{len(completed)}份精确删除回执，合计 **{removed:.3f} GB文件路径逻辑字节**；其中包含生成的恢复测试和共享副本，不能称为同量物理回收。起点可用空间为{before.get('free_bytes', 0):,} B，整盘变化受并行任务与APFS共享影响；同卷移动始终释放0 B。[空间账目](storage-accounting.json)保留每批前后观测、准确清单与SHA。

## 目录前后

```text
之前                                  现在
BalloonSpace/                         BalloonSpace/
  .build* ×17                           Sources/ Tests/ Resources/ balloon-assets/
  .claude/worktrees/ ×20                 scripts/ packaging/ docs/requirements/
  exports/、根任务输出                    PROJECT_STATUS.md / PROJECT_MAP.md
  data/ 下分散任务和deprecated            PROJECT_LAYOUT.md / AGENTS.md
BalloonSpace-data/                        build/（版本化交付物；用途逐项审阅）
                                         data/
                                           archives/       冷包与恢复入口
                                           investigations/ 按既有主题索引
                                           exports/        出站包与原回执
                                           build-cache/swiftpm/main,dev
                                           build-evidence/  保留证据
                                           worktrees/       1个受保护本机托管树
                                           indexes/         一套发现索引
                                           assets/perf/physics/research/tests/source-candidates/
                                         __deprecated/     唯一随时可删除边界
```

没有转发symlink森林。历史原路径保留在冻结证据中；[旧路径查询器](resolve_legacy_path.py)通过[迁移台账](migration-ledger.json)和[恢复索引](archive-recovery-index.json)给出真实当前目标或归档成员。原始逐文件清单、复杂操作journal与metadata证据已封存为可恢复冷成员，当前索引保留其旧路径、正文SHA与归档位置，不以README的hash替代原回执hash。

## 可恢复数据与已释放材料

[统一归档入口](../../archives/README.md)和[全归档文件审阅](report/archive-all-items/final-coverage/README.md)覆盖冷包、manifest、恢复recipe及原始控制。使用 `xz -9 -T1` 保存难重建的数据，压缩完整性、全成员集合/正文hash/metadata及实际新目录恢复都先通过，再将原件及成功恢复副本移入 `__deprecated`。未知历史toolchain、冻结绝对symlink和仅局部恢复的旧包均保留其真实限制，没有靠目录名宣称可重编或完整发布。

调查与交付目录的编译缓存审阅、源候选保全和完整498条编译目录闭环在[最终热数据审阅](report/final-hot-storage-audit/README.md)。Notes大轨迹、Rope候选与wiring历史源码、SVG混合证据、Connected496输入及恢复副本均已完整保存后释放。Connected496的旧gzip改为xz节省184,342,400个载体字节，精确TAR流及全成员可恢复；并不承诺复现原gzip封装字节。曲线不透明设置保留为可恢复冷包，不解读或覆盖其值。

[原生Git守恒](git-maintenance/README.md)：61,814个原对象全部保留，61,813个松散副本由新pack完整代表；refs/reflogs、34组admin/index、603个GitAI引用及dangling集合守恒，严格pack检查、隔离对象恢复与fsck通过。没有可达性/年龄expiry、历史改写、worktree remove/prune。原生文件分配计量减少1,423,773,696 B，与物理回收分开。

[工作树保全](worktree-lifecycle/README.md)保存245个baseline外独立commit、dirty patch、untracked/ignored值、原index、branch/HEAD及macOS metadata。26个普通/历史原件和成功重建副本已经退役；7个托管原件等待管理方受支持释放，不能按普通目录处理。[Drive重组索引](report/drive-backup/reassembly-manifest.json)包括真实新鲜下载验证及完整恢复recipe，最终证据包SHA为 `a6a92e3160ea91aea59e5145a04b7626cd074f78c396c75786d8443bedd4e890`。

[GitAI冷保存](../../archives/gitai-current-preservation-20261014/README.md)按不透明字节保全历史日志，使用手动原路径重载门禁。安装的1.4.49-trip不会自动查找 `data/archives`；将来checkout/reset到相应历史上下文前须先按精确recipe恢复，不覆盖现存日志。最大的74262历史日志2,509,352,410 B已保存为174,769,308 B冷包，真实恢复与独立metadata/hash审阅通过，原件与测试副本已按Stage12删除。其余6批共2,815,607,532 B已完整保存为404,607,328 B冷载体并实际恢复，271个历史单位已退役，六批post-move独立核验及Stage14精确删除回执已关闭。活动GitAI日志正文降至2,583,758 B；这是日期化当前上下文，不是永久零增长保证。4,209个精确重复blob的private-write COW表示已完成；未改变全局GitAI服务、queue或制造消费marker。

## 现行资料与复发预防

[当前状态](../../../PROJECT_STATUS.md)、[需求](../../../docs/requirements/confirmed-current.md)、[约束](../../../docs/requirements/constraints.md)、[完整输入要求](../../../docs/requirements/input-interaction-long-term-2026-10-14.md)和[文档SHA清单](docs/document-versions.json)区分已确认要求、旧裁决、提案、限定fixture证据和实际集成代码。原始Word、Q1–83、完整旧状态/地图保留；25组需求对应原规格30个章节。r67三件必要cloud资料SHA已核对，未下载554项全部实验；父任务负责接回最终cloud增量，不以本机存储快照覆盖新的实验。

气体循环仍是当前发布优先级，液体/气液共存延后；Treble交叉仍开；Donut父任务报告cloud完整1920 CPU cycle完成并备份，精确新pin待接回，独立本机GPU/Core限定8×3视图和169 impulses已完成、归属零差异，173边界拒绝及14 missing/12 extra仍使GateA开放，GateB未运行。v1已完成冷保存；v2一次2180-case数值batch出现148个subnormal相关差异及31个nonfinite位输出后停止；正常范围单独零差异，后续GPU夹具/AppGateB/World未跑，仍无发布接受。v2阶段已释放，521个文件/616条路径的完整实际恢复通过，80,651,047 B原件及成功恢复副本Stage18删除；主包和closeout新鲜Drive回读通过，39,896 B补充元数据仅本机保全，具体上传阻断单列。随后父任务重新预留整个Donut主题直至整体GPU工作流显式结束，已核验的冷保存继续有效，当前续接夹具与有用GPU构建值复位；后续短阶段完成不再自动触发冷迁移。Notes本机Core精确1000步parity零差异，candidate settle/compress/held均值17.214/30.872/97.150ms仍超4.167ms子步预算；native/cloud在step400起的差异未定位，不能推导Mac FPS或发布接受。长期Command整体固定/局部形变与触摸板模式的完整原文保留。目录整理没有改变产品优先级。

[引用修复报告](repaired-reference-report.md)区分当前调用修复与冻结历史路径；全量证据通过台账查询。Build入口固定 `data/build-cache/swiftpm/main` 或 `dev`；临时 `tasks/<slug>` 必须登记、完成时关闭。任务结束要求整合有用源码和摘要、索引证据与恢复资料、处置可重建cache，再运行只读 [storage_check.py](../../../scripts/dev/storage_check.py)。SwiftPM4 GiB、GitAI1 GiB是owner审阅提醒，扫描不完整直接失败；没有破坏性自动过期策略。

[最终独立预防验证](report/prevention-final-independent/README.md)记录测试、实际扫描与剩余7棵托管树警告。107处属性恢复helper缩进错误已修复并保留逐项前后SHA和原始preimage；生成模板与只读checker均加入语法检查。独立命令测试另发现目的目录GID继承条件，133个当前标准恢复入口已全部执行修正后的实际命令，展开62,076,913,350 B、358,910个Source成员与602个扩展属性全部通过；3个完整封装App严格签名通过，14个历史诊断App保留其原本未封装限制、精确MachO严格签名通过。完整范围及旧失败记录见[独立恢复验收](report/standalone-restore-acceptance/README.md)。`.gitignore` 排除大证据、冷载体和完整forensic清单；`.git-ai-ignore` 排除生成cache/交付/归档和本次forensic材料，NC7导出writer也已修复为 `data/exports`。安装二进制的递归glob调用路径已静态核对，未冒称实际checkpoint runtime捕获测试通过。

[正常Git路径整合回执](root/git-normal-integration-completed.json)记录最终提交身份、暂存范围及未改动的产品基线；提交后的产品源码核对单独保存。父任务cloud接回使用[本机整合增量](cloud/LOCAL-CONSOLIDATION-DELTA-20261014.md)，保留最新cloud身份，不覆盖后续实验。

## 剩余边界

[具体剩余动作](approval-only-actions.json)包含7个受保护托管树的受支持管理释放、精确GitAI包的可选Drive上传、88,084 B的133归档恢复修正说明包上传，以及39,896 B的Donut v2补充元数据上传。两份小包均在本机完整通过；三项上传各被自动审批两次拒绝，已请求精确文件/目的地批准，没有改用其他路线。用户直接批准本次空间释放删除，只在 `__deprecated`/本任务tmp边界执行；未直接删除其他文件。常规10 GiB余量仍是未来默认；临时5 GiB许可只限这次任务。[重启准备记录](report/reboot-readiness.json)列出任务暂存处置及持久恢复位置，没有执行重启或处理其他项目tmp。

自动审批两次拒绝将174,769,308 B的不透明GitAI历史包上传到Drive Dot文件夹 `1GaEFgUAmCHPVAspTwaa_6Kg4rfQKR1Wx`，理由是通用上传批准未明确覆盖此敏感正文。已停止该上传及替代路线；本机完整保存和真实恢复不受影响，不声称有异地备份。精确行动和两次原始理由见[阻断回执](report/drive-backup/gitai-upload-blocker-20261014.json)。
"""
(REPORT / "README.md").write_text(text)
print(json.dumps(dict(exact_release_receipts=len(completed),
                     removed_path_logical_bytes=accounting["deleted_path_logical_bytes"],
                     free_bytes=free, accepted=accepted)))
