# build6功能候选

提交`859bb58f965f0530d722a805c1bdc365942a095f`，2.1.0build6。独占4路Release构建exit0，版本、配置、签名、七份mesh及两个可执行文件等16项结构检查全部通过。290份源码/测试/资源/打包输入前后无漂移，旧build5全部文件哈希保留一致，见`execution.json`、`verification.json`及`preserved-build5.json`。

新包位于`build/BalloonSpace-2.1.0.app`，旧包位于`build/BalloonSpace-2.1.0-build5.app`。新增功能及315通过/1单屏跳过的功能回归见上级目录；随后固定App二进制的12项节能原生检查也通过。性能工作暂停，不能将此功能包视为正式2.1发布。
