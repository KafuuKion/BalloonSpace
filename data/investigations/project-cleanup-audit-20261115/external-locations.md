# 项目根外位置发现

核对日期：2026-11-15。范围是项目根外可能属于BalloonSpace的工具工作目录、旧数据根、应用支持目录、缓存、`/private/tmp`和`~/Documents/Codex`项目载体。仅做路径、项目标记和文件系统metadata核对；没有清理、移动、压缩、Git管理操作，也没有打开临时样本文件或通用会话日志、凭证。

核对了2026-11-14空间清单和工作树分类、项目布局、生命周期索引、2026-10-14外部根迁移ledger及Codex日期目录清理报告。当前主仓库的递归metadata清点由主agent执行；本记录只确定外部扫描边界。目录stat里的`size`是目录inode元数据，不代表目录占用空间。

## 发现结果

|位置|用途和归属依据|是否混有其他项目|扫描范围|
|---|---|---|---|
|`~/.codex/worktrees/__deprecated/`下6个`BalloonSpace`目录|6个精确路径均由`GIT_OPTIONAL_LOCKS=0 git rev-parse`确认，Git common-dir都是主仓库`.git`。目录和mtime见JSON|每个Git根确认为BalloonSpace；共同父目录另含一个未识别目录，故不扫共同父目录|6个逐根纳入`external-scan-roots.json`；只确认路径身份，不操作worktree|
|`~/.codex/worktrees/__deprecated/v2-n3-product-bridge-2026-09-26`|96B目录，仅有0B`.codex-worktree-name`文件；最大深度3未见`.git`、`Package.swift`或`Sources/BalloonSpace`|未确认|按主agent要求作为孤立空/marker-only路径纳入根清单，不能认作Git工作树|
|`~/.gemini/antigravity/worktrees/BalloonSpace`|目录名指向BalloonSpace；当前不是Git仓库，顶层只见`external_audit_solutions`|子内容未读取，无法判定|整根纳入metadata扫描|
|`~/.claude/worktrees`|精确路径不存在；没有读取Claude通用项目会话或聊天记录|不适用|不纳入|
|`~/.kiro`|最大深度5的BalloonSpace目录名查找无命中；未读全局配置或凭证|不适用|不纳入外部根；项目内`.kiro`配置已属于主仓库|
|`~/Library/Application Support/BalloonSpace*`|找到`BalloonSpace`、`BalloonSpace-NC7`、`BalloonSpace-NC7-Ordinary1x`、`BalloonSpace-NC7-DonutAppProposal`、`BalloonSpace-1x-Candidate`五个直接子目录。`SettingsStore.swift`确认默认设置位置，NC7 packaging profile登记项目存储命名空间|目录名显示为项目专属；内容未读|五个目录分别纳入主扫描根清单|
|`~/Library/Caches`|直接子目录名未找到BalloonSpace或`packaging`登记的bundle ID（`dev.kion.balloonspace`、`com.balloonspace.svg-next-candidate`、`com.balloonspace.nc7-ordinary1x-daily`）|无项目专属直接子目录命中|不纳入；只做一级目录名核对，没有递归扫描整个Caches|
|`/private/tmp/bs-*`|找到4个`bs-r141-optical-isolated-*`目录；项目`data/README.md`有同前缀的IPC路径记录|路径名前缀指向项目；目录内容未读|4个目录纳入主扫描根清单|
|`/private/tmp/balloon*`普通文件|找到`balloon_live_sample.txt`（228476B）、`balloon_live_sample_2.txt`（663844B）、`balloon_worktree_review.py`（6026B）。只读取路径和metadata，未读取内容；审阅脚本mtime为2026-11-15，保留其正在使用的可能性|由文件名识别为项目相关，文件内容归属未核实|三个文件纳入`external-scan-extra-roots.json`，仅扫描metadata|
|`~/Documents/Codex`|这是混合任务载体，包含多个日期任务和其他项目；没有把整个目录纳入扫描。挑出151个不重叠子根：按目录名识别的BalloonSpace载体，或具有`Package.swift`且含`Sources/BalloonSpace`的源码包。已确认54个源码包，54个均被当前根清单覆盖。候选来自`2026-10-03`至`2026-10-08`、`2026-11-06`、`h27`、`h28`、`c1`十个顶层组|总体容器混合；单个子根由项目目录名或源码包标记识别，完整内容由主agentmetadata扫描|151个子根纳入根清单；不扫日期父目录。6个2026-10-03至10-08历史日期目录另有未决owner/activity事项，详见现有验收报告|
|`~/.Trash/BalloonSpace-recoverable-cleanup-20261114T0350Z`和`...T0355Z`|两批均能stat，合计9个精确目标leaf全部存在。来源是项目`data/build-cache/swiftpm/tasks`缓存，批次回执分别记录407文件/343318522逻辑B和239文件/165698247逻辑B，实际物理回收均为0B|目标均来自本项目|两个批次根纳入extra roots，扫描仅限这两个项目专属目录；没有遍历或清空其他Trash内容|
|`~/Documents/Dev/BalloonSpace-data`|当前不存在。项目布局和迁移ledger确认冷包、索引已并入主仓库`data/`|历史外部根属于BalloonSpace|不纳入当前扫描|

