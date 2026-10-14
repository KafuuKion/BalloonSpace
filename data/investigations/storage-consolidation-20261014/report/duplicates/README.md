# 已注册工作树重复文件与冷候选盘点

核对日期：2026-10-14。此盘点补充结构验收重开后的工作树证据。它记录字节相等事实、分类和mtime线索，不据此授权删除、移动、打包或关闭任何工作树。

## 结果

原生`git worktree list --porcelain`登记的33棵项目工作树均按精确根目录核对：21棵位于`data/worktrees/`，6棵位于Codex工作树根，另6棵位于本项目的旧任务恢复目录。后两组只读取原生登记返回的工作树根，没有遍历其父目录。另有项目主checkout，未把它的普通文件纳入本重复哈希盘点，避免把本机活动主树与33棵linked worktree混算。

33棵工作树含428,454条纳入的普通文件路径，逻辑字节总和32,303,213,042B，按路径累加的分配字节33,294,860,288B。后者是`st_blocks*512`路径总量，不等于APFS独占物理用量。31,428,689,540B落在至少两个不同inode的同尺寸候选组中；利用已捕获SHA和本次稳定身份哈希，得到16,065组精确字节重复，超出每组保留一条路径后的重复逻辑字节为30,079,788,354B（所选路径逻辑字节的93.1%）。这不是可回收物理空间预测。

重复组的主要路径是试验CSV、JSON/NDJSON结果、演示视频和资源文件：

| 重复文件相对路径 | 路径数 | 单文件大小 | 重复路径超额逻辑字节 |
|---|---:|---:|---:|
| `data/investigations/deflated-idle-vibration/slack-candidate/seven.vertices.csv` | 30 | 35,864,790B | 1,040,078,910B |
| `data/investigations/deflated-idle-vibration/corrected/baseline-seven.vertices.csv` | 30 | 35,813,567B | 1,038,593,443B |
| `Resources/AppIcon/AppIcon.psd` | 32 | 24,118,382B | 747,669,842B |
| `data/investigations/deflated-idle-vibration/corrected/treble-diagnosticSelfCollisionOff.vertices.csv` | 30 | 8,290,634B | 240,428,386B |
| `data/investigations/rehaul-2026-09/behavior-prototype/candidate-coupled-material-step/notes-objective-material-dissipation-full-2026-09-23/full-results.json` | 28 | 8,606,653B | 232,379,631B |
| `data/investigations/rehaul-2026-09/behavior-prototype/phase3-integration-bfd-2026-09-24/dynamics/results-ball-kw0.ndjson` | 28 | 4,152,861B | 112,127,247B |

这些文件是保留的项目实验/资源证据。mtime显示所列大文件样例最近落盘时间在2026-10-02附近。全部SHA重复组的最新副本mtime最早为2026-09-19；没有“所有副本mtime均早于核对日前30天、重复超额至少10MB”的重复组。使用“当前mtime距核对日超过30天、目录内最大文件mtime也超过30天、每棵树逻辑字节至少100MB、至少两棵树重复出现”的机械筛选时，调查目录中没有命中目录。此结果只能说明重复组至少有一份近期mtime，不能证明所有成员都活跃；也不能把较旧成员判成可清理。

分类字节总量为：source 981,423,183B、documentation 1,022,221,634B、cache 688,714,682B、build artifact 88,221,743B、其它项目artifact 29,522,631,800B。后者主要是留存的试验结果、轨迹和素材。精确重复逻辑字节分别是source 897,648,599B、documentation 960,120,529B、cache 2,083,000B、build artifact 25,181,938B、其它项目artifact 28,194,754,288B。分类规则见`census_duplicates.py`。

## 方法、保全与范围界限

先按文件大小聚合候选；单尺寸只有一个不同inode的路径不读内容，作为非候选单例。对21棵已搬迁工作树，只有当本轮`device/inode/size/mtime_ns`都匹配此前`files-after.jsonl`时才复用SHA。227,081条路径符合该条件。其余候选执行SHA-256，使用不跟随符号链接的文件句柄，并在读取前、打开后、读取后复核inode、大小和mtime；199,228条路径、12,168,390,621B通过稳定性检查。0条哈希候选不稳定，0条同尺寸候选遗留未哈希。33棵中没有重复inode路径组；检测到的字节重复均来自不同inode的SHA-256一致组。

不读取符号链接目标、FIFO或其它特殊节点；不读取或哈希`.git/ai`、`.aws`、`.codex`、`.ssh`、`.env*`、凭据/密钥/签名材料。仅扫描这33个Git精确登记根，不检查其父目录、其它项目或个人目录。项目主checkout剩余文件、`data/exports/`、其它主题调查目录、主checkout下的`data/__deprecated/`和主仓库的GitAI控制数据仅有覆盖盘点元数据或由各自owner另行审计，不在本文件的字节重复哈希范围内。

## 机器可读证据

- [逐组SHA/路径JSONL](duplicate-groups.jsonl)：每一组SHA相等路径、哈希、分类、mtime和分配字节。
- [逐路径SQLite](duplicate-census.sqlite)：纳入/排除原因、大小、mtime、inode、分类、SHA及来源，可用SQLite查询。
- [汇总](summary.json)：范围、候选/单例字节、分类比例、哈希来源、重复总量与最大组。
- [mtime候选](cold-candidates.json)：大于100MB且在至少两棵树出现的调查目录及其后代mtime，只作进一步复核线索。
- [全覆盖输入](../coverage/coverage-summary.json)、[登记清单](../coverage/git-worktree-registry.json)、[覆盖完整性回执](../coverage/coverage-integrity.json)：34个root含项目主checkout，目录行匹配167,182/167,182，stat错误为0；未读文件内容。
