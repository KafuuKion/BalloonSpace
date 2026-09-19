# C2放气态静置颤动：发布修复第二轮（a4实施记录）

分支`claude/c2-release-fix`，起点第一轮提交`cfb9f06`（它的起点是main`90fa600`），worktree`~/Documents/Dev/BalloonSpace/.claude/worktrees/c2-release-fix`。
机器MacBook Air、Apple M5、10核、16GB，macOS 26.5.1，Apple Swift 6.3.3；测量期间本机还有别的agent在跑，`uptime`的load average在4到12之间波动，墙钟与p99不可跨窗口比较，中位数才是可比的量。
本轮原始输出全部在`data/investigations/deflated-idle-vibration/fable-release/raw/`，文件名以`a4-`开头；本文件每个数字都注明来源。没有改`NOTES-A1.md`、`README.md`、`before/`、`after/`。

## 0. 判决

**不可发布。**阻断发布的那条回归已经修掉并有56个用例的证据，但编排者给的判据清单里还有3条没过（第6节逐条），其中1条是可复现的真回归（notes重力落地静置留1处永久真自交），另外2条落在已知的混沌场景里。代码停在可恢复点，保留本轮认为最好的一档。

**最终默认值**：`ContactSolver.selfCCDMinRing`保持`8`（**不动决策204的参数**），`ContactSolver.selfGoalGapFraction`由第一轮的`0.5`改成`1.0`。

## 1. 编排者给的机理被实测推翻

编排者判断第一轮的设计错误是「`r_eff`同时用于屏障、解缠、CCD skin、候选乙gap四处」，并推测场景f（放气静置→`toStandard`再充气→静置600帧）的永久真自交来自「CCD的skin只有0.54 mm夹不稳、解缠推量`(depth + 0.54 mm) × 0.1`推不开」。

**分离做了，机理不成立。**把CCD的skin与解缠推量换回决策122的原样`rGuard`（近端3 mm、远端16 mm、过渡[12,26]，那里的`rGuard`是11.5到16 mm，不再是0.54 mm）之后，场景f的notes**一字不差地照样坏**：

| | 第一轮`cfb9f06` | 分离后（份额仍0.5） | 改前`90fa600` |
|---|---|---|---|
| 真自交峰/末态 | 2/2 | 2/2 | 0/0 |
| 交叉的边对 | 环距27边(9,10)×边(36,37)、环距18边(13,14)×边(31,32) | **同上，逐对相同**（`--detail`，`raw/a4-pen-f-notes-detail-frac05.txt`） | 无 |
| 面积比 | 0.9933 | 0.9936 | 1.0000 |
| 末600帧形变速度RMS | 0.8074 | 0.7776 | 0.0031 |

来源：`raw/b3-pen-f7-after.txt`（第一轮）、`raw/a4-pen-f-hold.txt`的`after-ring8-frac0.5`各行（分离后）、`raw/b3-pen-f7-before.txt`（改前）。

顺带核实并否掉了第二条推测。我怀疑过外层环距门槛写错了（CCD与解缠都是「外层先用**最近那条边**的环距过门槛，内层再逐边过一次」，外层那一道会把「最近边环距4到7、但自己在环距18上真穿越」的候选整个跳过）。加了一个临时static只留内层逐边那一道，场景f的notes仍是2/2、环距18、面积比0.9935（同一条命令，`--ringgate`档）。**推翻了，所以那个static已经从代码里删掉**，不留无用开关。

**分离本身不是白做的**，它修掉的是b3记的另外两条：

| 判据 | 改前 | 第一轮 | 分离后（最终档） | 来源 |
|---|---|---|---|---|
| `ear --sweep` 96例未分离 | 1 | **2** | **1**（同一例round/slot/throw/1.50） | `raw/a4-ear-sweep-v1f10.txt` |
| `df --pair` notes/empty×bunny/empty峰质心速mm/s | 595.7 | **1941.1** | **595.7** | `raw/a4-df-pair-v1f10.txt` |
| 同上 陷入对／最低一致度 | 37／0.054 | 37／0.054 | 19／0.212 | 同上 |
| `df --kink`放气态treble自交边对 | 7 | 2 | **0** | `raw/a4-df-kink-v1f10.txt` |
| 同上 符号交替率 环0／环1 | 0.756／0.583 | 0.200／0.000 | 0.156／0.000 | 同上 |

所以两处都保留分离：**CCD的skin与解缠推量用`rGuard`，屏障与候选乙用`rSpacing`**。

## 2. 真因（实测）

真正的成因是第一轮注释里那条**不成立的理由**所带来的一份额外松弛。

