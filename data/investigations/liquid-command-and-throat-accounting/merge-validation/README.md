# 水充放气命令main集成验证

本次把`claude/liquid-command-fix`的最终内容按`git diff --binary 28c7afe f642c58`应用到main起点`a1eda26`。来源提交为`79cecaa`、`0579b26`、`d5029a4`、`f642c58`，补丁在应用前通过`git apply --check`，产品源码没有冲突。机器为Apple M5 MacBook Air、16GB、macOS26.5.1。

集成时同步修正两处留档表达：`GasNetwork.rampTotal`的注释改为与实现一致的目标占用率`n/n_goal + V_liq/V_goal`；Opus留档把`0.0156339017m³`与`0.076247110m³`分别正确换算为`15.633902L`与`76.247110L`，并注明`d5029a4`提交说明中的mL是单位笔误，未改历史提交。

## 定向测试

检测水充放气真实命令、原有干气路径和直接相关液体及世界回归是否在main集成后失效。失败会阻止提交并回查补丁应用差异。

```bash
scripts/dev/test_fast.sh --scratch-path .build-liquid-merge --filter LiquidCommandTests --filter GasNetworkTests --filter LiquidOutflowTests --filter WaterGrabTests --filter HydrostaticsTests --filter ReferenceExperimentTests --filter WorldTests --filter LegacyPhysicsWorldTests
```

结果：第一层实际执行70项，70项通过、0项失败；第二层没有匹配用例。原始日志为`test-fast-70-main.log`、`test-fast-70-main-layer1.log`、`test-fast-70-main-layer2.log`。首次在受限沙盒内启动时因`/dev/fd`权限失败，没有进入产品测试；原始输出保存在`test-fast-sandbox-failure.log`及两份分层日志。随后在沙盒外以同一命令完成上述70项。

## A到E参考门禁

检测Core改动是否改变既定干气参考行为。失败会阻止提交并定位Core行为差异。

```bash
python3 scripts/dev/amalgamate.py --harness scripts/dev/harness_main.swift -o /private/tmp/balloon-liquid-merge-reference.swift
swiftc -O -module-cache-path /private/tmp/balloon-liquid-merge-module-cache-2 /private/tmp/balloon-liquid-merge-reference.swift -o /private/tmp/balloon-liquid-merge-reference-2
/private/tmp/balloon-liquid-merge-reference-2 A B C D E --time > data/investigations/liquid-command-and-throat-accounting/merge-validation/reference-A-E-main.json
python3 scripts/dev/compare_reference.py data/investigations/liquid-command-and-throat-accounting/merge-validation/reference-A-E-main.json -o data/investigations/liquid-command-and-throat-accounting/merge-validation/reference-A-E-main.md
```

结果：68项全部通过。去掉顶层`elapsedSeconds`后，两种既定JSON序列化口径均与基线相同：紧凑口径`5f3d81379cfd2a76207b7d702f27de96`，默认分隔符口径`bdcf5a12deee0385682f45ed7305dacd`。原始结果、对照报告和md5分别为`reference-A-E-main.json`、`reference-A-E-main.md`、`reference-A-E-main-md5.txt`。

最初直接使用默认模块缓存的`swiftc`命令被沙盒拒绝写入`~/.cache/clang/ModuleCache`，没有生成可执行文件；改为显式使用`/private/tmp`模块缓存后完成编译与门禁。这是执行环境权限问题，不是产品失败。
