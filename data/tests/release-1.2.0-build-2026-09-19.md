# 1.2.0 build 14 出包记录（2026-09-19）

工作树：主工作树，分支 `main`，HEAD `69a6f19`（决策222 登记，翻转兜底跳过接触顶点改成只认墙）。

## 一、修后定向套件

决策222 只改了 `Sources/BalloonCore/SoftBalloon.swift` 里翻转兜底对窗口接触顶点的跳过条件，此前已单独跑过 6 套 37 项；本次补跑与窗口压缩、接触、放气态相关的另外几套，覆盖面加起来共 9 套。

```
swift test --disable-sandbox --scratch-path .build-merge --filter 'CollapseResistanceTests|ContactTests|EarCaptureTests|DeflatedGrabTests|AssetRuntimeTests|NeckRootStretchTests|RetreatRestoreTests|FoldThroughTests|SurfaceForceTests'
```

- 起止（实测 `date` 输出）：2026-09-19 10:58:10 +0800 → 11:14:51 +0800，壳层总耗时约 1001 秒（16 分 41 秒），含 0.45 秒的增量编译
- `swift test` harness 自计时：**996.525 秒（约 16 分 37 秒）**
- 退出码：`0`
- 机器负载说明：跑本套件期间，机器上另有一个 agent 在自己的 worktree（`.claude/worktrees/agent-aecec5351f02a1dca/.build`）里跑测试试跑，`uptime` 在开跑前读到的 1 分钟负载 7.87（10 核机器），耗时数字受这份并发负载影响，不是纯净单跑基线

### 结果

```
Executed 41 tests, with 0 failures (0 unexpected) in 996.525 (996.531) seconds
```

| 测试套件 | 用例数 | 失败数 | 耗时(秒) |
|---|---|---|---|
| AssetRuntimeTests | 2 | 0 | 403.520 |
| CollapseResistanceTests | 4 | 0 | 68.369 |
| ContactTests | 4 | 0 | 0.346 |
| DeflatedGrabTests | 4 | 0 | 196.305 |
| EarCaptureTests | 3 | 0 | 162.500 |
| FoldThroughTests | 2 | 0 | 19.621 |
| NeckRootStretchTests | 1 | 0 | 41.270 |
| RetreatRestoreTests | 8 | 0 | 10.564 |
| SurfaceForceTests | 13 | 0 | 94.029 |

9 套全绿，41 项 0 失败。与合并态全量 694 项报告（`data/tests/full-swift-test-2026-09-18-night-integration.md`）里这 9 套的既有状态一致（含此前留档已修的 `EarCaptureTests`），未观察到决策222 改动引入新的相互作用回归。据此判定：可以往下出包，不需要改动源码。

## 二、release 出包

```
scripts/build_app.sh release
```

- 起止（实测 `date` 输出）：2026-09-19 11:15:14 +0800 → 11:16:13 +0800，总耗时约 59 秒
- 脚本内部编译耗时：`Build complete! (57.17s)`
- 出包前检查：未发现正在运行的 `BalloonSpace.app` 实例（`pgrep` 无匹配），未触发「先请其退出」分支，一次性构建成功
- 退出码：`0`
- 同样受机器负载影响（另一 agent 的测试仍在跑），耗时数字仅供参考

### 核对结果

| 核对项 | 期望 | 实测 | 结果 |
|---|---|---|---|
| `Contents/Info.plist` CFBundleShortVersionString | 1.2.0 | 1.2.0 | 一致 |
| `Contents/Info.plist` CFBundleVersion | 14 | 14 | 一致 |
| `Contents/Resources/BuildInfo.txt` revision | 69a6f19 | 69a6f19 | 一致 |
| `Contents/Resources/BuildInfo.txt` configuration | release | release | 一致 |
| `Resources/meshes/*.balloonmesh` | 7 个 | 7 个（bunny/donut/heart/notes/rabbit-cookie/round/treble） | 一致 |
| `Resources/AppIcon.icns` | 存在 | 存在（618384 字节） | 一致 |
| `Resources/MenuBarIcon.png` | 存在 | 存在（389 字节） | 一致 |
| `Resources/MenuBarIcon@2x.png` | 存在 | 存在（729 字节） | 一致 |
| `codesign --verify --deep --strict build/BalloonSpace.app` | 通过 | 通过（无输出，退出码 0；adhoc 签名，identifier `dev.kion.balloonspace`） | 一致 |

产物：`build/BalloonSpace.app`（未启动，交需求方自行打开）。

## 三、结论

- 定向套件：9 套 41 项，0 失败
- 出包：成功，版本与核对项全部一致
- 未做改动：源码未碰，仅跑测试与出包