第一轮取`r_eff = min(r_环距, max(g/2, r_floor))`，理由写成「`g/2`是两层膜各占一半间隙的对称分割，另一层的顶点在它自己的候选里同样只要`g/2`，两边加起来正好是`g`」。b3已经指出这条不成立，本轮确认并给出它的后果：`pen = dist - r`里的`dist`就是两段膜之间的**全**间距，反向候选量的也是同一个全间距，两条约束在`dist = g/2`处就同时满足，并不会叠成`g`。于是那个0.5不是「各占一半」，而是**允许两段膜靠到目标形状要求的一半**。

放气态notes的c0区是锯齿状的（决策214量过：放气态多边形锯齿是运行期物理压出来的），两侧在目标形状里相距`g`。屏障只在`dist < g/2`时才出力，`toStandard`充气过渡把两侧甩过对方时，齿就在那半格松弛里咬进对面；一旦咬住，屏障的带符号内外判定认定「当前这一侧就是对的一侧」，此后它反而按住不放，解缠也拆不开（这一点与决策214记的「熬过一个子步就成旧账」同源）。

份额取回`1.0`，屏障的平衡间距与形状目标的间距**取齐**，冲突消失（C2的极限环照样没有，数字比0.5那一档还低一个量级），同时屏障仍然拦着两段膜靠得比目标形状更近，齿咬不进去。

**这不是把`g`两边一分为二的问题，是那半格松弛本来就没有依据。**

### 份额不是一个可以随手调的旋钮

同一条场景f（notes，放气静置帧数300），逐份额扫描（`raw/a4-pen-fracscan.txt`）：

| 份额 | 0.4 | 0.5 | 0.6 | 0.75 | 0.9 | 1.0 | 1.25 | 1.5 | 2.0 | 1000（等于不封顶） |
|---|---|---|---|---|---|---|---|---|---|---|
| notes场景f真自交 | 2 | 2 | 0 | 0 | **2** | 0 | 0 | 0 | 0 | 0 |
| notes C2 hold形变速度RMS m/s | | 6.128e-06 | | | | **3.685e-06** | | | | **0.0458（不过门禁）** |

0.9一档同样落进那2处永久真自交，说明0.5到1.0之间**不是单调门限，是两个吸引盆的边界**。所以采用值不能只靠一条轨迹，见第3节的56个用例。
最右一列同时说明**封顶这一步是必需的**：把封顶完全关掉（份额取1000，只留近端替换）时notes的C2 hold形变速度RMS是0.0458 m/s，比改前的0.0457还高，门禁不过。屏障出力分布（`--barrier-out`，notes，份额1000）：2208个子步出力6097个候选，**全部**是`r > g`，环距集中在19到27，`r`在8.8到16 mm而该处`g`只有5.5到10.3 mm。

## 3. 改了什么（逐处）

| 文件 | 改动 | 理由 |
|---|---|---|
| `Sources/BalloonCore/ContactSolver.swift` `project()`第776到810行 | 把一个`r`拆成`rGuard`与`rSpacing`两个量 | `rGuard`＝决策122的原样环距过渡（`rPair`起步、`selfCapsuleRadius`收尾、区间[12,26]），与`90fa600`逐位相同；`rSpacing`＝第一轮那条（近端`selfContactGapFloor`起步、再`min`上`max(g × 份额, floor)`） |
| 同上 第886、889行 | CCD的`skin`由`r`改成`rGuard` | 防新跨越要的是「夹得稳」的量纲 |
| 同上 第943行 | 解缠推量`(cross.depth + r)`改成`(cross.depth + rGuard)` | 旧交叉恢复要的是「推得开」的量纲 |
| 同上 第1059行 | `entryBacktrack`的诊断计数`bestDist + r`改成`+ rGuard` | 这一支只在球间接触（`isSelf == false`）上走，两者在那里恒等，只为口径一致 |
| 同上 第846行 | 候选乙的`gap = bestDist - r`改成`- rSpacing` | 「还剩多少间距」量到的是接触面。b3实测换成`rSpacing`之后决策204那道门没有重开，本轮复核贴墙60格仍0交错 |
| 同上 第1010行 | 屏障`pen = dist - r`改成`- rSpacing`，诊断口同步 | 接触间距这一项 |
| 同上 静态区 | 新增`selfGoalGapFraction`，**默认1.0** | 第2节。留成static只为A/B |
| 同上 静态区 | 重写`selfGoalGapBound`与`selfContactGapFloor`的长注释 | 把「两边加起来正好是`g`」那段换成实际口径；写明近端是无条件替换、标准态与极限态同样生效、环距4到7没有CCD与解缠 |
| `Tests/BalloonCoreTests/DeflatedIdleStabilityTests.swift` | 新增`testDeflatedReinflateRecovery` | 第5节 |
| `scripts/dev/deflated_idle_main.swift` | 加`--ccdring`、`--goalfrac`两个选项 | A/B用，只写现有static，没有新旗子 |
| `data/investigations/.../tools/b3-*.swift`五支 | 同样加`--ccdring`、`--goalfrac`；`b3-penetration_main.swift`另加`--fhold`与把档位写进`run`列 | `--fhold`＝场景f里「放气后、再充气前」的静置帧数（默认300），用来在同一条判据上取多条独立轨迹。默认值不变，b3的原始输出仍可复现 |

