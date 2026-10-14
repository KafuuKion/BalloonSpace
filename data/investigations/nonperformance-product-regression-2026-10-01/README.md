# 非性能功能候选回归

日期：2026-10-01。基线为已提交5621d86，候选元数据2.1.0build18。本轮仅实现窗口端原子重连及EDR元数据兼容修正，准备完整绳输入接口。没有更改Kernel、BalloonRenderer、物理调度或既有数学公式，也没有运行benchmark或原生性能采样。

最终覆盖467个独立方法：466通过，1项因仅有单屏跳过，0失败。164个必需功能方法全部通过，302份源码/测试/资源/包装输入在最终执行前后完全一致。最终汇总见runs/edr-native-default-correction-v2/execution.json，原始XCTest日志、XML及每次冻结输入均保留。编译4路错峰，独立功能测试9路，真实窗口及Metal套件串行。已通过的方法没有无理由重复运行。

各阶段证据如下：

1. integrated-initial：测试夹具试图写private(set)状态，构建失败，未进入运行。改用合法窗口运动及World.step，不开放生产setter。
2. integrated-fixture-correction：构建通过，306项并行测试中305通过，新增窗口绳测试错误地传入external=[]导致该方法SIGTRAP。旧单条断开夹具没有窗口，不能沿用其假设。修正为world.committedExternal，生产求解器未改变。
3. remaining-after-external-frame-correction：构建和修正后的单项均exit0、真实PASS。执行器旧正则仅接受复数tests，导致记录阶段失败。没有把记录错误写成测试失败；原始日志保留。
4. final-serial：161方法中159通过、1单屏跳过、1新增EDR夹具失败。CAMetalLayer在完整表面初始化后可提供默认色空间；原nil假设不成立。新增统计解析器兼容单数test/failure，并核对每项起止、顺序和汇总数。
5. edr-native-default-correction：构建通过，裸CAMetalLayer与已配置表面默认状态不一致，目标夹具仍失败。独立系统API诊断见../edr-compatibility-fix-2026-10-01/native-layer-defaults.log，不使用不成立的默认假设修改生产。
6. edr-native-default-correction-v2：以完整初始化的原SDR表面为平台参考，目标方法真实通过；复用465项成功结果并核对必需方法覆盖，最终466通过/1跳过/0失败。

本轮回归证明连接命令、场景身份、无效目标、势能事件账本、缓存隔离、存档恢复、菜单和渲染机制。没有完成真实鼠标重连/完整绳力学/屏幕EDR光度验收，不代表正式2.0或2.1发布。持续性能阻塞仍待外部候选和本机验收。

packaging-build18目录的构建执行器使用最终通过的输入哈希核对源码，保留原build17，标准Release打包并核对16项结构合同；实际打包结果另记，不以准备脚本冒充成功。

build18已从28b1d2b标准Release打包并通过16项结构检查，未启动App。随后只增加重连菜单两条英日文并将build号递增19；生产本地化查询在中英日实际编译运行通过，所有其他300份功能输入逐字节不变。独立桥接及候选输入见packaging-build19/functional-evidence-bridge.json和accepted-source-hashes.json，后续包装结果不等同于新的全量测试或EDR实机亮度证明。

build19已从568d85b打包，16项包装检查通过，旧build17/18完整保留。App未启动，真实用户重连及EDR体验邀请待回复；新包不是正式发布。

## Storage consolidation (2026-10-14)

The localization checker and its successful execution receipt remain in this topic. Its historical Swift compiler `module-cache` was derived cache data, not a source or test input; it is preserved in the verified cold archive [`storage-consolidation-cold-payloads-20261014`](../../archives/storage-consolidation-cold-payloads-20261014/README.md), and the original directory is retained under project-root `__deprecated/storage-consolidation-20261014/nonperformance-product-regression-2026-10-01/`. The archive passed full member-hash and restore verification. Re-running the checker can recreate compiler cache data.
