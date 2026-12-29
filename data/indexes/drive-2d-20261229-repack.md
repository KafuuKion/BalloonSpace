# BalloonSpace 2D两版资料重组与恢复

2026-12-29以[2.0.2 build178](https://github.com/KafuuKion/BalloonSpace/tree/def364819f6c218a4afd48c296b2d4345bc11d63)和重构前最后的1.5.113 build163为依据。在`Dot/2D/索引`按原文件名或原ID搜索`BS2D-20261229-原件去向.csv`。用`BS2D-20261227-逐件地图.csv`核对现行名称、分片、父目录和SHA-256。旧文件保留在垃圾箱期间仍占用配额。

恢复时先选需要的版本和材料。重组后的Git差异可以完整恢复指定的历史仓库。对精简过的实验、1.5.113之前的旧App和测试程序，恢复期结束后只能取回表中列出的保留内容。旧凭证和回执中的路径、ID及SHA-256继续用于查证原始身份。

进入[2D历史资料恢复](drive-2d-20261229.md)查首轮精简、Swift与暂停快照。私有资料在获授权的Drive目录中按文件名查询。

## 两条路线保留的版本

从`备份/2D_明确命名恢复包`取`BS2D-两版源码及复核资料.tar.xz`和`BS2D-1.5.113-build163.app.tar.xz`。源码包内`BS2D-review/MANIFEST.json`列原始路径、字节和SHA-256。`SHA256SUMS`与`README.zh-CN.md`提供复查入口。

| 对象 | 固定提交 | 包内子目录 | 发布输入 | 依据与范围 |
| --- | --- | --- | ---: | --- |
| 2.0.2 build178 | [def36481](https://github.com/KafuuKion/BalloonSpace/tree/def364819f6c218a4afd48c296b2d4345bc11d63) | `2.0.2-build178` | 177 | 现行V3、7个v2网格、图标、Swift SVG、打包脚本和测试输入 |
| 1.5.113 build163成品对应源码 | [ddb39812](https://github.com/KafuuKion/BalloonSpace/tree/ddb398126e94e74e726b51ab56714cf90ae7ad83) | `1.5.113-build163` | 297 | 原Mac记录的修订为`29e3ab748`。本行Git快照匹配成品记录的全部发布输入指纹 |
| 1.5.113移除旧目标前最后源码 | [6eabcc26](https://github.com/KafuuKion/BalloonSpace/tree/6eabcc2645d5d3b11e4a4434fde34f30170f3a01) | `1.5.113-last-source` | 297 | 同一构建号，另含高光、退避和共享气嘴接触排除修正，独立保留 |

2.0.2的发布输入与核对时的[主分支](https://github.com/KafuuKion/BalloonSpace/tree/0fa730df1e84dc6b5886bd9f3f20d6c549b3879d)逐路径和SHA-256一致。12月27日冷存保留2.0.1 build177对照及回归资料。[2.0.2发布记录](https://github.com/KafuuKion/BalloonSpace/blob/0fa730df1e84dc6b5886bd9f3f20d6c549b3879d/docs/releases/2.0.2.md)记载233项测试通过，7种气球合计1,680帧的顶点和气量与2.0.1一致。原交付包在Mac项目根目录下的`data/exports/BalloonSpace-2.0.2-build178.zip`。[Git忽略规则](https://github.com/KafuuKion/BalloonSpace/blob/0fa730df1e84dc6b5886bd9f3f20d6c549b3879d/.gitignore#L74)排除了这个目录。原件大小为11,131,262字节，SHA-256为`e4f84c4a91779767c92423914d9ad7830b6efb60fdcc3c03e20a75b611ed59ba`。可在Mac项目根目录运行`shasum -a 256 data/exports/BalloonSpace-2.0.2-build178.zip`复核。云端未挂载Mac本机目录。核对时Drive、仓库及[GitHub发布页](https://github.com/KafuuKion/BalloonSpace/releases)均缺原ZIP。

1.5.113原App按`build/BalloonSpace-SVGNextCandidate-1.5.113.app`存放。保留1,128个文件共125,234,663字节，包括签名内容、文件模式及Mac元数据。Python 3.14和NumPy 2.5.1运行时共1,086项。该包使用ARM64指令过滤器，解压需XZ Utils 5.4.0或更高版本。使用能保留Mac元数据的归档工具，再在目标Mac核对签名与启动情况。本轮在Linux核对字节和结构。旧版P7留存定向复核资料、用户标注、对照图及[已知测试限制](https://github.com/KafuuKion/BalloonSpace/blob/6eabcc2645d5d3b11e4a4434fde34f30170f3a01/data/indexes/local-audit-20261219.md)。

1.5.113的可选兔形渲染测试另取`BS2D-1.5.113-P3J-兔形渲染复核.tar.xz`。将`P3J_RABBIT_COOKIE_ASSET`指向包内`rabbit-cookie.balloonmesh`。从10月14日历史仓库恢复的226顶点网格与[原测试记录](https://github.com/KafuuKion/BalloonSpace/blob/5c6406716038c4f861de21c9ff9ce54dd62b475c/data/investigations/rehaul-2026-09/behavior-prototype/p3j-rabbit-render-2026-09-26/README.md)指定的提交、路径和SHA-256相符。原短测5项通过。

## 10月和11月旧实验

共核对3,167份文件，分为3,147组。重组涉及其中3,166份文件。857组按成员完整保留，2,289组取回精简后的材料，另1组保留完整原件。重组后，旧载体的封装、时间戳和分片边界只作历史查询。其中11月5日的签名和安装材料包是Swift五片恢复说明的直接依赖，仍在数据留档按原ID保留。查此件时优先用原ZIP，实验清单中省略的34项也可从原ZIP取回。

按各组中的文件出现次数统计，共470,488项。从重组包及两版资料可取回392,151项，从其他保留材料按SHA-256补回1,412项（包括前述34项），共393,563项。其余76,925项仅留身份、校验及结论。精简内容包括逐帧响应、中间步骤、候选实现、失效二进制、旧编译中间文件和诊断输出。两版包外的保留材料按完整SHA-256去重，共191,644个独立文件内容。补充来源涉及373组，其中文件内容由精简转为完整的有33组。成员清单内嵌的逐组结果保留初版统计。现行逐组结果和原件去向表已计入补充来源。

1. 按原名或ID查`BS2D-202610-11-逐组结果.csv`，读「说明」「原记录摘录或字段」和定位信息。跨专题结论见`BS2D-202610-11-弃用方案结论与可复用证据.md`。24,101条摘录已对照9,026份原记录核对，保留当时的测试条件和评审范围。
2. 从`BS2D-202610-11-实验逐组结论与成员清单.tar.xz`取`groups/<旧首件ID>.json`。`parts`保留原片顺序、所在目录、大小和哈希。`members`按`fields`列名排列，记录各成员原路径、字节、模式、链接和SHA-256。原包按摘要存放的内容可在`aliasesBySha`查原路径。
3. 按`destination`在`packages`选取下表中的包。普通文件按`objects/<哈希前两位>/<完整哈希>`读取。`sources`和`app163`按`pathInBuildArchive`在两版源码包或旧App包内查找。`meta`记录目录和链接。遇到`omit`，再按旧组首件ID和成员序号查`BS2D-202610-11-同内容补充来源.tar.xz`内的`补充来源.csv`。命中时从对应原件或重组冷存取回，按`来源分卷.csv`核对分片和整包。未命中时仅留原始身份和结论。
4. 对照成员大小和SHA-256，在空目录按需恢复。相同字节有多种来源时直接使用`destination`。历史分类`route`保留当时的判定。`result`中的序号从0开始。`gui`保留6组旧交互实验20份日志的操作及控制请求，共2,517条，附原行号及运行条件。

| 去向键 | 文件或完整拼合名 | 位置 | 去重后件数 |
| --- | --- | --- | ---: |
| `record` | `BS2D-202610-11-结果与记录.tar.xz` | 数据留档 | 150,701 |
| `review` | `BS2D-202610-11-复核与诊断.tar.xz` | 数据留档 | 3,907 |
| `input` | `BS2D-202610-11-资产与输入.tar.xz` | 数据留档 | 5,657 |
| `picture` | `BS2D-202610-11-图像与录屏.tar.xz` | 数据留档 | 7,233 |
| `source` | `BS2D-202610-11-参考源码与脚本.tar.xz` | 备份/2D_明确命名恢复包 | 17,586 |
| `box` | `BS2D-202610-11-内嵌归档与交接.tar.xz` | 备份/2D_明确命名恢复包 | 483 |
| `unclassified` | `BS2D-202610-11-补充材料.tar.xz` | 数据留档 | 6,068 |
| `private` | `BS2D-202610-设置与原始输入.tar.xz` | 备份/2D_明确命名恢复包 | 9 |

`private`保存原设置和单独核对的输入。取回时保留项目现有权限。资料中的旧程序、脚本和历史命令仅供查阅。

10月16日另有8批旧二进制共16片、64个程序或模块。保留总索引、8份分批回执、所属文件的摘要与核对记录。旧6片和正式16片依赖同一批程序，长期留存材料无法还原这些二进制。

## 12月冷存按组号恢复

12月19日第04组原7片和12月26日第01组原22片仍用于11月15日暂停快照。12月26日第02和06组、12月27日冷存沿用原件。10月14日工作树历史、11月审计和D16也依赖12月26日第01组。

| 日期和组号 | 使用的文件 | 能取回的内容 |
| --- | --- | --- |
| 12月19日第01组 | `BS2D-20261219-01-user-files.tar.xz` | 保留用户文件、资源、构建回执和与1.5.113相同的运行文件。省去不同旧版的程序及编译产物。 |
| 12月19日第02组 | `BS2D-20261219-02-audit-files.tar.xz` | 保留100项独立内容。5,669项按记录从12月26日第03组取，另1项由P1原15片合成。 |
| 12月19日第03组 | `BS2D-20261219-03-investigations.tar.xz` | 从调查包取记录和保留对象。D16历史仓库由Donut数据和差异包还原。旧App的相同文件取自1.5.113。 |
| 12月19日第05组 | `BS2D-20261219-05-release-records.tar.xz` | 保留旧版发布清单、内嵌8份ZIP的成员身份、资源及签名记录。相同文件取自1.5.113。 |
| 12月19日第06组 | `BS2D-20261219-06-exports.tar.xz` | 展开XZ可还原原始TAR，逐成员哈希已验。 |
| 12月19日第07组 | `BS2D-20261219-07-handoff.tar.xz` | 保留交接信息、资源和构建回执。相同文件取自1.5.113。 |
| 12月26日第03组 | `BS2D-20261226-03-experiments.tar.remainder.xz` | 用第01组的主PACK还原Donut PACK，按记录偏移补回余段，得到完整原始TAR。 |
| 12月26日第04组 | `BS2D-20261226-04-data.tar.xz` | 按三位编号拼合XZ并展开，得到完整原始TAR。 |
| 12月26日第05组 | `BS2D-20261226-05-app-records.tar.xz` | 保留1.5.113原App及运行时，旧版保留资源、构建信息、签名记录和相同内容的出处。 |

在对应日期的`备份`目录查新包。若表中是成员归档，按`manifest.json`的`fields`查`members`。`object`从同包按内容哈希读取，`app163`与`sources`按`target`在两版包内取。`dec26-03`按`target`从重建的实验TAR取，`p1`按`p1Parts`拼合，`d16`按下方命令还原。`meta`保留目录和链接。`zip-receipt`在`nestedZip`查内层清单。`discard-app`只留原件身份和摘要。

11月P1另留`p1-residuals-and-evidence.tar.xz.part01`至`part15`。拼合后SHA-256为`ccf13ba9dbf74e3c86b9c47bfc1eacd7942821ce86dab1b8d1e5bfb309ee8f79`。

12月19日第06组和12月26日第04组用`xz -dc`展开即可还原TAR。第03组需将Donut数据放回原始字节位置，见下节。三组的TAR和逐件内容已核验，原Zstandard压缩字节不再保留。

| 原始TAR | 字节 | SHA-256 |
| --- | ---: | --- |
| 12月19日第06组 | 252,047,360 | `0a39c2883dccb129ba356a7ecf8fb5f7e718a0e929c8da59443d62a4243e7a74` |
| 12月26日第03组 | 1,190,256,640 | `430958a0b2a900170b5f7f25ddb762678be8738d9743b9c3c58258b5148d58f4` |
| 12月26日第04组 | 1,329,387,520 | `4dfaa9f3346736ab728b19f7515d090f2b7da3affb811683cc4bdb2304df187f` |

## 恢复Git历史与实验仓库

准备能读取XZ、Zstandard和TAR的环境。使用支持`--patch-from`的64位`zstd`，按自己的需要选下列步骤。每一步只在新的空目录执行，输出文件名须空闲。先核对所选原片和差异包的SHA-256，成功回显`OK`后再继续。以下命令已用Drive回读文件在Linux空目录验证。

12月26日第01组的22个原片从`01-git-objects.tar.zst.001`至`.022`，顺序拼合SHA-256为`584beae94078116b2700220a38283d197b2844599422b6f54e47ab5a00e605e9`。Donut差异和TAR余段在12月26日目录。其余3份Git差异在`备份/2D_明确命名恢复包`。

### 先从主仓库原22片取main.pack

```bash
cat 01-git-objects.tar.zst.[0-9][0-9][0-9] | zstd -dq -c | tar -xOf - .git/objects/pack/pack-410e51e39f00036c26acc25d72b35dbcc81c576f.pack > main.pack
printf '%s  %s\n' a03a7bddf7833ba63c71af14b5c061699f39f6857e77c104a15b0527fac3d6ce main.pack | shasum -a 256 -c -
```

### 用main.pack恢复10月14日工作树历史

```bash
zstd -d --patch-from=main.pack --long=31 -c BS2D-20261014-shared-worktree.bundle.patch.zst > 20261014.bundle
printf '%s  %s\n' ffd65160de093e15db151a72a5662a0730755ff3d255b991ffc1c5de5f128b50 20261014.bundle | shasum -a 256 -c -
```

### 用main.pack恢复Donut对象包

```bash
zstd -d --patch-from=main.pack --long=31 -c BS2D-20261226-03-donut.pack.patch.zst > donut.pack
printf '%s  %s\n' 19f50da3431a173f6ff3af3530e425bba4f9db884febe306ae97fc7ce954bc95 donut.pack | shasum -a 256 -c -
```

### 用donut.pack恢复11月审计

```bash
zstd -d --patch-from=donut.pack --long=30 -c BS2D-202611-audit-27d6ee428.bundle.patch.zst > 202611-audit.bundle
printf '%s  %s\n' fceef0541a22c1c76470742d1694c4ff86d0452f090e7d6a6ec0e6f14411c46c 202611-audit.bundle | shasum -a 256 -c -
```

### 用donut.pack恢复12月19日第03组里的D16

```bash
zstd -d --patch-from=donut.pack --long=30 -c BS2D-20261219-03-donut-d16-full.bundle.patch.zst > donut-d16-full.bundle
printf '%s  %s\n' d641de4775ddfee0286539b41548285e58ff76d898eae21122fb6109a0aedfe5 donut-d16-full.bundle | shasum -a 256 -c -
```

### 用donut.pack和余段恢复12月26日第03组完整TAR

```bash
xz -dc BS2D-20261226-03-experiments.tar.remainder.xz > remainder.bin
printf '%s  %s\n' 931e809512ff65e79ad765bb166e1131b4d1a0a7f2973deb596e417552bcaeed remainder.bin | shasum -a 256 -c -
(head -c 228298240 remainder.bin && cat donut.pack && tail -c +228298241 remainder.bin) > experiments.tar
printf '%s  %s\n' 430958a0b2a900170b5f7f25ddb762678be8738d9743b9c3c58258b5148d58f4 experiments.tar | shasum -a 256 -c -
```

10月14日和11月审计的两个bundle已按去向表中原片顺序和字节数分别切分复核，7片和23片全部符合原始SHA-256。D16也符合归档内的完整摘要。可用`git bundle list-heads`查看各自的引用。

## 重组文件及SHA-256

下表列出29个文件或分卷组，共42个Drive文件。整包大小按实际字节计。`.001`起的同组分片先按三位数字顺序拼接，核对整包大小和SHA-256后再取用。`.tar.xz`按TAR读取，`.patch.zst`需要指定的参照文件。`.tar.remainder.xz`是取出Donut数据后的剩余字节。

| 完整文件名（多片时从首片开始） | 片数 | 总字节 | 拼合后SHA-256 |
| --- | ---: | ---: | --- |
| `BS2D-两版源码及复核资料.tar.xz` | 1 | 16,838,524 | `82e4d6a42e8181a9a2cbed8be25656495e367de07ad02e02f388b9678ac8620b` |
| `BS2D-1.5.113-build163.app.tar.xz` | 1 | 26,586,420 | `ba7027b2cb89d855d9b9df0f433e427f4c94739afc44b0253d1f748073d8e91d` |
| `BS2D-1.5.113-P3J-兔形渲染复核.tar.xz` | 1 | 611,988 | `96201ee7543d85ad85284c62d7a7b9d69421192b11f14d9ddbdfd31734e216bb` |
| `BS2D-202610-11-逐组结果.csv` | 1 | 3,289,029 | `392f6f78dde852112f80dfebea8ce184d08877190050378bc90ce5676b8a90cc` |
| `BS2D-202610-11-同内容补充来源.tar.xz` | 1 | 186,300 | `ada0813942916844c3f2282a70fe6d1a8fc06acaaed46f6e54409c195ae206a4` |
| `BS2D-202610-11-弃用方案结论与可复用证据.md` | 1 | 11,648 | `e08c6d59d570cc320eb8ea04fa89a64bc30cf28db179c9db70d50d258c7bba32` |
| `BS2D-202610-11-实验逐组结论与成员清单.tar.xz` | 1 | 13,839,320 | `353f91bca93d0a339475d0d2db1c8a5c9f143a21cd1f5cc65bb9fb498ddcadbf` |
| `BS2D-202610-11-结果与记录.tar.xz` | 2 | 160,266,712 | `74c6dfe2172b2ac21f08e0178c6cbbeba7f4de2305a0cce845b81ed865488aea` |
| `BS2D-202610-11-复核与诊断.tar.xz` | 1 | 76,851,136 | `f06c106ff2a001c04a97e0f677d614b45e95e0f494b97257fef01b3cc2e8d74f` |
| `BS2D-202610-11-资产与输入.tar.xz` | 2 | 100,961,900 | `c9f056c952ffa55490d9ba033f2e40de2fc59a0793507dc68a21966ac0f6a4d9` |
| `BS2D-202610-11-参考源码与脚本.tar.xz` | 1 | 25,898,980 | `65612381ec690a1fb60eda1ce390f493b69dc4e2d5c32bcde1f03d61e2a3dde8` |
| `BS2D-202610-11-图像与录屏.tar.xz` | 4 | 357,357,368 | `455830139cb2d016f9b7137d17d5a9cf2452d55f3811f363bcfc38b7bb867fbe` |
| `BS2D-202610-11-内嵌归档与交接.tar.xz` | 5 | 433,228,236 | `00d46b1ac4fbe79d83cf3562c44ae10a9bfb9fccab8166214025a21e280b751d` |
| `BS2D-202610-11-补充材料.tar.xz` | 2 | 155,189,672 | `15fefb2f0e42ce2966be74bba362e7c8c8069b4c3f595c98a39dc90afc437996` |
| `BS2D-202610-设置与原始输入.tar.xz` | 1 | 135,484 | `77bac16af0f51e3dcfc56fdd23c2152a14c1080369e1edf1e5ec18423df857ed` |
| `BS2D-20261219-01-user-files.tar.xz` | 1 | 21,779,352 | `55e0df427abd68675705171f9c73fcdea4fb510ef0ddbfe76826440a9b9b2478` |
| `BS2D-20261219-02-audit-files.tar.xz` | 1 | 3,173,556 | `506caadc59f9283337eddc1f0d9d9f0edffb7dcbb52cde759dbe8e0e494b43da` |
| `BS2D-20261219-03-investigations.tar.xz` | 1 | 6,705,700 | `9d00c50a2b5d840390abf4988479f1d46e150f654e0f5c9477344320c90c7a47` |
| `BS2D-20261219-05-release-records.tar.xz` | 1 | 569,256 | `6f6102218acc7c351db6eac0b367aebf18d53ed5076366cd6b90dad3d890798a` |
| `BS2D-20261219-06-exports.tar.xz` | 1 | 11,965,880 | `f3af2dd17f92aab484e81cea60de8ca112ff04fc97fe6f58b98837b63c1a012c` |
| `BS2D-20261219-07-handoff.tar.xz` | 1 | 1,022,660 | `df21870c4f01b203c76f70e3effdfc6ad455dc064695588a8dc0ed2f151ca28e` |
| `BS2D-20261226-03-experiments.tar.remainder.xz` | 1 | 79,945,516 | `0dff681014906ca548ba01f46b3c421ec1cfc1b0a1c3cdd0d955c5cc228f6a87` |
| `BS2D-20261226-04-data.tar.xz` | 4 | 352,612,720 | `57f61e7c6cc5f7938e3063c00ba38c389526c9c03849917dd223558386800c80` |
| `BS2D-20261226-05-app-records.tar.xz` | 1 | 164,152 | `9a9f5644c127ea95a9a2ed9b33734cc3198b0a85da034a36f363357a79d5faef` |
| `BS2D-20261014-shared-worktree.bundle.patch.zst` | 1 | 82,468,404 | `d937fa441778f625f7e33f49d74ed81b384ea07f50c54f6fd733c2b3e0f4b623` |
| `BS2D-20261226-03-donut.pack.patch.zst` | 1 | 38,369,233 | `6ce3595444fee77f8ebfa317167f2a65127e71c2cfa7e28682dde60252e962bb` |
| `BS2D-20261219-03-donut-d16-full.bundle.patch.zst` | 1 | 3,499,152 | `28a063018bde2e5a9e9e3af588853121626347da31e8518f60dad44a6d37678f` |
| `BS2D-202611-audit-27d6ee428.bundle.patch.zst` | 1 | 5,259,992 | `1cf85f0e8ddb73fdbecee4eb214cd78a7adbe86209462edb445cb2fac5e12259` |
| `BS2D-20261229-重组前清单与核验依据.tar.xz` | 1 | 1,109,100 | `dfb37f02cc01ffb7c33f830a9dd3c0d4a3fd5d116a5944eef9989d961cdcaea5` |
