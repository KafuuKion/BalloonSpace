# 单球阶段：round与treble接入统一位置求解

任务包见`docs/handoff/fable-single-ball-batch-2026-09-19.md`。基线main`b7125f4`加本批文件。产品默认仍为legacy，本目录只放隔离验证证据。

| 子目录 | 归属 | 内容 |
|---|---|---|
| `u1-energy-solver/` | 轨U1（opus） | 四个能量项、求解器、静态测试、有限差分与一致性证据 |
| `u2-world-hooks/` | 轨U2（opus） | `beginSubstep`拆分与legacy逐位不变证据、接触行抽取、探针与legacy基线数字 |
| `u3-integration/` | 轨U3（opus，后续） | 合并、driver接通、S1到S6动态A/B |
| `review/` | R1复核 | 对模型定案与接口的反驳式复核结论 |

状态：2026-09-19夜启动，U1与U2并行，U3待两者完成。R1复核已完成并写入`review/`，采纳的修订见任务包第九节。
