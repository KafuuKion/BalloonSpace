# 温度释放迟滞可配置调查

## 改前结论

当前HEAD`95d170e4066a338dce73a8c7c0994889d9e02e88`把温度释放迟滞写死为2°C。阈值85°C且已进入降速时，84°C和83°C继续保持`reduced`，82.9°C才恢复；实际释放门限固定为83°C。`AppSettings`、设置界面、持久化JSON与`settings.get/settings.set`均没有该字段，用户无法把迟滞改为0到10°C内的其他值。

真实调用链是`AppSettings`经`SettingsStore.powerPolicy`转换为`PowerPolicy`，`AppDelegate`在启动及设置变更时把整份策略赋给`ThermalPressureMonitor`。因此最小接法是在`AppSettings`增加默认2、范围0到10的字段，沿现有`Codable`与IPC整包JSON路径持久化，再由`SettingsStore`映射到`PowerPolicy`；监测器只把该值用于释放侧，进入阈值与读不到温度时的系统档位回退不变。

## 改前量化

|阈值|写死迟滞|保持降速的最低温度|恢复条件|可配置|
|---:|---:|---:|---|---|
|85°C|2°C|83°C|温度低于83°C|否|

现有`ThermalPressureMonitorTests`在独立scratch执行22项、0失败，证明当前2°C行为稳定存在，不能证明其他迟滞值会生效。原始日志为`baseline.log`。

## 环境与命令

- 机器：MacBook Air，Apple M5，10核，16GB内存
- 系统：macOS26.5.1（25F80）
- 工具链：Apple Swift6.3.3，SwiftPM debug
- scratch：`/private/tmp/balloon-a6-build`

```bash
swift test --disable-sandbox --scratch-path /private/tmp/balloon-a6-build --filter ThermalPressureMonitorTests
```

## 实现与改后量化

释放迟滞进入`AppSettings.thermalReleaseHysteresisCelsius`，默认2°C，`clamped()`与设置页范围均为0到10°C。旧配置缺键时取默认2°C，不升schema版本。`SettingsStore.powerPolicy`把值传入`PowerPolicy`，`ThermalPressureMonitor`只在已经降速时用它降低释放门限；进入门限、持续时间和温度不可用时的系统档位回退不变。设置页重置、磁盘持久化以及`settings.get/settings.set`沿既有`AppSettings`整包JSON路径处理该字段。

|阈值|配置迟滞|保持降速的最低温度|恢复条件|
|---:|---:|---:|---|
|85°C|0°C|85°C|温度低于85°C|
|85°C|2°C（默认）|83°C|温度低于83°C|
|85°C|10°C|75°C|温度低于75°C|

正式红绿使用同一个`PowerPolicy`字段和同一`ThermalPressureMonitor.observe`产品接口。接口抽取但监测器仍使用旧2°C常量时，23项中2项失败：配置0°C后84.9°C仍未释放，配置10°C后80°C已经释放，见`formal-red.log`。监测器改读策略值后，同一23项全部通过，见`green.log`。

相关三套件最终执行100项、0失败：`ThermalPressureMonitorTests`23项、`SettingsTests`50项、`PersistenceAndIPCTests`27项。第二层实际0项，没有误跑6个窗口套件；正式日志为`regression-test-fast.log`、`regression-layer1.log`与`regression-layer2.log`。首次运行曾被共享工作树中未完成的`WindowLighting.swift`编译错误阻塞，测试没有开始；该文件不属于A6，本调查没有修改，原始输出保存在`regression-blocked-windowlighting.log`及两个分层日志。其所有者修复并确认稳定后只重跑一次，得到上述正式结果。脚本覆盖的3份`data/tests/test-fast-2026-09-19*.log`已恢复为运行前内容。

```bash
scripts/dev/test_fast.sh --scratch-path /private/tmp/balloon-a6-build --filter ThermalPressureMonitorTests --filter SettingsTests --filter PersistenceAndIPCTests
```
