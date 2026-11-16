# 本机交接：先读这里

项目根：`~/Documents/Dev/BalloonSpace`。直接访问该目录的现有文件；不要解压旧交接 ZIP 作为当前源码，也不要用旧 stage 覆盖本机。

1. 阅读 [用户要求](../../../../docs/requirements/user-guidance-20261030/USER-REQUIREMENTS.md)、[九项原则](../../../../docs/requirements/user-guidance-20261030/NINE-PRINCIPLES.md)、[空间与清理原文](../../../../docs/requirements/user-guidance-20261030/SPACE-CLEANUP-USER-TEXT.md)、[需求来源索引](../../../../docs/requirements/user-guidance-20261030/ORIGINAL-REQUIREMENTS-INDEX.md)和 [未完成工作](docs/OPEN-WORK.md)。最新用户明确要求优先于历史结论、旧状态与助手建议。当前有效 Drive HANDOFF / RECOVERY 链接保存在 [开发约束](../DEVELOPMENT-CONSTRAINTS.md)。
2. 阅读 [本机最新状态](LATEST-NATIVE-STATE.json)、[构建恢复缺口](docs/BUILD-RECOVERY-GAPS.md)和 [本机装配说明](docs/LOCAL-ASSEMBLY-INSTRUCTIONS.md)。这些是证据和限制，不是额外的读资料门槛；历史文档中的旧时间状态可能被最新状态取代。
3. 直接读取项目根的 [Sources](../../../../Sources)、[Tests](../../../../Tests)、[Resources](../../../../Resources)、[Package.swift](../../../../Package.swift)和 [packaging](../../../../packaging)。先检查 HEAD、未提交改动及用户 WIP，不得用 reset、checkout 或旧 stage 覆盖用户现有工作及 WIP。
4. 原配置补充附件为 [config v2](../BalloonSpace-build-config-supplement-v2-20261030.zip)；其重建 profile 未经干净构建验证。两轮 Git 映射分别为 [041459](../git-cleanup-20261030T041459Z/ID-MAPPINGS.json) 和 [060601](../git-cleanup-20261030T060601Z/ID-MAPPINGS.json)，映射不能恢复已删除数据。旧冷源恢复入口是 [cold-source](../../../../data/archives/cold-source-20261030/README.md)。
5. 当前本方 dot 的 2D 自研收口后暂停，Windows 暂停；这不要求外部 agent 停止，外部接续仍优先处理未完成高难事项，保持已验与未验边界。不得将旧证据当成当前完整验收。

保留九个正式 App、用户 state、普通源码和恢复索引；新测试数据默认写到系统或执行环境的临时目录（tmp）；确有较高价值再放项目内不跟踪的测试数据目录，写后确认极高价值才按规则进入 tracked；已有项目内测试数据仍优先清理。不可恢复删除须列具体批次并经用户批准。实际改代码后做合适验证，但不要求先完成干净构建才能阅读交接。
