# 2.0.0 build3用户验收后只读采样

验收包`build/BalloonSpace-2.0.0.app`的Info.plist显示`2.0.0`、build`3`；BuildInfo记录revision`955608d`、Release、4路构建，构建时间`2026-09-30T12:01:30Z`。本目录采样脚本只调用只读balloonctl命令，不修改设置、场景或UI，不做重复轮询。

UTC`2026-09-30T12:20:34Z`在沙盒内运行时，七条命令（ping、metrics、retreat --write false作为诊断、displays --write false、list作为气球清单、windows、settings.get）都因沙盒无法访问本机控制套接字而以exit2结束，没有收到JSON应答。`.json`文件保留了各次原始stdout（均为空），对应`.stderr`保留错误。该结果不能用于判断应用是否运行。遵照当时的单轮边界没有在沙盒内重试；之后取得的沙盒外授权采样独立保存在`external-round-1/`。

既有`data/investigations/startup-2026-09-30/build3-dock-live.json`来自本包revision`955608d`，包含45次成功的只读windows快照。45次`selectedBackgrounds`均为空，`sampled=false`、`pending=false`、`sampleAgeSeconds=null`。实现中帧缓存TTL为0.25秒，采样请求最短间隔0.1秒；本快照没有一次完成采样可读年龄，也没有采样正在进行。它说明这45次响应都没有选中的Dock背景，但单凭这些字段无法区分采样尚未完成、未触发或采样结果未获选中，不能据此认定生命周期或访问权限根因。逐条原始响应见该JSON，不将frameStatistics称为GPU呈现FPS，也不将physicsStep称为FPS。

沙盒外授权轮次`external-round-1/`于UTC`2026-09-30T12:25:08Z`完成，七条只读命令及help均exit0，source和HEAD为`955608d6356656a406f73a9c2e8a39c7d924ce54`。ping为pong，World2 authority=`published`、failure=null；metrics记录4只球、power=`idle`/`allQuiet`、slowDownFactor=1、physicsStep约25.26ms、frameStatistics文字显示「渲染2 fps」。该低帧数读数对应本次idle采样，不能说明运动状态的实际帧率；它也不能代替GPU呈现测量。此次只读状态没有复现用户报告的运动低帧率或超过1秒碰撞卡顿。退避诊断列出4只球，显示与窗口的重叠/拥挤数值保存在原始JSON；display快照1屏、1区域、无异常，球清单为4只，窗口快照7项，设置读取117个键，所有原始JSON均保留。

这轮windows响应的Dock诊断为AX权限已授权，读取到PID1119的单个AXList，AX状态码均为0，CGRect为(CG)29,1101,1652×59；`sampled=true`、`pending=false`、`sampleAgeSeconds=80.359`，`selectedBackgrounds=[]`。缓存TTL为0.25秒，因此当前快照中的AX采样比可用缓存窗口旧约80秒，且读取时没有采样正在进行。这里不能推断此后刷新未触发还是生产筛选拒绝候选；但该次旧样本内AXList的几何确实没有被选作Dock背景。无需将sampled字段误作「当前缓存新鲜」。

`external-round-1/collect-readonly.sh`、`commands.txt`、`run-metadata.txt`、`help.txt`和每项命令的原始JSON/stderr记录完整回放材料。原始命令help显示CLI没有名为`diagnostics`的命令，因此用只读`retreat --write false`收集退避诊断。
