# Root切口组件真实执行结果

日期：2026-10-01。基线084f36bf6c528f1c9f71ec9dce808d293faf30bc。revision-v2两个候选Swift文件逐字节复制到新生产/测试路径，复制SHA见root-integration-inputs.json；原v1完整保留，没有执行。

4路Release编译exit0，55.80486408399884秒；9路skip-build测试exit0，2.785257499999716秒。48个实际XCTest方法全部通过，其中新切口21、既有坐标12、Reader15，0失败/错误/跳过/重复/遗漏/多项。原始execution/command/log/XML、完整方法与输入前后SHA见../integration-release-v12-neck-cut/。Root独立解析XML及读取所有当前输入，候选SHA、既有v11输入和执行前后全部一致，见root-validation-readback.json；实际只增一个生产组件及21项测试，未改既有文件。

本轮没有构建错误或新增测试失败，没有修改历史测试以适应新实现。日志保留既有RenderPreview.swift未使用id及ContextMenuTests未使用perform返回值编译警告，未因无关警告修改生产代码。没有启动App、物理求解器或性能测量，没有改变用户设置/世界/草稿；测试子进程已结束。

成功只说明当前策略下切口几何与拒绝路径，不说明颈生成、三态SSF/材料/孔映射、局部物理、产品导入或正式发布。产品caller尚无深度/容差参数，保留颈识别及真实回退尚未实现，neckLengthMultiplier未应用。后续与参考量度边界详见../../../docs/handoff/svg-neck-cut-geometry-2026-10-01.md。

Git索引审查首次check因原始build.log两条编译器源码展示行含尾部空格而退出2，不是编译或测试失败。原始日志完整保留，不清洗证据；随后仅排除原始*.log的源码/测试/文档空白检查exit0，全部日志仍纳入本批次SHA与提交。
