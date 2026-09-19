# 改后复测命令记录（b1，worktree当前HEAD cfb9f06，即A1已落地的修复）

代号b1，模型sonnet，任务：只复测、不改Sources。所有命令与a2（before/COMMANDS.md）逐条相同，
唯一差别是构建来源：a2用`git archive 90fa600`把改前main单独归档到`main-snapshot`目录编译；
本次b1直接在worktree `~/Documents/Dev/BalloonSpace/.claude/worktrees/c2-release-fix`
（HEAD `cfb9f06`，A1的修复提交，`git status`确认无未提交改动）里用其自带的
`scripts/dev/amalgamate.py`生成单文件源码、`swiftc -O`编译，可执行文件放
`/private/tmp/balloon-c2-fable/b1/`。探针运行目录同样是worktree根（含`Resources/meshes`）。

墙钟秒数来自`date +%s.%N`前后差（见`_wall_times.txt`，逐位对应下表）。机器负载见`MACHINE.md`；
本次录制期间（17:24-17:49）机器load average在4.2到11.7之间波动，比a2录制窗口（16:39-16:54，
7.72到4.18）更高且更不稳定（`uptime`两次实测），墙钟数字因此普遍比a2的before慢30%到100%，
这是负载差异，不代表改动本身变慢——真正的每帧耗时对照要看`idle-seven-main.csv`里`TIMING`行
（该列由`Foundation.Date`在同一次进程内自己量，不受宿主进程调度以外的机器整体负载影响，
但仍与机器上其它agent共享CPU，只用于同机器同探针的粗略参考，不能当绝对值）。

## 0. 构建

```
cd ~/Documents/Dev/BalloonSpace/.claude/worktrees/c2-release-fix
mkdir -p /private/tmp/balloon-c2-fable/b1
python3 scripts/dev/amalgamate.py --harness scripts/dev/notes_fold_main.swift    -o /private/tmp/balloon-c2-fable/b1/fold.swift
python3 scripts/dev/amalgamate.py --harness scripts/dev/deflated_main.swift      -o /private/tmp/balloon-c2-fable/b1/df.swift
python3 scripts/dev/amalgamate.py --harness scripts/dev/ear_capture_main.swift   -o /private/tmp/balloon-c2-fable/b1/ear.swift
python3 scripts/dev/amalgamate.py --harness scripts/dev/press_main.swift        -o /private/tmp/balloon-c2-fable/b1/press.swift
python3 scripts/dev/amalgamate.py --harness scripts/dev/neck_contact_main.swift  -o /private/tmp/balloon-c2-fable/b1/nc.swift
python3 scripts/dev/amalgamate.py --harness scripts/dev/deflated_idle_main.swift -o /private/tmp/balloon-c2-fable/b1/idle.swift
python3 scripts/dev/amalgamate.py                                                -o /private/tmp/balloon-c2-fable/b1/amalgam.swift
for f in fold df ear press nc idle; do swiftc -O /private/tmp/balloon-c2-fable/b1/$f.swift -o /private/tmp/balloon-c2-fable/b1/$f; done
swiftc -O /private/tmp/balloon-c2-fable/b1/amalgam.swift -o /private/tmp/balloon-c2-fable/b1/harness
```

七个编译全部成功，`.build.log`里`grep -i error`零命中，只有既有代码的既存warning（与a2记录的一致）。

以下命令全部在worktree根目录运行，输出写到本目录（`after/`，路径均相对该目录）。

## 1. notes 贴墙掰折

| 命令 | 墙钟秒 | 输出 |
|---|---|---|
| `/private/tmp/balloon-c2-fable/b1/fold --sweep` | 25.68 | `fold-sweep.txt` |
| `/private/tmp/balloon-c2-fable/b1/fold --shapes` | 6.52 | `fold-shapes.txt` |

## 2. 放气态拖拽与挤压

| 命令 | 墙钟秒 | 输出 |
|---|---|---|
| `/private/tmp/balloon-c2-fable/b1/df --grab --states std,empty --variants base` | 58.36 | `df-grab.txt` |
| `/private/tmp/balloon-c2-fable/b1/df --pair` | 96.16 | `df-pair.txt` |
| `/private/tmp/balloon-c2-fable/b1/df --kink` | 9.81 | `df-kink.txt` |
| `/private/tmp/balloon-c2-fable/b1/df --jitter --states std,empty` | 195.97 | `df-jitter.txt` |

`df --grab`运行中打印4条stderr告警`气球2进入不可恢复状态，已复位并退避到后方`（与a2的before
同样出现，条数相同）；`df --pair`本次运行**零条**这类告警（before有2条，出现在最前两行附近）。