`selfCapsuleRadius`、`diagnosticsCapsuleRadius`、环距过渡区间、`selfCCDMinRing`、`untangleMinRing`、子步顺序、球间接触全部没动；没有加形状特判、没有关接触、没有加阻尼、没有锁速度。

### 近端替换的口径（如实写明，已写进代码注释）

b3逐对复算（`raw/b3-reff.txt`）：凡是有关键形态集的形状，**所有**环距<=12的自碰撞对，`rSpacing`都由3 mm变成0.5412 mm，与该处的`g`无关、与充气档无关（标准态、极限态同样变）：因为环距<=12时插值系数`k = 0`，而封顶那一步`max(g × 份额, floor) >= floor`在近端一次都起不了作用（七形状三个充气档下「g封顶起作用对数」在环距4到11的桶里全是0）。
而CCD、解缠、带符号内外判定都从环距8起（决策122、204的门槛），所以**环距4到7只剩一条无符号近距屏障**，按`r / dt_substep`估的单子步抗穿透闭合速度由0.72 m/s降到0.13 m/s。这一段是本轮唯一没有补上时间维判据的地方，代价见第6节第3条。

## 4. 两个候选与份额的A/B（同一个二进制，`--ccdring` / `--goalfrac`）

`ring`＝`selfCCDMinRing`（V1=8即决策204原样，V2=4）。全部来自`raw/a4-pen-*.txt`、`raw/a4-seven-*.raw.txt`、`raw/a4-df-*.txt`、`raw/a4-press-*.txt`。

| 判据 | 改前 | V1 ring8 frac0.5 | **V1 ring8 frac1.0（采用）** | V2 ring4 frac0.5 | V2 ring4 frac1.0 |
|---|---|---|---|---|---|
| C2 hold形变速度RMS treble m/s | 0.101622 | 1.7467e-05 | **3.4e-07** | 6.658e-06 | 2.2418e-05 |
| 同上notes | 0.0456809 | 6.128e-06 | **3.685e-06** | 7.188e-06 | 4.67e-06 |
| 场景f notes真自交（放气静置240/270/300/330/360/420六条轨迹） | 0全部 | **2全部** | **0全部** | 0全部 | 0全部 |
| 场景f treble真自交（同六条；V2 frac1.0只跑了240/300/360/420四条） | 0全部 | 0全部 | **0全部** | 0全部 | **2全部**（面积0.998、末形变速度RMS 0.117） |
| 场景f bunny末形变速度RMS（同六条；V2 frac1.0四条） | 1.23e-03 | 1.23e-03 | **1.23e-03** | **1.23e-03三条、7.7e-03两条、1.5e-02一条** | 1.23e-03三条、1.5e-02一条 |
| 场景a notes真自交峰/末（seed 7/3/11/20260918） | 0/0全部 | **0/0全部** | **1/1全部** | 0/0（seed 7/3/11） | 0/0（seed 7） |
| 场景a treble真自交末 | 16/55/48/24 | 6/7/6/10 | **5/12/6/8** | 9/6/6 | 6 |
| `df --pair` notes×bunny峰质心速mm/s | 595.7 | 595.7 | **595.7** | **2247.4** | 未测 |
| `df --grab` pair/donut放气态跟随率 | 0.919 | 0.914 | **0.834** | 0.764 | 未测 |
| `press --quasi --grab 5` | 20.09/27.78/0.9962/5.957 | 逐字段同 | **逐字段同** | 逐字段同 | 逐字段同 |
| `press --quasi 5 20`的20 N档 | 49.72/99.85/0.9847/7.255 | 逐字段同 | **逐字段同** | 49.75/101.25/0.9845/7.260 | 49.75/101.25/… |
| 贴墙60格交错 | 0 | 0 | **0** | 0 | 未测 |
| `ear --sweep` 96例未分离 | 1 | 1 | **1** | 1 | 未测 |

**为什么取V1 ring8 frac1.0**：
- V1 ring8 frac0.5没修掉阻断发布那条（六条轨迹逐条复现），直接出局。
- V2 ring4 frac1.0把treble的场景f弄成永久真自交（改前0），出局。
- V2 ring4 frac0.5修掉了阻断项，但（一）`df --pair`那一格峰质心速595.7→**2247.4**，比第一轮的1941.1还差，这是编排者点名的判据；（二）场景f bunny在六条轨迹里有三条的末形变速度RMS在7.7e-03到1.5e-02，超过0.005的判据；（三）它要动决策204的参数。出局。
- V1 ring8 frac1.0在阻断项上七形状×八条轨迹共**56个用例全清**（第5节），`df --pair`那一格逐位回到改前，按压逐字段不变，且不动决策204的参数。

