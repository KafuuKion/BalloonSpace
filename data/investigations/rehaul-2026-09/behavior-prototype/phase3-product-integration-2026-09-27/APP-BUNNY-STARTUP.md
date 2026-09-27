# 2.x开发包启动画面与bunny耳根调查（2026-09-27）

需求方用`open -n -a build/BalloonSpaceDev.app --args --world2-authoritative-backend --world2-experimental-connections`启动调试包。启动后的画面先冻结约1至2分钟，见`screenshots/bunny-startup-stalled-user-2026-09-27.png`。随后出现多只气球，bunny通常恢复正常；粗估运行约1fps、单线程CPU占用超过120%。窗口边缘从气嘴附近挤压bunny时，耳朵附近偶尔复现截图里的折角或锯齿。该图是用户提供的实际App截图，不是离屏夹具；当时没有2.x快照身份读数，不能据此认定折角出自2.x物理。按用户授权，已只向独立`BalloonSpaceDev.app`发送退出命令，未操作正式包。

同一开发包内的`bunny.balloonmesh`与仓库`Resources/meshes/bunny.balloonmesh`的SHA-1相同（`b738f7b5a1c0cf0bd3cff86c32e6657dfe5733ae`）。旧资产本身在两侧耳根有转折，但截图中耳内亮暗折痕及被窗口挤压时的变化仍需实际快照才能分清材料网格、接触与渲染。当前2.x候选尚未登记外部颈部链资产，不能用颈部链预览替代此包的真实资产。

在2026-09-27 20:24短门前读取的本机`world.json`保存于20:21:49，包含9只气球、0条连接；只在本地读取形状与数量，不把用户原始存档纳入仓库。显式短门`World2BackendCandidateTests/testExternalArchiveWorld2ReadbackWhenRequested`以那份存档、七个包内资源资产、默认物理设置和空障碍物尝试2.x恢复，在0.937秒内报`boundariesIntersect(first: 1, second: 7)`，即第2与第8只球的轮廓相交。退出开发包后，存档于20:26:49再次保存，仍为9只球、0条连接；20:35同一门重跑在0.711秒内报相同拒绝，原始输出`math/bunny-external-archive-rejection-short.log`。两份失败证明各自存档不能直接按该夹具恢复；不证明最初启动时的存档同样如此，也不证明那张截图已经由2.x发布。

为消除现有存档和启动球数的混杂，新加仅显式权威入口生效的`--world2-isolated-preview`：不读取也不写入用户`world.json`，固定出生round与bunny各一只；控制套接字也独立放在`~/Library/Application Support/BalloonSpace/World2Preview/control.sock`，避免与正式包互相解绑。`balloonctl --socket "$HOME/Library/Application Support/BalloonSpace/World2Preview/control.sock" ping`新增`world2Authority`值，`published`表示曾发布完整2.x快照，`stalled`表示已发布后停步，`not-published`只表示尚未发布，不能独自区分尚在等待与首帧回退。普通App启动行为不改。仅参数和离屏场景短门已过，真实App尚未用这个入口重新目检。

debug离屏短门`World2BackendCandidateTests/testIsolatedPreviewRoundAndBunnyPublishACompleteFrame`：两球无窗口首帧0.266秒，随后四个1/240秒物理段含快照为0.126/0.094/0.094/0.074秒，日志`math/bunny-isolated-debug-short.log`。另一短门把四个后续段拆开：求解0.124/0.091/0.091/0.070秒、完整快照约0.0023秒、存档约0.0073秒，日志`math/bunny-frame-breakdown-debug-short.log`。优化构建同夹具四段求解0.00404/0.00272/0.00277/0.00222秒、完整快照约0.00016至0.00022秒、存档约0.00029至0.00031秒，日志`math/bunny-frame-breakdown-release-short.log`，均为相同代码与无窗口的1/240秒段。优化构建相对debug求解约快30倍；这解释调试包的极低帧率为何不能代表正式包。真实App多球和窗口场景仍须另量，不能由两球无窗口短门推算。

下一步在优化构建的隔离开发包里确认`world2Authority=published`。真实画面须分别观察静置bunny和窗口从气嘴侧挤压时的变形，并保存逐帧物理轮廓与渲染结果；没有这份对照前不改资产和绘制平滑参数。多球性能另按求解器阶段拆分，不把debug包的1fps直接作为release结论。

## 隔离优化App首轮

