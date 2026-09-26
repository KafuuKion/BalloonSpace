# P3-HOLD-RED全量结果

2026-09-26在分支`claude/v2-p3h-hold-2026-09-25`、提交`488bad3`运行。原始汇总为`full-red-P3-HOLD-RED-20260926-004458.log`，每项红控原始输出在同目录`red-<编号>.log`，绿门原始输出也保存在同目录。本页仅摘录汇总行的判定；没有为本页重跑测试。

|轨|结果|
|---|---|
|KernelTests Accelerate与portable|各59/59|
|WorldTests四档（Accelerate、portable及两种确定性哈希）|各148/148|
|P3-M接触数学|12/12|
|变异红控|316项以`| ok`结束，0项`CHECK FAILED`|

`compare-green`四份都是148/148。与main原P3-H的146门对照，稳定变动为HD1、HD4、HD6，新加HD7、HD8；未固定哈希的两份另有W2哈希种子字段。登记表修正已落在`phase3-integration-bfd-2026-09-24/math/red-registry.tsv`：RA21改指HD2，R83和R85去掉W33，RN3改指W1、W14、W15、W50。以上证据足以合入P3-H刚体保持及登记决策288；Q78的F2死区候选仍在独立分支，未包含在本次全量里。
