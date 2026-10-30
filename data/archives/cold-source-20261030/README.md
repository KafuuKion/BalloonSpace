# 冷源码和旧产品恢复入口（2026-10-30）

三个已释放展开树分别由 `cold-01-20261030.json`、`cold-03-20261030.json`、`cold-04-20261030.json` 映射至同编号 `.tar.xz`。每个 JSON 的 `members` 含类型、mode、UID/GID、mtime、flags、逐文件 SHA 和链接目标；`references` 将旧精确恢复源映射到 archive/member。冻结旧回执保留原路径，通过本入口解释迁移。三个载体已独立解包并逐成员比较内容及元数据；保存前确认无 xattr、ACL 和非零 flags。

恢复某树：先按相应 JSON 中 `archive_sha256` 核验载体；确认 JSON 的 `source` 目标路径不存在，再在该路径的父目录运行 `/usr/bin/tar -xpf /绝对路径/cold-XX-20261030.tar.xz -C /原路径父目录`。禁止覆盖已有文件；恢复后按 JSON 的 members 重新核对 SHA 和元数据。对现有精确重复恢复引用，先恢复整个来源树，再依旧回执从原来源路径复制。归档不保证被永久删除的无关旧数据恢复。

`donut-world-batch-b46d344d/run-01/product` 的普通成员现由 `cold-05-20261030.json` 和同编号归档恢复，40 条已知引用已列入成员映射；带 hidden flag 的 `Resources/.DS_Store` 及其他特殊成员仍留原位。

`cold-06-20261030.json`、`cold-07-20261030.json` 分别映射 storage-consolidation 的 report/ 和 root/ 已迁移普通报告成员；README、最终摘要、活索引、审批和脚本等保留原位。三份清单以项目相对路径作为 archive member，状态为 removed 的成员如需恢复，先校验清单中的 archive_sha256，确认原路径不存在，再在项目根执行 `/usr/bin/tar -xpf /绝对路径/cold-XX-20261030.tar.xz -C /项目根 项目相对成员路径`，恢复后核对清单的 SHA 和元数据。现存文件不得覆盖。

## 固定41个 exports 主题（2026-10-30）

[主题恢复索引](exports-fixed-recovery-index-20261030.md)指向逐主题 `exports-fixed-NN.json` 和同名 `.tar.xz`。各 JSON 的 `members` 以原项目相对路径为键，包含原文件 SHA/元数据及受影响恢复引用；只对状态为 `removed` 的成员使用该映射。恢复前核对 JSON 中 `archive_sha256`、确认原路径不存在，然后从项目根执行 `/usr/bin/tar -xpf /归档绝对路径 -C /项目根 原项目相对成员路径`，再按清单核 SHA/元数据；不得覆盖现有路径。17 条在本批前已经迁移的 certified-current 恢复源仍由 `cold-04-20261030.json` 定位。
