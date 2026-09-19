# 改前基线命令记录（a2，未修改的 main 快照 90fa600）

所有命令的运行目录、构建方式、墙钟秒数、输出文件名。墙钟秒数来自 `date +%s.%N` 前后差
（见同目录 `_wall_times.txt`，本文件的数字与其逐位一致），机器负载见 `MACHINE.md`——不同探针之间
的负载不完全相同（机器上有其他 agent 并行跑构建），只用于同探针「改前 vs 改后」对照，不跨探针比较。

## 0. 快照与构建

```
mkdir -p /private/tmp/balloon-c2-fable/main-snapshot /private/tmp/balloon-c2-fable/a2
cd ~/Documents/Dev/BalloonSpace/.claude/worktrees/c2-release-fix
git archive 90fa600 | tar -x -C /private/tmp/balloon-c2-fable/main-snapshot
```

六个探针二进制，均在 `/private/tmp/balloon-c2-fable/main-snapshot` 目录下用该快照自带的
`scripts/dev/amalgamate.py` 生成单文件源码，再 `swiftc -O` 编译，可执行文件放
`/private/tmp/balloon-c2-fable/a2/`：

```
python3 scripts/dev/amalgamate.py --harness scripts/dev/notes_fold_main.swift     -o /private/tmp/balloon-c2-fable/a2/fold.swift
python3 scripts/dev/amalgamate.py --harness scripts/dev/deflated_main.swift       -o /private/tmp/balloon-c2-fable/a2/df.swift
python3 scripts/dev/amalgamate.py --harness scripts/dev/ear_capture_main.swift    -o /private/tmp/balloon-c2-fable/a2/ear.swift
python3 scripts/dev/amalgamate.py --harness scripts/dev/press_main.swift         -o /private/tmp/balloon-c2-fable/a2/press.swift
python3 scripts/dev/amalgamate.py --harness scripts/dev/neck_contact_main.swift   -o /private/tmp/balloon-c2-fable/a2/nc.swift
python3 scripts/dev/amalgamate.py --harness scripts/dev/deflated_idle_main.swift  -o /private/tmp/balloon-c2-fable/a2/idle.swift
python3 scripts/dev/amalgamate.py                                                 -o /private/tmp/balloon-c2-fable/a2/amalgam.swift   # 参考对照 A-E，用默认 harness_main.swift

for f in fold df ear press nc idle amalgam; do swiftc -O /private/tmp/balloon-c2-fable/a2/$f.swift -o /private/tmp/balloon-c2-fable/a2/<对应可执行名>; done
```

编译全部成功，只有既有代码的既存 warning（未使用的 `let t0`、`var obstacles`/`var point` 可换 `let`），无 error。
`amalgam.swift` 编出的可执行文件命名为 `harness`。

以下每条命令都在 `/private/tmp/balloon-c2-fable/main-snapshot` 目录下运行（探针读取相对路径
`Resources/meshes/`），输出重定向到 worktree 的
`data/investigations/deflated-idle-vibration/fable-release/before/`（下表路径均相对该目录）。

## 1. notes 贴墙掰折 — `scripts/dev/notes_fold_main.swift`

| 命令 | 墙钟秒 | 输出 |
|---|---|---|
| `/private/tmp/balloon-c2-fable/a2/fold --sweep` | 14.17 | `fold-sweep.txt` |
| `/private/tmp/balloon-c2-fable/a2/fold --shapes` | 3.36 | `fold-shapes.txt` |

## 2. 放气态拖拽与挤压 — `scripts/dev/deflated_main.swift`

| 命令 | 墙钟秒 | 输出 |
|---|---|---|
| `/private/tmp/balloon-c2-fable/a2/df --grab --states std,empty --variants base` | 26.13 | `df-grab.txt` |
| `/private/tmp/balloon-c2-fable/a2/df --pair` | 47.28 | `df-pair.txt` |
| `/private/tmp/balloon-c2-fable/a2/df --kink` | 5.89 | `df-kink.txt` |
| `/private/tmp/balloon-c2-fable/a2/df --jitter --states std,empty` | 112.45 | `df-jitter.txt` |

## 3. 耳接触分离 — `scripts/dev/ear_capture_main.swift`

| 命令 | 墙钟秒 | 输出 |
|---|---|---|
| `/private/tmp/balloon-c2-fable/a2/ear --sweep --frames 600` | 128.39 | `ear-sweep.txt` |

## 4. 按压与循环 — `scripts/dev/press_main.swift`

| 命令 | 墙钟秒 | 输出 |
|---|---|---|
| `/private/tmp/balloon-c2-fable/a2/press --quasi --grab 5` | 0.63 | `press-quasi-grab.txt` |
| `/private/tmp/balloon-c2-fable/a2/press --bounce` | 0.19 | `press-bounce.txt` |
| `/private/tmp/balloon-c2-fable/a2/press --cycle treble` | 1.70 | `press-cycle-treble.txt` |
| `/private/tmp/balloon-c2-fable/a2/press --cycle notes` | 0.82 | `press-cycle-notes.txt` |
| `/private/tmp/balloon-c2-fable/a2/press --cycle bunny` | 0.53 | `press-cycle-bunny.txt` |
| `/private/tmp/balloon-c2-fable/a2/press --pressdrag 5 --shape treble` | 0.37 | `press-pressdrag-treble.txt` |
| `/private/tmp/balloon-c2-fable/a2/press --pressdrag 5 --shape notes` | 0.23 | `press-pressdrag-notes.txt` |

## 5. 颈部 — `scripts/dev/neck_contact_main.swift`

| 命令 | 墙钟秒 | 输出 |
|---|---|---|
| `/private/tmp/balloon-c2-fable/a2/nc --scan --shape treble` | 28.37 | `nc-scan-treble.txt` |
| `/private/tmp/balloon-c2-fable/a2/nc --scan --shape notes` | 20.33 | `nc-scan-notes.txt` |

## 6. 参考对照 A 到 E — `scripts/dev/harness_main.swift`（经默认 `amalgamate.py`）

```
/private/tmp/balloon-c2-fable/a2/harness A B C D E > .../before/reference-before.json
```

墙钟 1.29 s。产出 `reference-before.json`（17020 字节）。

md5 核对（两条口径，见 SUMMARY.md 第 6 节的详细说明）：

```
python3 -c "import json,hashlib,sys;print(hashlib.md5(json.dumps(json.load(open(sys.argv[1])),sort_keys=True).encode()).hexdigest())" reference-before.json
```

再跑：

```
python3 scripts/dev/compare_reference.py .../before/reference-before.json -o .../before/reference-before-compare.md
```

产出 `reference-before-compare.md`（68 项，failures=0）。

## 7. C2 静置探针原样 — `scripts/dev/deflated_idle_main.swift`（未改动）

```
/private/tmp/balloon-c2-fable/a2/idle --shapes round,heart,treble,notes,donut,bunny,rabbit-cookie --case baseline \
  > .../before/idle-seven-main.csv  2> .../before/idle-seven-main.stderr.txt
```

墙钟 8.21 s（stderr 为空，无告警/崩溃）。产出 `idle-seven-main.csv`（9304 行 = 1 表头 + 7×1320
数据行 + 7×9 条 `SPECTRUM`/`STAGE` 尾行）。

## 8. 机器与构建

见 `MACHINE.md`。

## 原始墙钟时间戳（脚本自记，逐条对应上表）

见 `_wall_times.txt`（本文件已誊抄其全部数字，未做任何取整以外的改动）。
