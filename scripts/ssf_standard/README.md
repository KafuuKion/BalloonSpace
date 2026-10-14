# 标准态语义网格的历史三态生成规则

这是历史ssf_generator_rn3规则的受控bytes接口，状态只为generatedUncertified，即已生成但尚未认证。它从完整编译语义网格的standard关键帧生成deflated/max、真实maxNeckDisplacement、面积表及sidecar，不构建上游SVG标准颈、网格、腔室或喉部，不接产品或动态目录，也不进行认证。

公开函数generate_standard_mesh(standard_mesh_bytes, *, expected_input_sha256, source_id, recipe_id, params, limits)。caller必须显式给出真实不可变bytes及摘要、literal来源标记、完整historical-rn3-canonical-2026-09-25 recipe和ResourceLimits的8个正整数上限。函数没有文件I/O、cache、默认产品参数、故障参数覆盖或CLI。返回mesh_bytes、实时生成sidecar_bytes、input_sha256、recipe_id和固定状态；来源标记不用于文件访问。CANONICAL_PARAMS和RECIPE_ID从模块导出，限额由caller按运行预算设置，不是尺寸或认证门。

输入须有standard点、ordered loops、MVC/triangles、nozzle lips/knot/vertices/axis、root throat、chambers/throats、areaTables及正rest lengths。首版仅匹配旧LSTD/LMAX材料常量和outer.start==0的布局，完整固定params逐key/类型/值核对；无效输入InputRejected，旧GenerationFailure/code/detail及其它数值错误不改成成功。JSON重复键、非有限数字及超Double范围整数明确拒绝，不静默修复角色、补零Delta或改变shape。结构检查不构成物理认证。

历史原normal编译输出未持久保留，因此不能声称旧构建golden逐bytes重现。原生成mesh可作为明确的post-generated standard-state regression input比较冻结原函数与新接口；该无孔例不能证明有孔生成或任意SVG已通过。原件、精确port patch、19计算函数/类AST核对、候选原版及Root输入边界修正证据见../../data/investigations/svg-import-preview-2026-10-01/standard-ssf-port-preparation-v1/、standard-ssf-reference-freeze-v1/及standard-ssf-port-root-v1/。环境依赖只有Python标准库和numpy，不自动安装；数值调用应独立进程控制BLAS线程，禁止并发修改旧模块计算常量。