按`b6b0968`构建的release开发包，带权威、G参数和隔离预览三个开关通过LaunchServices启动。独立套接字`ping`返回`world2IsolatedPreview=true`但`world2Authority=not-published`；同时`metrics`返回两只球、CPU约37.90%、物理步约2.6325ms、GPU约5.694%。因此「release物理步耗时可接受」与「真实2.x快照已画出」必须分开：这轮App画面仍未证明2.x发布。开发包已通过其独立控制套接字正常退出，用户`world.json`的mtime与大小在启动前后均为`1790512099`与4016字节。现已在只读`ping`增加`world2Failure`，下一次启动先读具体失败原因，不凭推测改物理或渲染。

## 首次拒绝原因与隔离预览设置

`cf08d4e`保留首个失败原因后，release开发包的只读`ping`报告`world2Failure="2.x scene construction: 2.x World settings unsupported: single-chamber calibrated air and nozzle placement only"`，且`world2Authority=not-published`。本机用户设置中`inflatePlacement=cursor`、`deflatePlacement=cursor`，而`World2ProductProbe.makeGasSettings`当前只允许气嘴进气及气嘴移除或外排。此前截图和第一轮优化包均未证明2.x权威画面，不能拿它们判断2.x的bunny耳根或G连接效果。

现在仅对同时含权威与隔离预览开关的2.x候选拷贝设置，把进气改为气嘴、放气改为气嘴移除、自动进气改为气嘴；用户原设置和1.x影子世界不变，普通2.x权威入口仍明确拒绝尚未映射的光标气源。这是静态形态与G画面验证夹具，不是Q82光标局部充盈的产品实现；隔离预览中改变设置仍可能使候选停步。设置映射短门1/1通过，原始输出`math/bunny-preview-placement-short.log`。下一轮须以`world2Authority=published`为画面有效条件。

## 2.x真实发布后的拥挤出生越界

按`d6c9283`构建的release隔离开发包终于读到`world2Authority=published`且`world2Failure=null`。当时两只球，`metrics`读到CPU约141.9%至147.7%、物理步约113.3至118.4ms；`list`及`displays --write false`读到round质心约(0.2100,0.1214)m，bunny质心先后约(0.1353,-148.0)m与(0.1352,-88.6)m，后者已超出显示器(0,0,3.3203,2.1592)m。状态持续变化，所以本记录只引用各次短暂运行的读数，不把它们拼成同一帧。每次诊断后都只退出隔离开发包。其物理窗口表有一扇normal窗口：id18748，屏幕点矩形(162,136,1362,776)，换算比例515.0099点/米。该矩形占据屏幕中央，让两球出生区拥挤。`displays`还报告帧循环看门狗曾重建6次，优化包也不能据无窗口夹具断言实时性能。

同一显示器但无窗口，2.x离屏运行4秒，两球质心一直留在区域内，短门1/1通过，日志`math/balloon-bunny-app-sized-longer-short.log`。加入上述窗口后，原代码在第0帧把bunny边界放到y=-0.021951258m；底墙配对为`deferred`，到第84帧仍未加入，bunny质心落到-0.508296669m，复现门失败。原始失败记录`math/balloon-bunny-crowded-window-short.log`与含墙面状态的`math/balloon-bunny-crowded-walls-short.log`。

根因是`World2FixedScene`用气球轴对齐外框的半宽高搜索出生位置，最终平移却拿轮廓顶点平均位置去对齐搜索得到的「外框中心」。bunny的两种中心相差约0.022m，拥挤时搜索点贴近下沿，实际边界因此出生在墙内。现改为用同一外框中心计算平移；底墙在新第0帧为`admitted`，bunny最小y约为0，4秒内未下穿。拥挤窗口和无窗口两门3/3通过，`math/balloon-bunny-birth-fix-short.log`；追加逐帧下沿与接触状态断言后拥挤门1/1通过，`math/balloon-bunny-birth-assert-short.log`；既有Q22出生短门1/1通过，`math/balloon-bunny-q22-short.log`。修正尚未在重新构建的真实App中验证，窗口挤压时耳根锯齿和实机性能也仍未验收。

按修正提交`3a4fa67`重新构建release开发包，原始构建输出`math/balloon-bunny-fixed-app-build.log`。再次短暂打开隔离App，4次只读采样的原始JSON为`math/app-bunny-birth-fixed-sample-{0,1,2,3}.json`，每份`ping`均为`world2Authority=published`、`world2Failure=null`，显示器异常为空，bunny质心为(0.1351,0.2373)m，在允许区域内。但这4份报告均显示节能档位`frozen`、CADisplayLink暂停、物理读数不变，故只证实修正后的真实App出生帧，不证明持续运行、CPU改善或用户报告的耳根挤压观感。采样脚本在`finally`调用隔离包`quit`并得到`quitting=true`。此时没有测试应用需要需求方手动关闭。
