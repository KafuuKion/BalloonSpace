# 2.x World产品适配底座检查点

日期：2026-09-26。分支`codex/v2-world-product-bridge-2026-09-26`，基点Q65 App检查点`761e9a2`，第一检查点`78989e4`。设计依据为`docs/handoff/v2-world-phase3-design-2026-09-23.md`的I节、J节及`docs/development-guide.md`10.1至10.4。第二检查点将真实产品资产送进独立Package目标并从App模块调用离屏单帧探针；第三检查点在Package层验证固定拓扑的命令、几何快照与静态窗口映射；第四检查点补单球空气气量输入和快照读数；第五检查点合入本地主线至`bad4973`并接Q65可选削减迭代设置与过载警报边沿；第六检查点补固定拓扑多球、跨层接触与帧长消费；第七检查点合入N1运行期World增删接口、纠正固定步长并将增删命令接入离屏场景；第八检查点接Q73单球物理尺寸；第九检查点合入N2窗口内核并接稳定窗口ID与流式更新；第十检查点补N5诊断关闭时的产品读数。当前产品默认仍由1.x`PhysicsWorld`演算、绘制与存档。

## 已实施

- `Package.swift`新增`BalloonWorld2`库产品、目标及测试目标。新目标与`BalloonCore`保持独立模块，避免同名`World`、`Kernel`等原型类型与1.x公开API碰撞；第二检查点起新目标依赖`BalloonCore`读取资产与设置，`BalloonSpace`目标依赖新库仅供显式离屏诊断，正常物理线程仍只执行1.x。
- `Sources/BalloonWorld2/`纳入七份2.x原型源码快照：`Kernel.swift`、`PortableSparseCholesky.swift`、`P3ContactMath.swift`、`P3GasMediumMath.swift`、`WorldGas.swift`、`World.swift`、`P3RetreatController.swift`。第五检查点把其中四份更新到合入`main`后含P3-D3和Q65接口的原型内容；源码未在产品目标里单独改写。目标仍链接macOS的`Accelerate`框架，并保留可移植稀疏求解器。
- `scripts/dev/check-world2-snapshot.sh`按上述七份文件逐一比较产品快照与当前工作树的原型。第五检查点更新后7/7相同；未来若原型继续演进，脚本会明确报出有差异的文件，供适配者逐份审查。
- `WorldConstructionSmokeTests`从独立Package目标导入2.x源码，构造一个有外环和材料三角形的单球`Kernel`，再构造一只球的`World`。这证明包内类型与链接关系可用，只覆盖构造入口。
- `World2ProductProbe`把真正的`BalloonMeshAsset`边界、孔环、均值坐标内部点、三态面积和质量分配转换为2.x单球`Kernel`，按原型的`20N/sqrt(A_std)`形变模量、0.04s材料弛豫和结口约束构造`World`，并提供一次不超过1/120s的短步。已映射单球空气气量、重力、两项摩擦、Q62旋转和Q65可选削减迭代；其他产品设置仍待后续适配。
- App模块新增`World2ProductSmoke.run`入口，显式命令行`--world2-bridge-smoke`时调用原App资产加载器，取产品round资产并走上述单帧探针。该参数列入离屏诊断清单，普通启动没有2.x探针或额外演算。
- 第三检查点在`World2ProductProbe`加入`pause`、`resume`与Q62旋转设置命令；第五检查点再加Q65设置与性能边沿。整批命令先验证，再一次性更新；动态增球等未支持命令直接抛错。暂停时短步保持时间与几何不动。
- 第三检查点把资产的外环与孔环、2.x当前边界粒子坐标、世界时间和静态窗口实际配置读成独立`Sample`。`ObstacleSnapshot`只接受构造时的静态窗口，保留窗口ID、矩形、圆角和阻挡层；运动窗口、显示器允许区域与重复ID显式报错。后续增加气体和气嘴字段，但仍缺接触、连接、颜色等字段，不是开发指引10.1的完整`WorldSnapshot`。
- 第四检查点在单只产品气球上注册2.x单腔空气模型，把`PhysicsSettings`已有的气量、漏气、自动充气、过充恢复、环境气压等字段映射到`WorldGasSettings`，并接`inflate`五种模式、`autoInflate`、开气嘴和打结。命令使用显式的单球ID，错误ID与光标位置命令显式拒绝，整批先验证再在候选`World`上执行。`Sample`增加实际已提交的总摩尔数、固定标准气量比、平衡压差、空气种类、自动充气与打结状态，并按结顶点和唇顶点计算`NozzleSnapshot`。这些仍只是`WorldSnapshot`中的已确认字段；完整渲染、接触与多腔读数尚未映射。
- 此单腔切片只接受默认乳胶律、柔软度50、空气环境、气嘴充气位置和单一气体；非默认材料律、混气和鼠标充气位置会拒绝或保持命令未支持。第五检查点已合入本地主线`42b767a`并将P3-D3与Q65的原型源码同步进产品目标，仍未覆盖P3-F、P3-D2及其他独立分支；短门不能代替产品验收。
- 第五检查点把`PhysicsSettings.effectiveReduceSolverIterationsWhenOverloaded`映射到2.x`World`初始配置和Q65整包设置变更，把性能监视器已发送的`WorldCommand.setOverloaded`映射到同名2.x边沿接口。两个值在`Sample`中分别读回，错误批次保持两者不变；休眠口径仍待定，未启用。
- 第六检查点新增`World2FixedScene`。它从真实产品资产构造多只2.x气球，逐球记录ID、初始平移及层级；同层近接球的接触行进入世界计算，跨层重叠球的成员对被排除。逐帧接口消费App传入的`realElapsed`和可选子步数上限，叠加`PhysicsSettings.effectiveTimeScale`，支持暂停、恢复、Q62、Q65性能边沿及已存在球的层级命令。命令先核验，在候选世界推进成功后才提交，拒绝批次不改变tick、时间、几何或设置。读回帧只含ID、层级、边界、单腔摩尔数、成员对状态、跨球接触行数和计时诊断，尚不是完整`WorldSnapshot`。
- App模块新增`makeScene`离屏入口，可用产品资产和两个已知气球构造一只持续存在的2.x场景，连续传入真实帧长并累计世界时间；`runFrame`保留单帧便利入口。正常`AppDelegate`帧循环仍只调用1.x。第六检查点时2.x`World`尚无N1插入/移除API，因此`World2FixedScene`对`addBalloon`和`removeBalloon`显式报错；第七检查点已同步N1内核并接通这两个命令的无显示器场景。
- 第七检查点无冲突合入本地main的`e9d40d6`，将原型`World.swift`的N1版本同步到Package快照。上一检查点的帧调度曾按1.x的`dt=delta/n`把封顶后的剩余整帧时间分给每个子步；这与`docs/handoff/v2-product-integration-design-2026-09-24.md`§2.1规定的2.x固定1/240s相悖。本检查点改成固定步长与小于一步的余量累加，超过子步上限时丢弃整步，不扩大子步；快照分别读回请求的`effectiveTimeScale`与实际推进的`achievedTimeScale`。运行期增删的门面命令尚未接线。
- 第七检查点第二阶段让离屏场景持有可变的逐球元数据、单调递增且不复用的`BalloonID`与ID到`World`下标的映射。空世界从已登记的产品资产接收`addBalloon`，每tick最多出生2只，其余在队列中；没有显示器时出生位置与1.x的无允许区域路径一样为原点，重叠新球由N1内核延迟接触。`removeBalloon`先标记并调用`World.setRemoving`；在无显示器且有物理推进的帧末调用`World.removeBody`，按压紧后的下标重建映射。帧读数增加形状、颜色、图案和移除中状态，删除后不再输出该球；失败批次仍原子回滚。当前`ObstacleSnapshot.displays`仍显式拒绝，所以Q22有显示器时的随机避窗出生和出界后删除尚未接线，需N3显示器边界映射后实现。单球气量命令也尚未并入此多球场景。
- 第八检查点将Q73单球滑块接进离屏多球场景。出生时从当时的`PhysicsSettings.sizeScale(for:)`捕获全局与形状合成倍率，再乘单球0.25至4倍；之后改设置只影响未来出生。已出生球调整时，以边界顶点算术质心为中心同比缩放全部顶点，逐顶点速度保持，按新尺寸重建参考网格、面积表、气嘴过渡长度与气体标准气量，保留已提交的气量占标准气量比例。`World.replaceBodySize`在原下标替换该球，保留其他球、层、已排队气量及逐粒子质量路径；改变的接触对重新延迟准入。帧读数增加顶点速度、标准气量、实际尺寸倍率和单球倍率。现有渲染、点击与碰撞共用轮廓，按Q73允许的选择，本批不做仅观感缩放。原位替换对抓取中的球、未提交的填充与水内容物显式拒绝；Q73尺寸命令产生的外部几何/势能跳变尚缺独立账本行，不能把此短门当成账本验收。`BalloonMeshAsset`当前不承载SSF的全部可选几何字段，产品资产升级后需重新核对尺寸缩放的字段覆盖。
- 源码复核（2026-09-26）：接手时基点`3fd72b1`的1.x源码尚无单球尺寸控制；本地main随后在`499fe89`新增`PhysicsWorld.setSizeMultiplier`以及`ContextMenuController`单球尺寸滑杆和恢复原尺寸菜单。先前Q73所记「未找到单球入口」与当时基点一致。macOS关于读取其他应用资料的权限不影响工作树内这些源码的可读性，本批检索未依赖该系统权限。
- 第九检查点无冲突合入本地main的`09160f1`（内含N2内核`19bc5a0`），将N2后的原型`World.swift`同步到Package快照，保留Q73原位替换。`World2FixedScene.step`现可接每帧`ObstacleSnapshot`和显式`obstacleDiscontinuity`标志。场景按稳定窗口ID维护内核下标，消失时删除并压紧、初见或`previousFrame==nil`以及半径/层级改变时重新插入，连续移动与各边resize用`streamWindow`从已提交矩形铺到下一物理帧末；窗口关键帧最多保留2个。无物理子步时保留最新障碍快照，等下个物理步消费；暂停恢复自动重插窗口且首帧只推进一个固定子步。`Frame.windows`读回稳定ID、已提交矩形、层级、半径和关键帧数，App离屏入口也可透传障碍快照及断续标志。显示器区域仍显式拒绝；正常App循环尚未把自身`pendingObstacleDiscontinuity`和插值后障碍快照交给2.x；窗口连接失活需P3-G产品接线；Space切换等单帧大跳的识别与标志来源仍需I2a定案。
- 第十检查点依据产品接入设计2.2和N5，在Package适配文件`WorldProductReadings.swift`从已提交`World`状态独立生成读数，离屏场景初始化时设`WorldDiagnostics.none`。已加入的球窗对在x1求`E_AW`对边界顶点的势垒梯度，以负梯度单位方向给`ContactNormalSnapshot`并映射稳定窗口ID；同一顶点受多个窗口影响时取梯度模最大者、并列取较小窗口ID。延迟中的对不输出法向。`Frame.Body`还读回抓取/拖移锚点是否存在、贴住标志、净面积与面积目标之差、质量加权质心，均不依赖被关掉的段诊断。N5读数只在Package适配层新增文件，不改原型`World.swift`，避免与并行N3墙改动相撞。
- 第十一检查点在`AppDelegate.startPhysicsThread`的现有物理线程传入同一份命令、插值后障碍、断续标志、真实帧长与子步上限给`World2BackendCandidate`。只有显式参数`--world2-candidate-backend`才构造候选；默认启动仍只有1.x。候选运行时1.x继续产生唯一的渲染、存档、交互与节能快照，2.x帧只在内部供验证，不接替`WorldSnapshot`。已登记的相同资产`registerMesh`可跳过重复登记；含显示器允许区域的真实桌面帧在候选推进前停止并记录N3缺口，未知资产或未支持命令也一次性停止候选且不静默略过。`released`模式重建1.x世界时，在物理线程停下后同时重新构造显式候选。此路由是产品线程输入检查点，并非2.x产品后端切换验收。I1独立切片在`World2FixedScene`增加`setColor`、`setDecor`、`selectionChanged`的外层元数据与`Frame.Body.isSelected`读回；整批先验证，失败时帧和元数据均不提交，删除压紧后选择状态按稳定ID保持。未支持的连接、恢复存档、抓取、充放气及复杂设置继续显式拒绝。

