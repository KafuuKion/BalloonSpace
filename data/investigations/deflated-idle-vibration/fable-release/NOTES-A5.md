# C2放气态静置颤动：发布修复第三轮（a5收尾记录）

分支`claude/c2-release-fix`，worktree`~/Documents/Dev/BalloonSpace/.claude/worktrees/c2-release-fix`，起点main`90fa600`，接在a4未提交的改动之上。
本轮的原始输出全部在`raw/`，文件名以`a5-`开头。数字表在`README.md`，本文件只记过程与判断，不重复表格。
没有改`NOTES-A1.md`、`NOTES-A4.md`、`before/`、`after/`、`corrected/`。本轮改动**未提交**（共同约束禁止`git commit`）。

## 0. 判决

**候选Y不成立，最终默认保持X（下限＝两层乳胶厚度0.5412 mm，份额1.0）。**

需求方2026-09-19把notes列为低优先级（先是「发布时可直接排除」，本轮进行中更正为「交错问题定为低优先级，只要基础行为合理，notes可以带着交错bug发布」；判决口径不变，只影响留档的可发布结论怎么写，见`README.md`第一节），于是编排者提出候选Y：接触间距的下限不用乳胶厚度，改用球间胶囊半径`rPair`（3 mm），`rSpacing = min(rGuard, max(g × 1.0, rPair))`，指望它在不修notes的前提下保住treble、同时把X那一串副作用全部去掉。

**实测一条就否了**：Y下treble的C2 hold形变速度RMS是`0.130881 m/s`，比改前的`0.101622`还高，门禁`0.002`差两个数量级；二阶差`0.00232319`（门禁`0.0001`）、hold段自交峰6、最大顶点速`1.267 m/s`，末态还留2处真自交。`raw/a5-seven-Y.raw.txt`对`raw/a5-seven-before.raw.txt`。

机理与`NOTES-A1.md`第1节的出力分布对得上：冲突候选的环距均值中位数是4.76，近端`k = 0`时`rGuard`本来就是3 mm，而`max(g × 1.0, 3 mm)`只有在`g < 3 mm`时才咬得住，所以Y在真正出问题的那一段上等于什么都没做。**近端替换才是treble能修好的原因，不只是notes的。**这一点第一轮的`NOTES-A1.md`第5节只用notes论证过（那里treble在「只封顶」档是`0.000873`，因为份额0.5时`max(g/2, 0.54 mm)`在`g < 6 mm`处仍能封住3 mm），份额取回1.0之后这条通路关掉了，treble就跟着塌了。**这是本轮新得到的认识。**

Y的正面价值也留了档：它在副作用那一侧确实干净（`df --grab`无一行降超0.2个百分点、`ear --sweep`未分离0例、empty段自交瞬态与before逐位相同、五形状hold段与before逐位相同、场景a与c的notes回到0／0）。这反过来证明X那一串副作用确实是「近端3 mm降到0.5412 mm」换来的，不是别的改动带来的。

## 1. 本轮改了什么代码

| 文件 | 改动 |
|---|---|
| `Sources/BalloonCore/ContactSolver.swift` | `selfContactGapFloor`语义改成两档：`<= 0`用`capsuleRadius`，`> 0`用给定值；默认值仍是`2 × BalloonCalibration.unstretchedThickness`。`project()`里的近端起步值`rNear`与封顶的下限都改读这个量（原来封顶那一步直接读`selfContactGapFloor`，两档语义下必须读`rNear`才对） |
| 同上 | 重写`selfContactGapFloor`的长注释：两档的含义、X这一档「3 mm是球间标定、对同一只球两段膜没有物理含义」的论述（保留）、Y这一档被否的实测数字与机理、X这一档已知代价的清单 |
| 同上`project()` | 同步那两行注释 |
| `Tests/BalloonCoreTests/DeflatedIdleStabilityTests.swift` | `testDeflatedIdleStability`改成按形状取上界：treble`0.002`／`0.0001`原门禁不动，notes`0.01`／`0.0005`不回退上界；断言消息与两处注释写明需求方的排除决定与改前量级；用`print`把两形状的实测值打出来 |
| `scripts/dev/deflated_idle_main.swift` | 加`--gapfloor`；`gapFloorZero`这一档改取`1e-9`（新语义下`0`是「用3 mm」，不再是「去掉下限」） |
| `tools/b3-{penetration,press,deflated,notes_fold,ear_capture}_main.swift` | 加`--gapfloor`；`b3-penetration_main.swift`的`run`列加`floor`档位（`floor0.541`／`floorpair`） |
| `tools/b3-reff_main.swift` | 按两档语义复算`rNear`，并把写死的`g * 0.5`改成读`ContactSolver.selfGoalGapFraction`；加`--gapfloor`／`--goalfrac` |

