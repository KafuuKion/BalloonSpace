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

## 第二十四检查点：Q79产品失败建议

`World2FixedScene.step`在`seedInfeasible`失败时读取N7证书、最后失败事件、下一设置及本帧的稳定气球和窗口ID。`World2SeedDeferralPolicy`仅在`maxSqueezeSlider==100`且前后退避均关闭时给出建议。NNLS证书只保留真实窗口的约束行，同一球窗对的正权重由第23检查点的选择器相加，权重相同时按稳定气球ID、窗口ID选择；证书只涉及球球、地面、屏幕墙或静态障碍时不让位。零范数或缺证书时，只在最后失败事件本身涉及真实窗口时返回它，不伪造NNLS权重。失败错误附上明确标为`unapplied window deferral candidate`的诊断，World、帧和配对状态保持原有失败即不提交口径。

新短门`SeedDeferralPolicyTests`5/5通过，覆盖相加胜过另一对的单行权重、最后事件为球球仍选证书窗口、稳定ID并列、最大挤压与两种退避开关、零范数和缺证书退路、无窗口支持及静态障碍排除。初次与变异恢复后的原始输出分别见`q79-product-policy-short-tests.log`和`q79-product-policy-final-green.log`。定向变异脚本`run-q79-policy-red.py`暂时把最大挤压条件从`==100`改为`!=100`，`testOnlyExactSettingAndSeedFailureAllowSuggestion`按预期在`XCTAssertNil`失败，原始输出`q79-product-policy-red-max-squeeze.log`；脚本在`finally`恢复源码。七份内核源码未改动，`scripts/dev/check-world2-snapshot.sh`核对7/7。没有运行长动态或全量红控。

**未接线的部分**：当前World尚无按失败岛提交及主动把已加入球窗对转为延迟加入的N4/F1至F4产品失败链。因此本检查点只消费证书并记录建议，不会自动延迟加入窗口对，也不把一次失败当成功。完成N4和失败链后需在失败段起点应用选择，重试该段，验证不计失败、不改层、接触与能量账本及冻结现场。不能把上述5/5短门当作「无解让位」动态验收。

## 第二十五检查点：Q79单对自动延迟加入的隔离入口

在World里增加`queueWindowDeferral(body:window:until:)`，只接受已加入的真实窗口对。命令在提交前不改配对状态；成功段起点把`admitted`转为`deferred`，接触势能释放和可选的窗口分离势能加入段账本，记录配对事件，并在本次事务帧内暂缓重新加入。失败段仍沿用World的试算回滚。移除球或窗口时队列索引同步压缩；过期后下一段按原有严格合法判据决定是否重新加入。data原型的`World.swift`与Package快照已逐字同步，七份镜像检查7/7。

产品桥增加单对重试入口。先用原配置求解；若Q79条件满足且帧起点的该对确实已加入，就从帧前World复制本次命令与窗口轨迹，暂缓选中球窗对，在同一物理时长内完整重算一次。重算成功才提交World及帧；失败则还原帧前World，包括气量、随机数、输入与配对事件队列，并照常抛出失败。最多让位一对。`World2FixedScene`构造参数`automaticSeedDeferralEnabled`默认`false`，App正常路径未启用；未显式启用时仍仅报告第24检查点的未执行建议。

动态短门使用真实`KinematicWindow`而非静态障碍：两个相向窗口把薄条夹到N7的`seedInfeasible`，原始失败不改变状态；启用单对重算后通过World接受检查，所选对为`deferred`、`admitted→deferred`势能释放为负且恰好一次进入段账本、层不变。四个相向窗口的反例在只让位一对后仍不可行，确认失败后时间、位置、速度、气量、输入时钟、配对状态、配对事件、退避随机数及事件全部回到帧前。另造冻结证书中`edgeOwner=Int.min`的显示器软墙行，证书选择和最后事件退路均不得把它当窗口。定向变异把启用条件改为取反，真实双窗口门的`XCTAssertTrue`按预期变红；脚本`run-q79-retry-red.py`在`finally`恢复源码。最终将Q79新门与原有`FixedSceneFrameTests`合跑36/36，原始输出`q79-retry-final-green.log`，变异输出`q79-retry-red-disabled-gate.log`。改动World后还复跑原型W16/W25/N7a/N7b/N7c合计5/5及W35窗口延迟加入1/1，原始输出`q79-world-legacy-short.log`和`q79-world-w35-short.log`。迭代短门输出还留在`q79-retry-initial-short.log`、`q79-retry-three-short.log`、`q79-retry-combined-short.log`。未运行长动态或全量红控。

**与接入设计§3.4的差异和下一步**：本隔离入口在帧前重算，选中对从该帧第一段暂缓加入；正式设计要求在证书对应的失败段起点让位。当前没有N4逐岛提交、F1加深拆分、F2冻结、F3合法性重建和F4持续失败重建，单对重算仍失败时直接抛错，其他岛也不会独立提交。短门薄条是几何反例，并非七种产品气球的可见交叠或长期稳定性验收。后续应把已证实的World状态转换接进N4的失败段重试，补齐F1至F4、动态持续窗口场景及能量红控，再决定是否打开产品默认开关。

## 第二十六检查点：Q79在证书对应的失败段起点重试

对照接入设计§2.3和§3.2至§3.4后，当前完整合同与实现边界如下。N4要求先按x0和惯性目标y预分组，按组seed及盒相交重分组，逐岛求解和接受，成功路径与冻结岛x0盒复核，必要时把冻结岛作为静态接触重解成功岛，最后按最小body下标逐岛提交并分岛记账。F1要求三层后只对失败岛加深到六层，且每帧额外段数最多64。F2要求失败岛一段内x1=x0且v1=0，输入与障碍照常推进并记`heldKineticLoss`。F3要求下一段起点不再严格合法的对转`deferred`，合法后再准入。F4要求按失败事件或N7证书点名body，连续24个冻结段后参考几何刚体对齐重建，速度清零、全部对延迟加入并记`recoveryEnergy`，每段最多一只。Q79须在`seedInfeasible`且证书支持真实窗口、最大挤压100、前后退避均关闭时，在F1之前按同对权重相加选一对；零范数和缺证书按最后失败事件回退；不计作最终失败、不换层。