## 产品适配清单

1. 按开发指引10.1维持`PhysicsWorld.init(settings:rng:)`和`step(realElapsed:obstacles:commands:)->WorldSnapshot`的产品契约。2.x原型的`World`当前是目标内可见、并提供多个可变方法；需由独立适配层作为唯一写入口处理命令。现有`World2ProductProbe`只服务离屏短步诊断和固定拓扑接口切片，不是后端切换器，不把它的输出交给产品渲染或存档。
2. 将`PhysicsSettings`与`AppSettings`继续映射到2.x的材料、气体、柔软度、摩擦、退避、连接、输入和性能参数。Q62旋转设置、Q65可选削减迭代设置及性能边沿现已通过探针接线。Q65休眠要等静止速度阈值和稳定接触入睡口径定案，再接`setSleepConfiguration`；其余整包设置仍未映射。
3. 将`ObstacleSnapshot`的显示器和窗口（含`previousFrame`、层级、圆角、增删）转换成2.x地面、边界与运动窗口；真实墙钟步长、`timeScale`和Q65慢动作缩放只能按一次。窗口丢失时连接保留但暂不受力，关闭/最小化解除由App命令提供。
4. 将气球出生、资产三态及SSF材料三角、存档恢复、气量、抓取和拖动、退避、连接、暂停、颜色和选择等`WorldCommand`转成2.x输入，并把2.x边界粒子、材质拉伸、结口、接触法向、气体读数、连接、层级与退避诊断转回现有`WorldSnapshot`。当前探针只证明1.x产品目录的round资产可构造并单步推进；2.x最终SSF/颈部资产及七形状尚未通过这个入口验证。`BalloonMeshBuffers`和渲染层需保持一只球只绘制一次，尤其核对换层帧。
5. 完成P3-F柔软度、P3-D2局部充盈、P3-G连接及P3-C2共享气嘴排除等独立批次后逐份合入；P3-D3原型源码已同步，但产品桥对混合介质与喷流的映射仍未完成。还须整合颈部链资产、P3-J产品项与公开API；不能把本次短门当成完整动力学或产品验收。

