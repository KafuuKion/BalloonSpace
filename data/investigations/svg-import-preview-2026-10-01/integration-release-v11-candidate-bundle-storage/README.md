# 候选文件包及存储的Release验证

日期：2026-10-01；运行来源HEAD9da6f288d4250f48c64f47198c5a37af50b52c72加4个新增生产/测试文件。先4路Release编译56.027057秒，exit0；再skip-build运行9路独立测试3.768848秒，exit0。原始命令、时间及各阶段退出码见execution.json，完整日志和XCTest XML保留。真实XCTest共86项，0失败、0错误、0跳过、0遗漏或多项，不将SwiftPM压缩进度当执行数量。

新增文件包14项、候选存储10项，既有坐标、草稿、解析器和限定静态网格62项全部通过。输入快照before/after完全一致；Root与上一v10逐项比较，仅新增CustomShapeCandidateBundle.swift、CustomShapeCandidateStore.swift及其两个测试文件，所有既有Sources/Tests/Resources/Package.swift未改变。当前文件SHA也再次与after一致。独立回查见root-evidence-bridge.json。

候选存储测试使用独立临时目录，真实模拟在新修订的ssf.json建立阻塞目录，导致中途写入失败；原current.json、旧修订全部文件和重新打开读取均保留。其他测试覆盖每份来源/网格/附属文件和资料缺失或修改、旧SHA复用、草稿修订漂移、两实例修订冲突、固定路径/资料身份及符号链接。所有样例均为人工3顶点及opaque附属bytes，既不是完整三态，也不提供认证或注册。未执行World2动态、Notes、原生性能、完整App或包装。

Root审核时在生产测试中将一个被局部fixture变量遮蔽的辅助函数调用限定为self.fixture，发生在首次目标编译前；原候选语法检查版本完整保留，两个版本SHA和具体修正见candidate-storage-preparation-v1/root-integration-inputs.json。没有因旧测试或workaround修改生产物理。