份额的灵敏度另见第2节的扫描表：0.9一档会重新落进那2处永久真自交，所以这个值不能随手改，要改必须重跑`raw/a4-pen-f-hold.txt`那一组。

## 5. 新增的回归用例与红绿三份日志

`Tests/BalloonCoreTests/DeflatedIdleStabilityTests.testDeflatedReinflateRecovery`：seed7、零重力、关球皮与气嘴漏气，treble与notes各一遍，标准240帧（首帧`tieNozzle`）→`toEmpty`480帧→静置300帧→`toStandard`480帧→静置600帧。断言末600帧内`body.hasTrueSelfIntersection()`**始终**为false、末态非throat腔面积/标准面积>=0.999、末600帧去刚体形变速度RMS峰<0.005 m/s。

**这条用例检测的失败**：放气再充回来之后球永久卡在自交位形上、回不到标准形状。失败了意味着「放气再充气」这条最常见的用户动作会把球弄坏且不可恢复。

| 快照 | 结果 | 日志 |
|---|---|---|
| `cfb9f06`（第一轮，`git archive`展开到`/private/tmp/balloon-c2-fable/a4-cfb9f06/`） | **红**：执行1个用例、3处断言失败。notes「600帧里有600帧存在真自交」、面积比0.9931165594199678、形变速度RMS峰0.8102343824126673 m/s | `raw/a4-xctest-reinflate-cfb9f06.log` |
| `90fa600`（改前，同法展开；该快照没有这个测试文件，把本轮的文件拷进去并去掉引用`selfGoalGapBound`的setUp/tearDown） | **绿**：执行1个用例、0失败，209.7秒 | `raw/a4-xctest-reinflate-90fa600.log` |
| 修正后的worktree | **绿**（与C2门禁同一次运行，见下表） | `raw/a4-xctest-reinflate-fixed.log`（即`a4-xctest-green.log`的副本） |

两头都跑过，所以这条用例量到的是**第一轮引入的回归**，不是既有缺陷。

### 场景f的56个用例（探针，不是XCTest）

`b3-penetration_main.swift`场景f，七形状（round/heart/treble/notes/donut/bunny/rabbit-cookie）×放气静置帧数240/270/300/330/360/390/420/450八档，最终默认值一档：**56个用例里真自交0个、面积比<0.999的0个、末形变速度RMS>=0.005的0个**（`raw/a4-pen-f7-final-holds.txt`）。同一组在份额0.5下notes逐条失败（`raw/a4-pen-f-hold.txt`）。

## 6. 判据逐条（编排者的清单）

每条先写它检测哪种失败。

**1. C2门禁两个方法绿 ： 通过。**检测的是「放气后无输入仍持续颤动」与「放气再充气回不来」。
- 红（`BALLOON_C2_DISABLE_FIX=1`）：执行**2个用例、4处断言失败**，230.7秒。失败全部来自`testDeflatedIdleStability`：treble `0.1128030648831409` m/s与`0.0024043353002538496` m、notes `0.045680904626794264` m/s与`0.001429925823132377` m，与归档`old-core-deflated-idle-xctest-red.log`、与a1的`raw/xctest-red.log`**逐位相同**：这同时证明`selfGoalGapBound = false`这一档与`90fa600`逐位相同。`testDeflatedReinflateRecovery`在这一档**通过**，这是对的：它是针对修法自身的回归护栏，改前本来就绿（见第5节`90fa600`那一行）。日志`raw/a4-xctest-red.log`。
- 绿（去掉环境变量）：执行**2个用例、0失败**，191.5秒（`testDeflatedIdleStability` 95.6秒、`testDeflatedReinflateRecovery` 95.9秒）。日志`raw/a4-xctest-green.log`（同一份另存为`raw/a4-xctest-reinflate-fixed.log`）。

**2. 场景f七形状真自交0、面积比>=0.999、形变速度RMS<0.005： 通过。**检测的是放气再充气之后的永久损坏。56个用例全清，见第5节。改前同一组七形状是0真自交、面积比1.0000；最终档的末形变速度RMS与改前同量级（放气静置300帧那一档，改前→最终档：treble 7.212996e-04→7.214314e-04、notes 3.106514e-03→3.106513e-03、bunny 1.226648e-03→1.225135e-03、rabbit-cookie 3.730940e-03→3.733158e-03，七形状面积比全部1.0000）。

**3. 场景a notes真自交回到0： 未通过（本轮唯一可复现的真回归）。**检测的是放气球在重力下落地静置时会不会压出自交。
四个seed（7/3/11/20260918）下：改前`0/0`全部，最终档`1/1`全部，环距4，600帧里590到600帧存在（永久）。份额0.5那一档是`0/0`全部，所以这一处正是第2节那份松弛被收回之后换来的。`raw/a4-pen-abc-seeds.txt`、`raw/a4-pen-abcde.txt`。
同场景treble：末态`16/55/48/24`→`5/12/6/8`，峰`52/80/50/59`→`19/25/38/22`，**远低于改前的52/16**，这一半通过。

