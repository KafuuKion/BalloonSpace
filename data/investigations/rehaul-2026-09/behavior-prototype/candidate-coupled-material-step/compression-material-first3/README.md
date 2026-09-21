# 压缩抗性材料充气首3帧

在round径向门通过后，用compressionResistant、sharedCavity和barrier重放两形状原充气首3帧。共同X、质量、材料参数、`dt=1/120s`、2substeps和固定8个同步外层保持不变。

|形状|执行状态|净面积增长m²|末面积残差m²|末共享压力N/m|相对当前X最小detF|严格交叉|材料反向|总墙钟s|
|---|---|---:|---:|---:|---:|---:|---:|---:|
|round|3帧converged|0.00142690189|1.572782e-5|-0.314556|0.998544|0|0|0.174197|
|treble|3帧converged|0.00141830417|1.542324e-5|-0.308465|0.990971|0|0|0.298617|

两形状都实际增加净面积，没有靠冻结位置通过。表中最小detF取3帧全程最小值；treble第3帧本身为0.996705，低点0.990971出现在第1帧。`converged`只表示短数值入口完成；3帧不能覆盖完整充放气、接触长期稳定、ground或产品手感。共享压力符号按`(A_goal-A)/alphaA`解释，末态实际面积略高于目标所以为负。颈参考度量仍随fill直接变化，颈压力门未满足。

逐帧、outer诊断与完整坐标见`results.json`。复现命令：

```bash
bash data/investigations/rehaul-2026-09/behavior-prototype/candidate-coupled-material-step/run-compression-first3.sh
```
