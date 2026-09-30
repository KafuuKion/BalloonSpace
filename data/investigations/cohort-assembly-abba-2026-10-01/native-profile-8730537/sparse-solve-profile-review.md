# 稀疏正定求解器采样归因

本报告从一次3秒、1毫秒间隔的macOS`sample`原始输出中提取`Kernel.solveSparsePositiveDefinite`的栈样本、直接子帧和源码行。分析只读本地事件、原始profile和`Kernel.swift`，不启动App、不发送IPC、不调用Swift编译器或测试，也不改生产文件。

## 运行和输入核验

事件记录确认采样对象PID12280。启动环境为`BALLOON_WORLD2_COHORT_ASSEMBLY=1`、`BALLOON_FRAME_CADENCE_DIAGNOSTICS=1`、`VECLIB_MAXIMUM_THREADS=1`；启动后的ping也报告并行组装已开启。profile采集返回0，采集成功，拥有的App进程退出码为0。启动前world哈希为`796e90e78701daddad9533c704ed1eab981fb18ac7db3d8c2808f23451891f51`，settings哈希为`ec65f86735e7d3109b353912f52193c84ce5383216bc9b84854ccab20f32a3c1`。退出时world因运行发生变化，settings未变化；随后事件中的恢复记录、保存的原始文件和manifest均与两个启动前哈希一致。

采样对应的包版本为2.1.0、build4，包记录修订8730537。`Kernel.swift`SHA256为`e03d88aa7beff2587ed532d50dcfc4ee9d187e0106a859337e436e26e656f743`，与git提交`8730537`中的该文件哈希相同。整理本报告时工作区HEAD已前进到`cf1e2e4acfeefb8593e61ad5a50b08eabada7002`，但该HEAD里的`Kernel.swift`仍是同一哈希，因此本报告按源码字节匹配采样包，不把报告时HEAD误记为采样时提交。

## 求解函数自身采样位置

Apple原始「Sort by top of stack, same collapsed」表中，`Kernel.solveSparsePositiveDefinite`为199个顶栈样本。脚本将调用树中该函数的终端帧按`Kernel.swift`源码行归组，合计也为199，完成逐样本总数核对。以下是源码行样本数：

| 源码行 | 语句位置 | 顶栈样本数 |
|---:|---|---:|
| 3757 | `values[slots[pairIndex]] += row.inverseCompliance * a.value * b.value` | 105 |
| 3755 | 第二重Jacobian循环 | 28 |
| 3756 | 读取第二个Jacobian项 | 34 |
| 3753 | 第一重Jacobian循环 | 16 |
| 3750 | `system.rows`循环起点 | 3 |
| 3754 | 读取第一个Jacobian项 | 3 |
| 3775 | 生成`unfoldedDiagonal` | 1 |
| 3791 | 为曲率行查找矩阵槽位 | 2 |
| 3895 | 检查解向量是否有限 | 5 |

另有源码行3742的1个样本和1个无源码行的样本，用于与199总数核对。它们不属于用户指定的3750至3898行范围。这里的样本是采样器观察到CPU栈位置的次数，不是函数调用次数、耗时百分比或墙钟占比。

## 直接子帧

分析器将调用树中外层`solveSparsePositiveDefinite`帧的直接下一级帧单独分类，并把同一调用树节点内的不同分支保留在JSON中。外层共提取101个profile树帧节点；未发现嵌套的同名求解帧，因此没有递归fallback子帧需要另行排除。直接子帧样本汇总如下：

| 直接子帧类别 | 采样器样本数 | 解释范围 |
|---|---:|---|
| `SparseFactor` | 373 | 稀疏矩阵数值分解路径 |
| `SparseSolve` | 188 | 多列右端项求解路径 |
| `completeSchurSolve` | 17 | Schur补完结路径 |
| Swift retain/release | 81 | 引用计数相关栈样本 |
| Swift Array COW/唯一性 | 3 | 直接子帧中观察到的数组复制/唯一性辅助路径 |
| 分配、内存移动或清零 | 1 | 直接子帧中的内存操作 |
| 其他及稀疏清理 | 4 | 不属于上面类别的直接子帧 |

这些数值是多个profile调用树节点中的直接子帧样本汇总，不能互相相加后当作总耗时，也不能解释为调用次数。Apple输出的调用树帧位置把`SparseFactor`和`SparseSolve`都标到源码行3844附近；实际源码调用分别在3863行和3880行，因此报告保留函数符号和源码调用位置，不把优化后不精确的debug行映射当作精准归因。

为检查全局唯一性计数是否来自这个求解器，脚本另统计了该函数栈下终端的retain、COW和内存辅助符号样本：retain/release共79、内存移动/清零22、唯一性检查或数组复制7、分配/释放5。这个嵌套终端样本视图与直接子帧视图分开保存，不与直接子帧汇总相加。原始全进程顶栈表中`DYLD-STUB$$swift_isUniquelyReferenced_nonNull_native`有141个样本，`swift_isUniquelyReferenced_nonNull_native`另有104个样本；这是全进程结果，不能仅凭这些全局数字归因到本函数或`values`数组。

## 对稀疏values累加的判断

在当前源码中，`system.rows`的稀疏项累加位于3757行。该行对应105个函数顶栈样本，是本函数已映射顶栈样本最多的位置，说明采样确实把热点落在这个累加循环附近。如果「初始稀疏values材料+=」指的是此处，profile支持对该循环进一步做有针对性的性能验证。

当前profile不能证明该累加受到COW复制拖慢：求解函数直接子帧中的数组COW/唯一性相关样本只有3，函数下终端唯一性检查/数组复制样本为7，而全进程全局唯一性样本不具备归因能力。采样也不能从3757行的指令位置分辨乘加、数组访问、写入或同一行编译出的其他操作各自成本。因此合适结论是「稀疏累加循环是可验证的采样热点；COW是尚未证实的解释」，不应据全局unique-check数量直接优化或宣称解决COW瓶颈。

## 可复算数据

运行`python3 analyze_sparse_solve_profile.py`会重新解析`raw.txt`，使用固定源码SHA进行行号映射，核验Apple顶栈199与源码行终端帧合计一致，并验证事件中的包、环境、ping状态、PID退出、输入守卫和恢复哈希。脚本只读取本地文本/源文件并写派生JSON，不运行App、IPC或Swift。派生明细为`sparse-solve-profile-analysis.json`，包含直接子帧逐项原始行、样本数、符号和父栈上下文，以便逐条复核。

原始profileSHA256为`02b9fe398da224b1ab20495fa330b4cf01b409ba2346a4724724d1325094df71`；事件文件SHA256为`2ce5abfee5ef607780d980c8a7a2e626126e111b76b53bdb53e08c6025768075`。脚本不更改原始profile或事件。
