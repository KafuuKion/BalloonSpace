# 历史App完整冷保存执行回执

2026-10-14完成17个App冷保存和原件退役。完整冷正文在[冷包和离屏恢复入口](../../../../archives/historical-versioned-apps-20261014/README.md)，规范回执在[verification.json](../../../../archives/historical-versioned-apps-20261014/verification.json)。没有产品源码/测试/参数/UI变更、编译、App启动、Git写入或直接删除。

| 证据 | 结果 |
|---|---|
| `preflight.json` / `process-live.json` | 独占source owner；最新project进程仅GitAI owner，无App/build/compiler；source和restore lsof无句柄，10 GiB余量通过。 |
| `package-created.json` | 357源项，255文件，272,363,648 B；360冷成员；xz9/T1载体14,019,520 B，完整性和打包后source CAS通过。 |
| `restoration-proof.json` / `restoration-metadata.json` | 实际冷包独立全恢复；全部正文/metadata/private inode及17个deep/strict原CDHash通过。未使用原件正文作为恢复来源。 |
| `retirement-preconditions.json` / `retirement-journal.json` | 最新进程/lsof与source/restore CAS后18次同卷rename：17个App原件及1个完整恢复测试树。source正文及restorable metadata不变，原device/inode不变；顶层ctime仅记录rename正常改变。 |
| `protected-bundles-unchanged.json` | 5个明确保护raw App的全部文件SHA、mode/UID/GID/nsmtime与原audit相同，严格签名通过。 |
| `storage-check.json` | 收工只读检查，实际finding另记；不自动清理。 |

精确可删除边界为 `__deprecated/historical-versioned-apps-20261014/`，source和restore合计544,727,296文件路径逻辑字节。移动本身不释放空间；最终删除和空间释放由root协调者拥有。冷包/源metadata/完整成员manifest/recipes都在边界外。待root登记中央恢复索引和迁移台账后提供原路径到 `payload/<原路径>` 的统一发现；本owner未编辑中央文档。

首次尝试仅留下0 B载体，原因是macOS的xz在Homebrew而非 `/usr/bin`，已保存`attempt01-*`控制并更正可执行路径后成功。进程初次分类把GitAI的系统Python.app误归为产品App；原观察保留在`process-live-attempt01.json`，现行receipt明确更正，只认project build App和compiler生产者。原app/provenance值均未解码或改写。

此结果不产生发布接受、精确重编保证或异地备份。当前冷包完整恢复未留未解决的metadata或签名门；五个raw包保留范围不变。
