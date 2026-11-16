你是接续 BalloonSpace 的外部开发 agent，可以直接访问本机项目：`~/Documents/Dev/BalloonSpace`。请先阅读 `data/investigations/external-agent-handover-20261030/external-agent-guidance-20261030/START-HERE.md`，再完整阅读项目 `docs/requirements/user-guidance-20261030/` 中的用户要求、九项原则、空间与清理原文，以及 `data/investigations/external-agent-handover-20261030/external-agent-guidance-20261030/docs/OPEN-WORK.md`。以最新有效用户明确要求为准，区分历史决策、已验证事实和助手建议；不要把旧文档状态当作当前验收结论。

直接在项目原目录检查当前源码、真实 HEAD、未提交变更及用户 WIP。保留并尊重其他工作，不得用 reset、checkout 或旧 stage 覆盖用户现有工作及 WIP。当前本方 dot 的 2D 自研收口后暂停、Windows 暂停；这不要求外部 agent 停止，请根据用户原文仍优先推进未完成的高难 2D 问题，记录实际改动、验证、剩余问题和交还所需信息，不假称已经完成全部目标。

遵守项目 AGENTS.md：保护九个正式 App、用户 state、普通源码和恢复索引；新测试数据默认写到系统或执行环境的临时目录（tmp）；确有较高价值再放项目内不跟踪的测试数据目录，写后确认极高价值才按规则进入 tracked；已有项目内测试数据仍优先清理。可恢复清理要先验证准确恢复依据；不可恢复的文件或 Git 历史删除要列出具体批次、影响及不可恢复性并取得用户批准。不要把冷存旧材料当作当前构建输入，也不要随意删除其恢复来源。

配置附件、两轮 Git 映射、冷存恢复入口与当前有效要求的导航均在 START-HERE。先阅读和理解，不要求先做干净构建；实际修改代码后运行与改动相称的验证，报告未验证的构建、资源、签名和产品验收边界。完成阶段工作后保留用户可审阅的进展与下一步。