本检查点只完成Q79的精确段级入口与消费端。`World.step`接受一个默认不启用的`onSeedInfeasible`回调，三层拆分仍失败时，把该最短失败段的N7冻结现场交给产品选择器。选中已加入的真实球窗对后，只在该段起点排队让位并用相同h重试此段；此前已经提交的段不重算，切换与势能释放只随成功重试段提交。重试失败时还原World的队列、输入、随机数和事件状态，再返回原失败；产品帧若最终失败仍完整回滚到帧前World。一个产品帧最多选一对，启用开关仍默认`false`，App正常路径未打开。

新增真实动态夹具让两个窗口第一物理段静止、第二段相向挤压。第一段成功且保留，第二段原本因N7证书失败；启用后`admitted→deferred`转移时刻大于等于第一段终点，不发生帧前让位，整帧成功。原有四窗口反例继续核对失败整帧回滚，显示器软墙证书继续不得误作窗口。`SeedDeferralRetryTests`和`FixedSceneFrameTests`合计37/37通过，最终输出`q79-segment-final-green.log`；W16/W25/N7a/N7b/N7c为5/5，W35为1/1，输出`q79-segment-world-legacy.log`、`q79-segment-world-w35.log`。定向变异脚本`run-q79-segment-red.py`关闭失败段消费后，后一段真实窗口门按预期变红并自动恢复源码，输出`q79-segment-red-no-consumer.log`；原有`run-q79-retry-red.py`也已按新入口更新，启用条件取反后原真实窗口门变红，输出`q79-retry-red-disabled-gate.log`。七份源码镜像7/7一致。未运行全量或长动态。

**尚缺的发布阻塞**：N4全套分岛seed、接受、冻结岛复核和逐岛账本尚未实现；F1六层及64段预算、F2逐岛冻结与动能账、F3冻结后的非法对延迟、F4按body连续计数和重建均尚未实现。当前Q79回调只在原有三层拆分末端触发，且产品一个帧仍要求所有段成功；一个非Q79失败仍使帧抛错。上述37门不证明其它岛可独立前进，也不证明2.0.0连续窗口拖移的可见观感。下一步先按N4合同重构按岛seed和接受，特别建立「运动球接近冻结球」夹具及去掉冻结盒复核的红控，再落F1至F4。此入口保持关闭，直到真实动态和回滚门覆盖上述链路。

## 第二十七检查点：显式启用的F1加深拆分预算

`World.step`新增`productExtraSegmentBudget`，默认0，最多64。原有data路径的三层拆分及红控不变；仅显式传入预算且配置仍为三层时，在Q79失败段重试之后，把失败段继续对半拆到最多六层。每次多拆出两个子段，先从本帧余额扣2，再尝试任一子段，所以一个帧不会在先成功的子段之后越过预算。`WorldStepResult.productExtraSegments`报告实际预留的额外尝试数。产品离屏场景的Q79实验开关显式启用时传入64；该实验开关构造默认仍为`false`，App未传`true`。目前F1仍以整个World为求解与拆分单位，尚未达到设计要求的「仅失败岛加深」，不能作为正式F1验收。

四真实窗口的定向夹具对照默认三层、预算2及预算64：默认止于三层且额外数0，预算2止于四层且额外数2，预算64可到六层，所有失败段的World停在各自冻结现场时间与位置；先前已成功的子段允许提交，这是data原有事务口径。`SeedDeferralRetryTests`5/5通过，原始输出`f1-product-retry-initial.log`；变异把扩展条件翻转后，深度断言变红，脚本`run-f1-budget-red.py`恢复源码，输出`f1-budget-red-no-deepening.log`。原型W16/W25/N7a/N7b/N7c为5/5、W35为1/1，输出`f1-world-legacy.log`和`f1-world-w35.log`；七份源码镜像7/7一致。第一次测试中的两个断言曾错误假定World整步失败必保持时间0；data合同允许此前已成功的子段提交，修正为核对World时间与位置等于最终冻结现场，初始失败和修复输出分别保留`f1-budget-initial.log`与`f1-budget-green.log`。

**继续阻塞默认启用**：N4预分组、按岛seed/接受、冻结岛与成功岛路径盒复核及静态接触重解均未接；F2、F3、F4未接。没有N4时本批F1只提供有界诊断与段级求解基础，不能保证一个岛失败时其它岛继续推进，也不能让非Q79失败帧成功。下一步以N4的分岛冻结盒复核为优先，不以本批短门替代连续动态验收。

## 第二十八检查点：N4预分组、按组seed与按岛接受接口

在默认关闭的`WorldConfiguration.productIslandSeed`路径加入N4准备层。起始分组只依据已提交x0与惯性目标y的外扩包围盒，不依赖尚未得到的seed；每组单独运行原有CCD和NNLS投影并保存每组结果，即使先序组失败也计算后续组。成功seed的x0、y、z盒若跨组相遇，按最小body下标的确定顺序合并首对并重算，至多合并原岛数减一次。证书中的owner继续指向全World的稳定body和外部几何下标。实验路径由`World2FixedScene`的`automaticSeedDeferralEnabled`构造参数控制，缺省`false`；App未启用。

`endStateViolation`、`pathViolation`与`acceptance`新增可选body下标集合；在实验路径的求解后逐岛调用接受检查，随后仍调用整世界接受作为最终提交门。这样可检查单岛几何，却不会把暂缺的盒分离认证误当成部分提交许可。两个远隔的薄条夹具确认第一岛的真实窗口seed证书为不可行时，第二岛仍得到可行seed；把远处第二岛的材料三角压坏时，第一岛的接受检查仍通过，而第二岛和整世界按`invalidTopology`拒绝。Q79在分组seed下仍选真实窗口并成功让位。`SeedDeferralRetryTests`与`FixedSceneFrameTests`合计41/41通过，输出`n4-prep-combined-green.log`；原型W16/W25/N7a/N7b/N7c为5/5、W35为1/1，输出`n4-prep-world-legacy.log`和`n4-prep-world-w35.log`。定向变异分别跳过第二岛seed及把单岛接受退回全局检查，两门按预期变红，脚本`run-n4-prep-red.py`恢复源码，输出`n4-seed-red-skip-second.log`与`n4-acceptance-red-global-check.log`；七份源码镜像7/7一致。未跑全量红控或长动态。

