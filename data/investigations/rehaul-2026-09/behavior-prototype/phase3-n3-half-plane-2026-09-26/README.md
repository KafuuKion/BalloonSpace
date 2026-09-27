# N3显示器边界：任意方向半平面首检查点

2026-09-26。基点main `09160f1`。第一检查点`abbaf12`只添加任意单位法向半平面的接触能量、梯度与低秩Hessian行；第二检查点`f7766fb`加入静态墙面求解路径及显示器边界模式的纯几何计算；第三检查点加入运行期显示器场景的每球墙面选择和切换。产品桥尚未接入，不应视为N3完成。

`N3a`短门校验向上的半平面与原地面能量及梯度逐位一致，斜向半平面的x/y耦合与有限差分一致。与原`W9`同跑2/2通过。运行命令：`Q65_SCRATCH=/private/tmp/balloon-n3-compile bash data/investigations/rehaul-2026-09/behavior-prototype/q65-overload-iterations-2026-09-26/run-short.sh`，然后`WORLD_TESTS_ONLY='N3a W9' /private/tmp/balloon-n3-compile/world-tests`。日志见`short-N3a-W9.log`。未运行全量红控，遵守需求方暂停长测的要求。

第二检查点：`WorldConfiguration.wallPlanes`为静态半平面列表，World在初始化时校验单位法向和严格正间隙；出生交叠的墙面对延迟加入。已接入Schur接触行、CCD、seed法向、提交合法性、摩擦、接触诊断、退避读数及成对势能切换账本。`WorldBoundaryScene`按1.x源码实现五种模式的选墙函数：hard/selectedDisplays封闭最近显示器，connected打开有重叠的相邻边，wideArea取外接矩形，soft排除正在拖动的球，removing排除墙。`N3b`核对三显示器横向和竖向相邻、距离平局、五模式；`N3c`核对侧墙进入Schur、CCD、seed、一次动态提交、初态拒绝、出生延迟和无效法向拒绝。与`N3a`及旧`W9`同跑4/4通过，日志见`short-N3a-N3c-W9.log`。这些短门只证明静态墙面路径，不证明运行期屏幕重排。

第三检查点：`World.setBoundaryScene(_:draggedBodies:)`在已提交边界选择各球最近显示器的墙面；同一几何墙保留原加入状态，新墙延迟到下一合法段，去掉的已加入墙的势能记入下个成功段的`releaseEnergy`。`soft`拖动排除墙，松手时新墙延迟重入。`N3d`核对四墙加入、相同场景保持、软拖释放势能与恢复；`N3e`核对两只球分别归属两个显示器且交换显示器数组顺序后保持几何墙身份。加上`N3a`至`N3c`及旧`W9`，短门6/6通过，初版日志见`short-N3a-N3e-W9.log`。切换显示器几何按离散场景更新；产品桥接线尚未完成。

第三检查点后用`REGEN_OUT=/private/tmp/balloon-n3-regen bash phase3-integration-bfd-2026-09-24/math/regen.sh`重生旧342个红控补丁；在本目录对每个`red-*.diff`单独运行`git apply --check --unsafe-paths`，342/342可应用。此项只检补丁结构，未执行变异编译与红控判定；RC14因新增`wallPairFilter`上下文从直接匹配改为按改动行重锚，其故障仍是「地面不看移除标志」。

后续串行补充：`setBoundaryScene`现把旧墙移出与新墙延迟建立记入`pendingWallTransitions`，直到成功段与准入转换按顺序写进`pairTransitions`；失败段保留待记事件。N3d新增重复场景输入不重复记事件、四墙建立与释放的事件顺序门。产品集成设计第2.1节明确显示器重排属于不连续跳变，第2.3节N3只要求换显示器时新墙延迟加入，1.x边界墙也按每帧矩形重建而无连续扫掠；因此屏幕重排采用离散释放加延迟加入，不要求把显示器边界移动当作物理扫掠。新增RZ1（墙面不进Newton）、RZ2（连接模式缝墙未开）、RZ3（墙面释放漏账本）三个定向红控，命名门分别N3c、N3b、N3d。旧`run-math.sh`编译清单补入`P3RetreatController.swift`后，三个变异均成功编译并只跑命名门；RZ1/RZ2/RZ3各得到`RESULT passed=0 failed=1 total=1`，失败门分别为N3c/N3b/N3d，原始日志见`phase3-integration-bfd-2026-09-24/math/red-RZ1.log`等。RZ3首次未被击杀，是因为样例接触势能为0；把样例质量调至`1e-3`并显式验证移除前势能大于0后，正常门与变异门分别通过和失败。`N3a`至`N3e`加`W9`短门6/6，见`short-N3a-N3e-W9-updated.log`。

球删除跟进：发现`removeBody`原先会清空墙面待记事件，但仍保留已删球的`pendingWallReleaseEnergy`。现在删除该球事件、压紧幸存球事件的索引，并从保留事件重算待记释放能量。`N3f`构造两只球各有非零墙面势能，软拖同时去墙后删除第一只，再验证下一成功段只记录幸存球的4项移除事件与释放能量；N3a至N3f、N1a、N1b、W9短门9/9，日志`short-N3a-N3f-N1-W9.log`。新增RZ4故意留下已删球释放能量，成功编译后N3f准确失败，日志`phase3-integration-bfd-2026-09-24/math/red-RZ4.log`。346份红控补丁全部通过`git apply --check --unsafe-paths`结构核验，其余342项未执行变异判定。产品桥仍需传入显示器和拖动状态，N3产品行为及合批长门待后续。保持旧`Ground`路径以保留既有红控的逐位基线。
