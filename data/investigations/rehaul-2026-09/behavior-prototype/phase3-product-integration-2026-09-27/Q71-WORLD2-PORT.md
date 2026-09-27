# Q71 World2 移植检查点

日期：2026-09-27

## 已完成

在`Sources/BalloonWorld2/WorldLocalFill.swift`把实验性`WorldLocalFillCell`的映射改为可变，并保存局部颈部律的基础倍率、已应用的全局柔软度与滑块值。`World.setLocalFillNeckSoftness(_:body:)`读取当前已提交的全局柔软度，按原型`P3NeckSoftness.timingMultiplier`重建该球的`P3LocalFillMap`，保留区域fill历史及网格端点；若全局柔软度变为0，即使球的滑块值不变，也会更新旁路状态。函数只接受已经启用局部充盈的球和0至100的有限滑块值。

## 尚未完成及边界

`World2FixedScene`没有建立或登记`P3LocalFillMap`的代码；仓库内`enableLocalFill`仅在`WorldLocalFill.swift`定义，固定场景没有调用点。因此当前固定场景仍走标量充盈，新增的Q71世界方法不会被产品滑块调用，也不能声称滑块改变物理。

固定场景的`setNeckSoftnessOverride`命令目前落入未映射命令拒绝分支；`InitialBody`没有保存出生时的颈部默认值或覆盖值，场景创建快照时只从当前`PhysicsSettings`按形状读取默认值。直接连上滑块需要在出生/恢复路径保存这两个值、覆盖命令的验证与提交、快照读回，再把有效滑块传给已登记局部地图。当前恢复命令又要求覆盖值为空且默认值等于当前形状设置，和「已有气球保留出生默认值」的Q71补充规则不兼容。由于没有固定场景资产分区构建器，不能安全完成端到端物理接线；应先由P3-D2b资产接入确定局部地图如何产生及如何在trial原子提交后，再扩展Scene元数据桥接。

## 验证

`swift test --filter Q71World2NeckSoftnessTests`通过，1/1，2.498秒。短门使用真实notes局部地图先推进一个物理段，核对40档倍率、区域fill历史不变、全局柔软度为0时旁路，以及NaN和越界输入失败且状态不变。首次尝试暴露了测试需推进全局柔软度的0.5秒过渡才能观察已提交值，修正后的单一短门通过。未运行`WorldLocalFillIntegrationTests`，该长测正在主工作树执行。