**N4仍未完成**：现有`solveSegment`在首个岛失败时仍返回，`advanceSegment`也仍只在全部岛通过后提交全世界。本检查点没有成功岛路径盒与失败岛x0盒复核、把失败岛作为静态几何重解成功岛、逐岛提交与分岛账本，因而不能让其它岛在一个岛失败时前进。F1仍是整个World的有界深拆；F2冻结、F3失合法延迟、F4连续失败重建未实现。下一步应让求解返回所有岛的成功/失败与路径盒，用冻结岛x0盒复核并建立「运动球接近冻结球」夹具及移除复核的红控；完成安全的段级部分提交后再接F2至F4。自动入口继续默认关闭。

## 第二十九检查点：N4部分求解结果与冻结岛盒复核

实验分支的`solveSegment`遇到某岛Newton失败后继续求完其余岛，返回失败岛列表、成功岛候选位置和成功岛路径盒。`WorldFrozenSegment`保留这些候选与复核结果，明确标为未提交。新增`frozenIslandOverlaps`逐个对照成功岛路径盒与失败岛的x0盒，外扩原有接触激活距离并尊重同层接触过滤；结果按岛最小body下标顺序稳定列出。盒相遇表示成功岛不能独立提交，后续必须把失败岛作为本段静态几何重解该成功岛。当前仍返回原失败，未把候选写成World状态，也未把盒不相遇直接当作完整部分提交许可。

定向门用可复现的岛失败注入，让左侧薄条岛返回`stalled`，右侧远隔岛仍完成Newton并保留候选；两者路径盒分离时复核为空。另用右侧移动路径盒接近左侧冻结x0盒的反例确认复核点名这对岛，去掉复核条件的变异使该断言变红。`SeedDeferralRetryTests`9/9通过，输出`n4-partial-combined-green.log`；原型W16/W25/N7a/N7b/N7c为5/5、W35为1/1，输出`n4-partial-world-legacy.log`和`n4-partial-world-w35.log`；红控脚本`run-n4-box-red.py`恢复源码，输出`n4-frozen-box-red-no-recheck.log`；七份镜像7/7一致。测试第一次误把已收敛的右侧坐标变化约8e-20米当作必须逐位不变，现改为位移小于1e-12米，初始与修复输出分别留在`n4-partial-initial.log`、`n4-partial-green.log`。未跑全量红控。

**下一步的明确门**：本批只检测到盒相遇，没有把冻结岛作为静态接触送入成功岛的seed、CCD和Newton，成功岛之间的路径盒在失败场景下也尚未合并重解。按岛接受接口虽已在前一检查点接入，但最终仍是整世界成功才提交；F2逐岛冻结和`heldKineticLoss`、F3失合法转延迟、F4按body计数重建也未接。要完成N4，需先使成功岛相遇时合并重解、成功岛遇冻结岛时走静态接触重解或冻结，之后按岛顺序与分岛账本提交；届时再让Q79实验默认开关进入真实产品候选验收。

## 第三十检查点：冻结岛作为静态球球接触重解移动岛

`resolveMovingIslandAgainstFrozen`在独立的World试算副本里把冻结岛粒子逆质量置零，屏蔽冻结岛自身与外部几何、地面、屏幕墙和其它冻结岛的接触，同时保留移动岛与冻结岛的已加入球球接触。移动岛和冻结岛进入同一个局部布局，依次重新运行seed、Newton与限定这组body的路径接受检查；任一步失败就返回nil，要求调用方冻结移动岛，原World和输入、随机数、事件队列不改变。成功后只取移动岛候选，冻结岛仍留在x0。`solveSegment`的失败岛分支现在对盒相遇的成功岛调用此重解；它若通过，记录`staticContactRechecks`并更新移动岛候选路径盒；若失败，把该移动岛也归为冻结岛，并再次复核剩余成功岛。新增冻结岛后可以重做先前成功岛的静态接触，整段静态重解尝试上限64，超过则保留未认证盒重叠且仍不提交。

真实薄条门让右侧气球的抓取点朝左侧冻结气球移动。右侧单独求解时最左点到0.005000197米，穿过左侧气球的右边界0.01米；固定左侧粒子重解后，右侧最左点为0.010000000105米，仍在边界外，并通过seed、Newton和接受检查。失败岛注入后的完整部分求解也记录一次静态接触重解，候选保持在边界外，未认证盒重叠数为0。`SeedDeferralRetryTests.testN4*`5/5通过，输出`n4-static-final-green.log`；原型W16/W25/N7a/N7b/N7c为5/5、W35为1/1，输出`n4-static-world-legacy.log`和`n4-static-world-w35.log`。把冻结岛逆质量置零删掉的定向变异使移动岛重解门变红，脚本`run-n4-static-red.py`自动恢复源码，输出`n4-static-red-moving-frozen.log`。初次过强抓取在64次Newton后不收敛，改用较弱但仍会越界的抓取，过程证据见`n4-static-resolve-initial.log`、`n4-static-resolve-diagnose.log`、`n4-static-resolve-weak-grab.log`、`n4-static-integration-initial.log`和`n4-static-integration-green.log`。七份源码镜像7/7一致，未跑全量红控。

**仍禁止部分提交**：成功岛彼此靠近时的合并重解还缺；冻结岛的动能损失与逐岛账本尚未闭合；F3与F4未实现。当前静态重解及候选只写在失败诊断中，World仍返回失败而不提交。产品构造中的`automaticSeedDeferralEnabled`默认false，App没有打开该开关；即使显式打开，非Q79的失败仍会回滚整帧。下一步先处理成功岛间路径盒合并并建立重叠红控，再验证分岛能量账，最后才允许F2段级部分提交。

## 第三十一检查点：失败段中的成功岛路径合并

`solveSegment`在已有失败岛时，仍逐对比较成功岛的Newton路径盒。两个成功岛的路径盒在已加入的球球对上相遇，就按最小body下标合并，标记旧解被取代，在同一段起点重解合并岛；合并后的岛若失败，会进入冻结集合，后续仍走冻结岛静态接触复核。合并次数每次使岛数减一，上限仍为初始岛数减一。之前的冻结岛静态重解仅证明局部几何合法，当前这一步补上成功岛彼此相遇的认证，但两者仍不构成可提交许可：按岛接受、独立能量账本以及冻结后的配对合法性还有待完整闭合。

真实三薄条夹具让第0岛确定性失败，右侧第1岛受抓取向第2岛移动。初始盒分离，成功轨迹盒相遇后合并为`[1,2]`重解。`SeedDeferralRetryTests.testN4*`6/6通过，输出`n4-merge-final-green.log`；把失败岛分支里的成功岛合并判断临时关闭，`testN4FailedIslandDoesNotSuppressSuccessfulPathMerge`按预期变红，随后已恢复源码。七份World快照检查7/7一致。未跑长测试或全量红控。

