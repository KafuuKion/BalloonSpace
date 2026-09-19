# 既有隐式候选复核

## 固定版本与范围

旧Core与资产：`701b9a5eefb609b5cee2e9f809b8616759308118`。分支`codex/solver-feasibility`，worktree`/private/tmp/balloonspace-solver-feasibility`。本次只复核运行时原有的`iterative`、`implicit`、`implicitArea`，没有新增求解器或修改物理源码。机器为MacBook Air M5、16GB、macOS26.5.1，Swift6.3.3，`swiftc -O`。并行任务仍在运行，未把墙钟当作性能结论。

## 按压实测

命令共用`/private/tmp/balloon-solver-probe/press --quasi --grab 5`；两个隐式候选分别追加`--implicit --maxstride 4`、`--implicit-area --maxstride 4`。程序内seed3、round程序化标准态，零重力。构建：`python3 scripts/dev/amalgamate.py --harness scripts/dev/press_main.swift -o /private/tmp/balloon-solver-probe/press.swift`，随后`swiftc -O -module-cache-path /private/tmp/balloon-solver-module-cache /private/tmp/balloon-solver-probe/press.swift -o /private/tmp/balloon-solver-probe/press`。

| 现有模式 | 力度N | 内陷mm | 质心漂移mm | 面积/标准 | max_lambda |
|---|---:|---:|---:|---:|---:|
| iterative | 5 | 20.09 | 27.78 | 0.9962 | 5.957 |
| implicit，最大跨度4 | 5 | 18.34 | 26.11 | 0.9934 | 5.872 |
| implicitArea，最大跨度4 | 5 | 15.86 | 31.20 | 0.9950 | 6.292 |

按需求方后续更正（决策235），上述数值只描述候选差异，不由它们判定手感优劣。旧精确内陷和max_lambda不是重构门槛，必须观察实际按压、柔软程度、松手回弹和原始报告。不能把旧候选名称当成本轮已完成的重构，也不能由这三个数字推断整体重构不可行。下一步需要明确膜、面积和接触的共同残差与收敛对象，再实现新原型。

## 探针参数缺陷与修正

旧`press_main.swift`的力度解析没有跳过`--maxstride`的参数值，所以上述两个原始日志各多了一行4N。这是当前探针支持的真实命令触发的缺陷。原日志完整保留，本表只取5N行。修正只在解析跳过集合加入`--maxstride`，不改物理或力度量法。

`check_press_arguments.py`抽取并编译生产探针中的原始解析片段，传入`--implicit --maxstride 4 --quasi --grab 5`。旧版实际返回`[4.0, 5.0]`触发红，修正后返回`[5.0]`通过，见`press-arguments-red.log`与`press-arguments-green.log`。该检查只捕获选项数值误作力度，失败时修解析；没有重复整段物理运行。
