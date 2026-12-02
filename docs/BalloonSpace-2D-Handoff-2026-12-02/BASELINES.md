# 基线、证据与能否复用

## 1. 三套状态不要混作现行发行

| 状态 | 确切版本及用途 | 保留与限制 |
|---|---|---|
| 私有工作分支 | KafuuKion/BalloonSpace，handoff/2d-external-audit-20261130。预同步远端 27d6ee428ace8a6ec8eb73d8d0537601b9b91f3b；本包预期同步后继 9a8c688c46106de0dfb2a56e91b99880ad5777fd。 | 只新增一个可快进提交。该后继在 Sources、Tests、scripts、development-guide 的纳入路径与已审云端 dda2f41f 等效，不带本机工作树／归档／历史绝对路径；历史提交号不保证能在远端直接 checkout。默认 codex/paused-1.5.17 仍冻。 |
| 云端正式审计后源码 | e5d2e68d 上 dda2f41fc02ccb9d10dbf714a7adecf1550485e9。检查思路与清理记录可复用；不要把它的 269 个工作过程提交推到远端。 | 正常云 Swift 检查只作源码/流程证据。本轮删掉三只旧脚本和故障注入 hook；改按真实 SVG 写入、修复旧档 restore 配额。不能由静态语法推原生渲染、签名或 FPS。 |
| 最新原生可复用件 | macOS 1.5.110 / e4c20cc814495d5530a1c0fcffeb1fd54d1f32a7，原生基线 4983a606ca249308dac946ca6da75c1932cbbf23。真实 Release 完整编链和本机验签已做。 | 只有旧档 f16→f17 容量、静框撤选、右键移除及离屏 Metal 证据。系统鼠标／双屏／实际合成未验。原签件和 source/evidence 只在本机，云端不可冒称恢复或已纳入；原备份写入受阻，不换目的地绕行。 |
| 独立原生候选 | 5b53069bba5f965fd82d711a7e03430e8e7280b8（湿态／固定，未完成该候选的运行或签件）；2620421f3c6a95390a376489640b83c3250a9e9e（曲线真实输入、撤回／导出冷开，未见证全流程及桌面）。 | 比对现有云端叶，实际有净差额再移植。湿态候选唯一原件仍受保护；曲线已有薄包，见下。不凭这两个提交号合影子代码。 |
| 冻结历史 | 1.5.17 build 43（8a34567e…）及随后用户指定 QA 序列。1.5.102/build 152 与其 P1/12 步离屏是历史签验线，不自动覆盖 /110 或云端。 | 保原实体和既有 QA 身份，不换 QA，旧隔离未验任务不等于现行。真实软件发布和正式桌面需另行接受。 |

如 GitHub 访问已经获得授权，用精确提交开始本地审计分支；若权限受阻，由仓库负责人提供现有私有访问。不能公开仓库、改变权限、搬运私密源档或重做已交付内容。

## 2. 高价值恢复入口

这些链接保持现有私有访问。输入中可能包含用户存档或项目资料；只取当前工作必要的样本，不公开、不复制到本包、不加入源码提交。全部信息和更早资源见最后的只读目录，不要求逐条复测。

