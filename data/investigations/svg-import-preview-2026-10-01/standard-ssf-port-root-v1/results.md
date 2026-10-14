# 标准态三态生成规则受控移植实际结果

日期：2026-10-01。基线262577eaf0e7a3e762e20d182bc61cf3488749ba。本批次只新增scripts/ssf_standard，不改Sources/Tests/Resources/Package或外部性能/Notes实现。原候选保留在standard-ssf-port-preparation-v1/，历史原件13份逐字节冻结并经Root独立SHA/Git/HEAD核对，总517461字节。标准态上游构造、认证、动态目录、局部物理和完整SVG仍未完成。

## 同输入真实生成与完整读回

先在两个独立进程分别调用冻结原generate函数和候选bytes API，均exit0。输入是现存round-v3生成mesh，明确标记post-generated standard-state regression input，SHA336cf9f75f31e39bd405a6d590fc61d50b1ba56ee1db0fe0185df7539f77a219；不是缺失的原normal。采用完整历史canonical params，不执行旧main/passive_report/认证。两个实际输出mesh及实时sidecar逐字节相同，分别SHA f0d0fed94ee300ed72f865e890330bb216171f03c8164a362652c05dbdca455d与b922772ad4dfe15b234be2d2e38de466d07eb3995db5cc96d0a68950db3ee2d3；9512个mesh数值leaf与213个sidecar数值leaf全等，类型/keys/数组/角色/rest/Delta/面积表全比较，未忽略任何来源标记差异。来源标记显式采用同一原oracle路径，候选不据此读文件。

Root另核对standard关键帧保持原值、新Delta确有非0计算且生成mesh不同于输入，不是复制输出。Python3.14.6/numpy2.5.1，每进程BLAS/OpenMP1线程，无安装，具体版本/command/elapsed/log及输入前后SHA在positive-comparison-v1/，独立回读positive-root-readback.json。

## 测试有效性与真实边界修正

Luna拒绝测试v1准备存在3个错误假设，Root在执行前发现并保留原版：改bytes后没有重算expectedSHA、只有1 outer却索引loops[1]、无孔却预期BEM上限1拒绝。v1未执行，不用这些无效假设改生成代码。准备v2修正SHA和第二outer构造，移除不适用BEM负例，新增0/bool资源限额，共33个有意义拒绝案例。

对v2的400位整数坐标先实际执行原candidate一次：输入SHA正确，生成阶段未进入，实际OverflowError而非规定的InputRejected(input_contract)，exit1，证据huge-integer-red-v1.json。Root只修正新API的_finite，超出Double范围的Python整数返回False，归入显式输入拒绝；不改19个原计算函数/类、两个字节相同依赖、参数、认证门或原算法错误。原候选未覆写，生产复制与Root精确patch见production-integration-manifest.json/root-api-overflow-fix.patch。

## 集成源码真实验证

在scripts/ssf_standard实际运行35个独立进程案例：1生成正例对比复用的已成功原oracle、33个拒绝负例、1个原算法错误透传。全部exit0，33负例最多9路并行且各BLAS1线程，每例恰1个API调用，唯一案例名无重复/遗漏，0进入生成阶段/0意外成功。输入摘要、recipe、JSON重复/NaN/巨大整数、角色和ID、环布局、MVC/三角/表/rest/材料及资源限额拒绝均匹配具体code。

集成正例mesh/sidecar仍与原oracle逐字节一致，9725数值leaf全等。翻转气嘴轴的明确失败夹具在冻结原函数与生产API均返回GenerationFailure(code=neck_not_monotone,detail={start:163})，原错误不伪改成InputRejected或成功。原始案例每个command/log/result、完整名单、输入前后SHA及总判断见final-validation-v1/。Root独立逐案例和当前源SHA回读通过，final-root-readback.json；现有生产基线不变，唯一新增边界修正为巨大整数拒绝。拥有子进程全部结束，Python缓存已移动.build，路径在cache-relocation.json，未删除原证据。

## 适用边界

原独立normal文件未持久保留，不能把同输入移植等价说成旧normal到golden完整重现。此实际例无孔，不证明孔生成/BEM上限、任意SVG、网格/角色语义或物理认证成功。公共状态只有generatedUncertified，即已生成但尚未认证，不接App、草稿Bundle、动态目录/存档/注册；保留原schema1与候选pending。API仍严格要求完整standard语义网格、outer.start=0、旧材料常量和全量冻结recipe，caller显式8项资源上限，未开放fault/debug或默认产品值。

下一项是以真实切口构造任意主体的标准颈及语义标记、完整standard网格，再评估三态生成与完整静态/局部物理认证的适用性。有孔、长度倍率、preserve原颈识别及真实回退仍未实现或未通过。最新App仍2.1.0build22来源7ed2f5e，本批次不重包/启动。外部性能后Notes、本地性能/FPS及物理重复探索暂停；EDR/菜单栏暂停，模糊无满足目标新配置。正式2.0/2.1仍等待外部候选与Mac验收，水条件未满足。
