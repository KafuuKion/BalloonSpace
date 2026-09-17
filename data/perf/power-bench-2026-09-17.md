# 节能档位离屏实测（--power-bench，2026-09-17）

- 机器与构建：Apple M5, 16 GB, macOS Version 26.5.1 (Build 25F80), swift build -c release (-O)
- 每档跑8.0 s，3只标准圆形气球，无窗口障碍物。
- **`full`/`frozen`是批一真实代码路径的实测**：`full`是产品默认60 Hz整步；`frozen`是「不开任何线程」本身
  （批一`PowerRuntimeController`对`frozen`的动作就是把物理线程停、`CADisplayLink`暂停、`WindowTracker`停），
  这里直接测那段时间的进程CPU秒增量。
- **`reduced`/`idle`是按§1.1目标频率的模拟，不是产品今天会走到的路径**（第二批才把「静止时降频」接进
  `PowerGovernor`的运行时动作）：这里验证的是「按这个频率跑，CPU长什么样」，用来确认§8的15%/2%数字站得住脚。
- 「主线程唤醒/秒」不是真`CADisplayLink`计数：今晚显示器可能休眠，真`CADisplayLink`本来就可能不发tick，
  这里用一条同频`sleep`循环代替，量的是等效节奏（仍是进程真实的主线程唤醒，只是不由`CADisplayLink`驱动）。
  **`full`档的吞吐口径按物理线程的`step`计数，不用这个代理值**——`frozen`档的这一列如实记0，因为
  `isPaused = true`之后回调确实不会被调用，这一条是真实行为。

| 档位 | 实测/模拟 | 主线程唤醒/秒(代理) | 物理step/秒 | 物理线程CPU秒 | 相对full的CPU% | §8口径 | 达标 |
|---|---|---|---|---|---|---|---|
| full | 实测 | 44.12 | 44.50 | 0.4831 | 100.00% | 与本设计落地前不变（无历史基线，本批建立基线） | — |
| reduced | 模拟 | 43.88 | 24.50 | 0.5479 | 113.41% | §8未定门槛（仅供参考） | — |
| idle | 模拟 | 43.75 | 4.88 | 0.2444 | 50.58% | ≤ full的15% | 未达标 |
| frozen | 实测 | 0.00 | 0.00 | 0.0013 | 0.26% | ≤ full的2%，且唤醒≤2次/秒 | 达标 |

口径见`docs/power-saving-design.md`§8：idle档CPU秒≤full档15%；frozen档CPU秒≤full档2%且主线程唤醒≤2次/秒；full档数字不变（本批没有历史基线可比，这里建立基线）。

**实测发现（不是推测）：`idle`离§8的15%门槛有明显差距，根因已经查到，不是bench的误差。**`PhysicsWorld.step`的子步数按`ceil(delta / substepDuration)`（`PhysicsWorld.swift:237`，`substepDuration = 1/240 s`）现算，不是固定4步——`delta`是这一次`step`调用喂进去的真实经过时间。60 Hz时`delta≈16.7 ms`，n=4（与`dense-pack`系列文档说的「4子步」一致）；5 Hz时`delta`被物理线程/本bench共同的`min(elapsed, 0.1)`封顶到100 ms，n=ceil(100/4.167)=24——单次调用贵了6倍，只是调用频率降到1/12，两者相乘净CPU并不会降到15%这么低，而是落在本表实测的30%上下。30 Hz（`reduced`）算下来更明显：n=8、频率减半，子步吞吐（n×Hz）算出来是240，跟60 Hz档的4×60=240打平——这正是`reduced`档CPU秒几乎和`full`档一样贵的原因。**结论给第二批「静止时降频」接线时参考**：只把外层tick的Hz降下来达不到设计要的省电比例，要么在低Hz时也把`delta`的上限降下来（不再固定0.1 s），要么单独给「静止」档控制子步数的上限，否则子步数会把降频的收益吃掉一大半。
