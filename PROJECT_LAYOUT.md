# BalloonSpace目录职责与资料生命周期

本文件是目录定义的统一入口。共享执行指引位于`AGENTS.md`，当前项目状态位于`PROJECT_STATUS.md`；历史文档保存其形成时的事实，使用时沿当前索引解析代码身份和旧路径。Mac和云端使用相同相对职责，按各自项目根定位。

## 项目根

|路径|用途|当前处置|
|---|---|---|
|README.md|面向所有读者的简短导航|保留，链接现行状态和标准|
|AGENTS.md|共享agent项目指引|保留，目录定义引用本文件，删除相互冲突的旧副本条款|
|PROJECT_STATUS.md|唯一主要当前状态入口|保留简明现状与下一步，旧阶段记录归入有日期的历史入口|
|PROJECT_MAP.md|当前源码和维护入口地图|按现行profile（`nc7-ordinary1x-daily-svg`，`scripts/build_app.sh`据`packaging/liquid/build-profile.json`判定）和现存工具更新，旧路线地图保留历史身份|
|Sources/|产品及相关工具源码|1.5.17 build43 的源码身份见PROJECT_STATUS；`claude/2d-continuation`上的Sources承载2D引擎续做。结构整理不隐式调整实现或启用旧候选|
|Tests/|测试源码及与其一起版本化的固定夹具|保留在根；具体执行由当前Package/profile决定|
|Package.swift|当前SwiftPM配置|现行profile的模块，三个test target（2026-12-05起）和开发探针`sidepress-probe`|
|Resources/|运行所需资源及明确批准的资源源文件|按构建profile打包，保留原始艺术源及来源|
|balloon-assets/|作者资产、SVG及生成参数|与Resources的产物/源关系写入资产入口，避免静默互相覆盖|
|scripts/|现行可复用工具与有明确标签的历史工具|区分只读、构建、运行、生成资源与维护动作；历史专项按原输入解释|
|packaging/|版本、profile、打包和源码身份配置|按profile区分generic与SVGNext，不将版本号混写为同一来源|
|docs/|需求、设计、开发说明、交接和审查|现行入口简明；历史报告保持结论和来源|
|data/|需要持续保留的过程资料、条件、结果、索引和冷载体|按下表及主题归属维护|
|build/|选定的可运行交付App|不入Git，内容随机器不同；保留版本与用途见当前状态；过时与残缺产物单独整理|
|.git/|普通代码历史、分支及保全映射所需对象|由单一owner维护，保留已确认的有价值历史|
|.gitignore、.git-ai-ignore|本项目版本控制与追踪范围|保持输入、输出、冷载体和缓存的职责一致，忽略不等于移除已跟踪数据|
|.claude/、.swiftpm/|实际在用平台或IDE的项目配置（2026-12-07 本检出没有.kiro/、CLAUDE.md、.cursorrules）|只保必要配置；通用目录规范仍来自本文件与AGENTS|
|__deprecated/|可丢弃的回收目录|唯一有用内容先留在正常目录；按用户安排清空|
|.DS_Store等文件管理器元数据|本机临时元数据|忽略，不作为生产代码、实验结果或源码身份变化|

## data与临时输出

|位置|用途|
|---|---|
|系统/执行环境tmp|新测试的一般临时输入与输出；使用平台临时目录API，不硬编码某台Mac路径|
|data/test-data/untracked/<task>|需要暂留的较高价值测试数据，保持ignored并及时处置|
|data/test-data/tracked/<task>|写入后已确认极高价值、带来源/理由/成员清单的测试资料|
|data/tmp/test-data/|旧项目内临时位置；新增输出改用系统tmp，现存内容按实际价值归题或退役|
|data/investigations/<topic>/|具体研究、问题调查与阶段结果；有用代码、输入和结论归入实际主题|
|data/tests/|既有测试记录；新增一般运行产物使用系统tmp，需要保留时按专题及价值处理|
|data/exports/|明确对外交付、来源包与交付回执；已过时展开环境按价值精简|
|data/archives/|有价值冷载体、成员身份及读取说明；不默认保存全部旧环境|
|data/indexes/|目录生命周期、历史尝试、身份和路径的查询索引；不复制大型正文|
|data/build-cache/swiftpm/|main/dev及明确登记的短期任务缓存，按需创建|
|data/build-evidence/|有源码身份的简短构建与诊断证据|
|data/worktrees/|确需新建的注册工作树的统一位置；现有工作树以`git worktree list`为准，用完按Git生命周期移除|
|data/assets/|非交付资产调查、来源和有价值的输入资料|
|data/perf/、data/physics/、data/research/|既有专题资料；按历史尝试索引跨域发现，不为表面统一强制搬迁|
|data/source-candidates/|有明确身份和用途的源候选；当前采用状态需单独说明|

目录按实际需要创建，表格不要求预建空目录。测试源码和固定夹具保在源码体系；运行产生的临时数据遵循tmp与价值晋升规则。证据是否曾被跟踪、所在目录名和旧ACTIVE标签，都须结合当前用途解释。

## 历史与恢复

具体尝试按目标、做法、条件、结论和适用范围查询。源码引用保存来源库、旧ID、映射后ID及必要补丁身份；路径保存原始标识和正常保留位置。旧报告、日志、签名包和BuildInfo保持原字节，当前入口给出准确的后继和读取方法。

对已批准舍弃的大raw，查询结果指向保留的结论和条件说明；原字节可用性单独记录。保留集合以正常项目目录为依据，不依赖回收目录或系统回收站。
