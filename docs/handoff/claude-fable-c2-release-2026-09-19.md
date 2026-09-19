# Claude Fable5.1任务包：放气态颤动的发布修复

需求方已确认任务发送。C2现交Fable5.1执行；主代理不轮询Claude，由需求方转达完成情况。

## 任务和归属

接手BalloonSpace的C2：treble、notes放气后无输入仍持续形变颤动。当前最高优先级是修复现有版本并构建初版release，本任务必须优先利用已有证据完成可发布修正，不从头启动完整求解器重写。Astra负责液体形态/排空模型和最终合并，Claude Opus5独占选中辉光Renderer性能，不改它的文件。

项目`~/Documents/Dev/BalloonSpace`，从收到任务时的main建立独立worktree，记录准确起点。分支建议`claude/c2-release-fix`。可修改本主题所需的`ContactSolver.swift`、`SoftBalloon.swift`和`PhysicsWorld.swift`自碰撞调用点、直接测试及独立调查目录。不要改气液网络、Region体积模型、资产、BalloonSpace、共享状态和决策文件；不合并回main。当前main的Core只有A1水球抓取默认自重倍率变化，旧重构Core基线为701b9a5；已存在的implicit/implicitArea不等于新求解器。

## 先读与已有证据

先读开发指引§2、§3.2、§3.3、§10.1，决策122、123、147、149、204、208、214及本任务实际引用的相关决策；再读`data/investigations/deflated-idle-vibration/README.md`、`data/investigations/notes-drag-intersection/README.md`和`data/investigations/rehaul-2026-09/BEHAVIOR-ACCEPTANCE.md`。按需要查原始需求，不重新通读两百多条历史。

已有真实复现：seed7，单球标准240帧，toEmpty480帧，无输入hold600帧。旧treble去刚体形变速度RMS峰值0.10162m/s；半毫米自碰撞诊断约0.000098707m/s且该场景自交0。产品默认`PhysicsWorld.selfCapsuleRadius=0.016`、`diagnosticsCapsuleRadius=0.003`；诊断`selfSkinHalfMillimeter`同时把两者设为0.0005，因此不能直接说只改了一项自碰撞半径，也不能把该数值照搬为默认。既有按松弛度适配的scratch结果只用于候选线索，尚无交互验收。待实施红测在`deflated-idle-vibration/pending-tests/DeflatedIdleStabilityTests.swift`，旧Core实跑1项4处红。

旧量具曾把最后子步位置差按整帧时间算速度，并把速度做二阶差。目录根部旧量具结果无效；使用`corrected/`及当前探针。速度RMS和连续位置二阶差是不同量，不能把全频谱主峰0.1Hz叫作高频颤动；阶段hook记录的是相对子步起点累计位移，不能当相邻阶段增量。README已写清，无需重做这些调查。

## 要完成的工作

先判断16mm自碰撞壳与放气几何/恢复目标是否构成可消除的目标冲突，并解释该壳在过去保护了什么行为。把防新跨越的CCD、接触间距和旧交叉恢复分清。优先用一个一致的物理/几何定义修正接触目标，替代冲突的旧口径；不要为treble或notes另加形状特判、帽或旗子，也不要为了让静置归零关闭接触、锁住速度、提高阻尼或退回刚体。

允许直接实施你推导出的最小完整修复。若需要局部重构以解决此真实缺陷，可以做；不要扩成未经验证的整核替换。候选不得仅因静置更稳就推广，必须保住气球柔软弹性、按压回弹、正常拖拽跟手、放气后可再充气恢复、细部相互接触可分离和颈部长宽变化。重点防止把notes接触变成硬物或把较薄接触壳换成穿透。

复用现有探针，先C2红绿和七形状该静置场景，再检查直接受影响的notes贴墙折叠、放气态拖拽/挤压、耳接触分离与一次按压松手。只补受影响场景，不把全部历史表重录成前置任务；旧具体内陷/λ数字只作诊断，不能为复制parameter hunting结果加补丁。A到E若模型未动，应仍符合独立参考物理；保留旧结果并说明差异，不覆盖历史证据。测试用`scripts/dev/test_fast.sh`和独立`--scratch-path`，不跑全量。新增回归必须实际改前红、改后绿；旧判据若确实测错，写原因并故意破坏实现验证它会红。

把同场景release物理每帧耗时记下来，目标同时降低长期运行CPU负担；不能拿不同负载的CPU百分比直接比较。提供最少必要的逐帧轮廓/开发验证证据，不启动第二个可见主应用。当前只修Core可用离屏/无GUI探针，不改Renderer。

## 记录、提交和约束

结果写`data/investigations/deflated-idle-vibration/fable-release/README.md`：真因、所替换的旧机制、关键行为前后表、测试数量、机器/构建、命令、原始日志与下一入口，实测和推测分开。完成调查、实施、验证和本地提交后集中回报一次；如果结果推翻方案，留下有意义的反例并停在可恢复点，不重复调参。

只提交本主题显式路径，`git commit -F msg -- <paths>`，提交前检查索引；不push、不自动合并。不要`git checkout <rev> -- file`，用`git show <rev>:path > path`；删除移入`__deprecated/`。不调用Chrome，不出正式包。中文「」不用破折号，中英文数字不留空，负号ASCII。报告实际可达的真实缺陷，正确之处明确说正确；不增加无现实用途的防御框架、hash、兼容层。每项检查须有具体失败含义与失败后的行动，不做无目的重复验证。
