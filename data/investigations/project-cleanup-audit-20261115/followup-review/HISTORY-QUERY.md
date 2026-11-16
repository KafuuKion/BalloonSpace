# 如何查询历史目标、方法与结论

2026-11-16审阅草案。当前索引共169条导航记录：70条物理/接触/窗口尝试、1条材料参考定义对照、98条产品/输入/渲染/性能/资产导航。另有17个物理主题概览和[202个分支发现入口](branch-discovery.md)。3,201条提交元数据与71,154条路径事件保存在ignored的压缩快照中，供继续按线索挖掘。

## 先看什么

- [物理、接触和窗口的逐尝试阅读版](physics-attempts.md)：方法版本、输入条件、观测、采用状态、来源和谱系。
- [产品、输入、渲染、性能与资产阅读版](product-asset-attempts.md)：历史报告导航和人工核查范围；自动摘录明确为检索线索。
- [补充gate1场景和Q82参考定义线索](extra-history-cases.md)。
- [Git身份映射与实际读取命令](history-mapping-review.md)：旧完整ID、短ID、tree、工作树与独立旧库分别处理。
- [现有正文读取入口](../preservation/README.md)：用原路径与SHA从正常保全载体读源码和输入。

## 可直接运行的审阅原型

在项目根运行，只读查询候选索引：

```sh
python3 -B data/investigations/project-cleanup-audit-20261115/followup-review/query_prototype.py --query Q82逐顶点参考

python3 -B data/investigations/project-cleanup-audit-20261115/followup-review/query_prototype.py --query gate1 --query sweep0.3

python3 -B data/investigations/project-cleanup-audit-20261115/followup-review/query_prototype.py --field goal --query 1.5.17 --query 移动窗
```

三例均实际执行并各命中1条。第一例给出逐顶点与逐三角材料定义、Notes输入和翻向/偏移观察；第二例给出gate1改善idle等场景、在sweep0.3仍冻结251帧及必须保留的dirty patch身份；第三例给出build43固定harness、移动窗结果、生产输入身份和采用范围。

|问题|原型返回的具体依据|
|---|---|
|局部充盈为什么从逐顶点转向逐三角？|2026-09-27决策原文：逐顶点快速/较慢送入分别66/10个参考三角翻向；逐三角120段可提交，其偏移和后续更长段另记。历史研发警戒值按原语境保存。|
|gate1零步修复解决了什么、还卡在哪里？|idle/dragcorner/corner冻结减少，但sweep0.3在gate2自接触把可行步长设0；旧基底提交与zero-step.patch分别记录。|
|1.5.16和1.5.17性能数字为什么不同？|Checkpoint2、Checkpoint6、build43分条。95.96、70.87、95.08属于各自候选/场景，Core计时与实时呈现节奏分别定位。|
|Donut纹理绘制失败后为何有PASS？|run-02的e5af与run-06的69a632加overlay代码组合分开记录；相应结论绑定各自来源。|
|哪些旧源能直接用Git读？|先经过跨轮commit/tree映射；未提交差异必须加对应patch；独立旧Git按专门store读取。|

可重复`--query`表示同时包含这些文字，重复`--field`限制字段，`--case`精确选条，`--json`输出结构化结果。默认全文匹配可能命中仍未知事项中的提及，目标定位可用`--field goal`。同一主题的直接观测、报告归纳和用户原话保留各自来源类型。

## 获批后的正式入口

将核定后的记录发布到既有`data/indexes/experiment-history.jsonl`和Markdown入口，开发工具进入`scripts/dev/`。保持一个正式记录集，topic文档及preservation正文按身份链接。补齐跨轮身份、旧路径和compressed snapshot检索后，查询即可继续到源码/输入正文。

未采用、暂停、准备、编译通过、固定场景通过和用户验收按实际记录分列。零匹配的含义是当前索引没有命中文字；全部保留提交和202个分支的发现层可继续提供线索。需要进一步排除某路径时，按命中的版本与条件读取所列原文和代码。

## 待确认

本轮形成首批语义导航和查询草案，未逐字段独立复核全部历史原始试验。部分代码OID、输入原字节和用户原话仍只有报告或保全位置线索，具体状态留在每条记录。旧raw的批准舍弃与现存代码/条件可读取状态分别记录。
