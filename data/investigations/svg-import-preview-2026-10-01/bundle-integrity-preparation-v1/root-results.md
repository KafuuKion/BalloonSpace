# 候选文件包与存储集成结果

日期：2026-10-01。Root已集成CustomShapeCandidateBundle/Store及24个新增方法，统一4路Release构建、9路独立运行86项全部通过，0失败/跳过/遗漏，输入无漂移。逐套件真实XML及精确输入见../integration-release-v11-candidate-bundle-storage/，Root独立比对见该目录root-evidence-bridge.json。

相对上一v10只新增两个生产文件和两个测试文件，既有源码/测试/资源/Package.swift不变。不调用旧生成器、不做认证、不注册气球，不写用户草稿库。候选状态固定integrityPrepared/pending/unvalidated，附属bytes仅完整性验证，拓扑、SSF与局部物理语义未验证。旧schema1草稿API及其bytes恢复仍通过。

存储采用显式root、固定角色文件名、共享锁、sourceDraftRevision核对、expectedRevision冲突、完整文件包回读再原子更新current。每个旧修订及中途失败的未引用目录完整保留，没有自动删除。真实中途写入失败、新旧绑定漂移、每份文件损坏/丢失和两个实例冲突测试均通过。

原存储测试候选只经过语法解析。Root集成前为一处被局部变量遮蔽的fixture辅助方法补上self，原候选保留，生产测试与候选的精确SHA差异见candidate-storage-preparation-v1/root-integration-inputs.json。此次真实目标首次编译和运行成功，不把候选语法检查冒充执行结果。没有取消接口、schema2迁移、AppSupport写入、产品接线、重新包装或性能测量。最新可体验App仍为2.1.0build22，来源7ed2f5e。
