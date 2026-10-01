2026-10-01当前覆盖：Root已完成真实GUI检查，结果和边界见../native-component-review-2026-10-01/README.md；全部受控实例已退出。下文「GUI未执行」描述保留为代理最初交付时点，不能作为当前状态。

# 原生图案页夹具v8

日期：2026-10-01。状态：Root已确认并应用selectionPicker唯一生产变更`.pickerStyle(.segmented)`改为`.pickerStyle(.menu)`。本代理已完成v8独立构建和无GUI存储检查，未改生产源码或启动GUI。v7原清单和运行证据全部保留。

v8使用本目录和独立忽略缓存`.build-pattern-ui-fixture-v8`，不覆盖v7产物或数据。所有设置、合成图案及库PNG仍仅在v8的`runtime`目录。真实PatternSettingsTab、绑定、选择策略、canvas与renderer沿用当前源码，不扩展到完整App、物理或性能验收。App在240秒后自动退出，runner持有的child硬上限279秒。

本次已在收到Root确认后执行以下构建。生成器有显式确认参数，并核对把该处menu还原segmented后，整份SettingsTabs源码SHA等于v7构建输入，拒绝额外变更。

```bash
python3 ~/Documents/Dev/BalloonSpace/data/investigations/stretch-opacity-pattern-ux-2026-10-01/native-component-fixture-v8/build_fixture.py --confirmed-menu-change
```

已执行独立输入核对和无GUI存储检查，两者均成功。Root复核命令：

```bash
python3 ~/Documents/Dev/BalloonSpace/data/investigations/stretch-opacity-pattern-ux-2026-10-01/native-component-fixture-v8/verify_inputs.py
python3 ~/Documents/Dev/BalloonSpace/data/investigations/stretch-opacity-pattern-ux-2026-10-01/native-component-fixture-v8/run_fixture.py
```

Root审阅后负责GUI：

```bash
python3 ~/Documents/Dev/BalloonSpace/data/investigations/stretch-opacity-pattern-ux-2026-10-01/native-component-fixture-v8/run_fixture.py --gui
```

新构建清单将分别记录字符位置与UTF8字节位置，准确字段为`start_character`、`end_character_exclusive`、`start_byte_utf8`、`end_byte_utf8_exclusive`。main和ExtractedDeclarations整体SHA均纳入编译输入。2份路径副本以单独类别记录，片段不套用到整文件副本。已有v8构建清单时生成器拒绝覆盖。`preparation.json`记录准备阶段的历史状态；最终构建输入以`build-execution.json`为准。GUI未执行，没有v8目检结论。

## 已执行证据

构建exit0，线程4，复用41个Core/MeshKit对象。二进制SHA256：`c17a38a6a44bad4e1bcad43504e42d8a005e96cf8a3840e080b900f4d96671ee`。main SHA256：`bcd532fde9d6c2d9ba668ae4ecda04e8b241b3811961ba240f294c7d80ace177`。ExtractedDeclarations整体SHA256：`1ca1a24de626c367fe4533d0f8075018be6e6423a681de9504941f20b0e05a58`。

`verify_inputs.py`已执行成功，9份片段的字符/UTF8字节边界及SHA、2份路径副本、全部参与源码和复用对象、main、聚合文件和二进制均匹配新构建记录。

无GUI运行见`runs/20261001T164654-39412/execution.json`，PID39414，exit0，已退出。`runtime/native-events.jsonl`记录新私有合成图案导入及存储检查通过。未执行旧测试、GUI或性能测量。所有权归还Root。
