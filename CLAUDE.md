# BalloonSpace当前接手入口

本文件用于避免新Claude会话沿用旧项目恢复点。项目仍是Swift Package、macOS14+的BalloonSpace，通用工作规范见`docs/development-guide.md`§2、§3。

2026-09-20重构接续优先读`docs/handoff/astra-single-ball-response-2026-09-20.md`。真实单球已试过四个模型，Astra本轮修中轴拟合的精确梯度；不能再按下文早期「只有8个数学例」恢复。用户保留颈部鼓起，允许颈与结口独立厚度并移除unified中旧的按厚度重推静息尺寸逻辑；解除孔环深度旧近似和按压局部性硬门，优先拖拽及局部形变。1.2.2水渲染发布由Opus单独收口，发布进度以`PROJECT_STATUS.md`与其水渲染报告为准。

当前正式包为1.2.1build15，BuildInfo revision81525ad，用户已确认基础行为基本符合release。产品仍使用legacy物理；新的非线性算子仅在调查目录通过8个数学例，不能当成实际气球已重构完成。

Fable接手2D重构时先读`docs/handoff/fable-orchestrator-rehaul-2026-09-19.md`，再按其顺序读取背景、完成事项与设计。只领取水渲染任务的Opus按`docs/handoff/claude-opus-water-rendering-2026-09-19.md`执行，不接管Core重构。

最新用户定案和仓库当前状态优先于旧会话恢复记录。`PROJECT_STATUS.md`顶部记录当前阶段，下方旧进展有历史时点，不代表仍在进行。历史精确物理数字不再是新模型必须复刻的门槛；柔软、弹性、形状辨识、颈部伸长变宽与自然交互等正向要求仍须满足。当前继续2D，不做3D调查或原型。

本机Claude项目自动记忆的`c2-release-fix-track.md`仍写着旧分支未合入，这是历史恢复点。C2最终方案已经集成到main的8b362b0并出包，不要从90fa600重开旧轨。显式路径commit、独立worktree、锁屏测试范围和额度不足时的条件纪律仍有效，不一概废弃旧记忆。本文件不修改外部自动记忆。

出包文件名带版本号：`build/BalloonSpace-<版本>.app`，版本只改`packaging/Info.plist`一处，旧版本保留供对比，不要覆盖，细则见`docs/development-guide.md`2.5。

版本线命名（需求方2026-09-21定案）：基于初版legacy引擎的产品线为1.x，只做小幅迭代与修正；Astra与Fable正在进行的统一求解重构为2.x，合入产品前不占1.x号段。长时间跑数不得由subagent静默轮询等待：脚本须阶段性写盘，预计超过约30分钟的跑数由agent把命令交需求方在本机bash直接跑，细则见`docs/development-guide.md`2.6与2.7。

提交仅本地、显式路径、禁止push。已有用户或其他agent的修改要保留；开始前核对文件归属，避免重复实施。
