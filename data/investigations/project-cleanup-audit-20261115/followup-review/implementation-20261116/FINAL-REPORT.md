# 全项目整理实施结果

完成日期：2026-11-16。按用户「批准方案」执行，产品开发继续暂停。

## 当前结果

- 主工作树仍为1棵，保留1.5.17 build43及348项生产输入。全部输入元数据保持，复用既有核验哈希，生产文件新增重哈希0；其他owner的7份原有修改保持。
- 根README、目录标准、当前状态、项目地图、数据入口和开发指引已更新；9份原入口按原字节保留，原标题、锚点及行范围由document-history-map解析。Tests继续保留根目录，当前Package配置保持。
- 正式历史索引169条，附202个分支发现入口。统一查询可继续到旧commit/tree/ref、文档片段、原路径和源码正文。reader已修复路线字段漏查与压缩snapshot跳过，并支持原记录root的逻辑寻址。
- 普通测试数据默认系统tmp；高价值/极高价值规则沿用。45个旧tmp/untracked任务根的1019文件退出原位置：506份复用正常源，另外513份按416种内容冷存，新载体10,100,876B。关键报告导航按原任务列出，结论查询可直接使用。
- 34个外层残缺App目录退役，包含原35个.app目录；115份剩余文件都有正常恢复源。独有15份runtime元资料去重为14份，压成68,368B。
- 退役7,851个最小空子树根，共12,114个空目录；208条过时断链和27份Finder元数据移入回收。96条历史夹具链接保留，原1,395条有效链接全部有效。
- r67 JSON错链已改为准确定位说明。原始数组在11月15日批准E批次中退役，条件摘要、原件身份与执行依据已定位；说明页与原件标签分别表述。
- 开发启动脚本按profile使用独立dev产物，避免覆盖三个保留交付包；历史工具沿旧版本解析，不把旧原型合回产品源码。实际平台已有AGENTS入口，保留共同正文与目录标准。

## 验证和Git

[源码保护](source-conservation.json)、[身份与查询](identity-query-verification.json)、[reader正文恢复](reader-verification.json)、[退役后源文件读取](retired-source-readback.json)、[有效链接差异](valid-link-delta.json)和[工具修改](tool-changes.md)记录针对本次变更的检查。

最终[storage_check](storage-final.json)为ok=true，0错误、0警告。核验围绕目录、身份、引用、恢复和工具行为开展。当前Git历史体系保留，以跨轮解析补当前入口；9个历史checkpoint名称的消失原因仍按审查记录保持未知，其最终tree可读。普通本轮文件变更按显式范围整合，不包括其他owner的原有修改。

## 空间与回收

正常项目普通文件分配量约4.58GiB；本轮回收目录约0.59GiB，含退役载荷、压缩前证据和独立恢复临时副本。记录时可用空间49,385,627,648B，约45.99GiB。[完整计量](FINAL-STORAGE.json)区分逻辑量、分配块、新载体和卷可用空间。同卷移动物理释放0B；卷空间还受其他工作影响。

可清空的本轮目录为`__deprecated/project-structure-20261116/`。有用源码、输入、结论和读取入口均留在正常目录，回收目录继续由用户处理。

## 恢复与留档

- [正式历史查询](../../../../indexes/experiment-history.md)与scripts/dev/experiment_history.py。
- [路径迁移索引](../../../../indexes/structure-migrations-20261116.json)，完整定义与移动日志已压缩并保持ignored。
- [App逐成员恢复](app-preservation.json)、[测试资料处置](test-data-disposition.json)、[关键测试任务导航](../../preservation/test-inputs-20261116/TASKS.md)。
- [文档调整](document-changes.md)、[r67修复](r67-repair.md)、[修改前副本载体](before-copies.json)及[新增证据压缩](evidence-compression.json)。新载体已独立完整恢复/回读；旧已验证载体沿用其回执。

收口中一次空父目录暂存目标与前批子目录的暂存父路径重名，无覆盖操作保持源；随后使用独立empty-parent-directories位置完成。源文件读取小样发现迁移结果kind标签被成员字段覆盖，已修正并再次确认定位；这两项均已收口。
