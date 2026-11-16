## 2026-11-16统一入口

按目标、方法、条件和结论查询，使用[历史尝试索引](../../../indexes/experiment-history.md)及项目根`python3 -B scripts/dev/experiment_history.py --query <关键词>`。主Git旧ID、ref和tree由`python3 -B scripts/dev/history_identity.py <旧ID>`解析；旧文档片段由同工具的`--path`解析。独立旧Git与GitAI仍使用各自保存与恢复入口。

路线检索现覆盖route_id、做法、条件和结论；旧Git的压缩snapshot也参与`--find`。具体修复与正文读取记录见[本轮实施](../followup-review/implementation-20261116/README.md)。下列正文读取方式继续适用。

# BalloonSpace实验源码检索

`read_preserved_source.py`从本专题的来源索引中查找并读取已保全文件。`--find`输出JSONL检索结果，包含原始路径、SHA256、来源索引、保存位置或archive member，以及可用时的实验条件关联。`--source`只在SHA256校验通过后向stdout输出文件原字节；来源和恢复位置写到stderr，便于将正文重定向到文件。

## 按路径查找

查找源码、文档、配置、remaining inputs和archive members：

```sh
python3 data/investigations/project-cleanup-audit-20261115/preservation/read_preserved_source.py \
  --find 'PhysicsWorld.swift' --limit 200
```

结果中的`source_path`是已展开文件的原绝对路径；归档成员以`carrier`和`member`表示。`route-bindings.jsonl`把历史路线、输入条件、结论和引用文件关联起来，也可以按路线名称或证据路径搜索。

## 读取某个已保全文件

把`--find`结果中的原绝对路径和SHA传给`--source`。同一原路径有多个历史版本时，必须按结果指定`--sha256`：

```sh
python3 data/investigations/project-cleanup-audit-20261115/preservation/read_preserved_source.py \
  --source '~/Documents/Dev/BalloonSpace/Sources/BalloonCore/PhysicsWorld.swift' \
  --sha256 '<--find结果中的SHA256>' \
  > /private/tmp/PhysicsWorld.swift
```

archive member可以用`carrier#member`作为来源标识：

```sh
python3 data/investigations/project-cleanup-audit-20261115/preservation/read_preserved_source.py \
  --source '/absolute/path/to/experiment.zip#Sources/BalloonCore/PhysicsWorld.swift' \
  > /private/tmp/PhysicsWorld-from-archive.swift
```

## 查看历史Git版本

先用`--find`定位提交前缀、store和相对路径，再读取指定旧提交。此形式读取保存的snapshots、commits与`legacy-git/pool.tar.xz`。旧reader也已兼容压缩后的snapshot和pool；新helper同时接受旧reader的`COMMIT PATH [candidate|readback]`参数形态：

```sh
python3 data/investigations/project-cleanup-audit-20261115/preservation/read_preserved_source.py \
  --source '~/Documents/Dev/BalloonSpace/Sources/BalloonCore/PhysicsWorld.swift' \
  --commit '<commit前缀>' --store candidate \
  > /private/tmp/PhysicsWorld-historical.swift

python3 data/investigations/project-cleanup-audit-20261115/preservation/read_preserved_source.py \
  '<commit前缀>' 'Sources/BalloonCore/PhysicsWorld.swift' candidate \
  > /private/tmp/PhysicsWorld-historical.swift

python3 data/investigations/project-cleanup-audit-20261115/preservation/legacy-git/read-source.py \
  '<commit前缀>' 'Sources/BalloonCore/PhysicsWorld.swift' candidate \
  > /private/tmp/PhysicsWorld-historical.swift
```

## 主树1.5.17与pre-promotion源码

1.5.17文件以`active-release-inputs.json`的SHA为准。当前文件SHA相同时直接读取；文件后来变更时，读取`active-source-1.5.17.json`中经过历史映射的active commit，并再次校验SHA。需要读取升级前源码时，从`pre-promotion-author-inputs.json`选择SHA，正文从`pre-promotion-author-inputs.tar.xz`按member恢复。

剩余输入、E-extra源码、archive来源和源码证据池都按自己的members/来源索引寻址。pool已压缩时，helper从相邻`pool.tar.xz`按member流式读取；不会从`__deprecated`取回正文。未来索引若变为`.jsonl.xz`，helper会自动用`lzma.open`读取。

真实路径验证记录见运行索引[route-bindings.jsonl](runs/20261115T101325Z-8a8af3c4/route-bindings.jsonl)及其收集回执[collection-summary.json](runs/20261115T101325Z-8a8af3c4/collection-summary.json)。
