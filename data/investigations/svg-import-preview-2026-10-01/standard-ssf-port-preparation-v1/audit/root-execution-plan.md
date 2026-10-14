# Root统一真实执行计划

此文件是执行计划，未执行结果。现有static-checks.json仅syntax/AST通过。不得运行历史main、build_v3、balloonc、passive_report、认证器、benchmark或App。本候选本轮不接产品。

1. 再核对冻结manifest源/复制SHA及候选全部SHA。用冻结round-v3/round.balloonmesh当「post-generated mesh used as standard-state regression input」。expected_input_sha256显式为336cf9f75f31e39bd405a6d590fc61d50b1ba56ee1db0fe0185df7539f77a219，recipe_id显式canonical，params由冻结recipe.json全部读出并与sidecar.params、原DEFAULTS一致性独立核对。记录真实Python/numpy版本，不安装依赖。
2. Root为测试显式选择ResourceLimits，如input bytes=1048576、boundary=256、interior=512、triangles=1024、weight entries=100000、dense cells=131072、BEM panels=64、regions=8。以上仅此冻结输入的执行预算示例，不是API或产品默认值。先真实调用wrapper输入检查，发现不兼容即报告而不补字段。
3. 在独立进程加载冻结原模块及两个冻结依赖，仅直接调用generate(path, params=完整canonical, cache=None)，保存实际生成mesh/sidecar。候选在另一独立进程接相同bytes/params/limits/expectedSHA/source_id，仅generate_standard_mesh。两个进程在相同运行时与BLAS1线程环境；脚本只写Root新建显式输出目录且不得覆盖。原件/现有生产路径执行前后SHA相同。
4. 比较原生成asset与候选mesh所有JSON字段及每个浮点数精确相等。mesh编码格式可额外对比bytes，若byte不同须明确仅格式原因还是值差异。keyframes三个状态、shape标签、nozzle/root/loops、所有IDs、chambers/throats、interior weights/triangles、compiled/knot-kept rest lengths、65点areaTables、maxNeckDisplacement每点、其他body字段均不可忽略。sidecar全部数值/params/hole/share/knot/neck/rest/weights字段精确比对；仅normalSource路径与literal标记差异可逐项列明，generator仍应相同。不把golden sidecar复制为运行结果。记录实测nonzero Delta，禁止用zero填充；不要求新运行等于旧golden，因为原normal未留存。
5. 输入拒绝覆盖：bytes改变但expectedSHA旧值；错误recipe ID；每类未知/缺失/fault params；完整recipe单值或bool/int类型改变；每个资源限制低于实际计数；outer.start不为0；missing nozzle/root/MVC/triangles/areaTables/rest字段；非法或重复ID；重复regions/JSON keys；zero/nonfinite axis；nonfinite点/权重；lambdaStd/lambdaMax漂移。每次篡改JSON后重新计算expectedSHA以隔离相应拒绝；输入漂移用旧SHA。逐项断言code及输出未写。保持shape标签并不认为改标签即可物理通过。
6. 源算法错误透传需挑最小真实语义变更导致例如cylinder_not_found或neck_order并核对原generate和候选抛出同GenerationFailure.code/detail。不要设置fault recipe以绕公开API。若新结构检查先拒绝，记录该保守差异，另找仍满足结构合同的测试。
7. 有孔算法目前只保留源AST与依赖bytes，没有真实有孔normal输入运行证据。不要凭无孔正例声称孔生成通过。真实有孔与任意主体测试依赖上游标准态语义mesh，单独列为未验证。
8. 汇总为generatedUncertified等价检查或拒绝检查，不给passedAll/certified标签。归档日志、输入及候选SHA、实测输出SHA、逐字段结果和执行命令；不启动App或重包。已有round-v3认证失败及适用门原证据保留。
