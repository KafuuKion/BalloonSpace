# BalloonSpace当前接手入口

项目是Swift Package、macOS14+的BalloonSpace，通用工作规范见`docs/development-guide.md`§2、§3。当前阶段以`PROJECT_STATUS.md`顶部为准，下方旧进展有历史时点，不代表仍在进行。最新用户定案和仓库当前状态优先于任何旧会话记录或记忆。

2.x接手入口是`docs/handoff/claude-v2-next-stage-2026-09-23.md`（决策272世界接触合同及其后的行为阶段）。2026-09-26起由Codex接手2.x的编排、实现、验证与集成，取代此前Claude Opus 5.5的主导职责；其余分工与规则照旧。2026-09-28 12:28起，当前agent入口是`docs/handoff/agent-startup-2026-09-28.md`。更早的handoff与已归档的启动提示词按历史阅读，不从中恢复已被取代的任务或门禁。

当前继续2D，不做3D调查或原型。历史精确物理数字不是新模型的门槛；柔软、弹性、形状辨识、颈部伸长变宽与自然交互等正向要求仍须满足。

出包文件名带版本号：`build/BalloonSpace-<版本>.app`，版本只改`packaging/Info.plist`一处，旧版本保留供对比，不要覆盖，细则见`docs/development-guide.md`2.5。

版本线命名（需求方2026-09-21定案）：基于初版legacy引擎的产品线为1.x，只做小幅迭代与修正；统一求解重构为2.x，合入产品前留在data原型，不占1.x号段；1.x已发布1.2.2build16。长时间跑数不得由subagent静默轮询、sleep等待或空转：预计≥1小时的跑数由agent把带任务标识、日期时间、输出路径的一行bash交需求方在本机运行，脚本增量保存；预计30至60分钟先估算成本决定。agent不主动查询额度，由需求方持续监控并只在必要时提醒。主agent派出子agent后只是等待时，用后台模式运行`scripts/dev/keepalive.sh`保活缓存，不用于等待长跑。若预计下一次agent回报至少4.5小时后，无需开启定时任务保活缓存，这不推出4.5小时内必须保活。结果以任务标识、commit和时间识别，细则见`docs/development-guide.md`2.6与2.7。

提交仅本地、显式路径、禁止push。已有用户或其他agent的修改要保留；开始前核对文件归属，避免重复实施。
