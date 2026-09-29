# 2026-09-29 Agent会话改动与决策留档

这份文档供接手 BalloonSpace 2.x 项目的下一个 agent 及需求方查阅。
工作树 `~/Documents/Dev/BalloonSpace`，分支 `codex/v2-c2-g-integration-2026-09-27`。
提交链涵盖接手起点 `a6605a1`、事项 1 交付 `dfee67b` 以及本文件的留档提交。
本地提交、指定路径、禁止 push、未触碰正式门（ω 0.5、LF3 0.02、LF12 5%、Q82 默认关闭、N4 自动入口关闭、F4 阈值 24、空约束才允许种子回退）。未改动 `packaging/Info.plist`，未构建 `build/BalloonSpace-2.0.0.app`。

---

## 一、 本会话执行与结论

1. **事项 1（35 份 World.swift 补丁重锚与验证）全量通过**：
   - 针对当前 World.swift 源码结构，重写并重锚了 35 份 historical red mutation diff。
   - 运行命令：`red_runner.py --mode fast --jobs 4 --base-from ... --output .../targeted-red-35-reanchor-verified-20260929 --only <35项 + RA21>`。
   - 结果：**35 项适用补丁 100% 精准命中登记门（35/35 ok）**。
   - **RA21**：确认为已知失配（`no-kill:HD2 | CHECK FAILED`），HD2 断言 0 次拆分依然通过，按交接规则保持失配记录，未放宽 HD2 断言，未计入通过数。
   - **RZ1~RZ4**：确认在当前分支与登记目录下无 diff 文件，明确记录为未选入/非活动，不计入通过数。
2. **交接文档状态推进**：
   - `docs/handoff/agent-startup-2026-09-28.md` 中「当前做到」已推进为第 1 步做完，下一步为第 2 步与第 3 步定案。

---

## 二、 资产改动清单

1. **重锚脚本**：
   - `data/investigations/rehaul-2026-09/behavior-prototype/phase3-red-acceleration-2026-09-26/math/reanchor-35.py`：包含 35 项故障变异的精确语义替换与 AST 范围锚定逻辑。
2. **补丁文件更新（35 份）**：
   - `data/investigations/rehaul-2026-09/behavior-prototype/phase3-integration-bfd-2026-09-24/math/red-*.diff`
   - 涉及项：R4, R6, R7, R10, R11, R13, R15, R18, R34, R39, R41, R42, R43, R44, R46, R56, R57, R58, R88, R94, RF3, RA12, RA15, RC9, RC18, RD5, RD7, RD32, RD38, RX6, RX7, RN4, RH3, RH10, RH25。
3. **验证证据留档**：
   - `data/investigations/rehaul-2026-09/behavior-prototype/phase3-red-acceleration-2026-09-26/data/targeted-red-35-reanchor-verified-20260929/`
   - 包含：`run-summary.json`（ok_count: 35, selected_count: 36, wall: 395.876s）、`timings.tsv`、`metadata.json`、`progress.jsonl` 及各单项运行日志（不含二进制）。
4. **未跟踪文件遵守**：
   - 工作区未跟踪文件 `math/n4-aligned-20mm-4frame-xctest.log` 和 `math/n4-freeze-count-compile-short.log` 严格未被提交。

---

## 三、 决策项深度解读与专业 Reference 释义

后续接手 agent 或需求方推进出包前，需对以下关键决策项进行裁定：

### 决策点 1：事项 2 —— Q82 放气尾段失败的处置

* **现象与事实**：
  在 Q82 专项长跑 `Q82-SEED-DETAIL-CYCLE-CONSTRAINTS-20260928`（24 秒放气循环，包含 notes 气球模型、旧黏性、子步 1、已提交起点回退开启）中，第 2359 段遭遇求解失败，停轨原因 `seedTriangleInfeasible`。
* **专业术语与 Reference 解读**：
  - **Q82**：局部充气/放气（Local Fill）及非凸网格变形拓扑细化专题，用于处理气球在大幅度变形时的网格质量与能量守恒。
  - **Seed / `feasibleSeed`（可行种子）**：Newton-Raphson 求解前为非凸接触优化提供的初始位移猜测几何（$z$）。必须保证内部材料三角形不翻转、无穿透，否则产生 `seedTriangleInfeasible`（种子三角形退化/翻转不可行）。
  - **`body:0/0`（自身接触）**：第 0 号球体与自身的接触流形（Self-Contact），并非与外部边界（Window 窗口）或地面（Ground）的接触。在第 2359 段中共有 12 条此类约束。
  - **回退挡板（Fallback Blocker: `constraints`）**：当种子迭代失败时，引擎尝试回退到上一个已提交起点（Committed Start）。系统铁律为：**仅当种子约束集合为空时（`constraints.isEmpty`）才允许执行回退**。由于此处检测到了 12 条自身接触约束，回退被硬性挡板 `constraints` 拦截，避免盲目回退引发穿透物理爆炸。
  - **LF3 / LF12**：
    - `LF3`：局部填充阶段 3 门禁，要求逐顶点几何误差 $\le 0.02$。
    - `LF12`：局部填充阶段 12 账本门禁，要求质量与能量账本误差 $\le 5\%$。
  - **Bunny**：Stanford Bunny 经典非凸复杂几何测试集。
