# 水球抓取按自重标定

## 结论

基线`a11593e17c500ef4c5fbce4fbf7f8b05e2944ca0`的抓取弹簧统一受`2N`合力上限约束。空气球标准态自重约`0.14到0.30N`，该上限足够；换成液体水后自重约`58.1到146.8N`，旧上限只相当于自重的`1/29到1/73`，七形状在现有真实抓取场景中的跟随率仅`-0.004到0.091`。根因是力上限没有随内容物质量变化，不是形变刹车或自穿透衰减：旧探针中七个形状的合力均值都精确顶在`2.000N`，其余诊断项没有形成七形状共同瓶颈。

唯一产品改动是把`PhysicsWorld.grabMaxForceWeightMultiple`默认值从`0`改为`1`。现有公式仍为`max(2N,mass×gravity×multiple)`，所以水球至少可用一倍自重，轻于`2N`门槛的干气球保持原输出。

## 真实行为回归

新增`WaterGrabTests`通过真实`PhysicsWorld`和七份生产mesh复现`deflated_main --grab --states water --scenes floor`路径：标准重力下静置后，光标在`1s`内横移`0.3m`，按质心位移除以光标位移计算跟随率。水球逐形状要求`≥0.3`；干气round分别把倍率设为`0`和`1`，要求两次结果在`1e-12`内相等。

改前运行同一测试：计划2项；水球测试产生7处断言失败，七形状均低于`0.3`；干气A/B通过。改后运行同一测试：计划2项，0失败。原始日志见`raw/red-test-fast.log`和`raw/green-test-fast.log`，分层日志一并留在`raw/`。

```bash
scripts/dev/test_fast.sh --scratch-path /private/tmp/balloon-a1-build --workers 2 --filter WaterGrabTests
```

## 七形状实测

探针命令只运行现成水场景，没有重录其他档：

```bash
python3 scripts/dev/amalgamate.py --harness scripts/dev/deflated_main.swift -o /private/tmp/balloon-a1-build/deflated.swift
swiftc -O /private/tmp/balloon-a1-build/deflated.swift -o /private/tmp/balloon-a1-build/deflated
/private/tmp/balloon-a1-build/deflated --grab --states water --variants base --scenes floor
```

改前与改后分别从对应源码生成二进制。完整输出见`raw/deflated-water-before.tsv`和`raw/deflated-water-after.tsv`。

| 形状 | 改前跟随率 | 改后跟随率 | 改前合力均值(N) | 改后合力均值(N) |
|---|---:|---:|---:|---:|
| bunny | 0.012 | 0.494 | 2.000 | 33.136 |
| rabbit-cookie | 0.002 | 0.719 | 2.000 | 65.266 |
| heart | 0.021 | 0.839 | 2.000 | 146.479 |
| round | -0.004 | 0.956 | 2.000 | 85.936 |
| donut | 0.032 | 0.771 | 2.000 | 19.730 |
| notes | -0.004 | 0.923 | 2.000 | 37.045 |
| treble | 0.091 | 0.937 | 2.000 | 33.188 |

七形状改后均高于`0.3`。改后合力均值是实际每帧输出，受误差、阻尼和既有衰减影响，不等于静态自重；该列用于确认上限已不再统一卡在`2N`。

干气七形状用同一场景另跑`--states std`。改前与改后TSV逐字节相同，跟随率依次为bunny`0.920`、rabbit-cookie`0.735`、heart`0.909`、round`0.942`、donut`0.926`、notes`0.955`、treble`0.947`。原始输出见`raw/deflated-air-before.tsv`和`raw/deflated-air-after.tsv`。

## Core门禁

```bash
python3 scripts/dev/amalgamate.py
swiftc -O data/tests/amalgam.swift -o /private/tmp/balloon-a1-build/reference-after
/private/tmp/balloon-a1-build/reference-after A B C D E --time > data/investigations/water-grab-weight/raw/swift-reference-run-A-E.json
python3 scripts/dev/compare_reference.py data/investigations/water-grab-weight/raw/swift-reference-run-A-E.json -o data/investigations/water-grab-weight/raw/compare-reference.md
```

结果为A到E共68项通过、0失败。去掉根字段`elapsedSeconds`后，两种既有JSON规范化口径都与`data/tests/swift-reference-run-2026-09-17.json`逐位相同：紧凑分隔符口径md5为`5f3d81379cfd2a76207b7d702f27de96`，默认`json.dumps(sort_keys=True)`口径md5为`bdcf5a12deee0385682f45ed7305dacd`。

没有重复运行`press_main`：`--grab`确实同时启用抓取与按压，但其标准空气球自重低于2N，两档倍率都仍取原2N上限；七形状干气抓取已直接验证不变。没有运行`notes_fold_main`：其探针自行计算并限制抓取力，没有读取`grabMaxForceWeightMultiple`。没有运行`ear_capture_main`：本次变更只在`applyGrabSpring`中且对自重低于`2N`的干气球取值不变；更直接的七形状干气抓取探针已逐字节确认该分支未变。

## 环境与文件

机器为MacBook Air（Apple M5、10核、16GB），macOS26.5.1（25F80），Swift6.3.3，arm64。测试scratch为`/private/tmp/balloon-a1-build`。历史`data/tests/test-fast-2026-09-19*.log`在每次运行后均恢复，未把本轮日志覆盖写入旧留档。

本轮产品和回归文件只有`Sources/BalloonCore/PhysicsWorld.swift`、`Tests/BalloonCoreTests/WaterGrabTests.swift`；本目录保存本轮调查文档和原始数据。
