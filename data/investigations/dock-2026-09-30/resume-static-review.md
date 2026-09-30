# Dock后台AX采样恢复审查

日期：2026-09-30。输入为e23b6e9上的未提交工作树及docs/handoff/pause-checkpoint-2026-09-30.md。仅审查并修改WindowTracker.swift、DockGeometryTests.swift，未编译、未运行测试、未修改核心数学、未提交。对应源差异保存在resume-static-review-source.diff，主执行者统一构建与验证。

## 已修问题

1. 实机Dock的CG容器为整屏，AXList才提供实际栏体。原逻辑选出正确AX栏体后，仍使用整屏CG容器执行fullScreenWindows=false过滤，导致Dock物理障碍被误排除。改为已有确认Dock栏体时绕过普通整屏应用过滤；普通整屏窗口继续遵守原开关。新增回归同时包含整屏Dock栏体保留、普通整屏排除、开关开启与普通非整屏负控。
2. CG栏体优先于AX栏体，但旧诊断只要AX候选存在便标记AXList，会把实际CG几何错误归因于AX。改为来源标记与实际选择优先级一致。
3. 同一CG窗口ID关联两个不同AXList有效栏体时，旧字典最后写入获胜，无法保证几何来源唯一。改为拒绝该ID的含混映射；完全重复的矩形可去重保留。新增两种顺序拒绝及重复矩形保留门。
4. AXUIElementSetMessagingTimeout失败后仍读取属性，无法确保单次消息使用指定0.02秒超时。改为应用元素设置失败时停止该PID采样，子元素失败时跳过该子元素并记录原错误码。

## 异步、缓存与身份审查

pending、requestedAt、sampledAt、frames和诊断均由同一NSLock保护，后台队列串行且最多一个pending；AX IPC期间不持锁，未发现新数据竞争或主线程同步AX阻塞。缓存从请求时间算0.25秒，慢请求不能凭完成时间延长旧几何。诊断采样与selectedBackgrounds分别加锁，具备线程安全，但两者不是原子同次采样，实机读回应结合requestUptime与sampleAgeSeconds，不将单次诊断视为整个refresh的同帧证明。

AX候选只绑定当前onScreen列表中的com.apple.dock bundle/PID、正层级、alpha>0.01、唯一包含AX矩形的真实CG窗口ID；隐藏CG窗口不会从缓存产生障碍。只读取最多8个顶层子元素的role，以及AXList自身Position/Size，不读取放大图标。几何经过既有屏边长条规则与屏幕裁剪。实际AXList是否始终代表可用栏体仍需原生验证，不能因纯夹具通过宣告Dock修复完成。

## 已修低捕获频率缓存饥饿

AppSettings允许captureHz=1...1000，WindowTracker.pollingInterval=1/max(captureHz,1)。旧AX异步完成后仅更新缓存，不主动触发refresh。若实际refresh间隔超过0.25秒，下一次refresh读到上一请求的缓存时已经过期，随后才发起新请求，可能持续不发布AX栏体。默认60Hz不因此失效，但1Hz及其他低频是产品真实支持路径。现按主执行者确认的范围，每次正常tracker采样发起的AX请求完成后仅投递一次当前tracker运行循环refresh(requestDockAX:false)，重新读取当前CG可见列表并使用未过期AX缓存。该completion刷新不能发起AX请求，不建立独立10Hz循环，不改变设置频率，保留单pending、0.1秒请求限速及从请求时刻起0.25秒有效期。投递前和执行时均在lifecycleLock内复核runLoop身份及stopLocked推进的generation，忽略停止或重启前的旧回调。此路径尚未编译、运行或做1Hz原生验证。

## 原生证据边界

主执行者提供重启后只读CLI证据：startup-2026-09-30/resume-runtime/ax-dock-after-reboot.json与cg-dock-after-reboot.json。其报告PID1119顶层AXList坐标(38,1112)、尺寸1634×59，隐藏时位于屏外，CG窗口ID18的整屏容器1710×1112为offscreen。该输入符合隐藏状态拒绝实体的规则；本执行者未独立读取该两份文件，不将此段标为独立实测。App身份下的展开AX几何、CGID归属、隐藏移除、点击与物理行为仍由主执行者取得运行证据。
