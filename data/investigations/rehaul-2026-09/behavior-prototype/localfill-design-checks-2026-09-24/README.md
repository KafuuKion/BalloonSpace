# 单腔局部充盈分配设计的数值核对（2026-09-24）

设计文档`docs/handoff/v2-single-cavity-local-fill-design-2026-09-24.md`的短小离屏核对，Python与numpy，只验证分配层的准静态序列，不含Kernel动态。原始运行目录在临时目录，此处为归档副本。

- `folf/`：设计1充盈前沿分配（主干）。`front.py`为分配求解，`shapes.py`为notes与bunny的简化区域图，`run3f.py`、`run4.py`、`run5f.py`为充气顺序、对称与拆分、放气用例；`f_*.txt`为充气序列，`q_*.txt`为放气、吹开、拆分与对称核对输出。
- `energymin/`：设计2中轴节点图能量最小化的示意核对与输出。
- `refevent/`：设计3逐三角事件续推，`load.py`与`geom.py`读`Resources/meshes`的notes与bunny网格，`checks.py`为各用例，`ck*.log`为输出。
- `orchestrator/tub.py`：编排者对1.x `LatexLaw.calibrated`归一浴缸曲线峰、谷与C支回峰点的复算。

- `review/`：独立审查的复算脚本（chk*.py）与编排者重跑输出，以及颈部开启压力换算neck.py，对应设计文档第13节。
