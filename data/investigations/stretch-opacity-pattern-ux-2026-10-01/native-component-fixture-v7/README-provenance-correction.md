# 输入来源字段修正

日期：2026-10-01。本次只修正证据，没有改源码逻辑、重编或启动GUI。

旧`build-execution.json`中的`start_byte`及`end_byte_exclusive`实际是Python Unicode字符位置。这是我的字段命名错误。9份片段按字符切片重新编码UTF8后均匹配原记录SHA，片段实际内容正确；按旧字段直接切原始字节会失败。旧清单保持原字节不变，其SHA256为`b96228bde75033d63781d1114dc1c960abe60f6e6e5e493af04f1972418178e3`，各次运行仍关联该原清单，不改写旧运行证据。

新`corrected-input-provenance.json`将9份片段和2份存储路径诊断副本按类别分开。片段中的`start_character`/`end_character_exclusive`表示字符边界，`start_byte_utf8`/`end_byte_utf8_exclusive`表示真实UTF8字节边界，终点均不包含在片段中。两种切片分别验证SHA。2份诊断副本核对整文件SHA、仅替换路径的预期结果及差异文件SHA，不使用片段边界。

`main.swift`的SHA已在原构建清单的`fixture_main_sha256`记录，当前仍匹配：`292fe081e3798a1b1a386ed3d40dd0261204a54580e931514dcce1536e0ed4f3`。`ExtractedDeclarations.swift`的整体SHA未在原清单记录，现仅补当前整体SHA：`943f47c9e9e333259c411569782514cc0192bb8f9b4dab9ea4819d614b9d2328`。当前按已记录片段及最小包裹语句重建，逐字节等于当前文件；这不能倒推原编译时聚合文件的精确字节。二进制当前SHA仍等于原构建记录，但未重编，不能用此次修正扩大来源证明范围。

Root独立复核命令：

```bash
python3 ~/Documents/Dev/BalloonSpace/data/investigations/stretch-opacity-pattern-ux-2026-10-01/native-component-fixture-v7/correct_input_provenance.py --verify
```

脚本只读取输入和比较清单，不调用旧构建脚本、编译器或App，不更新原清单。已执行，9份片段、2份路径副本及main/二进制SHA均验证通过。

Root此前在输入核验失败后已启动一次GUI，PID9586由拥有的`runtime/stop`正常结束，exit0，未执行Cua或UI动作。该次只有组件启动、7份资产加载及退出记录，不记为目检通过。原README中的「GUI未启动」描述是本代理初次交付时的历史状态，当前状态以本补充为准。

修正完成，目录所有权归还Root。
