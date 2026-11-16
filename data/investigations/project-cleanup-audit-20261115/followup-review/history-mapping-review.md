# Git历史映射与实验检索只读审计

2026-11-16。范围为保留映射、当前入口和少量对象存在性抽样；复用已有3201提交和1626 refs快照，不重验全部对象、body或产品。以下数量是映射文件之间的键值连接统计，不是对象完整性复验。

## 映射链与实测

11月15日事务说明`data/investigations/project-cleanup-audit-20261115/execution/git-transaction/README.md:7,17-21,27-30`记载3197 commit、34479 tree和refs映射；1414改写commit与8474改写tree原始metadata在压缩载体，711个批准移除的大blob不在其中。旧源码应先查commit-map，再读映射后版本；精确旧父图需要在独立库按说明恢复metadata。冻结记录原文保留旧OID和路径。

10月30日第一轮`ID-MAPPINGS.json`原链接已失效，但经现行source helper从`remaining-inputs/pool.tar.xz`按SHA256 `c9624815173317cec5c941f52d4ab92d125181639b6abb23287dc0434e1088c5`读取成功。其1380条旧commit映射的全部目标均是11月15日commit-map的键，可做两段精确连接。6777个旧tree映射目标中5550个直接连接11月15日tree-map，余下1227个全部通过10月30日060601Z的tree映射接入，故该两轮样本6777/6777有完整OID链。060601Z载体SHA为`4f09a2e811c9c5b232ee9eed06faed238b9422ede38a973a2258ec9bd1c91c75`，其中1234个tree映射、6个ref映射、0个commit映射。223条旧ref中214个名称出现在11月15日ref-map，其中213条中间OID一致；其余1个branch发生后续推进，见下。9个缺名均为Codex checkpoint tree ref，6个先经060601Z、3个直接进入11月15日tree-map；9个最终tree均经只读`git cat-file -e <OID>^{tree}`实际可读。它们的ref名称确已不在11月15日清单和当前快照，名称何时、为何消失没有找到可靠回执；对象身份可解析，不能将其消失原因说成已证实的正常清理。

- `c3df95ef744bf1d7206fb28b5f2c0d83893c0c4b`物理对象和直接`git show`均失败；11月15日映射为`3a8b386afbd4023933ee13fd1de07ddda8268a10`，后者`Sources/BalloonCore/PhysicsWorld.swift`可读。
- `f175e8d15e709a3cd3a952e0e000af1b58335e35`物理对象和直接源码读取失败，映射为`c853baa484b33e4fcf14dd9d6d9c0263889e424e`，同源码路径可读。
- `2e929372f0067f2fbe210bafdd84fd3292d93856`经10月30日映射为`dd249e94dda60e103bb8ffed643163961dca45b5`，再映射为`dd34001c5de7cba1a3c45058eecfd46d3295b46f`；旧对象物理不存在，但完整旧OID通过现有replace可读取该源码，映射后也可读。缩写`2e929372`直接解析失败；`c3df95ef7`同样失败。replace兼容、物理存在、缩写解析是不同状态。

10月14日迁移本身没有改写历史，见`data/investigations/storage-consolidation-20261014/git/README.md`。其21棵worktree HEAD中19个经10月30日首轮及11月15日两级映射、2个直连11月15日映射；其157个commit型branch/tag记录中135个经两级映射、22个直连11月15日映射，均有OID链。现有worktree-relocation-map、branch-and-tag-refs-before、两轮旧映射及新映射分散，没有统一解析入口。该统计不覆盖其他库或dirty正文。10月14日工作树迁移映射与退役回执提供路径、身份及阶段信息，11月15日已退役旧工作树。应先使用旧路径、来源hash查preservation索引；同路径多版本须指定hash，不能将旧工作树路径直接当现存checkout。历史独立Git需按`preservation/README.md:35-51`使用专用store与快照，不能假设属于主库提交图。GitAI opaque命名空间继续按其恢复入口只读保留，不能因Git对象映射推断其内部引用已更新。

## 应修入口与保留范围

1. 当前入口需要统一注明11月15日两阶段身份查询、旧完整ID和缩写的歧义处理、10月30日两个映射载体位置、旧工作树路径查询；`CURRENT-GIT-MAPPING-20261030.md:3`应保留形成时事实并加后继入口，其原ID-MAPPINGS链接当前缺失。`PROJECT_MAP.md:1-7`仍把11月7日线路称当前，需增加11月15日暂停与清理覆盖说明。`PROJECT_LAYOUT.md:17`旧5个App数量应明确历史背景，当前最终报告为3个。
2. `PROJECT_MAP.md:304`、`docs/requirements/confirmed-current.md:154`、`PROJECT_STATUS.md:1534`将preservation README标作r67 JSON/RECOVERY原件，目标是源码读取指南，应恢复准确指向或明确原件载体及读取方法。先确认原件是否可读，不用猜测替换。`preservation/README.md:14`称可按路线名称检索，但helper `read_preserved_source.py:242-252`只搜索证据reference/path/SHA；两个具体route_id在JSON存在但这些字段不含该字符串。
3. 对仍作为活动操作入口的脚本、示例及文档，针对精确旧SHA/已迁移路径补解析器或更新调用；事务构建示例`git-transaction/README.md:主agent操作入口`是历史操作，不应误认可直接在当前主库重跑，需明确历史标签。搜索范围应从根入口、scripts、当前requirements扩展到仍被标记CURRENT的专题，再逐项判断，不批量替换。冻结receipt、日志、命令及历史文献保留原始字节，旁加迁移索引与时间上下文。
4. 当前证据支持文档、索引及只读解析器修复，未见为可查询性再次改写Git对象或refs的必要。重复重写将产生新身份和映射链，不能填补已移除的blob。保留现有refs、对象、签名信息及GitAI；如后续发现特定损坏，单独列对象、期望行为、保全与授权再决定。