## 短门与结果

命令：`CLANG_MODULE_CACHE_PATH=/private/tmp/balloon-world2-clang-cache swift test --disable-sandbox --jobs 4 --scratch-path /private/tmp/balloon-world2-swiftpm --filter 'WorldConstructionSmokeTests'`。首次构建完成，烟雾测试1/1通过（构造耗时0.007s）。`scripts/dev/check-world2-snapshot.sh`核对7/7相同，`git diff --check`通过。未运行2.x原型动态门、产品演算、长时序或全量红控。

第二检查点短门：同一SwiftPM命令使用`--filter 'WorldConstructionSmokeTests' --filter 'ProductAssetBridgeTests' --filter 'World2ProductSmokeTests'`，3/3通过，原始输出见`short-tests.log`。后两门分别在新目标与App模块从`Resources/meshes/round.balloonmesh`读取同一份产品资产，构造2.x世界并推进1/240s，末次复跑各耗时0.244s与0.230s。直接运行App二进制的`--world2-bridge-smoke`在本次受限桌面会话中10s内无结果，超时退出码142；原始启动日志见`app-cli-smoke.log`（LaunchServices通知及`com.apple.hiservices-xpcservice`连接报错）。此前未设时间上限的一次尝试在约60s后中断。只能确认App模块的同一调用入口通过单测，不能声称命令行进程验证通过；日志尚不足以断定卡在App启动的哪一步。

第三检查点短门：同一SwiftPM命令复跑上述三个筛选器，5/5通过，执行用例数5，原始输出见`command-snapshot-short-tests.log`。新增用例验证产品round资产的初始外环与孔环及顶点逐项对应、暂停恢复、Q62命令、含未支持增球或非Q62设置的批次原子拒绝、静态圆角窗口的坐标与层级读取、移动窗口和显示器允许区域的显式拒绝。最初静态窗口用矩形宽高逐位比较，因`right-left`的浮点末位误差失败；改按四条边以1e-12容差比较后全过。`scripts/dev/check-world2-snapshot.sh`仍为7/7相同，`git diff --check`通过。未跑长动态、全量红控或受限桌面App命令行入口。

