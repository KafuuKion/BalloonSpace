# B17选中覆盖图GPU探针

- 构建：`swift test -c release`。
- 场景：1800×1800离屏，12只冻结选中球，4×MSAA；前6帧预热，记录30帧`MTLCommandBuffer`GPU时间。
- 中位数：4.382ms。95分位：6.245ms。
