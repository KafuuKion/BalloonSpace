# donut逐腔液量、面积与容量对照

## 目的与范围

本次只在基线同一donut场景上增加一次只读运行，记录`initial`、`touch`、`final`与`zeroGravityFinal`的逐区域内容物和面积账目。没有重跑round或bunny，没有修改产品源码、参数或物理模型。

原始数据为[donut-chambers.json](donut-chambers.json)。每个时点都记录所有区域的`name`、`kind`、`volumeModel`、`liquidVolume`、`moles`、实际`area`、`liquidOnlyArea`、`targetArea`、`volume(area)`与`equilibriumPressure`。六个主体区域`s0`到`s5`均为`chamber/tube`，`nozzle`为`throat/blob`；纯水场景全部区域的moles均为0，气嘴液量为0。

## 汇总

| 时点 | 总液量（mL） | 主体实际面积和（cm²） | 液体单独占满面积和（cm²） | 目标面积和（cm²） | 实际/目标面积 | `volume(area)`和（mL） | 容量相对液量 |
|---|---:|---:|---:|---:|---:|---:|---:|
| initial | 5930.576805 | 733.573670 | 733.589170 | 733.589170 | 99.9979% | 5930.363694 | -0.0036% |
| touch，0.750s | 5930.576805 | 591.443066 | 598.745268 | 598.745268 | 98.7804% | 5489.870615 | -7.4311% |
| final，触地后10s | 5930.576805 | 541.117679 | 553.560963 | 553.560963 | 97.7521% | 5288.833370 | -10.8209% |
| zeroGravityFinal | 5930.576805 | 733.580631 | 733.589170 | 733.589170 | 99.9988% | 5930.458665 | -0.0020% |

纯水腔的`targetArea`与`liquidOnlyArea`在四个时点相等。零重力最终目标面积和为733.589170cm²，落地最终目标面积和为553.560963cm²，减少24.54%。实际主体面积和减少26.24%。目标面积变化已经解释了两者差值的93.54%，说明总投影面积减少的主要来源确实是水向少数扇区重新分配后，管状腔`V(A)`的非线性改变各腔目标面积和。这一部分不是膜求解缺陷证据。

## 最终逐腔对照

| 区域 | kind/model | 液量（mL） | 实际面积（cm²） | 目标面积（cm²） | 实际/目标 | `volume(area)`（mL） | 容量减液量（mL） | 平衡压差（Pa） |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| s0 | chamber/tube | 3096.733799 | 211.97430 | 228.61138 | 92.723% | 2649.645291 | -447.088509 | 1265294.7 |
| s1 | chamber/tube | 693.761553 | 108.37104 | 104.56462 | 103.640% | 749.042544 | 55.280991 | 4454.2 |
| s2 | chamber/tube | 2.063301 | 18.35940 | 11.90283 | 154.244% | 10.272178 | 8.208878 | 4882.3 |
| s3 | chamber/tube | 7.748392 | 20.67111 | 15.52727 | 133.128% | 17.849118 | 10.100725 | 4906.9 |
| s4 | chamber/tube | 11.727498 | 18.03931 | 18.26357 | 98.772% | 11.303320 | -0.424178 | 4838.1 |
| s5 | chamber/tube | 2118.542261 | 163.70252 | 174.69128 | 93.710% | 1850.720919 | -267.821343 | 7771.9 |
| nozzle | throat/blob | 0 | 0.16410 | 0.67040 | 24.475% | 0 | 0 | 1265294.7 |

最终液体集中在s0与s5，两腔合计占总液量87.9%。它们的实际面积分别只达到目标的92.7%和93.7%，按各自`V(A)`换算少容纳447.1mL和267.8mL；其他少水腔的面积超出目标只能补回一小部分。主体`volume(area)`和最终比记账液量少641.743435mL，即10.82%。初始和零重力对照的同一差值只有0.004%和0.002%，所以这不是量具固定偏差。该差值出现在接触场景，但现有证据尚不能在膜、面积、接触约束与液量分配之间单独定因。

## 判断边界

- 不能把26.3%的总投影面积减少整体称为缺陷。约93.5%的面积差由真实液量重分配和既有管状`V(A)`目标变化解释。
- 同时也不能把全部差异归给`V(A)`。触地时主体实际面积已低于目标1.22%，10秒后低2.25%；以`volume(area)`计算的容量缺口从7.43%扩大到10.82%。膜、面积、接触约束与液量分配共同待查，不能先指定只有接触约束导致残差。
- 最终单步压力与液体转移诊断见[pressure-transfer](../pressure-transfer/README.md)。现行液面规则会产生流向更高膜压腔的实际转移，但s0在final时因容量余量为0而没有继续流入。本次仍没有区分各项约束对s0和s5面积残差的贡献。

## 复现

逐腔入口直接放在基线探针中：

```bash
python3 scripts/dev/amalgamate.py \
  --harness data/investigations/liquid-weight-shape-baseline/liquid_weight_shape_main.swift \
  -o /private/tmp/balloon-water-shape/liquid_weight_shape_chambers.swift
swiftc -O /private/tmp/balloon-water-shape/liquid_weight_shape_chambers.swift \
  -o /private/tmp/balloon-water-shape/liquid_weight_shape_chambers
/private/tmp/balloon-water-shape/liquid_weight_shape_chambers \
  --chamber-accounting \
  --head b62325eb4f13b2bafc93f73dd2c61277cf8cbb3a \
  > data/investigations/liquid-weight-shape-baseline/chamber-accounting/donut-chambers.json \
  2> data/investigations/liquid-weight-shape-baseline/chamber-accounting/donut-chambers.stderr
```

运行stderr为空，没有触发`recoverCollapsedBalloon`。
