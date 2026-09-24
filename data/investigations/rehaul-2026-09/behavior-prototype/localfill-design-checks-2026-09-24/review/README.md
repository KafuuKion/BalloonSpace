# 独立审查复算（2026-09-24）

审查者脚本（chk*.py，依赖同目录front.py与shapes.py，front.py与`../folf/front.py`逐字相同）与编排者重跑输出（out_*.txt），外加编排者的颈部开启压力换算neck.py。对应设计文档`docs/handoff/v2-single-cavity-local-fill-design-2026-09-24.md`第13节「审查处理」。运行：`python3 chk6.py mu`、`python3 chk6.py rate`，其余直接`python3 chkN.py`，每个不超过约2分钟。
