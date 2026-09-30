# 2026-09-30 17:44暂停检查点

用户准备锁屏、睡眠及断网，本次工作暂停，等待用户通知恢复。当前分支codex/v2-c2-g-integration-2026-09-27，HEAD e23b6e9。下面修复与诊断为尚未提交的完整工作树，所有subagent已停止，暂停前无活动编译或测试。不自动启动新任务或定时唤醒。

## 版本与原生状态

2.0.0 build2已实际Release构建、16项包验证通过，原位置build/BalloonSpace-2.0.0.app；另完整保存build/BalloonSpace-2.0.0-build2.app，二进制SHA256相同，旧build1也保留。build2仍是当前原生运行包，用户看到静止、鼠标拖拽无响应，右键菜单正常，不能作为通过实机验收的版本。packaging/Info.plist现为2.0.0 build3，但build3尚未打包或启动；不得把build2认作build3。

2.1启用暂缓。5个生产接线文件已精确恢复到e23b6e9版本，默认仍单路。2.1完整差异、恢复ownership验证与未来build3至2.1.0 build1补丁保留在data/investigations/island-parallel-2026-09-30/，新测试保存在__deprecated/v2.1-pending-2026-09-30/IslandParallelProductConfigurationTests.swift，未删除。先修完2.0原生交互，再重新启用2.1，不直接跳到2.1。

## 拖拽修复与测试

真实现场最初4只气球均为behind，World2抓取预检却仅接受normal。InputRouter左键直接发grabBegin，右键菜单不发，所以右键可用而拖拽被拒绝。后来用户操作后实际ping已出现stalled、失败为grab move requires an active gesture and finite point，印证断点。

已修World2FixedScene临时前移与松手条件归还、显式切层优先、零时间存档或setLayer与grab同批、事务回滚。World.swift仅新增14行setGrabPromotedLayer来保留待执行退避命令的原因与顺序，同步prototype镜像；其他7份镜像与既有World方法逐字节不变。精确source delta、diff及审查在data/investigations/startup-2026-09-30/build2-freeze-runtime/。新方法不被standalone13源执行路径调用；旧336/337数学结果可保留为历史适用证据，但其whole-file哈希不能称与当前完全一致。RA21/HD2仍为已接受的故障注入未命中，不是全337通过。

首次swift build -c release --build-tests因打包缓存没有测试访问权限而失败，日志build3-release-tests-build.log保留。加-Xswiftc -enable-testing后实际Release测试构建116.80秒成功。8路FixedSceneFrameTests与World2BackendCandidateTests组合68项压缩进度、exit0，新增4条Facade测试及1条Candidate真实behind存档抓取集成测试均在该轮；日志build3-grab-release-tests.log。5条新测试包含实际移动后的边界位置变化、Frame与Snapshot抓取状态、归还层级和无fallback，不以空帧作为成功。尚未新包人工拖拽复验。

## Dock原因、已改与未验证

用户确认build2仍抢Dock点击。先前只对behind保护，旧测试还刻意让normal/front保留命中优先。新LayerManager对Dock背景栏和隐藏触发带的所有层新点击保持穿透；已开始手势仍保留到结束，普通窗口的后层判据不变。相应旧测试按本次Dock优先修正，并覆盖可见栏、下左及右触发带、栏外正常交互与进行中手势。增量Release构建41.49秒完成，8路Dock/ClickThrough/WindowTracker短门26项压缩进度、exit0，日志build3-dock-click-release-tests.log。该产物用的是旧CG几何，不能覆盖随后新增的AX采样。

原生隐藏与用户回复「已展开」后的CG证据在build2-dock-runtime/cg-dock-windows.json及cg-dock-expanded-windows.json。Dock PID1199、bundle com.apple.dock、正层20、窗口ID40，隐藏与展开的Bounds均为整屏1710×1112，只有inOnScreenList从false变true。旧背景长条判定会漏掉展开的Dock。不能把整屏容器当Dock实体或点击保护区，NSScreen.visibleFrame也没有足够信息恢复自动隐藏栏体。

脚本scripts/dev/capture_dock_background.swift只读顶层角色及几何、0.02秒超时，不扫描放大图标、不请求新权限。该CLI AXIsProcessTrusted=false、状态-25211，没有取得AXList矩形。用户随后称已授予ChatGPT辅助功能权限，尚未重新验证；这不等于Swift诊断CLI或BalloonSpace的授权状态。BalloonSpace此前菜单显示辅助功能已授权，新代码应在其原生进程内验证。

WindowTracker现有后台DockAXFrameSampler已保存完整：串行单pending、最多每0.1秒请求、element timeout0.02秒、从请求时刻算0.25秒缓存；仅顶层AXList自身Position/Size，不合并图标；空、无权限、报错或过期不发布。AX背景只关联当前onscreen、Dock bundle/PID及唯一包含该背景的正层真实CG窗口ID，隐藏时不得用缓存制造实体。已加3条纯metadata/几何绑定测试。新Sampler与3门尚未编译、尚未取得App真实AXList背景几何，Dock仍为发布卡点。

只读接口WindowTracker.currentDockDiagnostics类型[String: Any]线程安全，字段sampled、pending、sampleAgeSeconds、accessibilityTrusted、applications各pid与AXstatus、AXList cgFrame、listFrameCount、selectedBackgrounds各cgWindowID/source/pointFrame。尚未接IPC。恢复后在AppDelegate同文件添加访问私有tracker的只读桥接，并将现有balloonctl windows加dockBackgroundDiagnostics与blocksAllBalloonLayers，便于实际新包验证。不得为了验收绕过系统权限。

## 恢复顺序

1. 读本记录、PROJECT_STATUS与Dock README，确认没有遗留测试或编译。不要重做已完成全slow或只因新增未被standalone调用的API就重跑337故障注入。
2. 静态检查新Sampler与3条测试，接只读IPC诊断，实际Release预编译必须带-Xswiftc -enable-testing，jobs2；随后完整BalloonSpaceTests与BalloonWorld2Tests以8路运行，6个共享屏幕套件另串行。失败先评估测试是否符合当前合同。
3. 回归通过后本地提交，执行scripts/build_app.sh release，保存已有build2，核对build3的16项包检查与BuildInfo实际revision。通过有权限的原生App读取AXList真实背景矩形，与可见性及实际CGID核对；若AXList也是容器或采不到，继续修复，不能用纯夹具宣告Dock已好。
4. 在build3实际验证拖拽、Dock新点击穿透、开启Dock物理过滤后的跨层挤压以及休眠恢复。渲染请求率与physicsStepMilliseconds不能代替GPU呈现60fps或用户体验验收。
5. 2.0完成后重新应用2.1补丁与归档测试，验证默认最多4路且Core默认1、独立及连接岛完整Frame精确一致、存档/资源释放重建、实际IPC配置、2.1.0 build1包。Notes慢移仍按用户决定等2.1完成后确认。

不远程push。不要加入两份旧未结束的n4日志。删除仍采用移动到__deprecated；本次没有删除文件。所有新subagent继续显式用GPT-6.1 Sol或简单任务GPT-6 Luna。多核全局约定保持：10核机器优先8路测试，必要时9路，高RAM编译错峰，GUI共享资源串行，性能测量独占。
