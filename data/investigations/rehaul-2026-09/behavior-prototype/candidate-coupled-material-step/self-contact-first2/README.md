# 同步自接触首2帧真实反例A/B

本实验用同一个binary、同一treble真实资产、deflated初态、共同`X(fill)`、sharedCavity全腔压力、材料、质量和固定预算，唯一差异是`selfContact:.disabled`与`.barrier`。第1帧fill=0.008333，第2帧fill=0.016667。每帧保存382个粒子的全部坐标和每个Gauss-Newton外层诊断。

|模式|帧|停止|净面积相对初始增长m²|面积残差m²|全腔压力N/m|真交叉|反向三角|min detF|限步次数|min scale|耗时ms|
|---|---:|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
|disabled|1|converged|4.53559e-4|1.00034e-5|-0.200069|0|0|0.812062|0|1|15.46|
|disabled|2|invalidTopology|8.93064e-4|-1.81179e-5|0.362357|2|0|0.684256|0|1|4.16|
|barrier|1|converged|4.53559e-4|1.00034e-5|-0.200069|0|0|0.812062|0|1|49.52|
|barrier|2|converged|9.21601e-4|1.04187e-5|-0.208374|0|0|0.803786|3|0.0541277|64.42|

实测结论：disabled精确复现第2帧2组严格真交叉；barrier第2帧保持0交叉、0反向且净面积继续增长，没有靠冻结通过。本结果只覆盖这2帧，不等于完整接触行为通过。共同X仍直接改变颈参考度量，因此颈压力门未满足。

运行：

```bash
bash data/investigations/rehaul-2026-09/behavior-prototype/candidate-coupled-material-step/run-self-contact-first2.sh
```

完整数据见`results.json`，终端摘要见`run.log`。