第四检查点短门：同一SwiftPM命令复跑三个筛选器，8/8通过，原始输出见`gas-command-short-tests.log`。新增3项用例分别核对单次充放气、目标气量过渡和命令批次失败回滚；初始快照与产品资产气嘴几何、空气气量相符。每次气量比较的是`step`后已提交摩尔数，发命令后的即时快照仍读到旧摩尔数。未运行长时序、全量红控或主线P3-D3集成门。

第五检查点：`git merge --no-ff main`无冲突，合入目标为`42b767a`，随后将原型四份发生变化的源码同步至Package目标，`check-world2-snapshot.sh`为7/7相同。Q65设置与警报的独立性、失败批次原子性由`ProductAssetBridgeTests.testOverloadSettingAndAlarmEdgesAreIndependentAndAtomic`核对；Package桥接、App设置与性能警报合计短门11/11通过，原始输出见`q65-merged-short-tests.log`。没有运行长动态或全量红控。

第五检查点后续同步：再无冲突合入主线`bad4973`，含rabbit-cookie渲染阈值修复。合入后`ProductAssetBridgeTests`7/7和`World2ProductSmokeTests`1/1通过；App模块烟雾用例补验从`PhysicsSettings`把Q65选项送到新目标初始配置，1/1通过。rabbit-cookie点名门第一次直接运行时缺受限会话的`CLANG_MODULE_CACHE_PATH`，SwiftPM清单无法写默认缓存；设置`P3J_RABBIT_COOKIE_ASSET=/private/tmp/balloon-p3j-rabbit-render-bridge/rabbit-cookie-neck-chain.balloonmesh`与`CLANG_MODULE_CACHE_PATH=/private/tmp/balloon-world2-clang-cache`，再用`swift test --disable-sandbox --jobs 4 --scratch-path /private/tmp/balloon-world2-swiftpm --filter 'RenderMeshTests'`复跑5/5通过，残留翻转数为认证允许的3。资产按主线脚本从提交`317942a`提取，尚未进入产品目录。

第六检查点短门：`CLANG_MODULE_CACHE_PATH=/private/tmp/balloon-world2-clang-cache swift test --disable-sandbox --jobs 4 --scratch-path /private/tmp/balloon-world2-swiftpm --filter 'FixedSceneFrameTests' --filter 'ProductAssetBridgeTests' --filter 'World2ProductSmokeTests'`，14/14通过，原始输出见`fixed-scene-short-tests.log`。4项新Package门覆盖跨层重叠排除且跨球接触行为零、同层近接真实接触行大于零、同层远距可加入及换层排除/恢复、真实帧长和子步上限、暂停及时间缩放、出生/删除批次原子拒绝。App门从1项增至3项，新增单帧帧长传送与多球连续两帧时间累计。没有运行长时序、全量红控或正常App帧循环的2.x切换验收。

第七检查点第一阶段短门：`FixedSceneFrameTests`5/5通过，原始输出见`fixed-step-n1-sync-short-tests.log`，新增半个1/240s子步的余量累计和超过4子步上限时整步丢弃，旧2倍速度预期改为请求2倍、实际1倍。`scripts/dev/check-world2-snapshot.sh`核对七份源码7/7一致。此阶段未运行长门或全量红控。

第七检查点第二阶段短门：`CLANG_MODULE_CACHE_PATH=/private/tmp/balloon-world2-clang-cache swift test --disable-sandbox --jobs 4 --scratch-path /private/tmp/balloon-world2-swiftpm --filter 'FixedSceneFrameTests' --filter 'ProductAssetBridgeTests' --filter 'World2ProductSmokeTests'`，17/17通过，原始输出见`n1-product-bridge-short-tests.log`。新增Package门从空世界发出3只出生命令，核对每tick最多2只、ID依次为1至3、重叠成员对延迟、移除中快照、删除中间ID后的下标压紧、幸存ID3的换层以及新球ID4；App模块门从空场景出生ID1再删除，均通过。无长动态和全量红控。

第八检查点短门：同一SwiftPM命令使用上述三个筛选器，19/19通过，原始输出见`q73-world2-short-tests.log`。新增2项Package门验证出生时全局2倍乘形状1.5倍、运行中单球2倍与4倍的几何比例、质心、每顶点速度、相对标准气量及后续设置只影响新球；同时验证错误命令整批回滚、非零子步继续可解、未提交充气量按新标准气量缩放，以及逐粒子质量分配重建。`scripts/dev/check-world2-snapshot.sh`为7/7相同，`git diff --check`通过。未跑长时序、原型动态门或全量红控。

第九检查点短门：相同三个筛选器21/21通过，原始输出见`n2-product-bridge-short-tests.log`。新增2项Package门覆盖2个既有窗口中删除第1个后ID到下标压紧、连续移动及resize、快照重排时ID不变、新窗口加入、关键帧维持2点、重复ID批次原子拒绝、零物理步暂存、显式断续及暂停恢复重新插入。第一次测试用`BoardRect`宽高逐位比较，因浮点减法末位差异失败；改按四边以1e-12容差比较后通过。`scripts/dev/check-world2-snapshot.sh`仍为7/7，`git diff --check`通过。本批未验证靠近窗口的动态接触、窗口连接失活、App正常帧循环、长门或全量红控。