**4. 场景b、c、d、e的真自交峰与末态不高于改前 ：d、e通过，b、c未通过（notes）。**
- d（放气静置300帧后`toStandard`）：treble峰19/末0 → 峰8/末0；notes 0/0 → 0/0。通过。七形状一起跑也全清（`raw/a4-pen-f-hold-v2f10-and-d7.txt`的`## scene d 7shapes`段）。
- e（5 N按压放气态后松手）：treble峰31/末10 → 峰0/末0；notes 0/0 → 0/0。通过。
- b（窗口压到50%再移开）：treble峰118/末47 → 峰82/末11，通过；notes峰12/末0 → 峰17/末1（四个seed：改前峰12/10/11/8、末0/3/1/0，最终档峰17/12/13/13、末1/1/0/1）。**未通过**。
- c（沿地板拖300 mm）：treble峰41/末13 → 峰86/末23（seed7）；换seed是41/59/42/49 → 86/14/42/46、末13/43/19/27 → 23/6/7/10，四个seed里三个变好、一个变差，属这一场景本身的混沌量级；notes末0 → 末1（四个seed三个是1）。**未通过**。

**5. 贴墙30格0交错 ： 通过。**检测的是决策204那道门有没有被重开。`fold --sweep`60格（含贴墙30格）首交错帧全部「从不」、峰对数全部0，与改前逐格一致。`raw/a4-fold-sweep-v1f10.txt`对`raw/b3-fold-sweep-before.txt`。峰子步位移由1.89/1.95 mm涨到2.11/2.20 mm（略软，与第一轮同量级）。

**6. 5 N按压逐字段相同 ： 通过。**检测的是自碰撞口径有没有把球压软或压硬。`press --quasi --grab 5`：`20.09 / 27.78 / 0.9962 / 0.01 / 5.957`，改前与最终档**逐字段相同**；`press --quasi 5 20`：5 N档`20.10 / 17.60 / 0.9962 / 0.01 / 5.956`、20 N档`49.72 / 99.85 / 0.9847 / 0.10 / 7.255`，两档都逐字段相同。`raw/a4-press-quasigrab-{before,v1f10}.txt`、`raw/a4-press-quasi520-{before,v1f10}.txt`。

**7. 耳96例未分离不多于改前的1： 通过。**检测的是细部相互接触之后分不分得开。改前1例（round/slot/throw/1.50/放空，末一致度0.169），最终档**同一例**1例（末一致度0.212）；第一轮是2例。`raw/a4-ear-sweep-v1f10.txt`。

**8. `df --pair`那一格峰质心速不高于改前 ： 通过。**检测的是两只放气球相撞会不会被弹飞。notes/empty×bunny/empty：`595.7 → 595.7` mm/s逐位相同（第一轮1941.1）；同一行的陷入对37→19、最低一致度0.054→0.212、末最大顶点速110.2→15.9 mm/s，都变好。
**同一张表里另有两格变差**（不在判据清单内，如实记）：round/empty×bunny/empty `596.2 → 2415.0`、treble/empty×bunny/empty `593.8 → 595.6`；变好的有rabbit-cookie×bunny `1448.7 → 793.1`、heart×bunny `972.9 → 960.8`、donut×bunny `1771.3 → 1674.4`。这一族正是决策214记的「两只放气球相撞本身仍暴力、早于1.1.0、未定位」的既有缺陷，逐格跳动很大。`raw/a4-df-pair-v1f10.txt`对`before/df-pair.txt`。

**9. `df --kink`交替率不高于改前 ： 通过。**检测的是放气态锯齿有没有变糟。放气态九行逐行对比：notes 0.222→0.089、treble环0 0.756→0.156、treble环1 0.583→0.000，其余六行逐位相同（bunny 0.378、rabbit-cookie 0.200、heart 0.111、round 0.400、donut环0 0.089、donut环1 0.000）。自交边对treble 7→**0**（第一轮是2）。末顶点速treble 740.49→0.00、notes 115.40→0.04 mm/s。`raw/a4-df-kink-v1f10.txt`对`before/df-kink.txt`。

**10. 放气态跟随率不低于改前 ： 未通过（7行下降，最大一行-8.5个百分点）。**检测的是放气球拖不拖得动。21行里14行持平或变好，其中pair/treble `0.643→0.762`、pair/notes `0.710→0.812`、pair/bunny `0.749→0.807`、floor/treble `0.906→0.933`；下降的7行是pair/donut `0.919→0.834`（-8.5pp，最大）、pair/round `0.777→0.761`、pair/rabbit-cookie `0.830→0.824`、pair/heart `0.808→0.805`、floor/donut `0.935→0.932`、floor/rabbit-cookie `0.935→0.933`、free/notes `0.956→0.955`。pair一族是两只球压在一起的场景，与第8条同一族的混沌；floor与free两族的三处下降都在0.3个百分点以内。`raw/a4-df-grab-v1f10.txt`对`before/df-grab.txt`。

