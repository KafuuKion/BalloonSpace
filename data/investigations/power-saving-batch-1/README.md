# 节能方案第一批：原始输出索引

本目录存放本批实施过程中的原始命令输出（回报正文只放结论，细节在这里）。

## 文件

- `power-bench-run.log`、`power-bench-final-run.log`：`--power-bench`的历次运行输出（release构建）。
  第一次跑（debug构建）量到的Hz严重失真（`full`档只有约8.6 step/秒，应接近60），
  查明是debug构建下`PhysicsWorld.step`没有优化、加上诊断进程`.prohibited`激活策略在无界面时
  被系统按后台节流（App Nap一类的机制），两个因素叠加。改成release构建、给bench线程
  `.userInteractive` QoS、并用`ProcessInfo.beginActivity`声明「不要休眠」的活动之后，
  数字才稳定（多次运行`full`档约44到49 step/秒，`frozen`档稳定在0）。`power-bench-final-run.log`
  是修正后、写进`data/perf/power-bench-2026-09-17.md`之前的最后一次跑（8秒/档）。
- `swift-test-balloonspacetests.log`：`swift test --filter BalloonSpaceTests`全量输出。

## 关键实测发现（不是推测）

`idle`档（5 Hz模拟）测出的CPU占比在30%到50%之间波动，没有达到§8的15%门槛。查到根因：
`PhysicsWorld.step`（`Sources/BalloonCore/PhysicsWorld.swift:237`）的子步数按
`ceil(delta / substepDuration)`现算（`substepDuration = 1/240 s`），`delta`是这一次`step`调用
喂进去的真实经过时间，且物理线程本身把`elapsed`封顶在0.1 s（`AppDelegate.startPhysicsThread()`
与本bench都是这个口径）。60 Hz时`delta≈16.7 ms`→4子步；5 Hz时`delta`被封顶到100 ms→24子步，
单次调用贵6倍，只是调用频率降到1/12，乘出来并不是1/12。30 Hz（`reduced`）算下来子步吞吐
（子步数×Hz）与60 Hz档几乎打平（8×30=240 对 4×60=240），所以`reduced`档CPU秒接近`full`档。

这条发现已经写进`data/perf/power-bench-2026-09-17.md`表格下方，供第二批「静止时降频」的实现者参考：
只降外层tick的Hz达不到设计要的省电比例，需要同时管住子步数上限或`delta`的封顶值。