第十检查点短门：相同三个筛选器22/22通过，原始输出见`n5-product-readings-short-tests.log`。新增N5门以真实round资产和近距离窗口比较诊断全开/全关：关闭时仍返回窗口ID42及向外接触法向，延迟窗口即时不返回法向，抓取锚点、贴住标志和面积残差可读；各自推进1个1/240s子步后位置、速度和产品读数逐位一致。`World2FixedScene`在诊断全关下的初始接触法向与面积残差也与直接World读数一致。没有跑长动态、全量红控或墙碰撞门。

第十一检查点短门：`CLANG_MODULE_CACHE_PATH=/private/tmp/balloon-world2-clang-cache swift test --disable-sandbox --jobs 4 --scratch-path /private/tmp/balloon-world2-swiftpm --filter 'World2BackendCandidateTests' --filter 'FixedSceneFrameTests'`共14/14通过，原始输出见`i1-app-candidate-short-tests.log`。候选短门从真实round资产与空场景经同一输入接口出生ID1，应用Q73单球尺寸、N2窗口ID73和N5面积残差/选择读数，再用显示器允许区域证明N3缺口会使候选停止且不会自行恢复；另一门以未支持的连接命令证明不会丢命令后继续运行。I1门验证颜色、图案与选择更新、未知ID命令使整批回滚，以及删除前一个气球后幸存ID20仍被选择。此处测试直接调用与App物理线程相同的候选入口，未在受限桌面会话启动完整App或核对GUI帧。首次编译输出含SwiftPM清单缓存只读警告，不影响14项测试结果。最后补上候选初始化失败的显式日志后，候选门再跑2/2通过，原始输出见`i1-candidate-final-compile.log`。

## 第十一检查点时的下一步（后续进展见下文）

继续按依赖合入2.x内核的最终组合。N1的无显示器增删命令和N2的离屏流式窗口已接通；N5当前只覆盖球窗势垒法向、抓取/贴住标志、面积残差与质量质心。N3墙完成后须补边界法向、按显示器允许区的Q22随机避窗出生、出界后删除与逐球边界碰撞；不能用重建`World`替代。当前离屏场景仍未接抓取/拖移/贴住命令，相关标志在产品门面通常为false，N5门通过直接World输入验证读数。旧`BalloonSnapshot.centroid`注释是算术中心，产品接入设计2.2要求质量加权中心；本桥明确命名为`massCentroid`，最终快照映射前需统一口径。`areaResidual`也尚无正式`BalloonSnapshot`字段。连接状态、窗口连接失活、混气及多腔输入、障碍断续标志的App来源、其余设置和完整产品快照/渲染仍未接线。当前离屏场景不能接替产品主世界；在后端覆盖率足够前，App继续保持1.x为唯一默认世界。需要在可用的桌面会话里补验App进程的离屏命令行入口。完成后同一集成提交运行相关红控、原型动态门、产品短门和需求方通知后的全量红控。

N3独立分支`codex/v2-n3-half-plane-2026-09-26`后续已到`801e9d0`，包含墙面切换事件与删除气球时的释放能量账本。第十一检查点没有合入该分支，也没有把真实桌面的显示器允许区域当作N3已完成；以下第十二检查点开始接线。本检查点新增的候选路径只用于显式开发诊断，不能作为切换或发布依据。

## 第十二检查点：N3显示器墙面进入离屏场景

隔离分支`codex/v2-n3-product-bridge-2026-09-26`从产品桥`809a86e`分出，合入N3`801e9d0`无冲突。data原型的`World.swift`与`P3ContactMath.swift`同步到现有`Sources/BalloonWorld2`快照，`scripts/dev/check-world2-snapshot.sh`核对七份源码7/7相同。`World2FixedScene`把有效显示器矩形和`PhysicsSettings.boundaryMode`映射为`WorldBoundaryScene`，启动时登记，运行时只在真实物理步的已提交边界更新；暂停或零子步时的新显示器采样保留至下次物理步。它校验显示器ID唯一、矩形有限且宽高为正，并在尚无Q22出生位置与出界删除规则时拒绝带显示器的出生或移除命令。App物理线程的受控候选仍对真实显示器帧显式停止，1.x继续给出唯一权威快照，不把这段离屏映射误认为可替换产品。

新增定向门核对两块相邻显示器的四墙延迟加入、第一次物理步后准入、`connected`模式在零子步时不提前改墙而在下一步打开屏间缝、重复显示器ID与未映射出生命令均原子拒绝。`FixedSceneFrameTests`与`World2BackendCandidateTests`合跑15/15，原始输出`n3-display-bridge-short-tests.log`。N3独立分支的内核短门9/9、RZ1至RZ4及346份补丁结构核验详见`phase3-n3-half-plane-2026-09-26/README.md`；本集成分支未重跑全量或长动态。后续串行接Q22显示器内出生、出界删除、软拖状态及显示器墙法向读数，之后才撤除App候选的显示器停用门。

## 第十三检查点：有显示器时的出界删除

在离屏场景接通`removeBalloon`的显示器路径。命令先使内核把该球标为移除中并排除屏幕墙与球球对；每次成功的物理步末，使用该球物质边界顶点的AABB检查当前已提交的显示器矩形。只要仍与任一显示器相交就保留球与移除中状态，离开全部显示器后调用`World.removeBody`并压紧ID映射。零物理步只标记，不提前删除；无显示器时仍按先前路径在下一物理步删除。新增短门覆盖标记、屏内继续保留、显示器移走后的销毁，连同原有场景与App候选短门16/16通过，输出见`n3-display-removal-short-tests.log`。没有运行长时序或全量红控。

