# 标准态网格三态生成规则接续

日期：2026-10-01。执行基线262577eaf0e7a3e762e20d182bc61cf3488749ba。新增scripts/ssf_standard，提供纯bytes标准态语义网格到deflated/max/真实Delta/面积表/sidecar的历史canonical规则，状态只generatedUncertified，即已生成但尚未认证。Source/Test/资产/Package未改，不接App/Bundle/注册/存档或物理求解器。Root核对明确路径提交，实际新提交以Git为准。

实际同输入旧函数与候选输出mesh/sidecar逐字节相同，9512+213数值leaf全等。原normal未保留，使用明确的post-generated round-v3 mesh作回归输入，不是原normal或旧golden复现；没有复制历史sidecar冒充生成。候选输入400位整数坐标会OverflowError，真实红例已保留；Root只修正新API有限数边界，原算法不改。

集成生产脚本完成35个实际进程案例：正例、33个具体输入拒绝、原GenerationFailure(code=neck_not_monotone,detail={start:163})透传全过。33负例最多9路/每进程BLAS1线程，无重复/遗漏/进入生成/意外成功；生产基线与原件/候选执行前后SHA一致，Root独立读回通过。拥有进程全部结束，未启动App/认证/被动报告/性能或物理测试。原始日志、command、每例result、AST/patch及完整限制见data/svg-import-preview-2026-10-01/standard-ssf-port-root-v1/results.md。

接口generate_standard_mesh(standard_mesh_bytes, *, expected_input_sha256, source_id, recipe_id, params, limits)，caller必须给全部值。source_id仅来源字符串，不读文件或作为cache；params逐key/type/value匹配historical-rn3-canonical-2026-09-25，不接受fault/debug或未知缺项。ResourceLimits8项都是显式正整数，material固定旧LSTD/LMAX，outer必须start0且有完整ordered环、nozzle/root、MVC/三角、chambers/throats/面积表/rest元数据。旧NormalInput.lambdaCheck仅报告，wrapper已拒绝不同材料，避免错用固定常量。结构检查不等于语义/认证，有孔BEM数值未在本轮无孔例执行。

Sol候选在standard-ssf-port-preparation-v1/，3历史模块中19计算函数/类AST未改，两个依赖bytes相同；原候选保留，Root的唯一额外边界patch单列。Luna13份原件冻结在standard-ssf-reference-freeze-v1/，全部原路径/SHA/大小/来源链说明可回读，总517461字节。Luna拒绝夹具v1的3个无效假设先审查后纠正，未执行；revision为standard-ssf-negative-tests-preparation-v2/，原件保留，不改生产适应错误测试。

下一步仍缺：基于切口实际left/right与纯旋转frame，构造任意主体的标准颈接入与有序语义标记、完整standard网格及孔/材料映射，再使用这个真实生成入口，完成静态/局部物理认证。不能从round固定行号或17cm声明推测任意SVG颈参数，不套整份round模板，不改shape或补零Delta取得通过。长度倍率只管段变长、原颈识别失败后真实回退和动态物理注册尚未完成，与外部Notes最终接口协调。

最新App仍build/BalloonSpace-2.1.0.app，2.1.0build22，来源7ed2f5e，包装16项通过，不含新切口/生成组件，本批次未重包或启动。正式2.0/2.1仍依赖外部性能候选、Mac性能/交互验收和最终数学红控适用性。外部先性能后Notes；本地性能/FPS/Notes重复探索、EDR超paper white和菜单栏仍暂停。deflated透明度、材质、图案以及节能/绳端真实App体验仍待用户，模糊没有满足目标的新公开配置，水条件未满足，28分钟保活不变。