**下一步**：当前部分结果仍只进入失败现场，不进入World状态。需要先把成功岛与冻结岛的账本按岛分行、确认动能损失和输入势能切换只记一次，再建立F2逐岛冻结的可提交门；F3的下一段起点失合法转延迟加入和F4连续失败重建仍缺。产品自动选项继续默认关闭。

## 第三十二检查点：显式实验段级部分提交与逐岛动能行

新增独立的`WorldConfiguration.productIslandCommit`，默认`false`，产品桥和App都不打开。它只供N4/F2直接验证：分组seed即使某岛失败，也保留其余岛的seed候选；失败岛以x0进入求解，成功岛继续Newton。求解后只有成功岛彼此路径合并完、成功岛与冻结岛的静态接触重解完、没有未认证盒重叠，并且所有岛及整段的接受检查都通过，才把成功岛的候选和冻结岛的x0一起提交；任一门失败仍按原事务回滚。冻结岛提交x1=x0、v1=0，输入和外部几何推进到段末。`WorldSegmentDiagnostic`新增`frozenIslands`、按最小body顺序排列的`islandKinetic`（段前与段后动能）及`heldKineticLoss`，后者逐冻结岛取段前动能后求和。它们只在实验部分提交上计算，常规路径不多做逐岛动能计算。

真实双岛夹具给第0岛上沿粒子-10m/s的速度，分组seed以`seedBudgetExhausted`失败，第1岛以0.2m/s向右运动。默认开关关闭时单段失败且World时间与位置不动；显式打开后同一段提交，第0岛位置逐点等于x0且速度全零，第1岛位移为正。逐岛动能before、after之和分别与直接按段前和段后全部粒子计算相等，`heldKineticLoss`等于冻结岛段前动能，成功岛该行损失为零。`SeedDeferralRetryTests.testN4*`7/7通过，最终输出`n4-segment-freeze-final-green.log`；原型W16/W25/N7a/N7b/N7c为5/5，W35为1/1，输出`n4-segment-freeze-world-short.log`与`n4-segment-freeze-w35.log`。把实验部分提交条件临时置为false后，同一门按预期因未提交变红，输出`n4-segment-freeze-red-disabled.log`，源码已恢复。迭代夹具与输出保留在`n4-segment-freeze-preliminary.log`、`n4-partial-speed10.log`、`n4-partial-final-green.log`和`n4-segment-freeze-gate.log`。七份World快照检查7/7一致，未运行全量红控。

**本检查点的界限**：动能行已闭合，完整的分岛势能、输入功与耗散账本还没有逐岛闭合；当前全局账本仍随一个实验段整体计算。冻结岛与移动窗口在段末可能使已加入对失去合法性，此时整段接受检查拒绝提交，F3尚未接入；F4连续失败计数与重建也未接。`productIslandCommit`只能作为隔离实验，不用于产品自动路径；它和Q79选择器同时打开时尚未裁定让位与F2的先后执行，产品桥并未同时启用。下一步补全逐岛能量账与F3、F4门，再评估自动入口。

## 第三十三检查点：冻结窗口穿透与既有已加入对的F3安全反例

保持接入设计的F3时序，不提前把已加入球窗对转为延迟。当前实验性F2段若冻结球与窗口的整个路径或段末几何不合法，原有逐岛及整段接受检查拒绝该段，World整体回滚。新增`invalidAdmittedWindows`只扫描真实窗口，不把静态折线或显示器软墙当窗口；在`productIslandCommit`路径的段起点，它先检查既有已加入球窗对是否仍严格合法。若不合法，在任何配对转移和`-E_pair(x0)`记账之前返回`infeasibleStart`及稳定的球、窗口本地下标，World不变。这条是安全拒绝路径，不是F3自动延迟加入。

两种时序已用真实`KinematicWindow`固定。第一种是冻结段内窗口从球左侧移到球体内部：段初配对合法且已加入，段末若冻结则配对不合法、`pairBlock.energy`为nil；实验段拒绝提交，时间、位置和配对状态保持段初。把该非法段末视作下一段起点时，`invalidAdmittedWindows`点名第0球与第0窗口，说明无法从该状态计算有限的势能释放。第二种是窗口从球左侧整段穿到右侧：段初、段末配对都合法，但保持球x0的路径CCD发现相交，实验段仍拒绝提交并回滚。定向门`testN4FrozenWindowIngressCannotUseAnInfiniteNextStartRelease`通过，输出`f3-frozen-window-two-timings.log`；N4受影响短门8/8通过，输出`f3-conservative-n4-green.log`，首次较窄的段末挤入门见`f3-frozen-window-ingress.log`。七份World快照保持一致。未运行全量红控。

**F3仍未实现，关键场景被拒绝**：已加入窗口确实扫进冻结球时，产品要求下一段转延迟，但当前F2无法提交该段，所以不会产生下一段非法x0。若强行让它提交，窗口接触势能和穿越路径外功没有有限账值；缓存上个合法势能也不能使经过奇点的路径外功闭合。需要先确定一个既保持有限账本又满足F3时序的规则，才可让这类段推进。产品自动入口继续关闭；下一检查点处理其余分岛势能、输入、耗散账及F4失败归责。

## 第三十四检查点：F4连续冻结的事件归责

在`World`试算状态中加入逐body的连续冻结失败计数，出生时补零、移除时同步移位，随成功段原子提交。实验性部分提交的失败岛才计数；优先使用该岛N7不可行证书点名的body，证书缺失时取最后失败事件点名的body，两者都没有时给该失败岛全体body计数。非冻结body和后续成功段的计数清零。`WorldSegmentDiagnostic`记录本段被计数的body与全部body的提交后计数，默认World路径仍无冻结计数。这里只落实F4的连续归责前半段，不达到24段时重建几何，也没有`recoveryEnergy`。

