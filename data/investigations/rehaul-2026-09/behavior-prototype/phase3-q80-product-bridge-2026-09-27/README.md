# Q80混合气体内核与产品桥核对（2026-09-27）

独立工作树从产品桥`1df01d0`建立。该提交包含`809a86e`之后的逐球混气账本和Q79证书选择器；原型内核`b3b30d9`与产品桥的气体算法分别演进，本检查点逐项对照并补齐回归，不合并其他C2/G世界改动。正常App循环仍使用1.x，2.0.0产品切换、长动态及全量红控尚未验收。

## 合并口径

- 一只气球的cell按物种保存摩尔数。已发出的单次和目标充气斜坡保留命令时物种；`setNextGas`控制现有球后续手动或按住充气，以及以后出生的球；自动充气沿用开启时捕获物种。正向输入相加，放气按当时组成比例扣除。
- `setGas`将整份现有混合物等摩尔替换成指定物种，并清除该球未执行的斜坡。压力和充盈读取总摩尔数；内容质量从各物种`n_i M_i`求和，浮力和变质量读取相同的平均摩尔质量。
- Q73物理尺寸重建后，`cell.mixture.scale(to: cell.moles)`将全部物种同比缩放到新总摩尔数，排队斜坡同时按标准容量比例缩放，物种身份不变。新增产品帧断言核对三种气体的每种摩尔数和平均摩尔质量。
- 产品桥的`WorldGas.swift`与原型镜像保持逐字相同；将原型内核检查点的显式`contentMass`读数同步到两份。移植原型Q80直测，以避免产品桥测试单独通过而原型镜像失效。现有`RE16`红控补丁按混气登记点重锚，故障仍为环境密度误用作空气阻力参考密度。

液体水仍不在2.0.0内容物范围；`liquidVolume`独立于气体组成，保留后续气液共存的状态位置。该后续功能及自定义气体摩尔质量覆盖值在运行中变化时的重新估值未在此检查点实现。

## 定向验证

原型入口：`math/run-q80-short.sh`，只编译并运行`Q80`门。产品入口：`CLANG_MODULE_CACHE_PATH=/private/tmp/balloon-q80-product-clang-cache swift test --disable-sandbox --jobs 2 --scratch-path /private/tmp/balloon-q80-product-swiftpm --filter 'FixedSceneFrameTests.testExistingBalloonAccumulatesSelectedGasesAndDeflatesProportionally' --filter 'FixedSceneFrameTests.testQ73WorldReplacementPreservesScheduledGasAndPerParticleMassPath'`。结果分别在`math/prototype-short.log`和`math/package-short.log`。源码镜像检查用`scripts/dev/check-world2-snapshot.sh`，补丁静态应用从原型目录用`git apply --check phase3-integration-bfd-2026-09-24/math/red-RE16.diff`。

产品定向两门实跑2/2、0失败，新增断言在一只球的空气、氦、氢混合后执行真实Q73尺寸命令，三物种各自同比放大且平均摩尔质量不变。七份源码镜像7/7，`git diff --check`和`RE16`静态补丁应用均通过。`RE16`原有登记门的动态红控不在本次短门内重复运行；内核检查点此前在`030a712`对同一变异通过`E4`。

`package-short.log`保留SwiftPM完整诊断与测试输出；入库前仅移除了编译器回显行的尾随空白字符。

原型Q80门实跑1/1、0失败：空气、氦、氢三物种总摩尔数与标量气量一致，内容质量进入浮力和惯性目标，放气保持组成比例，`setGas`整体等摩尔替换。原始输出见`math/prototype-short.log`。
