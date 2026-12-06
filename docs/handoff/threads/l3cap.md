# 线程 BJ：L3 刚体推出限幅与回普通层挤出窗口续期（R15，审计 BH 缺口 A、B）

分支 `claude/2d-l3cap`（worktree `data/worktrees/l3cap`，基于 `0c2cf26d`）。代码提交 `3523f1a1`，未推送。
**未编译、未跑任何测试或 probe**（用户要求避免重计算），由主线程在热构建里编译并跑下列测试。

## 设计

**缺口 A：`PhysicsWorld.l3RigidPushCap`（选项，默认关）。**
- `pushOutRigid` 每次调用的平移不超过 `l3RigidPushLimit`。
- 上限是 max(`settings.maxFrameDisplacement` / 子步数, 推它的墙或窗口本子步自己走过的距离)，即 `clampContactTransport` 的有效上限按子步拆分。
- 余下的穿透不另存状态：下一子步包围圆仍然穿透，继续推出。
- 上限按每次调用计算，不是每球每子步共享的预算。
- 墙已核对（仅 owned 后端）：L3 球永远不在 `jointStaticBodyIDs` 里，端点准备与终端墙投影这两道逐顶点静态墙在每个子步都把轮廓留在墙内。
- 与任务描述不同的发现：L3 球虽然没有联合静态窗口行，但晚期法向窗口投影（`projectWindows(normalOnly:true)`）仍会逐顶点投影它们。
- 诊断量 `l3RigidPushLargest`：本帧单次推出的最大平移，计入回滚。
- 测试用覆盖值 `l3FillFractionForTesting`：按世界设置，产品里为 nil。

**缺口 B：默认开的 `retreatReturnExtrusion` 的缺陷修复，不加选项。**
- 新增 `BalloonInstance.returnExtrusionHeldBack`，计入回滚，由 `recordFrameEndLayer` 记下“本帧限速挡住了修正”。
- 下一帧 `beginFrame` 扣时后如果入口时间归零，就保留为 `frameDt * 1.000001 - frameDt`，不让它过期。
- 原来按帧长续期的写法保持不变。

## 逐位一致

- A 关时：`n * depth`（`depth = -d`）与原来的 `n * (-d)` 逐位相同。
- B 在恒定帧长下：续期后剩余时间不小于 fl(dt·1.000001) > dt，扣掉 dt 后仍为正，新分支不会执行。把握很高。
- B 只在“下一帧比上一帧长 1 ppm 以上且限速仍在挡”时改变行为，例如 timeScale 调大、60→30 Hz 切换。
- 存档格式（`OwnedSavedInstance`）未改：恢复存档后该标志为 false，这一帧等同旧行为。

## 测试（未运行）

- `L3RigidPushCapTests/l3WindowPushIsCappedPerSubstep`
- `L3RigidPushCapTests/l3WindowPushJumpsWithoutTheCap`（对照：关时一次推出超过 50 mm）
- `ReturnExtrusionEntryTests/heldBackEntrySurvivesALongerFrame`（纯记账）
- `ReturnExtrusionEntryTests/cappedReturnKeepsTheBoundThroughALongerFrame`（两窗挤压返回后接一帧 1/30 s）

## Probe 开关

`l3cap=1`。B 不是选项，没有开关。

## 要跑的门

1. 编译 BalloonCore 与 sidepress-probe。
2. `swift test --filter 'L3RigidPushCapTests|ReturnExtrusionEntryTests|RetreatReturnTests'`。
3. 可选：`RetreatRestoreTests`（两处回滚捕获都加了字段）。

## 不要做

- 不要在测试未通过前打开 `l3RigidPushCap` 的默认值。
- 不要删掉 `recordFrameEndLayer` 里原有的按帧长续期：它决定恒定帧长下的逐位一致与快照里的数值。
- 不要把 `l3FillFraction` 改成全局 var 去造 L3：并行测试会被波及，用 `l3FillFractionForTesting`。
- A 的场景测试依赖 owned 世界接受窗口在轮廓内的 L3 帧；B 的场景测试依赖返回后限速仍在挡，失败时先看 `#require` 的提示，再决定是否调整场景，不要放宽断言了事。