真实双岛部分提交门中第0岛失败、第1岛前进，诊断与World计数均为`[1,0]`，下一合法成功段恢复`[0,0]`。另用合成N7证书和最后事件分别指向同一失败岛内不同body，验证优先计证书body；缺证书取事件；两者均无则计整座岛；没有失败岛不计数。`SeedDeferralRetryTests`15/15通过，输出`f4-attribution-initial.log`。把证书参与body临时忽略时，归责门从期望`[1]`变成`[0]`而变红，输出`f4-attribution-red-ignore-certificate.log`；恢复源码后的定向门通过，输出`f4-attribution-final-green.log`。七份World快照检查一致。未跑全量红控。

**下一步**：K=24的选择还要求并列时按材料应变能密度排序、按当前气量的参考几何刚体对齐重建、速度清零、全部对延迟加入及`recoveryEnergy`，这些尚未实现。分岛的完整势能、输入与耗散账也仍缺，故不能打开产品自动入口。

## 第三十五检查点：实验性部分提交的逐岛核心账行

仅在`productIslandCommit`显式启用且发生部分提交、账本诊断启用时，`WorldSegmentDiagnostic.islandEnergy`按求解岛输出储能起末、窗口终点外功与路径外功、空气拖曳、材料耗散、局部气量输入功、抓取输入功。储能按最小body顺序逐步扩大集合，用相邻前缀差分把跨岛接触势能恰好分配一次；拖曳与材料耗散从同一个全世界装配结果按body自由度分行；窗口路径若走经seed的折线，逐岛和全局使用同一条外部运动段。此处的储能行是在试算状态的输入参数下对x0、x1量测，尚不是包含所有开关势能的完整逐岛能量守恒式。

真实双岛部分提交门核对逐岛储能、终点外功、路径外功、拖曳、材料耗散、抓取和局部气量输入行的和与相应全局行一致；真实移动窗口使路径外功非零，冻结岛窗口功为零；独立抓取夹具使第1岛抓取功为非零、第0岛为零。受影响`SeedDeferralRetryTests.testN4*`10/10通过，输出`n4-island-ledger-final-green.log`；移动窗口与抓取单门分别在`n4-island-moving-window-initial.log`、`n4-island-hand-work-final.log`。把逐岛抓取输入错误地改为全局输入时，抓取门按预期在第0岛得到0.4而变红，`run-n4-island-ledger-red.py`自动恢复源码，输出`n4-island-ledger-red-global-hand.log`。第一次抓取门使用只读World数组直接改Kernel导致编译失败，过程输出`n4-island-hand-work-initial.log`，随后改用World的`setGrab`接口。七份World源码镜像7/7一致，未跑长动态或全量红控。

**仍缺的发布合同**：这只是核心账行。分岛的气体摩尔输入、环境变化、摩擦、退避、软度与分离驱动等账口尚未分配，也没有逐岛总残差闭合门。F3的冻结窗口关键时序仍等待需求方对段起点预判的裁决；当前维持拒绝与完整回滚。F4只完成失败body连续计数，尚未完成24段重建与`recoveryEnergy`。产品自动入口默认关闭。

## 第三十六检查点：F4求解预算耗尽时的点名

产品接入设计的F4连续计数须与Newton预算设计4.4一致：`outerBudgetExhausted`按失败岛最后一次outer中最大位置修正所在的body计数，并列取最小body下标。此前没有N7证书或seed失败事件时会把整岛全员计数。本批在实验性部分求解结果中保留每座预算耗尽岛的修正历史，且不改变原冻结现场只报告首个失败岛的接口；部分提交时逐失败岛应用最大修正规则，修正记录缺失或非有限时才退回整岛。N7不可行证书与最后seed事件的已有优先级保持不变。

纯函数门覆盖两个失败岛分别点名、修正并列、非有限值回退。F4定向短门2/2通过，输出`f4-outer-attribution-green.log`；真实N4部分提交门的复核输出`f4-outer-partial-integration-green.log`。把最大修正反写成最小修正时点名门按预期变红，`run-f4-outer-attribution-red.py`恢复源码，输出`f4-outer-attribution-red-smallest.log`。首次单门在修改多岛保存前已过，输出`f4-outer-attribution-initial.log`与`f4-outer-attribution-final.log`。未跑全量红控。

**仍未完成**：连续计数达到24后，材料应变能密度并列排序、当前气量参考几何的质心与主轴刚体对齐、速度归零、该球所有对延迟加入、逐段最多重建一只，以及`recoveryEnergy`都未接。静态冻结球与移动窗口发生真实穿入时仍按第三十三检查点保守回滚；等待F3时序裁决，不开启产品自动路径。

## 第三十七检查点：F4段末单球重建与势能跳变

在显式打开的`productIslandCommit`实验路径中，部分提交段先按F2规则冻结失败岛并累计F4计数；某body达到连续24段后，在该段边界只选一只重建：计数最高优先，并列按当前激活材料参考下的应变能密度排序，再并列按body下标。材料量由Kernel的距离弹簧及当前形状项计算，排除压力、接触、拖曳和抓取。几何取当前气量对应的充气参考；没有充气参考时按当前面积目标缩放静态参考，质量加权质心对齐，主轴朝向对齐并用最小质量加权残差消除180°歧义，速度与历史位置置零。重建球与其它球、窗口/折线、地面和显示器墙的已有对均转为延迟加入；其它球与层不变。`World.recoveryCount`、段诊断的`recoveredBody`及`recoveryDeferredPairs`记录事件。默认阈值24，短门仅在隔离World配置中临时设1以触发同一段末代码，App没有开启`productIslandCommit`。

重建前后在同一个段末外部几何下量全世界储能，差额一次记入`recoveryEnergy`，其中已包含移除接触势能与新延迟对的分离势能，不再另记一次逐对释放。原段`islandEnergy.storedEnd`是重建前的储能；加上`recoveryEnergy`等于重建后实际储能。重建先在World副本上计算并检查参考拓扑、有限储能与剩余已加入对的合法性，失败时不提交重建、保留冻结段与计数，下一段可重试。