## 3. 耳接触分离

| 命令 | 墙钟秒 | 输出 |
|---|---|---|
| `/private/tmp/balloon-c2-fable/b1/ear --sweep --frames 600` | 184.59 | `ear-sweep.txt` |

运行中出现6条stderr告警`气球2进入不可恢复状态，已复位并退避到后方`（before是4条），与
before一样发生stdout/stderr交织；本次按行数与字段数核对98行（2表头+96数据）全部可解析，
未见需要手工拼接的截断行（与before的1/96行文本交织不同，本次交织未截断任何数据行，
可能是行时机不同、纯属交织巧合，未深究）。

## 4. 按压与循环

| 命令 | 墙钟秒 | 输出 |
|---|---|---|
| `/private/tmp/balloon-c2-fable/b1/press --quasi --grab 5` | 0.62 | `press-quasi-grab.txt` |
| `/private/tmp/balloon-c2-fable/b1/press --bounce` | 0.27 | `press-bounce.txt` |
| `/private/tmp/balloon-c2-fable/b1/press --cycle treble` | 2.06 | `press-cycle-treble.txt` |
| `/private/tmp/balloon-c2-fable/b1/press --cycle notes` | 1.20 | `press-cycle-notes.txt` |
| `/private/tmp/balloon-c2-fable/b1/press --cycle bunny` | 0.60 | `press-cycle-bunny.txt` |
| `/private/tmp/balloon-c2-fable/b1/press --pressdrag 5 --shape treble` | 0.50 | `press-pressdrag-treble.txt` |
| `/private/tmp/balloon-c2-fable/b1/press --pressdrag 5 --shape notes` | 0.40 | `press-pressdrag-notes.txt` |

## 5. 颈部

| 命令 | 墙钟秒 | 输出 |
|---|---|---|
| `/private/tmp/balloon-c2-fable/b1/nc --scan --shape treble` | 28.87 | `nc-scan-treble.txt` |
| `/private/tmp/balloon-c2-fable/b1/nc --scan --shape notes` | 33.39 | `nc-scan-notes.txt` |

## 6. 参考对照 A 到 E

```
/private/tmp/balloon-c2-fable/b1/harness A B C D E > after/reference-after.json
```

墙钟1.09s，产出`reference-after.json`（17022字节）。

```
python3 -c "import json,hashlib,sys;print(hashlib.md5(json.dumps(json.load(open(sys.argv[1])),sort_keys=True).encode()).hexdigest())" reference-after.json
# c86d66e1aa8304d129f12fbca3a3c39e（含elapsedSeconds，逐次不同，不可比较，见SUMMARY.md）

python3 -c "import json,hashlib,sys;d=json.load(open(sys.argv[1]));d.pop('elapsedSeconds',None);print(hashlib.md5(json.dumps(d,sort_keys=True).encode()).hexdigest())" reference-after.json
# bdcf5a12deee0385682f45ed7305dacd（剔除elapsedSeconds，与before逐位相同）

python3 scripts/dev/compare_reference.py after/reference-after.json -o after/reference-after-compare.md
# wrote ...; failures=0
```

## 7. C2静置探针（七形状，`--case baseline`即改后默认行为）

```
/private/tmp/balloon-c2-fable/b1/idle --shapes round,heart,treble,notes,donut,bunny,rabbit-cookie --case baseline \
  > after/idle-seven-main.csv  2> after/idle-seven-main.stderr.txt
```

墙钟10.63s（stderr为空）。产出`idle-seven-main.csv`（9325行=1表头+7×1320数据行+7×9条
`SPECTRUM`/`STAGE`尾行+7×3条`TIMING`尾行）。**行数比before的9304多21行**：这21行是新增的
`TIMING,shape=...,phase=standard/empty/hold,...`统计行——`scripts/dev/deflated_idle_main.swift`
本身被A1的修复提交改了239行（新增`--timing-out`等选项与默认TIMING输出），是脚本层面的产出格式
变化，不是Sources物理行为变化；除这21行`TIMING`尾行外，其余9304行与before同规格（表头与
9240条`SPECTRUM`/`STAGE`/数据行逐字段对齐，数值对照见SUMMARY.md）。

## 8. 机器与构建

见`MACHINE.md`。

## 原始墙钟时间戳

见`_wall_times.txt`（逐条对应上表；含一条`idle seven shapes baseline`的重复记录，第一次未拆分
stderr，第二次补拆分后为最终产出，两次数值均如实保留）。