`Sources/`里除`ContactSolver.swift`那三处之外一行未动；`selfCapsuleRadius`、环距过渡区间、`selfCCDMinRing`、`untangleMinRing`、子步顺序、球间接触全部没动。

### 一条实施上的坑：`--gapfloor`必须写足17位

`2 × BalloonCalibration.unstretchedThickness`是运行期算出来的，实际值是`0.00054117715158862284`。编排任务里写的`0.000541177`与它差`1.5e-10 m`（0.15 nm），在混沌场景里不保证逐位一致。本轮统一用17位有效数字的写法，并**逐位核对过**：新二进制不给任何选项跑C2七形状，与a4的X（`raw/a4-seven-v1f10.raw.txt`）七形状全部读数逐位相同，说明本轮的语义改造对X是行为保持的。

## 2. 测量矩阵怎么跑的

- **Y**：七形状C2静置（含`--timing-out`）、场景f七形状×八档56例、场景a到e两个seed、`df --pair`／`--kink`／`--grab`、`ear --sweep`、`press`两条、`fold --sweep`、A到E。
- **before与X缺的格**：场景d、e的seed3（a4只跑了a到c的多seed与a到e的seed7）；场景f的before八档（a4只有默认的300那一档）；最终默认档的`nc --scan`。
- **同一窗口重跑三档的C2七形状**：a4的before是在load average 8上下的窗口里测的，X是本轮测的，两者的耗时不可比。本轮把before／X／Y连着跑了一遍（load 3.6到3.9），4.1与4.13两张表因此内部可比。物理读数三档都与各自的历史记录逐位相同，只有耗时不同。
- a4已有的其余before／X数字直接引用，未重跑。

`ear --sweep`的stderr要单独重定向：那个探针会往stderr打「进入不可恢复状态」的日志，混进stdout会把一行数据截断（a4的`raw/a4-ear-sweep-v1f10.txt`就有一处被截断，看起来像多了一例未分离，实际不是）。

## 3. 自己做的判断，和依据

1. **Y只跑探针矩阵，不跑XCTest与全量套件。**它在C2门禁上差两个数量级，跑出来只会是同一条结论的重复，且要占15分钟的机器时间。
2. **保留两档语义而不是直接把默认值写回去。**理由是Y这一档需要能被复现（`--gapfloor 0`），而`<= 0`取`capsuleRadius`比让调用方重复写`0.003`更不容易错（`capsuleRadius`不是常量，是`ContactSolver`的实例属性）。代价是一个三元表达式。
3. **`gapFloorZero`这个诊断档改成`1e-9`而不是删掉。**a1的`NOTES-A1.md`第5节引用了它（「只封顶且`r_floor = 0`」那一行），删了那条记录就不可复现；但在新语义下写`0`会静悄悄变成「用3 mm」，是另一件事。
4. **notes的不回退上界取`0.01`／`0.0005`。**改前是`0.0457`／`0.00143`，所以这两条在`BALLOON_C2_DISABLE_FIX=1`下必红（实测确认）；同时实测值`3.685e-06`／`4.43e-11`离它们有2713倍与1.1e7倍余量，不会因为噪声误报。没有取更紧的值，是因为这条上界的用途是「守住不回到改前量级」，不是替代门禁。
5. **README里把「场景f末形变速度RMS < 0.005」这条判据的临界性写出来。**因为`90fa600`自己在round的三格上就是`5.034e-03`，这条判据对round本来就压线；不写出来会让人以为是Y引入的。

## 4. 遗留

数字与清单在`README.md`第九节，不在这里重复。本轮新增的两条：

- **notes的静置残余在Y下是`0.00344 m/s`**，机理与`NOTES-A1.md`第3、5节记的一致（锯齿把环距4到5的两段压到2.7 mm，屏障按3 mm顶回去）。也就是说「不动近端」这条路对notes同样不成立，Y不是notes的解，它只是把notes的副作用还回去了。
- **`nc --scan`在最终默认档下24格「达标」计数由19升到22**，一处下降（notes／top／0.85）。这一项a4没跑过，本轮补的，不在判据清单内，未归因。