短门分别核对纯刚体变换复原、材料密度并列排序、24阈值选择、运动学固定粒子不被重建移动、双岛部分提交时第0球单独重建，以及两座失败岛同段只重建一只。第0球带有小形变的门使`recoveryEnergy`非零；第1球的位置逐点与未重建对照相同，球球对、真实窗口对和地面对均转延迟，冻结动能损失仍相同。两座失败岛的门中两球计数同为1，但平移后的浮点材料密度不严格相等，所以只核对恰好一只重建及另一只计数仍为1；严格并列取最小body下标由纯函数门单独核对。F4定向门7/7通过，输出`f4-recovery-seven-final-green.log`；N4受影响短门10/10，输出`f4-recovery-n4-green.log`。关闭段末重建或保留原球球已加入状态两种变异均使定向门变红，`run-f4-recovery-red.py`恢复源码，输出`f4-recovery-red-no-boundary-event.log`与`f4-recovery-red-keep-body-pair.log`。过程单门见`f4-recovery-geometry-initial.log`、`f4-boundary-recovery-initial.log`、`f4-boundary-all-pairs-green.log`、`f4-two-frozen-islands-final.log`，初次把两座岛误认为材料密度严格相等的断言失败保留在`f4-two-frozen-islands-initial.log`。未跑全量红控。

**当前边界**：短门降低阈值触发相同逻辑，没有构造连续24次真实失败的动态场景；到达24后若参考几何或重建后的储能不合法，会保留计数并推迟重建。分岛账本中气体摩尔、环境、摩擦、退避、软度和分离驱动仍未逐岛闭合。F3真实窗口扫入冻结球的时序等待裁决，保持保守回滚；产品自动入口继续关闭。

## 第三十八检查点：F2动能损失与F4重建功进入总账

原有`heldKineticLoss`和新加的`recoveryEnergy`虽有段诊断行，但`ledgerDissipation`与`ledgerInput`尚未计入，按现有总账公式会分别漏掉冻结时的动能损失和段末重建的储能跳变。本批把F2的`heldKineticLoss`作为耗散加入总账，把F4的`recoveryEnergy`作为输入加入总账；无冻结或重建的常规段仍走原表达式。双岛部分提交门核对总耗散恰好是原各项加一次冻结动能损失；同一物理段的有无重建对照核对总输入差恰好等于`recoveryEnergy`，总耗散相同，重建前逐岛储能末行之和加该跳变等于重建后实际储能。

定向短门分别1/1通过，输出`n4-held-ledger-total-green.log`和`f4-recovery-ledger-total-green.log`。临时删去总账中的冻结损失或重建功，两门分别按预期变红；`run-f2-f4-total-ledger-red.py`自动恢复源码，输出`f2-ledger-red-drop-held-loss.log`和`f4-ledger-red-drop-recovery-work.log`。这完成两项总账接线，尚不等于所有分岛输入、耗散和残差闭合；产品自动入口仍关闭。

## 第三十九检查点：分岛气体摩尔输入与环境功

`World.gasInputWork`和`mediumRecord`新增可选body集合，缺省仍按原顺序遍历全世界；显式传入某岛时仅计算该岛的摩尔输入功、环境压力变化功与重力功。实验性N4部分提交的`islandEnergy`逐岛记录三行。没有改变`WorldGas.swift`或产品气体命令接口。

真实round资产构造两只分开的气球，在两只上注册单腔气体并给不同的非零摩尔输入，环境压力按既有通道上升；两岛的摩尔输入功和压力变化功分别非零，逐岛和各自等于全局。独立双薄条夹具让第1岛上移、重力向下，只有第1岛的重力功非零，逐岛和等于全局。对应短门`FixedSceneFrameTests.testN4GasAndPressureInputWorkPartitionByBody`与`SeedDeferralRetryTests.testN4MediumWorkPartitionsNonzeroGravityByBody`均通过，输出`n4-gas-pressure-partition-initial.log`、`n4-medium-gravity-initial.log`；N4受影响门11/11通过，输出`n4-gas-medium-prefix-green.log`。让气体或环境功忽略body集合，两种定向变异各自按预期变红，`run-n4-gas-medium-red.py`恢复源码，输出`n4-gas-red-ignore-body-set.log`与`n4-medium-red-ignore-body-set.log`。未跑全量红控。

**下一步**：摩擦、手部耗散、退避保持、分离驱动、软度与配对事件仍需分岛归属并核对整体残差；气体混合实现由另一独立批次进行，本检查点只拆现有摩尔输入功。F3裁决前仍拒绝冻结窗口穿透段，产品自动入口关闭。

## 第四十检查点：分岛摩擦耗散与窗口摩擦输入功

摩擦接触帧在段起点以全World的body和外部几何身份冻结；本批让`frictionDissipation`与`frictionInputWork`接受可选body集合，按岛布局只取属于该岛的摩擦帧。实验性N4部分提交在`islandEnergy`中逐岛记录两项，原全局账本路径仍用缺省的全body顺序。某个摩擦帧若跨越两个分岛，已有`islandFrictionRows`前置条件拒绝错误归属，要求接触岛先合并求解。

真实双薄条加横移窗口短例中仅第1岛接触窗口，摩擦耗散为`3.72261920334695e-05`，窗口摩擦输入功为`-3.722619203347268e-05`，第0岛两项均为0；逐岛之和与全局值在`1e-12`内一致。原N4部分提交门也核对新增的两行总和。`SeedDeferralRetryTests.testN4*`12/12通过，输出`n4-friction-final-green.log`。分别把摩擦耗散或窗口输入功的岛筛选改成全body筛选，两次变异使第0岛错误取得非零值、总和重复而按预期变红，脚本`run-n4-friction-red.py`自动恢复源码，输出`n4-friction-red-global-loss.log`和`n4-friction-red-global-window-work.log`。七份源码镜像7/7一致，未跑全量红控。

**尚缺发布门**：手部耗散、退避保持、分离驱动、软度和配对事件尚未逐岛归属，完整分岛输入、耗散与残差没有独立闭合。F3关键冻结窗口时序仍保持保守回滚并等待裁决；自动产品入口默认关闭。

## 第四十一检查点：分岛手部锚点与旋转保持账

`handRecord`和`orientationRecord`接受可选body集合，缺省全body的原有段诊断路径不变。实验性部分提交按岛取手部锚点、目标变化和旋转保持的输入功，叠加在原有单点抓取输入功行；手部相对阻尼及旋转保持阻尼进入每岛`handDissipation`。这些项都以单body定义，无跨岛分摊。

双薄条短例仅给第1岛施加移动锚点，手部目标功和阻尼耗散均非零，第0岛均为0，逐岛和等于全局。另一短例只让第1岛旋转并移动旋转保持目标，旋转保持功和耗散非零，按岛和仍与全局一致。真实N4部分提交段中第0岛冻结，第1岛带移动锚点前进，`islandEnergy.handWork`与`handDissipation`各自加总等于段诊断且冻结岛为0。`SeedDeferralRetryTests.testN4*`15/15通过，输出`n4-hand-final-green.log`；将锚点或旋转保持的body筛选改为全body，两次变异都把第1岛值错误记到第0岛并按预期变红，脚本`run-n4-hand-red.py`恢复源码，输出`n4-hand-red-global-anchor.log`和`n4-hand-red-global-orientation.log`。七份源码镜像7/7一致，未跑全量红控。

