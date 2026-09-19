# 内核重构验证与基线边界

需求方已授权主代理在判断合理时直接启动，并可与main独立修复并行。本文是所有参与者的入口。完整交付目标仍包含原A、B、C待办；重构不能使既有bug报告失效。

## 代码归属

| 路径或分支 | 用途 | 当前边界 |
|---|---|---|
| `main`，`~/Documents/Dev/BalloonSpace` | 已验证修复逐项收口 | 默认仍是旧求解器；应用层可继续推进 |
| `codex/solver-feasibility`，`/private/tmp/balloonspace-solver-feasibility` | 主代理独占的求解器可行性验证 | 从`701b9a5eefb609b5cee2e9f809b8616759308118`分出；已有未接Core的线性约束行原型，非产品求解器 |
| `~/.codex/worktrees/edr-msaa-coverage/BalloonSpace` | Terra的A4水位渲染留档 | 同为701b9a5起点；B10与A4已同步main，A4提交14fb8fd，使用现有IF-10 |
| `codex/liquid-integration`，`/private/tmp/balloonspace-liquid-integration` | Sol独占A1抓取与后续A2排水 | a11593e起点，初始Core等于701b9a5；新结果单独记录，不改旧基线 |

基线`701b9a5`包含决策231的窗口光照；它的Core与本轮开工时一致。后续main应用层提交不改变这个物理基线。记录新旧结果时必须写明提交、求解器模式、静态配置、机器和构建配置，不得把现有`implicit`／`implicitArea`称为本轮新实现。

## 当前阶段

当前已保存旧基线、已有候选复核及一个独立线性约束行算子。尚未宣称P0全部表齐，尚未进入R1正式替换。第五节原计划中的动能单调、面积比与提前删尽补救路径等条件需按决策229、230修订。需求方已更正为行为基线（决策235），冻结原始报告、输入与预期即可，不要求重录全部旧数值。历史数据有对应来源时复用，新求解器按需求行为、物理规律及性能验收。

`baseline-legacy/`用于固定基线说明与原始结果；每项缺失、旧历史或实测明确标注。A到E旧参考保留，作为诊断记录，新模型按独立物理含义验证，不为复现旧字节加补丁，不由新实现输出覆盖原始需求。

现行门与依赖见`INVARIANTS.md`。旧候选按压实测与探针解析红绿在`existing-candidates/`，验证分支提交86d32bf。

`coupled-linearized/`同步原型分支提交d7c03b1：3个独立解析例有实际红绿，但尚未装配任何真实气球状态，也没有性能结果或正向交互证据。main的Core仅另有A1抓取默认值修复（2b424d7），没有切换求解器。
