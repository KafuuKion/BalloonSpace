# Dense Cholesky独立探针

本探针从`git show 955608d:Sources/BalloonWorld2/Kernel.swift`和当前工作树分别按括号层级提取`solveDensePositiveDefinite`函数体，只替换类/静态访问上下文与顶层函数名，不手抄或重写生产算法。生成的独立Swift文件导入Foundation、Accelerate和Darwin，以`swiftc -O`单独编译；不运行SwiftPM、App或测试套件。

输入矩阵为明确合成的对称严格对角占优SPD矩阵，尺寸1、16、96、331、560；331和560各测一次以限制总耗时。探针对每种算法记录耗时，使用完整输入矩阵计算相对残差，并比较两种解的相对差。另用`[[1,2],[2,1]]`确认两版本均拒绝非正定输入。线程配置为`VECLIB_MAXIMUM_THREADS=1`。

此处331和560只作为合成矩阵尺寸，参考真实接触规模来选择量级，不代表探针加载了真实接触矩阵。测量只反映同一合成dense分解的成本和数值差异，不能推断App整体FPS、真实Newton迭代收敛或`outerBudgetExhausted`是否解决。运行脚本保存提取哈希、Swift源、准备日志、编译输出、结果JSON及UTC/工具exit；SDK导入签名若编译失败，应保留原始诊断并停止，不替换算法。

首次微编译尝试记录在本目录根层`run-metadata.txt`和`swiftc.log`，于UTC13:11:26因沙盒禁止写入用户Clang模块缓存而失败，尚未编译探针程序，也没有性能测量。该错误不是Accelerate导入签名诊断。后续独占重试应把`DENSE_PROBE_OUT`指向新的子目录，保留这次失败材料；执行时不得与Release回归重叠。

独占运行目录为`isolated-2026-09-30/`，源HEAD为`955608d6356656a406f73a9c2e8a39c7d924ce54`，线程上限1。Python括号抽取与`swiftc -O`在UTC13:15:43至13:15:47完成，两个工具均exit0，整个尺寸扫描约3秒。尺寸331的scalar/Accelerate分别为5.789/0.672ms，尺寸560分别为25.750/0.987ms；这些为单次合成求解耗时。五种尺寸中两种实现的相对解差最大约`3.8e-16`，完整矩阵相对残差最大约`1.3e-15`，两版都拒绝`[[1,2],[2,1]]`。Accelerate导入的旧式`dpotrf_`/`dpotrs_`接口产生macOS 13.3弃用警告，但编译与探针成功；按要求未改换API。第一轮失败沙盒编译、提取哈希、精确输入定义及所有原始计时均保留在各文件中。此函数级基准不能折算为App帧率或用户卡顿改善。
