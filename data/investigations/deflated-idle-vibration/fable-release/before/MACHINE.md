# 机器与构建（a2，改前基线）

实测，来源：本次会话内直接执行下列命令的输出。

```
$ sw_vers
ProductName:    macOS
ProductVersion: 26.5.1
BuildVersion:   25F80

$ swift --version
swift-driver version: 1.148.6 Apple Swift version 6.3.3 (swiftlang-6.3.3.1.3 clang-2100.1.1.101)
Target: arm64-apple-macosx26.0

$ sysctl -n machdep.cpu.brand_string
Apple M5
```

开始时（2026-09-19 16:39 +08）：

```
16:39  up 1 day,  1:28, 1 user, load averages: 7.72 5.77 5.51
```

结束时（2026-09-19 16:54 +08）：

```
16:54  up 1 day,  1:43, 1 user, load averages: 4.18 4.95 5.31
```

说明（实测）：整段录制期间 load average 从 7.72/5.77/5.51 降到 4.18/4.95/5.31，机器上同时有其他 agent
（编排者所述）在跑构建/探针，本报告的墙钟秒数与其他机器负载共享，不能当成孤立 CPU 占用；仅用于同机器
「改前 vs 改后」同探针墙钟对照，不跨机器、不跨负载状态比较。
