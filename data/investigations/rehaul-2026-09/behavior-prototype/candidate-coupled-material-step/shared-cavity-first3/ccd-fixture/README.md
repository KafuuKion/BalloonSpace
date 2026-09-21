# treble sharedCavity真实坐标BoundaryCCD夹具

日期：2026-09-21

状态：通过。1条真实正向夹具通过，2条针对同一夹具的负向控制真实失败。

本目录读取既有`crossing-replay/replay.json`，以第1帧全部坐标作起点，以第2帧减第1帧作线性方向，调用`BoundaryCCD.earliestContact`。该线性夹具不是原同步Gauss-Newton非线性outer轨迹，只验证这两个已保存端点之间的移动边界几何。

## 判据修正及授权

夹具初稿增加了「最早接触必须等于末帧严格交叉pair」断言。原版CCD实际先返回`67-68×76-77`，而末帧严格交叉是`67-68×77-78`和`68-69×76-77`。最早接触可以早于末帧且不要求最终仍为同一配对，所以旧断言测错了`earliestContact`语义。

在保留旧断言时，`investigation.json`已先写出独立几何证据，随后旧断言使进程退出133。root据此提出更强的替代门：tau处直接点到线段接触；稍早时刻有正间距；`0.9*tau`全边界严格扫描无交叉；停用CCD和把tau缩成0.5倍都必须红。用户随后明确批准这项具体判据修正，并持续授权项目内specific测试判据在符合项目方向时修改、合并或删除，同时要求记录理由并保留必要红绿。最终夹具按这一批准范围删除旧错误断言，没有使用「同一邻域」作为通过门。

## 正向结果

- `tau=0.8617417700455254`，满足`0<tau<1`。
- 第一条边为outer ring edge67，即顶点67-68；第二条为outer ring edge76，即顶点76-77。两条均为outer-body，不含nozzle或knot节点。
- 接触形式为顶点68投影到边76-77，投影比例0.8807404007033307，接触点为`(0.2657010767998923,-0.26416144149978005)m`。
- tau处两条线段最短距为0m，独立接触阈值为1e-10m。
- `0.9999*tau`处最短距为1.439138274356786e-7m，大于阈值。
- `0.5*tau`处最短距为7.229475429326625e-4m，大于阈值。
- `0.9*tau`构造的全边界位置经独立严格异号扫描为0组交叉。
- `matchesFinalStrictCrossingPair=false`保留为诊断事实，不参与通过门。

完整字段见`result.json`，绿灯输出见`green.log`。

## 真实红控制

`negative-control.patch`只把`BoundaryCCD.earliestContact`完整函数体替换为`return nil`。同一真实输入因此触发「expected real treble contact but BoundaryCCD returned nil」并退出133，见`negative-control.log`。

`half-tau-negative-control.patch`只把被验证时间从CCD返回的tau改为`0.5*tau`。独立点到线段距离为0.0007229475429326625m，大于1e-10m阈值，触发「returned pair is not in contact」并退出133，见`half-tau-negative-control.log`。这证明夹具不会因任意提前时间或恒真检查而通过。

一行复现命令：

```bash
bash data/investigations/rehaul-2026-09/behavior-prototype/candidate-coupled-material-step/shared-cavity-first3/ccd-fixture/run.sh
```

本夹具只证明纯几何CCD能检出这段真实端点构型的首次线性接触。它没有接入Phi、接触势能或动力学响应，不能声称修复treble sharedCavity第2帧。完整动态反例和径向拖拽仍等待接触API后另行裁决。