* **裁定选项**：
  - **路线 A（推荐/交接基线）**：保持 Q82 生产环境**默认关闭**，将“在第 2359 段自身深度接触极端放气下不可解”作为 2.0.0 已知限制（披露项）写入文档，不阻塞 2.0.0 发布。
  - **路线 B**：要求彻底修复。必须先在失败日志补充点索引（`point`）、边端点（`edge0, edge1`）定位拓扑，解决非凸自身接触流形种子翻转，并重新运行 24 秒耗时长跑。

---

### 决策点 2：事项 3 —— N4 盖板工况与 F4 连续冻结计数的处置

* **现象与事实**：
  在真实的圆球 N4 盖板下压测试中，气球在 160mm 大变形下压时发生过单次局部冻结，但在随后抬回（lift-back）与再靠近时，接触力完全自主恢复，没有再次冻结；成功提交的物理段会自动将连续冻结计数清零，导致计数永远达不到 24。
* **专业术语与 Reference 解读**：
  - **N4**：真球应力测试夹具与测试套件（`N4RealRoundStressDiagnosticTests`），使用刚体盖板施加大载荷位移。
  - **F1 ~ F4 故障防御梯级（Fault Tiers）**：
    - **F1（时间步拆分）**：失败时步长对半拆分（$h/2$）并重试，深度最大为 3（或带产品预算的 6）。
    - **F2（岛级别部分提交）**：互不影响的连通块中，解出的岛先提交，未解出的岛原地等待。
    - **F3（接触暂缓与自适应准入）**：当接触窗口几何过于拥挤时暂缓准入，下移一段后再恢复接触力。
    - **F4（持续冻结保护门）**：连续 24 段处于冻结状态无法求解时触发的最终停机门。
  - **正式门铁律**：**F4 阈值 24 严格不动**，不可随意调低阈值去迎合测试。
* **裁定选项**：
  - **路线 A（推荐/交接基线）**：需求方书面接受把“在标准盖板工况下接触力自主恢复，F4 连续 24 段冻结未触发”列为 2.0.0 披露项，无需再设计盖板工况。
  - **路线 B**：若需求方坚持必须在自动化测试中见证 F4 触发，则需额外构造一个能彻底阻止 F3 恢复且连续 24 段物理失效的人工死锁夹具工况。

---

### 决策点 3：事项 4 —— App 权威循环切换与真实电源采样

* **现象与事实**：
  底层 World 物理层已集成 2.x，但顶层 App（`BalloonSpace.app`）目前仍处于 1.x 循环中。
* **专业术语与 Reference 解读**：
  - **1.x vs 2.x 权威循环（Authoritative Loop）**：1.x 为早期离散质点弹簧物理；2.x 为连续介质薄膜弹性、可行种子初值、连续碰撞流形与多体接触的现代物理循环。
  - **G 模块（Grab & Contact Physics）**：手部抓取、拉伸与接触动力学。当前代码中三项为暂用研发值：阻尼 `0.9`、激活长度 `1mm`、贴住阻尼 `0.9`，待需求方给定正式默认。
  - **`balloonctl ping` 电源指标**：
    - `powerLevel`：App 当前节能层级。
    - `powerExplanation`：节能状态触发原因归因。
    - `displayLinkPaused`：主屏幕渲染链路是否挂起。
    - **铁律**：测试中必须走真实 App IPC 交互，严格禁止绕过节能管控。
* **裁定与前置要求**：
  - 在事项 2（Q82）与事项 3（N4/F4）定案前，**绝对禁止**将 2.x 切为 App 正常权威循环。
  - 事项 4 中可先行实施的短任务：在真实 App 运行状态下执行一次 `balloonctl ping`，记录上述三个电源字段留档。

---

### 决策点 4：事项 6 —— 2.0.0 最终全量验收与出包流水线

* **出包前置依赖项（全部满足才可触发）**：
  1. 需求方书面接受 Q82 与 N4/F4 披露项（或完成修复）。
  2. 2.x 已切入 App 正常权威循环。
  3. 当时 commit 上跑全量活动红控（必须命中全量有效门，预期为 336/337，RA21 仍为已知失配）。
  4. 运行 `scripts/dev/test_fast.sh --slow` 全量 PASS。
  5. 仅改动 `packaging/Info.plist` 中的版本号为 `2.0.0`。
  6. 构建 `build/BalloonSpace-2.0.0.app`（保留旧版本包不覆盖）。
