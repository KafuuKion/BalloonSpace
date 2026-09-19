# C2发布集成复核

集成目标为`claude/c2-release-fix`相对`90fa600`的累计提交`cfb9f06`与`1a20f2c`。应用到main`488f737`前，完整补丁通过`git apply --check`；main在共同起点之后对3个Core文件只有`PhysicsWorld`水充放气命令区的改动，C2补丁只在候选构建前增加目标形状刷新，两处没有文本或调用语义覆盖。`ContactSolver`与`SoftBalloon`没有main侧重叠。

最终X保持`rGuard`原环距插值，用于CCD、防新跨越与旧交叉恢复；`rSpacing`只用于接触屏障与抓取穿透预测的剩余间距。`selfGoalGapBound=false`时每帧清掉缓存的`selfContactGoal`，新增测试在`tearDown`恢复静态开关。已有最终日志`raw/a5-test-fast-2026-09-19.log`实际执行216项、0失败，包含水球与干气抓取两项；A到E对照68项、0失败。

发布权衡保留一项已量到的非notes风险：`round/empty × bunny/empty`碰撞的峰质心速度由596.2增至2415.0mm/s，陷入对由23增至156。该类放气球碰撞在改前已经异常，最终仍能分离；本批不加限幅或继续扫描。`toEmpty`过渡中的瞬时自交累计也增加，rabbit-cookie由2增至76、bunny由53增至109、donut由30增至62，三者静置末态自交均为0。

## Z候选单次验证

Fable留档没有试过以下精确公式。X把近端插值起点改成两层乳胶厚度，Y则把下限设为3mm；Z保留旧`rGuard`插值，只在目标间距确实更小时降低接触间距：

```swift
rSpacing = min(rGuard, max(goalGap * 1.0, 2.0 * BalloonCalibration.unstretchedThickness))
```

在`/private/tmp/balloon-c2-z-candidate`以main`488f737`加Fable累计补丁生成派生amalgam，唯一产品公式差异见`z-candidate/candidate-z-formula.patch`。构建与运行：

```bash
python3 scripts/dev/amalgamate.py --harness scripts/dev/deflated_idle_main.swift -o build/idle.swift
swiftc -O -module-cache-path build/module-cache build/idle.swift -o build/idle
build/idle --shapes treble,notes --case baseline > results/idle-treble-notes.csv 2> results/idle-treble-notes.stderr
```

| 形状 | hold形变速度RMS峰值(m/s) | 二阶差RMS峰值(m) | hold自交峰 | 判定 |
|---|---:|---:|---:|---|
| treble | 0.006073539 | 0 | 0 | 高于0.002门禁，否决 |
| notes | 0.003435764 | 0.000050096 | 0 | 高于0.002门禁 |

Z虽比改前treble的0.101622m/s改善，但没有修掉主C2。按预定停止规则，没有运行pair、再充气或其他形状，也没有扫描参数。原始CSV与空stderr保存在`z-candidate/`。

## main集成直接验证

集成最终X后把notes静置门禁恢复为与treble相同的`0.002m/s`与`0.0001m`；notes仍是受支持形状，低优先级只针对已知交错，不放宽静置稳定性。产品版本改为1.2.1、build15，`packaging/Info.plist`通过`plutil -lint`。

```bash
scripts/dev/test_fast.sh --scratch-path .build-final \
  --filter DeflatedIdleStabilityTests --filter ContactTests --filter FoldThroughTests \
  --filter EarCaptureTests --filter DeflatedGrabTests --filter WaterGrabTests \
  --filter LiquidCommandTests
```

结果：第一层实际执行38项，38项通过、0项失败；第二层没有匹配用例。覆盖C2静置与再充气、接触、贴墙折叠、耳部分离、放气态拖拽、水球与干气抓取、21项水充放气命令。原始日志为`test-fast-direct-38-main*.log`。

A到E用重新生成的`data/tests/amalgam.swift`执行：`compare_reference.py`68项全部通过。去掉顶层`elapsedSeconds`后，紧凑口径md5为`5f3d81379cfd2a76207b7d702f27de96`，默认分隔符口径为`bdcf5a12deee0385682f45ed7305dacd`，均与基线一致。原始结果、对照报告与md5在本目录的`reference-A-E-main*`文件。
