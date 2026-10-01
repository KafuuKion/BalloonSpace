# Standard SSF独立拒绝案例准备

本目录只提供待Root调用的独立拒绝案例脚本，不导入候选模块、不执行生成或测试。脚本源代码可由Root运行器导入，之后将精确冻结输入字节、recipe参数、资源限制和source_id传给`run_cases(port_module, mesh_bytes, params, limits, source_id)`。

## 输入边界

必须从`data/svg-import-preview-2026-10-01/standard-ssf-reference-freeze-v1/manifest.json`所列冻结副本读取`payload/data/investigations/rehaul-2026-09/behavior-prototype/round-neck-v3-2026-09-25/assets/round-v3/round.balloonmesh`原始bytes。manifest记录该文件为141446 bytes，SHA-256为`336cf9f75f31e39bd405a6d590fc61d50b1ba56ee1db0fe0185df7539f77a219`。这是历史round-v3生成mesh，含standard keyframe；不是丢失的临时normal文件，也不构成物理认证或golden重建。

recipe使用冻结包中的`recipe.json`所载`historical-rn3-canonical-2026-09-25`及完整params。候选API实际入口为`generate_standard_mesh(standard_mesh_bytes, *, expected_input_sha256, source_id, recipe_id, params, limits)`。`ResourceLimits`八字段依次为`max_input_bytes`、`max_boundary_vertices`、`max_interior_vertices`、`max_triangles`、`max_weight_entries`、`max_dense_weight_cells`、`max_bem_panels`、`max_regions`。建议Root调用时采用显式值8388608、4096、4096、20000、500000、2000000、1024、64；这些值只用于基准测试，脚本的资源拒绝案例会逐字段临时降低对应限制。

## 案例及判定

脚本包含32个互相独立的拒绝输入，覆盖输入SHA、recipe完整性、bytes类型、JSON解析及重复键、非有限值、超大整数坐标、loop分区、角色和ID、MVC、三角形、area table、rest edge、材料常量，以及八类资源上限。每个案例单独从冻结bytes解析并只改一个目标字段。期望结果是候选API抛出`InputRejected`且`code`与案例声明一致；结果同时记录实际异常类型、调用数、意外成功和生成阶段保护是否触发。

脚本暂时将模块的`_gen.generate`替换为会记录并抛出保护异常的哨兵，再于finally恢复原函数。任何案例到达历史生成函数都会被明确记为失败，确保这里仅检查生成前的输入合同。400位整数坐标案例要求返回`InputRejected(input_contract)`；如果实际出现`OverflowError`，脚本会保留并报告原异常类型，不会修改候选API来让案例通过。

脚本不构造通过样例、不计算expected mesh，也不读写项目外路径。Root统一运行并保存实际结果；本准备文件本身不表示测试已运行或通过。