Q22有显示器时的随机避窗出生仍未接线，App候选继续拒绝真实显示器帧。第十二检查点末段所列「出界删除」已由本检查点完成；余下出生、软拖状态、显示器墙法向和产品快照仍需继续。

## 第十四检查点：N7证书源码同步

将本地main的N7证书输出合并进隔离产品桥，原型`World.swift`与Package中的现有快照再次逐字同步，`scripts/dev/check-world2-snapshot.sh`核对七份源码7/7。`FixedSceneFrameTests`及`World2BackendCandidateTests`短门16/16通过，原始输出见`n7-merged-bridge-short-tests.log`。产品桥目前只携带不可行证书数据，尚不执行Q79待裁决的同对权重聚合、无解让位，也不接N4/F1至F4消费端。App正常循环仍使用1.x；长动态和全量红控继续等需求方通知。

## 第十五检查点：Q22有显示器时的出生位置

独立分支`codex/v2-q22-display-birth-2026-09-26`从产品桥`8c691fb`分出，补齐`World2FixedScene`的显示器出生路径。场景持有可注入且可复现的`RandomSource`，随机状态与内核、命令队列一起只在整帧成功后提交，失败不消耗随机序列；现有调用默认固定种子0，最终产品门面须传自己的种子。出生的标准气量与零速度沿用现有内核构造，新球边界顶点的算术中心移到选中的位置。位置搜索对多显示器取与1.x相同的允许区域外接矩形，只把普通层窗口视为窗口阻挡，并避开非移除中普通层现有球的物质边界包围盒：最多64次均匀随机、带随机相位的半格网格，找不到则先取第一个避窗点；完全避不开窗口时按48档网格先找零重叠，之后按「重叠面积比+16×装不下长度比」选最小损失点。窗口与显示器的当前输入采样用于本tick出生位置，显示器墙本身仍在物理步边界更新。无显示器路径仍使用原点，不额外消耗随机数。

短门：`FixedSceneFrameTests`17/17与`World2BackendCandidateTests`2/2，合计19/19，通过；原始日志`q22-display-birth-short-tests.log`。新增门覆盖同种子逐位相同的两次出生、普通层窗口避让、出生标准气量及零速度、出生后一个物理子步仍可提交、64次随机失败后半格网格找到窄角，以及没有避窗位置时的最少重叠点。`scripts/dev/check-world2-snapshot.sh`仍为7/7一致，`git diff --check`无输出。未跑长动态和全量红控，等待需求方通知。

与1.x的差异：本批保留1.x正常尺度下的出生位置搜索与无位置时的最少重叠兜底，但1.x在真的压成自交后可延迟转到窗口后层的监测路径尚未接入2.x。为防止把这个缺口误判为产品可切换，App受控候选仍拒绝真实显示器帧，1.x继续是唯一权威快照。对异常巨大的允许区域，2.x在半格网格会超过100000点时跳过该轮、直接进入有界48档兜底；正常显示器尺度不触发。后续仍需软拖状态、墙面产品法向、其余命令与完整产品快照。

集成核对：把第十五检查点与第十四检查点的N7证书同步放在同一隔离分支后，七份原型源码镜像仍7/7相同，`FixedSceneFrameTests`与`World2BackendCandidateTests`合跑19/19通过，原始输出见`q22-n7-merged-short-tests.log`。没有运行长动态或全量红控。

## 第十六检查点：软边界拖移的手势状态

离屏场景接入`dragBegin`、`dragMove`与`dragEnd`，用2.x质量加权质心锚点和按下时的光标偏移保持拖移目标。手势及目标只在成功帧提交，移除被拖气球时撤销手势；错误ID、非有限坐标和没有活动手势的移动整批拒绝。N3软边界模式现在把当前拖移球传给`World.setBoundaryScene`，下一物理步移除该球的显示器墙，松手后的下一物理步按延迟准入规则恢复。新增定向短门1/1通过，原始输出`n3-soft-drag-short-test.log`；全套组合短门留待与后续独立分支合并时复跑。抓取手势的前层临时提升、软墙排除和归还仍未接，本检查点只覆盖拖移。
## 第十七检查点：多球离屏场景的逐球气体命令

独立分支`codex/v2-world2-gas-commands-2026-09-26`从产品桥`fadea5e`分出。`World2FixedScene`把`WorldCommand.inflate`的`once`、`deflateOnce`、`toStandard`、`toMax`、`toEmpty`，以及`autoInflate`、`openNozzle`、`tieNozzle`按稳定`BalloonID`转成已有`World`单腔气体输入。验证阶段拒绝未知ID、移除中气球及光标位置输入；同一批次先移除再充气也在候选世界中拒绝，整批不提交。`Frame.Body`从已提交气体状态增加自动充气与气嘴打结读数，原有摩尔数读数继续只报告已提交量，零物理步的充气排队不会提前改变它。删除球后的下标压紧、新球出生后取新ID，都继续按逐球ID定位。

定向短门`FixedSceneFrameTests`20/20通过，原始输出`world2-gas-short-tests.log`。新增3门覆盖双球独立气量、五种模式的目标变化、气嘴开结和自动充气切换、Q24放空低于标准量1%后的自动解结、回充自动打结、删除压紧与再出生后的稳定ID、未知ID/光标输入/未支持`setGas`/移除后输入的整批原子拒绝。为检验逐球路由门，临时把`inflate(.once)`的目标下标改为0，单门出现2个预期失败，见`world2-gas-id-routing-red.log`；源码已恢复，恢复后单门通过，见`world2-gas-after-red-green.log`。没有运行长动态或全量红控，等需求方通知。