## 7. 七形状C2静置（`deflated_idle_main`，最终默认值一档）

seed7、零重力、关球皮与气嘴漏气、单球；标准240帧、`toEmpty`480帧、无输入静置600帧。改前一列用同一个二进制的`--case selfGoalGapBoundOff`。`raw/a4-seven-before.raw.txt`与`raw/a4-seven-v1f10.raw.txt`。

| 形状 | hold形变速度RMS峰m/s改前→改后 | 二阶差RMS峰m | hold自交峰 | 最大顶点速m/s |
|---|---|---|---|---|
| round | 7.898e-06 → 8.959e-06 | 0 → 0 | 0 → 0 | 1.988e-04 → 2.256e-04 |
| heart | 1.8153e-05 → 1.873e-05 | 0 → 0 | 0 → 0 | 4.289e-04 → 4.332e-04 |
| treble | **0.101622 → 3.4e-07** | **0.00201392 → 0** | **21 → 0** | **1.08654 → 5.057e-04** |
| notes | **0.0456809 → 3.685e-06** | **0.00142993 → 0** | 0 → 0 | **0.24124 → 2.227e-04** |
| donut | 4.55467e-04 → 4.55467e-04 | 0 → 0 | 0 → 0 | 0.0101295 → 0.0101295 |
| bunny | 0.00126136 → 0.00126384 | 0 → 0 | 0 → 0 | 0.0278012 → 0.0280708 |
| rabbit-cookie | 1.8836e-05 → 1.8836e-05 | 0 → 0 | 0 → 0 | 0.00102820 → 0.00102821 |

「二阶差0」是探针按`%.9f`打印的0。改前七个数与归档基线、与`NOTES-A1.md`第4节的改前列逐位相同。门禁是0.002 m/s与0.0001 m，treble余量约6000倍、notes约540倍。
`PowerGovernor.QuietMotionDetector`的0.005 m/s门槛：treble与notes改后都远低于它，donut `0.0101`与bunny `0.0281`仍在门槛之上（本修法对这两个形状几乎不生效，与`NOTES-A1.md`第4节一致，不在C2范围内）。

### empty段（放气过渡）的自交计数，b1那条观察的复核

b1观察到「rabbit-cookie在empty段self_crossings 2→74」。本轮在最终默认值下复核，七形状的empty段（480帧）**峰值／逐帧累计**：

| 形状 | round | heart | treble | notes | donut | bunny | rabbit-cookie |
|---|---|---|---|---|---|---|---|
| 改前 峰/累计 | 1/4 | 1/13 | 76/4980 | 1/4 | 4/30 | 4/53 | 1/2 |
| 改后 峰/累计 | 2/14 | 1/10 | **51/892** | 5/29 | 11/62 | 17/109 | **6/76** |

rabbit-cookie的累计`2 → 76`与b1的`2 → 74`是同一件事（差2是份额由0.5改成1.0），**确认存在、本轮未修**。这些都是放气**过渡段**的瞬态：七形状在hold段的自交峰全部是0（上表），末态也全部是0。treble的同一列大幅变好（4980→892）。

### 每帧`world.step`墙钟耗时（µs，中位数/p99）

`raw/a4-seven-before.timing.csv`与`raw/a4-seven-v1f10.timing.csv`。**p99这一列本次不可比**（测量期间本机load average在8上下）。

| 形状 | standard改前→改后 | empty | hold |
|---|---|---|---|
| round | 543/663 → 637/892 | 685/1310 → 758/1442 | 827/1266 → 766/883 |
| heart | 714/1003 → 548/674 | 708/1657 → 655/1298 | 703/828 → 674/837 |
| treble | 812/971 → 853/1077 | 2342/7990 → 1548/9946 | **2681/4402 → 1346/1545** |
| notes | 618/761 → 594/755 | 866/1491 → 805/2023 | **913/1242 → 804/987** |
| donut | 1025/1296 → 1153/1668 | 1466/4754 → 1284/5411 | 1429/2118 → 1300/3237 |
| bunny | 463/704 → 466/655 | 704/1538 → 650/2366 | 843/1344 → 671/933 |
| rabbit-cookie | 670/1115 → 605/1083 | 858/1977 → 791/2287 | 951/1388 → 722/827 |

能说的：treble的hold段中位数降了约50%、notes约12%，来源是屏障不再出力。其余五个形状的中位数变化在±17%以内，与本机噪声同量级（本轮的绝对值普遍比`NOTES-A1.md`第4节高，是负载差异，不是改动变慢）。