## 统一实验索引方案

沿用`data/investigations/project-cleanup-audit-20261115/preservation/`现有主题，在此增加单份逐尝试JSONL及Markdown浏览入口，复用已有`local-experiment-lessons`、`worktree-experiment-lessons`、`route-bindings`、`docs/reviews/external-audit-20261114/SCHEME-OVERVIEW.md`、`DECISION-REGISTER.md`和原文语料，不复制正文。保留路线与尝试的多对多关系；每条记录稳定ID、标题与别名、目标、方法、时间和状态、场景及条件、观察和可适用结论、未知、源码旧/新OID及dirty补丁身份、前后继/决策关系、证据原路径/段落/哈希/载体/可读取状态、来源类型、审阅状态和更新日期。显式区分用户裁决、原始观察、二次归纳，空值标注未知、未读、源不可读或不适用；不把暂停、未采用或无搜索结果写为失败。先对已审材料建索引并标注覆盖范围，再按需求分批回读。

轻量只读CLI支持按目标、方法、结论、时间、状态和关键词过滤，输出条件、证据读取入口和未知；查询旧SHA时要求至少明确唯一前缀，枚举全部命中并区分来源库、映射轮次、replace与物理对象，不唯一时拒绝自动选取。Markdown按主题浏览及给出查询例子。至少用「局部充盈逐顶点与逐三角」「gate1零步在sweep0.3」「窗口挤压卡顿所有方法及1.5.17采用情况」验收：前两例现有材料可回答有限范围，第三例须跨来源核对，不能把不完整索引的零结果作为不存在。索引结果须可回溯具体来源，源码正文另由现有helper读取。

待确认：9个checkpoint ref名称消失的时间与原因、所有历史路线的语义及全文可读取范围；本次未重跑全对象核验或产品测试。

## 进一步核实与可复现命令

单一OID不一致是`refs/heads/codex/v2-c2-g-integration-2026-09-27`：10月30日HEAD映射`dd34001c5de7cba1a3c45058eecfd46d3295b46f`，当前branch指向`5de45ce27771f4b5e5e26150136d4589b72fc2d0`。关闭replace后执行`git merge-base --is-ancestor dd34001c5de7cba1a3c45058eecfd46d3295b46f 5de45ce27771f4b5e5e26150136d4589b72fc2d0`返回0，证明历史点是当前头的祖先，说明分支后续推进；不把两者合并为同一身份。9个树ref名称缺失，tree均可访问；不建议重新创建原ref，先保留旧ref与映射链的目录。确认批准移除的711个blob和早一轮139及128个blob不由映射恢复原字节；是否有其他独立副本需按OID或文件单独定位。

以下均在项目根执行，实测命令成功。按11月15日map对短ID唯一性校验后读源码：

```sh
python3 - <<'PY2'
import json, subprocess
m=json.load(open('data/investigations/project-cleanup-audit-20261115/execution/git-transaction/run-final/commit-map.json'))
hits=[(k,v) for k,v in m.items() if k.startswith('c3df95ef7')]
assert len(hits)==1, hits
print('old, mapped:', *hits[0])
subprocess.run(['git','show',hits[0][1]+':Sources/BalloonCore/PhysicsWorld.swift'],check=True,stdout=subprocess.DEVNULL)
PY2
```

跨10月30日首轮与11月15日按短ID查找，先将压缩载体原件提取到系统tmp，helper校验SHA后输出：

```sh
python3 data/investigations/project-cleanup-audit-20261115/preservation/read_preserved_source.py --source ~/Documents/Dev/BalloonSpace/data/investigations/external-agent-handover-20261030/git-cleanup-20261030T041459Z/ID-MAPPINGS.json --sha256 c9624815173317cec5c941f52d4ab92d125181639b6abb23287dc0434e1088c5 > /tmp/balloon-history-review/map-20261030.json
python3 - <<'PY2'
import json,subprocess
a=json.load(open('/tmp/balloon-history-review/map-20261030.json'))['old_to_new_commits']
b=json.load(open('data/investigations/project-cleanup-audit-20261115/execution/git-transaction/run-final/commit-map.json'))
hits=[(k,v) for k,v in a.items() if k.startswith('2e929372')]
assert len(hits)==1, hits
old,mid=hits[0]; new=b[mid]; print(old,mid,new)
subprocess.run(['git','show',new+':Sources/BalloonCore/PhysicsWorld.swift'],check=True,stdout=subprocess.DEVNULL)
PY2
```

旧工作树路径的正文读取实测：

```sh
python3 data/investigations/project-cleanup-audit-20261115/preservation/read_preserved_source.py --source ~/Documents/Dev/BalloonSpace/data/worktrees/h1-zerostep-20261030/Sources/BalloonCore/ContactSolver.swift --sha256 d27b80884f56beef39438a7d3de1bcb754e692a323046c6a3ae3b31e00aaddcb > /dev/null
```

如需显示源码，将`stdout=subprocess.DEVNULL`去掉或将`> /dev/null`换为指定输出路径；短ID唯一性只在所选映射文件中得到验证，统一解析器还需跨全部已知身份空间消歧。