| 入口 | 适用范围 |
|---|---|
| [本轮 GitHub 同步薄包](<redacted-private-drive-link>) | 102039 B；SHA256 5704201867a4d90e06c37bf6fdfacb019612dccb87d997af8f53f3908809f3f9。对已有精确 27d6ee42 的仓库，先 git bundle verify，再取 refs/heads/sync/balloonspace-audited-cloud-source；parent 和目标见上。GitHub 已含目标时直接使用远端，不再取包。 |
| [侧窗深压真实 f130](<redacted-private-drive-link>) | Round＋Heart 同层，窗与屏边、同伴实际约束，真实几何互穿；照片/帧需看轮廓。 |
| [前三案差异与关键对照](<redacted-private-drive-link>) · [第四案最小否决证据](<redacted-private-drive-link>) | 已拒，不应用。四案的关键行为均写在 PLAN，不重新打包或重跑。 |
| [同伴释放候选](<redacted-private-drive-link>) · [遮挡窗下解除候选](<redacted-private-drive-link>) | 前者用真实接触数据抑制原侧甩、分开对照原样；后者解除立刻松锚，带真实遮挡不跳，原窗让位后自然回层。候选的范围不等于侧压互穿或真屏幕通过。 |
| [生产写回双孔](<redacted-private-drive-link>) · [原四/六点嘴草稿与候选](<redacted-private-drive-link>) · [有效形状替换入口](<redacted-private-drive-link>) | 真存档和原形状，开放编辑／冲突路径各有边界，不再导入重复副本。形状改名/更改 1.17 长度后明确写回、仅解析成功才允许替换。 |
| [曲线独立原生 2620421f](<redacted-private-drive-link>) · [Linux 0080](<redacted-private-drive-link>) · [Linux 0081](<redacted-private-drive-link>) | 薄原生和 Linux 是独立证据；真实长曲线、持久/临时参考压、原曲线导出和湿态分别见包，不是 Mac 系统菜单／桌面。 |
| [设置里真正移除所有](<redacted-private-drive-link>) · [不同世界清回退选择](<redacted-private-drive-link>) · [同帧退场不能重新抓起](<redacted-private-drive-link>) | 生产行为和真实旧档。相同数字索引可能属于不同 World，保取消和新选择，不做全局状态推断。 |
| [同档位计时不抖](<redacted-private-drive-link>) · [设置启动渲染](<redacted-private-drive-link>) | 同设置不重建计时器，物理/显示独立；手动释放资源后的恢复还需保其它冻结原因与手动暂停。 |
| [湿态折返及预约](<redacted-private-drive-link>) · [旧真实 349 恢复](<redacted-private-drive-link>) | 补至标准不擅自减气，真旧档预约/暂停不漂；349 与真正依赖旧 Treble 的 16888 不同，后者需正确资源，勿误标同用例。 |

## 3. R 组生产调用点与原结论

- **R03：输入事件与画布。** 这是查看真实右键、框选、静止框自动撤选、跨屏按可见球、不同应用的释放，以及开档前后组范围的入口，不需要重跑整个矩阵。真实窄框没有顶点落框仍须抓到外轮，孔内框不选。e4c 的签名离屏与系统实际按钮分开。
- **R04：独立外部释放、随指针施力。** 外部按钮释放应清本动作，不抢别的按钮或另一个球的手势；随鼠 ⌘ 静按/回原点应无无故施力。[输入实证](<redacted-private-drive-link>)。
- **R19：真实旧档、权限与 CLI。** 手动开启与自动恢复须区分，实际资源损坏不能经设置层吞掉；不需曾活跃或同目录的无用旧资源不应拦有效档。云端已有 CLI --raw 不吞后续参数、保存图案按 UUID 恢复、实际外部水；登录项和吐嘴 CLI 仍没有同范围完整原生验收，不将离屏推作系统效果。
- **R22：窗口追踪与能源共享。** 原生项目追实际多个时钟，不为相同档或布局重新挂。UI 内切形态叠层不停止窗跟踪。[实际回放](<redacted-private-drive-link>)。
- **R23：文件编辑、图样与曲线。** 真实 498 点预览曾从 4.07 降至 1.43 ms，非真实 App 帧率。已有参数保真、撤销、同名 UUID 辨别、图样禁误改材质与真实导出候选。[预览例](<redacted-private-drive-link>)。
- **R27／R28：Dock 和系统叠层。** R27 历史确认 Dock 前台点击失败不能复述为已通过；R28 同一输入目标观察成功并另有同快照防抢区云生产补丁。[R28 生产源码和回放](<redacted-private-drive-link>)。确切 R28 Mac 已编链，另两个失败断言在其父也可复现，不归因给该补丁。仍需最新签件上实际系统桌面验收，不再重复旧静态回放。
- **不要重移植已经采用的 E、提速、Donut 干态。** fd30749a 的退避叶等同原 42c3bf4f 对应差量，d1733f62 对应 5df7daac 的原生移植 f9844643；从 handoff dddedaf2 至云端 9d6befa0 相关 blobs 一致。Donut D9 的 ee1a2c4f 将原专用求解迁至 Round/Heart 共用路径。D16 湿态旧候选保留，不能由 D9/external 旧压测替其运行或假称合入。

完整现行文档：[BalloonSpace 2D 项目详情](<redacted-private-drive-link>)。本地包中的只读 URL 索引按原详情锚文本和顺序收录，便于查缺，不要求接手者读内部运行历史。
