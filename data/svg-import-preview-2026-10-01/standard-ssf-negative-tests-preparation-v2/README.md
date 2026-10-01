# Standard SSF拒绝案例准备v2

本目录是独立修订版。v1原文件保留，未修改。这里只提供待Root调用的案例脚本，不导入候选模块、不执行API或测试。

Root运行器应从`data/svg-import-preview-2026-10-01/standard-ssf-reference-freeze-v1/manifest.json`所列冻结副本读取`payload/data/investigations/rehaul-2026-09/behavior-prototype/round-neck-v3-2026-09-25/assets/round-v3/round.balloonmesh`原始bytes。manifest记录该文件为141446 bytes，SHA-256为`336cf9f75f31e39bd405a6d590fc61d50b1ba56ee1db0fe0185df7539f77a219`。它是历史round-v3生成mesh，含standard keyframe，不是缺失的临时normal文件，也不构成物理认证或golden重建。

recipe使用冻结包`recipe.json`中的`historical-rn3-canonical-2026-09-25`和完整params。候选API实际入口为`generate_standard_mesh(standard_mesh_bytes, *, expected_input_sha256, source_id, recipe_id, params, limits)`。`ResourceLimits`八字段为`max_input_bytes`、`max_boundary_vertices`、`max_interior_vertices`、`max_triangles`、`max_weight_entries`、`max_dense_weight_cells`、`max_bem_panels`、`max_regions`。建议基准限制依次为8388608、4096、4096、20000、500000、2000000、1024、64。

调用`run_cases(port_module, mesh_bytes, params, limits, source_id, case_names=None)`。`case_names`可为一个案例名或案例名序列，Root可每个子进程只选一个案例。未指定时运行全组。结构/数值mutation完成后，脚本以该案例实际传入的bytes计算`expected_input_sha256`；只有「expected SHA drift」案例故意覆盖为错误SHA。结果逐例记录实际输入SHA、传入expected SHA、期望与实际code、原exception type、是否意外成功和生成阶段保护是否触发。冻结fixture SHA仍单独校验。

案例涵盖SHA漂移、recipe缺失/未知/错值/类型、bytes类型、JSON错误/重复键/非有限常量、400位坐标整数、loop分区及重复outer、角色/负数/越界ID、MVC权重、triangle、area table、rest edge、材料常量、八类资源实际消耗上限，以及零值和bool资源限制。fixture的loop布局只有一个outer且没有hole；第二outer案例会追加第一outer的真实副本。该fixture无法支持BEM/hole-panel资源超限验证，本组明确不覆盖该场景，也不伪造holes。

脚本临时将`_gen.generate`替换为哨兵并在finally恢复。任何案例到达历史生成函数都会记录失败，确保这里验证生成前拒绝。400位坐标案例要求`InputRejected(input_contract)`；若观察到`OverflowError`，脚本保留异常类型并判定不匹配，不改候选API。脚本不构造通过样例、不生成expected、不读写项目外路径。本目录只准备案例，实际调用和结果留档由Root完成。