**仍缺发布门**：退避保持、分离驱动、软度、配对事件及其它输入/耗散尚未逐岛闭合，尚不能以这些账行认定独立能量守恒。F3保持保守回滚并等待裁决；产品自动入口默认关闭。

## 第四十二检查点：分岛退避刚体保持耗散

F2退避刚体保持的每个冻结项只属于一只球，`retreatHoldDissipation`现在使用同一个可选body筛选函数计算全局值和实验性N4逐岛值。常规路径缺省遍历全部冻结项，逐岛行仅在实验性部分提交且账本诊断开启时产生。未改变死区、保持力或退避状态机。

双薄条构造两只保持项，按产品死区速度0.04m/s，第0岛静止而第1岛位移0.0002米；前者耗散为0，后者为`4.0000000000007976e-07`焦耳，逐岛和等于全局。`SeedDeferralRetryTests.testN4*`16/16通过，输出`n4-retreat-hold-final-green.log`。忽略body筛选会把第1岛耗散重复记到第0岛，定向变异按预期变红；`run-n4-retreat-hold-red.py`恢复源码，输出`n4-retreat-hold-red-global.log`。七份源码镜像7/7一致，未跑全量红控。

**仍缺发布门**：分离驱动、软度、配对事件与其它分岛账口及独立残差尚未闭合。冻结窗口F3时序待裁决，保守回滚和自动入口关闭保持。

## 第四十三检查点：分岛软度变化功

软度变化会在相同段末位置切换材料和充气参考的储能。实验性N4部分提交沿用储能行的升序岛前缀差分：分别计算新旧软度参数下的前缀储能差，再把相邻前缀之差记给本岛，跨岛接触项因此只记一次。整段原有`softnessChangeWork`仍按全World差值计算；没有软度变化时逐岛行保持0。

真实双薄条部分提交让第0岛冻结，第1岛带非零材料形变并把软度从50向100调节。该段软度功绝对值超过`1e-11`焦耳，第0岛为0，两行之和与段诊断在`1e-12`内相等。`SeedDeferralRetryTests.testN4*`17/17通过，输出`n4-softness-final-green.log`。把每座岛的前缀误设为全body时，第0岛错误获得约`-2.2842390216150393e-10`焦耳，定向变异按预期变红；脚本`run-n4-softness-red.py`自动恢复源码，输出`n4-softness-red-global-first-row.log`。七份源码镜像7/7一致，未跑全量红控。

**仍缺发布门**：分离驱动、配对事件及其它分岛账口与独立残差未闭合。F3真实冻结窗口的时序仍待裁决，维持保守回滚；产品自动入口关闭。

## 第四十四检查点：延迟对分离驱动的预并岛与逐岛输入功

分离驱动对两球施加等大反向力，求解时两球必须属于同一岛。此前`separationContributions`只在两球都处于当前岛时装配驱动项，但N4起始分岛只依据几何盒，远距延迟对会静默漏力。本批在`productIslandSeed`实验路径的seed预分组和Newton起始分岛加入冻结驱动项的body链接，即使两球盒相距很远也预并为一岛。默认路径不执行驱动链接预并岛，维持其原有分组结果。实验性部分提交在接受前核对每个驱动项的两球仍处于同一最终岛，否则整段失败并回滚；逐岛`separationDriveWork`只记在该耦合岛，和全局驱动功一致。

远距双球短例先出生一球，再在0.1米外出生另一球，实际配对状态为延迟。对这个状态冻结出的分离驱动项有非零力；N4分组把两球并成`[0,1]`，默认分组仍为`[0]`、`[1]`，账本函数拒绝拆岛。该短例直接验证分组和拒绝函数；若进入下一段正常配对状态转移，远距合法对会先被加入，因而不能把它冒称为动态远距驱动段。另一个真实三球部分提交短例让第0岛失败、[1,2]重叠延迟对受到分离驱动；第0岛保持冻结，驱动功非零且只记入[1,2]。`SeedDeferralRetryTests.testN4*`19/19通过，输出`n4-drive-final-green.log`。移除驱动预并岛或放行跨岛驱动账两种变异均使远距门按预期变红，`run-n4-drive-red.py`恢复源码，输出`n4-drive-red-no-prejoin.log`和`n4-drive-red-allow-split.log`。七份源码镜像7/7一致，未跑全量红控。

**覆盖边界**：默认路径的几何盒分岛仍有远距延迟驱动漏力风险，本批只修N4实验路径；常规`advancePairStates`在合法远距对上先转已加入，现有动态门没有复现默认漏力。配对事件、分岛总残差及F3冻结窗口时序仍未闭合。产品自动入口继续关闭。

## 第四十五检查点：段起点配对转移势能逐岛归属

N4部分提交把`advancePairStates`产生的逐事件势能开关分配到`islandEnergy`：球窗、地面、显示器墙归其body所在岛；球球事件两球若跨岛，按确定的升序岛顺序归给较后岛，与储能前缀差分一致。`switchedEnergy`的正负分别进入加入与释放，`separationSwitched`的正负分别进入分离势能加入与释放。事件body找不到所属岛时拒绝实验性部分提交，整段回滚。全局配对转移函数及默认路径不变。

纯事件短例覆盖跨岛球球、球窗、地面和显示器墙，核对四类能量与缺失body拒绝。真实双岛部分提交短例中第0岛冻结，第1岛离开已加入的真实窗口，非零释放势能`-1.3516370020918811e-06`焦耳只记到第1岛。`SeedDeferralRetryTests.testN4*`21/21通过，输出`n4-pair-switch-final-green.log`。把跨岛球球释放归到较前岛、把外部配对事件归到第0岛，两种定向变异分别使对应门变红；`run-n4-pair-switch-red.py`恢复源码，输出`n4-pair-red-cross-to-earlier.log`和`n4-pair-red-external-to-first.log`。七份源码镜像7/7一致，未跑全量红控。

