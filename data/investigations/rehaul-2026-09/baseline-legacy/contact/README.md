# 旧接触行为补录边界

本次按最新基线口径调整为只记录原始预期行为和输入，不把历史数量当作重构验收。固定源码树：`/private/tmp/balloonspace-solver-feasibility`，提交`86d32bf458c7214589bf11426cb127ed6481c4a3`；该树声明Core与资产仍对应旧基线701b9a5。源码只读，未修改。

## 已确认的预期行为

|探针|输入|原始预期行为|重构后的判断|
|---|---|---|---|
|`notes_fold_main --sweep`贴墙30格|notes，墙侧`left`，速度`0.30/0.50/0.75/1.00/1.25/1.50m/s`，幅度`100/150/200/250/300mm`，默认抓取侧`far`，默认重力0、settle180、hold120、`selfCCDEnabled`和`grabPenetrationFade`默认开|notes可软折但不穿透。原历史表曾有「贴墙30格改后0交错」数字，但该数字不再是新验收门。|后续新接触实验只需证明软折路径无真自交，并说明若接触失败会改变求解器接触方向/收敛方案；不为重现旧数量而调参数。|
|`ear_capture_main --sweep`默认96例|`--sweep`默认600帧，round与rabbit-cookie各自撞bunny耳朵，aim为`slot/tip/graze`，mode为`throw/drag`，速度`0.2/0.4/0.6/0.8/0.9/1.0/1.2/1.5m/s`；不传`--fix`，使用当前默认`ContactSolver.earFixMode`。|耳朵与放气皮不应互相吸住，末态应能分离；「未分离恰好2」只属于历史诊断数字。|后续新接触实验验证耳朵/颈等细部不互吸、不形成不可恢复拓扑；若失败，改几何包围和分离方向判定，不把历史2例作为目标。|

其他输入约束：离屏运行，不启动主应用，不开窗口，不改Core，不扫候选开关。

## 编译留档

机器信息：`sw_vers`为macOS26.5.1(25F80)；Apple Swift6.3.3，target`arm64-apple-macosx26.0`。本次`sysctl`读取硬件信息被系统权限拒绝，未猜测硬件型号。

使用独立输出目录和module cache：`/private/tmp/balloon-p0-contact-build`、`/private/tmp/balloon-p0-contact-build/module-cache`。实际执行的合并与编译命令为：

```bash
python3 scripts/dev/amalgamate.py --harness /private/tmp/balloon-p0-contact-build/notes/notes_fold_main.swift -o /private/tmp/balloon-p0-contact-build/notes/fold.swift
swiftc -O -module-cache-path /private/tmp/balloon-p0-contact-build/module-cache /private/tmp/balloon-p0-contact-build/notes/fold.swift -o /private/tmp/balloon-p0-contact-build/notes/fold
python3 scripts/dev/amalgamate.py --harness scripts/dev/ear_capture_main.swift -o /private/tmp/balloon-p0-contact-build/ear/ear.swift
swiftc -O -module-cache-path /private/tmp/balloon-p0-contact-build/module-cache /private/tmp/balloon-p0-contact-build/ear/ear.swift -o /private/tmp/balloon-p0-contact-build/ear/ear
```

为避免执行无关的自由空间30格，notes的临时harness只把`--sweep`循环限制为`wall=left`，原始探针文件未改；该临时文件和合并产物均留在`/private/tmp`。两份可执行文件均已成功编译，Swift只报既有未使用局部变量警告。

按最新要求，本次没有启动任何探针，所以本目录没有伪造raw输出。没有`notes`30格或`ear`96例的新数字，也不把旧调查目录的表复制成当前基线。

## 后续失败动作

若未来运行中notes出现真自交，保留逐帧原始输出，检查`ContactSolver.sweptSelfContact`、`freshCrossTarget`和`untangleTarget`的同侧推开与旧交叉恢复；若耳朵或颈细部互吸，保留落入顶点、真交叉、候选带宽和分离方向，检查`collectIntrusions`与`wrappedEscape`的几何包围判据。只有这些具体失败发生时才改变接触实现决定，不因历史表的数量差异扩展参数扫描。
