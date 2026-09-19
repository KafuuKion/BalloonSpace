# 连接恢复调查

## 结论

改前存档只遍历`WorldSnapshot.connections`中的气球橡皮筋，既不保存`sharedNozzleNodes`，也主动丢弃窗口橡皮筋。已有`connectionCommands`没有调用点，并且把所有已保存记录都还原成普通气球橡皮筋。结果是冷启动与节能释放后恢复会丢失共享气嘴和窗口连接，屏幕重配则为避免丢连接而整段跳过位置映射。

修复后，存档用气球数组下标保存气球橡皮筋、共享气嘴成员和窗口锚点。实际重生完成后再从快照取得新ID，并按保存顺序恢复连接。窗口连接只在当前窗口表能找到同一windowID时恢复；已关闭或被过滤掉的窗口只跳过对应连接。冷启动与节能释放恢复均由`startupBalloonCommands()`建立同一待恢复状态，显示重配也交给同一`connectionCommandsIfReady`入口。

## 改前复现与量化

改前基线提交为`a5161e4561bd6917a6287f21ace70ef8b8d9a326`。调查期间主工作树并行提交推进，最终测试时HEAD为`1e685a12a0099f2e6980b856469ffebc9335d78c`，B6修改均未提交。

冻结场景使用真实`PhysicsWorld`出生3只圆形气球，再建立1条气球橡皮筋、1个包含3只气球的共享气嘴和1条窗口橡皮筋。随后在同一个世界删除旧气球并按存档恢复，使旧ID`[1,2,3]`变为实际新ID`[4,5,6]`。一帧出生上限为2，因此首帧只有2个新ID，第二帧才得到完整3个新ID。

| 项目 | 物理快照 | 改前存档 | 改前恢复 | 改后恢复 |
|---|---:|---:|---:|---:|
| 气球橡皮筋 | 1 | 1 | 1 | 1 |
| 共享气嘴节点 | 1 | 0 | 0 | 1 |
| 窗口橡皮筋 | 1 | 0 | 0 | 1 |
| 首帧新ID未齐时发连接 | 2/3个新ID | 不适用 | 无调用点 | 0条 |
| 第二帧新ID齐全后发连接 | 3/3个新ID | 不适用 | 无调用点 | 3条 |

窗口缺失场景中，改后恢复0条窗口连接，同时保留1条气球橡皮筋和1个共享气嘴。这沿用现有关闭窗口语义，不根据旧windowID猜造目标。inactive连接只可能是窗口连接：快照会在窗口暂时不在追踪表时保留它并标记`isActive=false`；保存时要求同一windowID仍存在于与快照同步读取的窗口表，因此不会把已经关闭的窗口重新连上。气球间橡皮筋快照始终为active。

顺序口径已对照实现：`restoreCommands`按`saved.balloons.prefix(limit)`入队，`PhysicsWorld`每帧从`spawnQueue`队首取最多2只，`spawn`按同一顺序追加到`balloons`，快照也按该数组输出。显示重配过滤旧ID后得到的新ID顺序因此与保存顺序一致；最大数量截断与`prefix(limit)`一致。节能恢复的`reconfigureWorldAfterRelease()`明确再次调用`startupBalloonCommands()`，不是测试辅助函数的平行实现。

## 红绿证据

改前既有`PersistenceAndIPCTests`为27项0失败，见`baseline.log`。新增真实恢复测试的红测同时发现共享气嘴和窗口连接数量均为0；2项测试均失败，其中第二项在已记录4个数量断言失败后继续索引空共享节点而以signal 5结束，见`red.log`。断言随后改为`XCTUnwrap`，恢复判据未改变。

改后专用套件为3项0失败，覆盖旧ID到新ID、三种连接、分帧等待、缺失窗口和旧存档可选字段，见`green-focused.log`。最终用项目两层脚本运行`ConnectionRestorationTests|PersistenceAndIPCTests|DisplayReconfigurationTests`，第一层45项0失败，第二层匹配0项，合计7秒，见`test-fast-final.log`及两份分层日志。脚本覆盖的3份历史`data/tests/test-fast-2026-09-19*.log`已恢复为HEAD内容。

```bash
swift test --scratch-path /private/tmp/balloon-b6-build --filter PersistenceAndIPCTests
swift test --scratch-path /private/tmp/balloon-b6-build --filter ConnectionRestorationTests
scripts/dev/test_fast.sh --scratch-path /private/tmp/balloon-b6-build --filter 'ConnectionRestorationTests|PersistenceAndIPCTests|DisplayReconfigurationTests'
```

## 环境

- macOS26.5.1（25F80），arm64
- Apple Swift6.3.3，swift-driver1.148.6
- 独立构建目录：`/private/tmp/balloon-b6-build`
- 未启动主应用，未运行全量测试
