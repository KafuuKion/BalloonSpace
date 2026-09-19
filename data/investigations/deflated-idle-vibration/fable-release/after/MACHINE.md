# 机器与构建（b1，改后复测）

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

开始时（约17:24 +08，见`_wall_times.txt`第一条命令前的会话时间戳）：

```
17:23  up 1 day,  2:12, 1 user, load averages: 5.44 5.36 5.76
```

结束时（约17:49 +08）：

```
17:49  up 1 day,  2:37, 1 user, load averages: 4.24 5.87 7.46
```

说明（实测）：本次录制期间load average在4.24到11.7之间波动（`df --grab`运行前后一度测到
10.65/11.67/9.23），比a2录制窗口（7.72到4.18，单调下降）更高、更不平稳，机器上同时有其它
agent在跑构建/探针（编排者所述）。本报告的墙钟秒数与其它机器负载共享，不能当成孤立CPU占用；
仅用于同机器「改前vs改后」同探针墙钟对照的粗略参考，不跨机器、不跨负载状态比较——考虑到本次
负载明显更重，凡是b1记录的墙钟数字比a2的before更大，优先怀疑负载差异，不直接归因为改动本身
变慢；真正可比的每帧耗时对照见`idle-seven-main.csv`里的`TIMING`行（同一进程内自计时，见
COMMANDS.md第7节）。