## 8. 参考试验A到E

`raw/a4-reference-after.json`。剔除`elapsedSeconds`后md5 **`bdcf5a12deee0385682f45ed7305dacd`**，与`raw/reference-after.json`（第一轮）、与决策187以来一直在用的值相同。`compare_reference.py`报告68项、**failures=0**（`raw/a4-reference-after-compare.md`）。
结构上为什么不可能变：`ReferenceExperiments`用程序化几何、没有`keyframeSet`，`selfContactGoal`为nil、`goalGap < 0`、`useGoalBound`为false，于是`rSpacing`恒等于`rGuard`，而`rGuard`就是`90fa600`的那条算术。

## 9. 烟测

`swift test --disable-sandbox --scratch-path .build-agent-c2-a4 --jobs 4 --filter "FoldThroughTests|DeflatedGrabTests|EarCaptureTests|ContactTests|DeflatedIdleStabilityTests"`：
**执行15个用例、0失败**，423.6秒。ContactTests 4、DeflatedGrabTests 4、EarCaptureTests 3、FoldThroughTests 2、DeflatedIdleStabilityTests 2。日志`raw/a4-xctest-smoke.log`。
这五组正是本轮必须保住的行为：`FoldThroughTests`（notes贴墙掰折不交错，决策204的门）、`EarCaptureTests`（细部相互接触可分离）、`DeflatedGrabTests`（放气态拖得动、被拖处不抽动、两只放气球不被判成缠绕，决策214的门）、`ContactTests`（含自碰撞排除邻边）、`DeflatedIdleStabilityTests`（C2门禁两个方法）。
`ReferenceExperimentTests`本轮没进这个过滤器（按任务给的清单），A到E走第8节的探针口径单独验。

## 10. 命令

```bash
cd ~/Documents/Dev/BalloonSpace/.claude/worktrees/c2-release-fix
R=data/investigations/deflated-idle-vibration/fable-release/raw
D=data/investigations/deflated-idle-vibration/fable-release/tools
T=/private/tmp/balloon-c2-fable/a4
swift build --disable-sandbox --scratch-path .build-agent-c2-a4 --jobs 4

# 探针（全部在本worktree根目录下跑，那里有Resources/meshes）
python3 scripts/dev/amalgamate.py --harness $D/b3-penetration_main.swift -o $T/pen.swift && swiftc -O $T/pen.swift -o $T/pen
python3 scripts/dev/amalgamate.py --harness scripts/dev/deflated_idle_main.swift -o $T/idle.swift && swiftc -O $T/idle.swift -o $T/idle
python3 scripts/dev/amalgamate.py --harness $D/b3-press_main.swift  -o $T/press.swift && swiftc -O $T/press.swift -o $T/press
python3 scripts/dev/amalgamate.py --harness $D/b3-notes_fold_main.swift -o $T/fold.swift && swiftc -O $T/fold.swift -o $T/fold
python3 scripts/dev/amalgamate.py --harness $D/b3-deflated_main.swift -o $T/df.swift && swiftc -O $T/df.swift -o $T/df
python3 scripts/dev/amalgamate.py --harness $D/b3-ear_capture_main.swift -o $T/ear.swift && swiftc -O $T/ear.swift -o $T/ear
python3 scripts/dev/amalgamate.py -o $T/amalgam.swift && swiftc -O $T/amalgam.swift -o $T/harness

SEVEN=round,heart,treble,notes,donut,bunny,rabbit-cookie
for h in 240 270 300 330 360 390 420 450; do $T/pen --shapes $SEVEN --scenes f --fhold $h; done > $R/a4-pen-f7-final-holds.txt
$T/pen --shapes treble,notes --scenes a,b,c,d,e --c2fixoff            > $R/a4-pen-abcde.txt   # 改前
$T/pen --shapes treble,notes --scenes a,b,c,d,e --ccdring 8 --goalfrac 1.0 >> $R/a4-pen-abcde.txt
$T/idle --shapes $SEVEN --case selfGoalGapBoundOff --timing-out $R/a4-seven-before.timing.csv > $R/a4-seven-before.raw.txt
$T/idle --shapes $SEVEN --goalfrac 1.0 --timing-out $R/a4-seven-v1f10.timing.csv > $R/a4-seven-v1f10.raw.txt
$T/press --quasi --grab 5 --goalfrac 1.0 > $R/a4-press-quasigrab-v1f10.txt
$T/press --quasi 5 20 --goalfrac 1.0     > $R/a4-press-quasi520-v1f10.txt
$T/fold --sweep --goalfrac 1.0                          > $R/a4-fold-sweep-v1f10.txt
$T/df --kink --states empty --goalfrac 1.0              > $R/a4-df-kink-v1f10.txt
$T/df --grab --states empty --variants base --goalfrac 1.0 > $R/a4-df-grab-v1f10.txt
$T/df --pair --goalfrac 1.0                             > $R/a4-df-pair-v1f10.txt
$T/ear --sweep --frames 600 --goalfrac 1.0              > $R/a4-ear-sweep-v1f10.txt
$T/harness A B C D E > $R/a4-reference-after.json
python3 scripts/dev/compare_reference.py $R/a4-reference-after.json -o $R/a4-reference-after-compare.md

# 红绿
git archive cfb9f06 | tar -x -C /private/tmp/balloon-c2-fable/a4-cfb9f06
git archive 90fa600 | tar -x -C /private/tmp/balloon-c2-fable/a4-90fa600
# 把本轮的测试文件拷进两个快照（90fa600那份去掉引用selfGoalGapBound的setUp/tearDown）
（在各自快照目录下）swift test --disable-sandbox --scratch-path <快照>/.build-agent-c2-a4 --jobs 4 \
  --filter "DeflatedIdleStabilityTests/testDeflatedReinflateRecovery"
BALLOON_C2_DISABLE_FIX=1 swift test --disable-sandbox --scratch-path .build-agent-c2-a4 --jobs 4 --filter DeflatedIdleStabilityTests
swift test --disable-sandbox --scratch-path .build-agent-c2-a4 --jobs 4 --filter DeflatedIdleStabilityTests
swift test --disable-sandbox --scratch-path .build-agent-c2-a4 --jobs 4 \
  --filter "FoldThroughTests|DeflatedGrabTests|EarCaptureTests|ContactTests|DeflatedIdleStabilityTests"
```

