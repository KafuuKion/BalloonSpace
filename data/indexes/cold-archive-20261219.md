# BalloonSpace历史资料冷存

2026-12-19从`main@5f6c072df`建立7组冷存，范围见[原归档清单](<redacted-private-drive-link>)末节。本机后续整理按[1.5.113清单](<redacted-private-drive-link>)执行。表中路径是冷存包内的原始位置。恢复请使用Drive，日常查询只读取项目内保留的索引。

截至本机审计，已迁出62265项。第02组与两个独立Git仓库重合的5669项仍随原仓库保留，以保护未入包的Git和GitAI数据。第04组保留Git跟踪的程序、映射和回执，原始数据池由Drive恢复。第06组保留空的`data/exports/`作为新交付入口。

第04组的7片原件同时用于[11月15日暂停快照恢复](drive-2d-20261229.md)。保留原名、卷号和校验清单。

## 恢复入口

[Google Drive私有冷存目录](<redacted-private-drive-link>)包含分卷和`SHA256SUMS.txt`。目录ID为`1rRQg3j9g-AJn5iSVyByX94pd9eD9iZjq`。每组按下表编号开头。单卷上限96MiB，06和07为完整包。

| 编号 | 仓库相对路径 | 条目 | 包字节 | 卷数 |
| --- | --- | ---: | ---: | ---: |
| 01 | `data/source-candidates/balloonspace-user-files-20261128/` | 48157 | 1689482420 | 17 |
| 02 | `data/archives/interaction-audit-20261129/` | 5774 | 390965203 | 4 |
| 03 | `data/investigations/interaction-audit-20261129/` | 7091 | 768392057 | 8 |
| 04 | `data/investigations/project-cleanup-audit-20261115/` | 652 | 676034046 | 7 |
| 05 | `data/archives/balloonspace-b94-recovery-20261127/` | 84 | 345261117 | 4 |
| 06 | `data/exports/` | 5024 | 46082389 | 1 |
| 07 | `data/source-candidates/native-c32-r23-postreview/` | 1152 | 39352943 | 1 |

共67934项，含4个符号链接。逻辑大小8971449785字节，分配9131511808字节，整包共3955570175字节。排除跨项目文件62项、可能包含桌面隐私的截图28项、仅限本机资料4项、`.DS_Store`和Git元数据包各1项，另跳过两处`.git`目录。本次移动0字节，回收0字节。

## 校验与解包

已从Drive逐文件回读42个数据文件和[校验清单](<redacted-private-drive-link>)，核对归属目录、未共享状态、大小和SHA-256。43个文件合计3955575466字节，目录回读无重名、缺卷或额外文件。[逐文件回执](cold-archive-20261219.csv)记录云端文件ID、修改时间、字节数和校验值。

1. 将42个数据文件和校验清单下载到独立空目录。核对`shasum -a 256 SHA256SUMS.txt`结果为`396c37fae7cb6cd4c5a59bca487606516dd846f56afda56694f61b0ffd56d29c`，再运行`shasum -a 256 -c SHA256SUMS.txt`。
2. 按三位卷号从小到大拼接同一组。例如在该目录中运行`cat 01-*.tar.zst.[0-9][0-9][0-9] > 01.tar.zst`，核对整包SHA-256。06和07直接校验。
3. 在短路径下新建空目录并进入，使用`zstd -dc ../01.tar.zst | tar -xf -`恢复相对路径。01含深层目录，使用相对路径校验。先在独立目录核对需要的内容，避免覆盖现有工作区。

| 编号 | 整包SHA-256 |
| --- | --- |
| 01 | `7eb85f39da801957f2cf862e66a0c0909588a7043cc937ae8257013fbde3097e` |
| 02 | `f1c5025e4c5be0b87744e16931c3a265384dd3074ca09b94036cf23dfe853fcd` |
| 03 | `806a1b5744f2c21fba80c23e4e185a601624279c1f7724ba1fdd90c8020aa5c3` |
| 04 | `51f715c89f380ea42f56e1829d524b02b2d00415f48d2d77cb23384a2d068afa` |
| 05 | `36f5a10c972b8406de375493c93bf8cf63db6bc75eb3a3b7a1691d7c4e443dd6` |
| 06 | `f9f47fccebf74c75f8ec867ae1574343c82a733271088e334bb5a10aea4a924a` |
| 07 | `7427753599b84d30c2b05eace47945245532c3d192c523bbe092378344d06880` |

归档时已独立恢复7组并对照成员清单，分卷按序拼接后整包校验一致。本机整理时重新核对云端43个文件的ID、归属、修改时间、大小和SHA-256，均与回执一致。

## 历史查询

关键词、旧提交号和文档路径可直接按[历史查询说明](experiment-history.md)检索。完整旧源码正文和已退役的空目录明细按需恢复第04组。在独立目录放置与`fce6ba8a8`对应的已跟踪文件，再将核验过的第04组解压到该目录，按[原始读取说明](../investigations/project-cleanup-audit-20261115/preservation/README.md)运行读取程序。保留当前项目和本地用户资料原样。