本检查点沿用单球探针的空气与气嘴注入限定；`setGas`、`setNextGas`、按住持续充放气、光标注入及其他混气入口仍显式拒绝。App正常路径继续由1.x产生唯一权威快照，真实显示器的2.x受控候选门仍未撤除；本离屏命令覆盖不构成产品切换依据。

集成核对：把第十六检查点的软边界拖移和第十七检查点的逐球气体命令合并后，七份原型源码镜像7/7相同；`FixedSceneFrameTests`21/21、`World2BackendCandidateTests`2/2，合计23/23通过，原始输出`q22-n7-drag-gas-merged-short-tests.log`。只核对了本次受影响的短门，长动态和全量红控仍待需求方通知。

## 第十八检查点：N3显示器墙的产品接触法向

`WorldProductReadings`现在对已准入的显示器半平面墙求物质边界顶点上的势垒梯度，并与窗口接触一样按梯度模选出每个顶点最强的外法向。显示器墙输出的`ContactNormalSnapshot.windowID`为`nil`，符合原产品快照对边界接触的约定；与窗口梯度完全相等时保留窗口，多个墙相等时保留先登记者。延迟准入的墙不输出法向；读数直接由已提交World状态计算，不依赖段诊断。新增真实round资产门先确认场景初始墙处于延迟准入且法向为空，再推进1个1/240s物理步确认法向指向显示器内部，同时对照诊断开启/关闭的直接World在步前与步后给出相同状态及读数。定向短门1/1通过，原始输出`n3-wall-readings-short-test.log`。本批不改七份原型源码；App受控候选的真实显示器停用门仍保留，原因是出生后的真实自交转层监测及其它产品覆盖尚缺。未跑长动态或全量红控。
## 第十九检查点：IF-3按住持续充放气

独立分支`codex/v2-held-gas-2026-09-26`从产品桥`ec6dd86`分出。`World2FixedScene`把`inflateHoldBegin/Set/End`映射到已有的2.x单腔`World.gasHold`，按稳定`BalloonID`只持有一个活动手势；重新按住另一球会清掉前一球，按住期间`Set`切换充放气方向，松手和移除当前球会清掉手势。无活动手势时的`Set/End`沿用1.x的无操作口径。气量由内核按已推进的物理时间和每0.5s一次单次气量的速率计算，零步、暂停以及因子步上限丢弃的时间均不提前增加气量；命令与物理帧继续只在成功时一并提交。未知或移除中ID、光标注入显式拒绝，失败批次不改已有手势。`Frame.Body.totalMoles`仍只报告已提交气量。

新增两项定向门：双球独立气量及速率、换方向与换球、松手、暂停、子步上限、未知ID与光标拒绝、同批移除后按住拒绝、已有手势在失败批次后继续，以及移除时结束手势。首次只跑新增两门为2/2，原始输出`held-gas-short-tests.log`；补齐暂停及子步上限后，与受影响的场景和App候选短门合跑`FixedSceneFrameTests`23/23、`World2BackendCandidateTests`2/2，合计25/25，原始输出`held-gas-combined-short-tests.log`。七份原型源码镜像7/7一致；本批未修改原型内核，没有跑长动态或全量红控，等待需求方通知。光标注入、混气及App正常路径切换仍未接入。

集成核对：与第十八检查点的显示器墙产品法向合并后，`FixedSceneFrameTests`23/23、`World2BackendCandidateTests`2/2、`WorldProductWallReadingsTests`1/1，合计26/26通过，原始输出`n3-wall-held-gas-merged-short-tests.log`；七份原型源码镜像7/7一致。App真实显示器候选门、长动态和全量红控仍按上述缺口及需求方通知处理。

## 第二十检查点：窗口位置突变标记送到2.x候选

产品物理线程原已有`pendingObstacleDiscontinuity`并把它交给2.x候选，但Space切换与屏幕重排没有设置此标记。现在Space切换在同一把锁下立即标记，屏幕重排仅在`pointsPerMeter`或显示器允许区域实际变化时标记；已有的显示相关设置变更和渲染重建路径也补上「下一份追踪快照」标记。因为系统事件可能早于新的窗口表，单次立即标记有被旧快照消费的风险，所以同时记下事件的单调时钟时间；只有`WindowTracker`从该时刻之后开始的新查询回报时，才再次标记一次。物理线程会重置窗口插值器，2.x离屏场景收到同一标记后按N2规则重新插入窗口，避免把跨Space或跨比例的跳位当作一个物理步的扫掠。App模块编译及`WindowFrameInterpolationTests`10/10、`World2BackendCandidateTests`2/2合计12/12通过，原始日志`i2a-obstacle-reset-short-tests.log`。没有在真实桌面触发Space或显示器切换，也未撤App真实显示器候选门；长测试继续等需求方通知。

受控候选遇到真实显示器帧时，停用原因已从过时的「N3显示器边界未映射」改为当前实际缺口「出生后真实自交的后层恢复未映射」；相应候选短门2/2通过，见`i1-candidate-display-reason-short-tests.log`。这只修正诊断文字，真实显示器停用门仍保留。
## 第二十一检查点：逐球内容物种类与新球默认气体

