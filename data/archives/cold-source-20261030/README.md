# 冷源码和旧产品恢复入口（2026-10-30）

三个已释放展开树分别由 `cold-01-20261030.json`、`cold-03-20261030.json`、`cold-04-20261030.json` 映射至同编号 `.tar.xz`。每个 JSON 的 `members` 含类型、mode、UID/GID、mtime、flags、逐文件 SHA 和链接目标；`references` 将旧精确恢复源映射到 archive/member。冻结旧回执保留原路径，通过本入口解释迁移。三个载体已独立解包并逐成员比较内容及元数据；保存前确认无 xattr、ACL 和非零 flags。

恢复某树：先按相应 JSON 中 `archive_sha256` 核验载体；确认 JSON 的 `source` 目标路径不存在，再在该路径的父目录运行 `/usr/bin/tar -xpf /绝对路径/cold-XX-20261030.tar.xz -C /原路径父目录`。禁止覆盖已有文件；恢复后按 JSON 的 members 重新核对 SHA 和元数据。对现有精确重复恢复引用，先恢复整个来源树，再依旧回执从原来源路径复制。归档不保证被永久删除的无关旧数据恢复。

`donut-world-batch-b46d344d/run-01/product` 的普通成员现由 `cold-05-20261030.json` 和同编号归档恢复，40 条已知引用已列入成员映射；带 hidden flag 的 `Resources/.DS_Store` 及其他特殊成员仍留原位。

`cold-06-20261030.json`、`cold-07-20261030.json` 分别映射 storage-consolidation 的 report/ 和 root/ 已迁移普通报告成员；README、最终摘要、活索引、审批和脚本等保留原位。三份清单以项目相对路径作为 archive member，状态为 removed 的成员如需恢复，先校验清单中的 archive_sha256，确认原路径不存在，再在项目根执行 `/usr/bin/tar -xpf /绝对路径/cold-XX-20261030.tar.xz -C /项目根 项目相对成员路径`，恢复后核对清单的 SHA 和元数据。现存文件不得覆盖。

2026-11-04：为修复现行 `resolve_legacy_path.py` 的输入，按上述方法从 `cold-07-20261030.tar.xz` 恢复 `data/investigations/storage-consolidation-20261014/root/duplicate-export-verification.json`。载体 SHA-256 为 `bf45502c7a3d3e88e1be1dd093f8a8fc23a6d9257c437259fc74d06f25364d72`；恢复成员 4,267 B，SHA-256 为 `68bbb763d13260e04780e510394cdcb38526afd8b950b3bb0fcf1c34ebf49a41`，mode 644、UID 504、GID 20、flags 0，与清单一致。解析器 `--help` 已恢复可运行。冻结清单原有 `removed` 状态不改写，现行路径现已重新存在；载体保留。

2026-11-04 后续：为修复现行文档链接，从 cold-06 恢复 `report/` 下的 `codex-six-date-cleanup-acceptance-20261015.md`、`reboot-readiness.json`、`drive-backup/gitai-upload-blocker-20261014.json`、`storage-growth-20261022/APPROVED-CLEANUP-RESULT.md` 和 `storage-growth-20261022/POST-DELETE-SPACE-DIAGNOSIS.md`；从 cold-07 恢复 `root/` 下的 `release-conserved-gitai-forensic-stage12-20261014.completed.json`、`release-deprecated-completed-20261014.json`、`git-normal-integration-completed.json` 和 `CLAUDE.md.before`。前缀均为 `data/investigations/storage-consolidation-20261014/`。九个成员共 52,614 逻辑字节、73,728 分配字节；恢复前确认原路径不存在并核验两个载体 SHA，恢复后核对各成员 SHA、大小、mode、UID/GID、mtime 和 flags。冻结清单仍记录当时的 removed，以上原路径现已重新存在；载体保留。

同日现行 `data/indexes/data-lifecycle.json` 将 53 个缺失引用改指本目录对应清单，逐条保留原路径、成员 SHA、载体身份及恢复范围。相关 39 个载体及 53 个成员内容大小和 SHA 已核验；此不声称本轮重验各载体全部成员元数据。`cold-04` 的两个成员使用整树恢复，不能按其他清单的单成员步骤恢复。

## 固定41个 exports 主题（2026-10-30）

[主题恢复索引](exports-fixed-recovery-index-20261030.md)指向逐主题 `exports-fixed-NN.json` 和同名 `.tar.xz`。各 JSON 的 `members` 以原项目相对路径为键，包含原文件 SHA/元数据及受影响恢复引用；只对状态为 `removed` 的成员使用该映射。恢复前核对 JSON 中 `archive_sha256`、确认原路径不存在，然后从项目根执行 `/usr/bin/tar -xpf /归档绝对路径 -C /项目根 原项目相对成员路径`，再按清单核 SHA/元数据；不得覆盖现有路径。17 条在本批前已经迁移的 certified-current 恢复源仍由 `cold-04-20261030.json` 定位。
