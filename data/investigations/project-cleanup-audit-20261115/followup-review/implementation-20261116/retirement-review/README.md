# 目录整理批次审阅（2026-11-16）

本文件是分阶段的只读准备记录，机器清单见[retirement-review.json](retirement-review.json.xz)。主agent负责实际no-clobber移动。

## App残留

当前115个文件全部逐个计算SHA256，合计167,044,210逻辑字节、167,276,544分配字节。95个NC7几何JSON与3个AppIcon文件在当前1.5.17 active-release输入中按SHA匹配；OpenSSL的AUTHORS.md和README.md分别从既有source-manifest与archive-sources载体读取并校验SHA。其余15个Python runtime文档、许可证或图标没有正常来源命中。主agent已完成34个外层根no-clobber移动；100个成员复用正常来源，15个唯一成员（14种不同内容）已写入`preservation/structure-inputs-20261116/pool.tar.xz`，独立恢复、hash、mode与纳秒mtime核验通过。逐文件原路径、SHA和执行回执见[JSON清单](retirement-review.json.xz)及[主线App保全回执](../app-preservation.json)。

## 失效链接

快照304条在准备时均复核为当前仍存在且目标仍不存在。208条旧packet/overlay、root-level `exports`兼容路径与临时stage链接的目标字面值完整保存在JSON；主agent按208条候选执行，并保留96条历史fixture。`scripts/dev/fixtures/storage-growth-guard-r2`的2条有效fixture链接单独列为保留项，未列入失效候选。

## 空子树、断链与测试数据

主agent已完成7,847个最小空子树根移动（共12,109个空目录）、208个断链移动、96条fixture链接保留，以及27个Finder元数据移动。

本轮对`data/tmp/test-data`和`data/test-data/untracked`的1019个现存普通文件按metadata与现有索引逐项核对。对608个小型文档、结构化输入和作者资源计算SHA256，得到218种内容；其余大raw、JSONL、GZip和Git容器只用metadata分类。SHA+size在正常来源索引中的命中结果、全部1019个原始路径、45个任务根、133条当前引用路径、逐项归题建议均在[retirement-review.json](retirement-review.json.xz)。

主agent随后完成完整的1019路径收口：506个文件复用已存在正常来源，513个文件按SHA去重为416种内容，写入`preservation/test-inputs-20261116/pool.tar.xz`并独立恢复核验，10,100,876B；所有原路径已登记。45个tmp/untracked任务根均已no-clobber移入回收目录。结果和原路径映射见[主线处置清单](../test-data-disposition.json)。其中唯一引用的H1零步补丁按正常SHA来源恢复；H1评估文档归入H1专题，旧引用路径在处置清单中映射。513个未被正常来源覆盖的文件路径按416种内容进入新pool；其中Git pack及idx/rev伴随文件保留原字节，不重验Git图。逐路径处置以主线JSONL清单为准。

历史Summary/Run/Release/README用于解释当时方法和结果，不构成当前1.5.17版本接受。普通trace、raw结果和临时编译环境不重新执行。

## 核验边界

只读检查，没有移动、删除、改权限、启动旧测试或产品验证。三个小型保全读取（两个OpenSSL文档和H1 `zero-step.patch`）由现有reader校验到索引SHA，未恢复到文件。
