# 单球阶段：round与treble接入统一位置求解

任务包见`docs/handoff/fable-single-ball-batch-2026-09-19.md`。基线main`b7125f4`加本批文件。产品默认仍为legacy，本目录只放隔离验证证据。

| 子目录 | 归属 | 内容 |
|---|---|---|
| `u1-energy-solver/` | 轨U1（opus） | 四个能量项、求解器、静态测试、有限差分与一致性证据 |
| `u2-world-hooks/` | 轨U2（opus） | `beginSubstep`拆分与legacy逐位不变证据、接触行抽取、探针与legacy基线数字 |
| `u3-integration/` | 轨U3（opus，后续） | 合并、driver接通、S1到S6动态A/B |
| `review/` | R1复核 | 对模型定案与接口的反驳式复核结论 |
| `astra-fit-gradient/` | Astra（分支`codex/unified-fit-gradient`） | 相似拟合链式梯度修正的红绿、行规模、legacy门禁与单步诊断 |
| `u5-fit-gradient-convergence/` | 轨U5（opus，集成分支，`a853f34`） | 接入精确梯度后两个固定状态的诊断、treble梯度增长来源、横向几何刚度候选（有效） |
| `u6a-convergence-tolerance/` | 轨U6a（opus，集成分支，`494ba77`） | 外层预算与平台诊断、静置漂移容差证据、坏实现红测、成本分段 |
| `u6b-dynamics/` | 轨U6b（opus，集成分支） | round与treble三态、主体与细部拖拽、松手回弹的动态验收与轮廓图 |
| `u6c-neck/` | 轨U6c（opus，分支`claude/unified-neck`） | 颈厚度虚功标定、参考尺寸固定、完整充气轨迹与颈长颈宽读数 |

状态：2026-09-19夜U1/U2/U3a/U3b/U3c/U3d/U4全部完成（分支见PROJECT_MAP）；2026-09-20晨升级Astra，答复见`docs/handoff/astra-single-ball-response-2026-09-20.md`；上午启动U5。

2026-09-21：各轨证据目录已从分支按路径归档到main本目录（`git archive <分支> <路径>`，不经索引），分支上保留原始提交；U6b的`treble/`只有缩短版严格口径与全长诊断口径产物。
