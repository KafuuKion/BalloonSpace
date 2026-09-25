# P3-E1：环境介质、逐粒子质量、结口乳胶与变质量（2026-09-26）

Claude Opus 5.5，worktree分支`claude/v2-p3e1-2026-09-26`，基点`488bad3`（claude/v2-p3h-hold-2026-09-25，含P3-H与退避后刚体模态保持）。

## 进度（中断后从这里接）

- 已完成：检查点1（实现与新门E1、E2、E3、E4、E5、ED1、EM1、EM2、EM3单跑通过，7c0a4cb）；检查点2（四份WorldTests 157/157，旧148门与基点488bad3逐行相同，W2非确定性哈希两份只差哈希种子字段；KernelTests两后端59/59与集成BFD日志逐字节相同；math/compare-green.log）。
- 检查点3：为保住既有红控的锚行，applyGasMassUpdate的均匀路径与气体各函数的原行逐字恢复（环境值改为在段提交时写进gas.settings的环境气压与密度，commitEnvironment），逐粒子路径拆成applyParticleMassUpdate；统一登记加RE1、RE3、RE5、RE7至RE14与手工重生的R33、RD31，regen 327个diff（225上下文匹配、23重锚、13手工）；E门9个单跑通过。检查点3之后四份绿门需重跑（代码结构改过）。
- 检查点4：新增11个红控RE1、RE3、RE5、RE7至RE14单跑，预定门全部FAIL（math/red-RE*.log；RE8改成保留ratios读取以免未用值编译错）。
- 检查点5：R33（W34）、RD31（GS15）与上下文变的RD1（GS1a）、RD2（GS5）、RD9与RD10（GS8）、RD24与RD38（GS7）、RH25（HD7）单跑，预定门全部FAIL。
- 下一步：四份绿门在检查点3之后的源码上重跑与对照；README补全。
