# 测试夹具来源

- `xpbd-experiment-results.json`：复制自`data/physics/xpbd-experiment-results.json`，由`scripts/physics/xpbd_ring_experiment.py`（v5，v1.3实测标定参数）生成。Swift参考试验对照它，容差见`docs/development-guide.md` 3.3。
- `pressure-curve.csv`：复制自`data/physics/pressure-curve.csv`，由`scripts/physics/derive_defaults.py`生成。

重新生成Python结果后需同步复制到这里，并在`PROJECT_STATUS.md`记录。