A/B的档位用`--ccdring N`与`--goalfrac X`切换（探针里只写现有static，没有新旗子）；`--c2fixoff`（或`idle`的`--case selfGoalGapBoundOff`）＝改前。

## 11. 遗留

**实测（有数字，未修）**
- 场景a：notes重力落地静置600帧留1处环距4的永久真自交（四个seed全部），改前是0。这是本轮唯一可复现的真回归，也是第一轮就有的那一条（b3的「需修」第一项）。份额0.5那一档没有它但有阻断项，两者不可兼得（第4节的表）。它落在环距4到7，那一段没有CCD、没有解缠、没有带符号内外判定（第3节末），所以形成之后拆不掉。
- 场景b、c：notes末态各留1处真自交（改前0），峰值b 12→17、c 2→6（seed 7；换seed见第6节）。
- `df --grab` pair/donut放气态跟随率0.919→0.834。pair一族是两只球压在一起的混沌场景。
- empty过渡段的自交瞬态：rabbit-cookie累计2→76、bunny 53→109、donut 30→62、notes 4→29、round 4→14；treble 4980→892。hold段与末态全部0。
- bunny `0.0281`与donut `0.0101` m/s的最大顶点速仍在`QuietMotionDetector`的0.005 m/s之上，本修法对这两个形状几乎不生效（与`NOTES-A1.md`一致）。

**实测未做**
- 多球密排（20/60/200只）的每帧耗时没量（`NOTES-A1.md`也留着这一条）。本轮又给每个自碰撞候选多算了一遍环距壳（`rGuard`与`rSpacing`各一次线性插值），单球看不出来。
- `CoveredScreenTests`与全量Core套件没跑（本轮只跑了第9节那五个）。
- V2 ring4那一档只跑了part守门（`df --pair`、`fold`、`ear`、`kink`、`press`、场景a到f），没跑A到E与XCTest；因为它在`df --pair`上已经出局。
- 场景f只在零重力下验过（探针场景本身如此）。重力下的「放气再充气」没有单独的56用例那种覆盖。

**推测（未验证）**
- 场景f的失败与不失败在份额0.5到1.0之间不是单调的（0.9会坏），推测这是两个吸引盆的边界，不是一条门限；本轮只在场景f上观察到，没有在别的场景上验证这个性质。
- 场景a那1处环距4的永久真自交，推测补上环距4到7的时间维判据（把`selfCCDMinRing`降到4）能修掉它：V2在场景a上确实是0/0：但V2会换来`df --pair`那一格2247.4与场景f bunny的抖动，所以本轮不采用。要修这一条得另想办法，不是调这个参数。

## 12. 下一入口

- 整条回退：`ContactSolver.selfGoalGapBound = false`（探针用例名`selfGoalGapBoundOff`／`--c2fixoff`，测试环境变量`BALLOON_C2_DISABLE_FIX=1`），回到`90fa600`逐位相同的行为。
- 只回退份额：`ContactSolver.selfGoalGapFraction = 0.5`即第一轮的接触间距口径（阻断项会回来）。
- 要看屏障在任何场景下的出力分布：`ContactSolver.diagnosticSelfBarrierHook`（参数里的半径现在是`rSpacing`）。
- 本轮的改动在worktree里**未提交**（按共同约束禁止`git commit`）。