**尚缺账口**：本批只分配`advancePairStates`的逐事件记录。先前窗口移除、窗口重采样、插入窗口分离势能的待记标量尚无完整逐body来源，逐岛账不保证在这些场景下与全局闭合；喷流、气体质量转移、F4重建也未分岛。F3真实冻结窗口时序待裁决，保守回滚和自动入口关闭保持。

## 第四十六检查点：窗口待记势能的逐球来源和逐岛归属

窗口重采样、关键帧区间重分、窗口移除及延迟窗口分离势能此前只有全World标量，真实N4部分提交的逐岛行会漏账。本批给每个窗口的重采样保存`[window][body]`来源，给已移除窗口的接触势能和分离势能保存逐body来源；出生追加零来源，删除球时移除对应来源并重算待记标量。实验性部分提交按最终岛的body集合汇总这些来源，关键帧区间重分按每只球在旧/新外部帧的接触能量差归属；新插入窗口的分离势能按其真实重叠球归属。段提交后清空待记逐body来源。段起点待记的显示器墙配对事件也纳入已有的配对事件逐岛分配，防止这条路径漏账。默认非实验路径的求解与配对选择保持原样。

双岛真实段短例中，一岛失败冻结，另一岛分别承受窗口关键帧重分、流式重采样、已加入窗口移除、重叠窗口插入和已延迟窗口移除。五种非零账项均只在所属岛，逐岛和与全局账在`1e-12`内相等。延迟窗口移除夹具按真实时序先插入并提交一小段，再移除；直接以相交窗口初始化World会在初始合法性检查被拒绝。`SeedDeferralRetryTests.testN4*`26/26通过，输出`n4-window-pending-green.log`；整个`SeedDeferralRetryTests`39/39及窗口ID/移除/流式更新短门1/1通过，输出`n4-window-retry-green.log`和`n4-window-n2-green.log`。`run-n4-window-pending-red.py`的五个定向变异分别删去关键帧重分、流式重采样、窗口接触释放、延迟窗口分离势释放、插入窗口分离势加入的逐岛记账，均使对应短门按预期变红，见五份`n4-window-red-*.log`。World源码七份镜像7/7一致，未跑全量红控。

**仍缺发布门**：目前这些门证明各行归属与全局标量一致，还没有证明每座岛独立能量残差闭合。喷流、气体质量转移及F4几何重建的逐岛账仍需查验；N4部分提交和F2/F4需要更长的真实动态门。F3冻结窗口失合法的时序仍待需求方裁决，保守整段回滚保留，产品自动入口默认关闭。

## 第四十七检查点：逐岛喷流、变质量、F4重建和残差

实验性N4部分提交新增每岛完整输入与耗散行及残差计算。喷流输入拆为每岛空气场功和该岛喷嘴反冲功；气体质量更新返回每只球的质量增加耗散及流出动能，支持均匀质量和逐粒子质量路径。`WorldIslandKineticRow.before`改取质量更新前已提交动能，冻结损失`heldLoss`仍取质量更新后、速度清零前动能，因此两次损失不会重复。F4在段提交后发生的几何重建，按升序岛前缀的重建前后储能差分给各岛的`recoveryEnergy`和`storedEnd`，逐岛和等于原有全World重建势能跳变。非实验路径仍沿用原有全World账本。

真实N4部分提交短例中，第0岛冻结，第1岛开放喷嘴产生非零喷流功，其它岛喷流功为0；另一三岛短例中第1岛空气改氦气产生流出动能，第2岛空气改二氧化碳产生质量增加耗散，第0岛两行均为0。两类质量路径的单球动能变化分别与质量账精确闭合。无气体的基础N4短例以及F4重建短例中，每岛残差绝对值小于`1e-12`和`1e-10`焦耳；混合均匀及逐粒子气体的部分提交短例已证明逐岛输入、耗散、动能与残差之和分别等于全World对应量，但未建立每岛残差接近0的界限。`SeedDeferralRetryTests.testN4*`28/28、F4短门1/1、变质量直接短门1/1及Q73尺寸替换气体路径1/1通过，证据见`n4-energy-rows-green.log`、`n4-energy-f4-green.log`、`n4-energy-mass-green.log`和`n4-energy-q73-green.log`。`run-n4-energy-rows-red.py`的五个变异分别删去喷流、质量增加、流出动能、重建势能或把起点动能误取质量更新后值，均使对应门变红，见五份`n4-energy-red-*.log`。World源码七份镜像7/7一致，未跑全量红控。

**仍缺发布门**：气体圆球短例的逐岛残差虽然与全World严格一致，但其绝对值未达到基础薄条的近零水平，需要建立针对真实资产和隐式Euler数值误差的独立界限及更多帧验证。F3冻结窗口失合法的时序仍待需求方裁决，保守整段回滚和产品自动入口默认关闭保持。

## 第四十八检查点：气体残差对照与双冻结岛F4复核

以相同的两个round资产和一座失败薄条岛构造三组对照：未注册气体、注册空气但不换气、分别改氦气与二氧化碳。对`h=1/240`和`h=1/480`各跑一次真实N4部分提交，三组都只冻结薄条岛。未注册气体的两个圆球岛已有约`-2.2304e-4`及`-2.1350e-4`焦耳的残差；空气对照与未注册气体的每岛差值小于`5e-8`焦耳，换气与空气对照的每岛差值也小于`5e-8`焦耳。原始数值见`n4-gas-residual-measurements.log`，正式门`testN4GasMassResidualMatchesUnchangedGasAndPlainControls`见`n4-gas-residual-control-green.log`。删去质量增加耗散或流出动能的逐岛账后，对照差值分别跃至约`1.48e-4`及`2.71e-6`焦耳，`run-n4-gas-residual-red.py`使两项变异按预期变红，原始日志`n4-gas-residual-red-*.log`。这证明换气新账没有引入相同量级的漏项；圆球夹具原有的绝对残差尚未归因，不能标记为物理近零闭合。

F4双冻结岛短例重新核对每段最多重建一球、重建前后储能跳变的逐岛和、重建后储能与World现值、逐岛输入和及两岛残差，均通过；单门见`n4-f4-two-islands-green.log`，`SeedDeferralRetryTests.testF4*`7/7见`n4-f4-boundary-green.log`，N4受影响门29/29见`n4-gas-residual-n4-green.log`。本批只加强证据，没有改World实现；七份源码镜像保持一致，未跑全量红控。F3时序仍待裁决，保守回滚和产品自动入口关闭保持。