## Codex载体的补充根

首轮目录名筛选能定位源码包，但不会覆盖源码包旁边采用通用名称的缓存和证据目录。已确认以下6个父级只承载BalloonSpace项目内容，因此单独列入`external-scan-supplement-roots.json`，由主agent补扫并按inode去重：

- `accepted-round-window-xiisbj_0`、`accepted-round-window-dgul0055`、`accepted-round-window-0ubtj4sa`：三个`source/Package.swift`均声明`name: "BalloonSpace"`；各自父级还含`.module-cache`、`.tmp`、构建目录、基线包和日志。
- `accepted-liquid-native-6ryoj93w`：含5份BalloonSpace源码包、`.module-cache`、`.tmp`、基线包和证据。
- `nc7-ordinary-1x-f04659ef`：README标明其为BalloonSpace NC7源码/资源补丁，父级包含`preimage`、`static-replay`、`overlay`和通用命名的补丁、核对文件。
- `v1-native-validation-2026-10-06`：父级直接含BalloonSpace App、`swift-scratch`、`clang-module-cache`和`swiftpm-cache`。

这6个父级覆盖主根清单中的51个子根。主扫描需合并父子路径后按inode计一次，避免父目录和已列子目录重复计量。

## 记录中的缺口和权限结果

- 迁移ledger记录旧`BalloonSpace-data`根有2个文件、16392B，并移入`__deprecated/storage-consolidation-20261014/empty-external-root`；当前旧根和记录的暂存目标都不存在。ledger引用的`root/retire-external-empty-skeleton.json`也不存在，属于缺文件，不是权限拒绝。原外部根不作为现存扫描目标。
- Application Support一级项目名核对中，系统拒绝读取以下无关Apple目录的metadata遍历：`CallHistoryTransactions`、`CloudDocs`、`com.apple.sharedfilelist`、`Knowledge`、`com.apple.TCC`、`FileProvider`、`AddressBook`、`FaceTime`、`DifferentialPrivacy`、`CallHistoryDB`。五个BalloonSpace直接子目录均能读取；拒绝路径不按空目录处理，也不纳入项目扫描。
- 精确Trash批次与9个目标路径均可读取，没有TCC拒绝。没有递归读取整个Trash。

## 扫描清单

- [外部扫描根清单](external-scan-roots.json)：当前168个绝对目录根，其中`~/Documents/Codex`的151个项目子根覆盖54个确认源码包。主agent已报告扫描初版182项；当前清单剔除14个`Sources`/`Tests`内层目录，执行汇报应注明实际使用的根清单及其哈希。
- [外部补充扫描根](external-scan-supplement-roots.json)：6个只按父级容器识别的BalloonSpace目录，用于补齐通用命名缓存和同级材料。
- [外部追加扫描根](external-scan-extra-roots.json)：3个临时文件与2个精确Trash批次根。
- [机器可读发现与metadata](external-locations.json)记录路径归属、stat信息、查找来源和访问失败。