独立分支`codex/v2-gas-species-bridge-2026-09-26`从产品桥`d8848fd`分出。`World2FixedScene`把`setGas(id:species:)`按稳定`BalloonID`映射到P3-E1内核的等摩尔替换；已排的该球气量斜坡由内核丢弃，物种和摩尔质量在零物理步的已提交帧中可读，变质量更新发生在下一物理段。`setNextGas`映射到内核的后续登记物种，因此与同批出生一起使用时新球取选定物种，既有球不变。`Frame.Body`增加稳定`gasSpeciesID`和`gasMolarMass`读数。错误ID、移除中球、未登记物种及Q77排除的液体水内容物显式拒绝，整个失败批次不改球、默认气体或tick。

自定义气体和摩尔质量覆盖从本场景的`PhysicsSettings`解析，不依赖1.x进程全局注册表；自定义条目的空名、重名、非法摩尔质量按1.x注册规则跳过，摩尔质量覆盖仅在有限正值时生效。旧单球`World2ProductProbe`仍沿用原校验；只为多球场景开放这两项设置。首次定向两门因该旧校验拒绝设置而失败，原始输出`gas-species-initial-fail.log`；修正后定向2/2通过，见`gas-species-short-tests.log`。再合跑`FixedSceneFrameTests`25/25、`ProductAssetBridgeTests`7/7、`World2BackendCandidateTests`2/2、`World2ProductSmokeTests`4/4，共38/38，见`gas-species-combined-short-tests.log`。七份原型源码镜像7/7一致，本批未改原型内核；长动态和全量红控等需求方通知。

当前限制：P3-E1内核为每球单一内容物种类，`setNextGas`只决定以后`registerGas`的种类。1.x还把`setNextGas`用于既有球后续充气，可在同球内形成混气；2.x这条行为仍缺，不能把本检查点当成完整的1.x换气语义。运行期`applySettings`尚不接受自定义气体目录或摩尔质量覆盖的更改，App正式路径仍使用1.x。

集成审查修复：多球场景构造时先按当前设置解析空气并设为内核的默认后续登记物种，再登记初始气球。否则设置中的空气摩尔质量覆盖只影响以后显式换气或新球，不影响初始球；新增断言以0.031kg/mol的空气覆盖钉住两只初始球。与第十八至二十检查点合并后，`FixedSceneFrameTests`25/25、`ProductAssetBridgeTests`7/7、`World2BackendCandidateTests`2/2、`World2ProductSmokeTests`4/4、`WorldProductWallReadingsTests`1/1，合计39/39通过，原始输出`gas-species-wall-merged-short-tests.log`。长动态、全量红控及真实桌面验收仍等需求方通知。

需求方追加口径：2.0.0必须允许同一只气球混合多种气体，`setNextGas`选中的气体也要用于既有气球的后续充气。气体与液体共存是2.x后续必需能力，液体水只从2.0.0首版范围移出。本检查点的逐球单物种桥接仅为可回退的中间状态，不满足2.0.0混气验收；后续需要在内核气体账本与产品桥接两层补齐，并保留未来液体内容物的扩展路径。

## 第二十二检查点：单球多气体混合账本与产品帧

按Q80为每个单腔气体状态增加逐物种摩尔数账本，压力与充盈仍读取总摩尔数，内容物质量、喷口气体密度与喷流质量读取混合平均摩尔质量。`setGas`把已有混合物等摩尔替换为单一物种并取消该球待执行的斜坡；`setNextGas`既控制以后出生的气球，也控制已有球随后发出的单次、目标和按住充气。正向斜坡在发命令时记下物种，不会被之后的`setNextGas`改色；自动充气沿用1.x在开启时记住物种的行为。放气与漏气按当时混合比例扣减，带有不同物种的重叠斜坡按命令顺序记账；Q73物理尺寸调整同比放大各物种份额和未完成斜坡。液体体积仍是独立字段，液体命令继续按Q77拒绝；此处没有实现后续气液共存。

`World2FixedScene.Frame.Body`保留原主物种ID与混合平均摩尔质量读数，另增加逐物种的`gasComposition`，每项给ID和摩尔数。新短门核对已存在球先充氦再充氢、排队气体不随下一次换气改变、混合平均摩尔质量、按比例放气、按住充气在下一帧读取新选择，以及Q73尺寸替换后排队氦气仍按氦气提交。组合短门`FixedSceneFrameTests`27/27、`ProductAssetBridgeTests`7/7、`World2BackendCandidateTests`2/2、`World2ProductSmokeTests`4/4、`WorldProductWallReadingsTests`1/1，合计41/41通过，最终原始输出`gas-mixture-short-tests.log`；前两次迭代的通过日志分别留在`gas-mixture-early-short-tests.log`和`gas-mixture-second-short-tests.log`。七份原型源码镜像7/7，`git diff --check`通过。长动态、全量红控、真实桌面混气与最终产品快照映射仍待需求方通知及后续P3-J集成，本检查点不等于2.0.0发布验收。

## 第二十三检查点：Q79证书选择器源码镜像

把main决策301的N7证书球窗权重相加选择器同步进本隔离产品桥的data原型与`Sources/BalloonWorld2/World.swift`。七份源码镜像检查7/7一致。`WorldConstructionSmokeTests`包级短门1/1通过，原始输出`q79-package-short-test-retry.log`；第一次`q79-package-short-test.log`在编译前因默认Clang模块缓存位于沙盒外而失败，重试把模块缓存定向到`/private/tmp`。选择器在data原型上的5/5短门及1/1相加变异证据见`phase3-n7-seed-certificate-2026-09-26/math/q79-*`。本批只同步可调用算法，`World2FixedScene`尚未按最大挤压100和退避关闭的条件消费它或自动延迟加入窗口对；完整动态与长红控仍待通知。
