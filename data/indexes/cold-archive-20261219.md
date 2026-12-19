# BalloonSpace历史资料冷存

2026-12-19按[归档清单](<redacted-private-drive-link>)全文末节的修订范围，从`main`的`5f6c072df`工作区归档7组未跟踪载荷。只收录表中目录下通过筛查的内容。保留本地原件、已跟踪的审计回执与引用路径。第4组仍有`experiment_history.py`和`history_identity.py`引用。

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

本地7组均已独立恢复并对照成员清单，分卷重新拼接后整包校验一致。临时回执在`$TMPDIR/bs-cold-abdt19a4/ready/`的`*.receipt.json`、`*.members.jsonl`和`drive96/`。
