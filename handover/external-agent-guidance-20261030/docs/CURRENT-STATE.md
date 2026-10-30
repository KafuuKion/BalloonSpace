# 当前产品与验证状态

观察时间：2026-10-30 05:54 UTC。当前阶段已收口，外部交接仍未正式交付；普通清理、最后用户Git128与最终装配状态见 CLEANUP-STATUS.md。

## 发布与源码身份
- 本机项目：`~/Documents/Dev/BalloonSpace`。
- 分支：`codex/v2-c2-g-integration-2026-09-27`。
- 当前实际已核 HEAD：`dd249e94dda60e103bb8ffed643163961dca45b5`（用户已执行第一轮139数据清理后的身份）。原提交 `2e929372f0067f2fbe210bafdd84fd3292d93856` / 原tree `81feb1621466dcf3c3f6c7ec4b11f80abee540e7` 是清理前身份，不能当当前tree。32项（31源叶+版本plist）实际提交，暂存区空。原stage基于旧HEAD `f76b666b32473c43b72248cb4da118aeb14481ed` 加31源叶，本机已核31源码与用户stage逐SHA一致；第32版本plist在独立v2配置补充中，云端该补充字节待用户提供。
- union为26 Core + 5 App源叶。此前GitAI trace2输出管道导致正常提交未完成；现提交已完成、trace2完整本地保存，GitAI归属等价尚未确认，不能冒称归属审计已闭环。
- 已构建 1.5.11 / build 37，binary SHA256 `019aa433f44f5cb7367d8ebf60fdb8f9cc4444b5ca2eaf8736e7e5e4de831a70`。仅确认正常启动、设置页、正常退出及原用户状态 hash 恢复。不是完整 App 验收。
- 必要 World 收口修复：union World `b2fdce837dd64c94f01fa03725a6c3b181eb8c646a19a91afcd53872369780ca` → `baab374402a95a57ed73169ba2edbda3fc8878c0ceadeb937a8df48238ba45cd`；已合流并构建1.5.12/build38。

## 已完成，严格限定范围
- 已保留纯气 1.3.0、独立液体 1.4.0、SVG 系列本地发布基线；不回灌返工已交付 1.3.0。
- 1.5.10 链：正常启动/恢复、混合新增删除、R23 曲线库真实编辑/压力预览/保存/重开/跨进程持久化、已保存库浏览退出与未保存草稿保护；R19 非法受保护设置非模态拒绝和恢复显示，合法 diffuse 修改可见。
- union 云端：完整 163 Core ABI 与 native-support link；材料系数、逐球质量、密度厚度及参考尺寸语义；旧球保留出生参数、新球用新值，混合存档恢复。参考尺寸不是批准轮廓重建，任意材料值未实物标定。
- R16 云端真实 InputRouter（AppKit 类型适配）与 runtime：自然下垂、圆角窗口路径、端点随窗、丢失 fresh-hit 后松手与取消、迟到 mouseUp 不重获捕获。**不等于真实 AppKit 派发/显示验收。**
- 一条 wet pressure/释放/fresh restore 路径通过，不是全部液体/共存验收。

## 已真实失败并修复限定尾段
原拟 1800 步连续流程仅完成 555 帧，删除已缩放/绳加载 Heart 后第 556 次 begin_substep 自交停世界。同一 539 checkpoint 重放基线在 554 后以同 body5/phase/reason 失败，保留一帧差异。固定后同 checkpoint、同删除新增尾段推进至 600；退场轮廓相对残差 max 5.55e-17 m，首采样消失 558，实际图显示平顺刚性向下退场。

这关闭该实用失败，不代表未运行的长流程通过，不代表平台实际 shader/交互/帧率通过。详见 Core 技术回执与 `OPEN-WORK.md`。

## 尚未验证
真实屏幕隐藏/恢复、鼠标 resize；新 union 绳交互、材料外观及混合参数平台恢复；完整 R18 系统/显示器组合；全部 R19 设置；R21 HDR/背景效果；任意库曲线生产 apply；长期持续用户视角动态审查；可见整 App 后续 60 fps。现有离屏和 Core 结果不得冒充这些。


## 平台候选与回读边界
- 1.5.12 / build 38 已真实构建，binary SHA256 `a210cb44bfcb641e0e05785a6f2b56b0ebc47570c2939e93a618d81eeb67bb9b`，World 为 `baab374402a95a57ed73169ba2edbda3fc8878c0ceadeb937a8df48238ba45cd`。
- 实际正常启动/菜单加球；native-ready显示非headless、3个可见surface与渲染提交成功、球已分配。CUA单App透明窗口截图空白不能证明桌面不显示；新绳/材料/hide/resize真实交互仍未验。正常退出、写入权安全收尾、原状态恢复通过。
- 本机stage原agent上传拒绝未执行；随后用户亲自提供附件，云端已安全解包并核1709manifest文件。缺当前liquid profile/plist及部分构建步骤，见BUILD-RECOVERY-GAPS；正在补齐，不宣称独立干净重建通过。
- 本方仍在做必要收口，不新开2D功能路线。

## 最后 Git 步骤尚未执行
用户已具体批准128数据内容（125日志+3旧系统快照）不可恢复删除，安排普通清理结束后本人Bash最后执行，云端交接说明可同时准备。其只读preflight已通过，apply尚未有完成回执；未来HEAD/tree/map不得预填。原2e929→dd249映射位于 `handover/git-cleanup-20261030T041459Z/ID-MAPPINGS.json`，第二轮结果须保旧映射并串接新映射，不覆盖旧回执；映射无法恢复已删数据。

配置v2本机已存在（11,301B，SHA81d2f96ff9d5d38ba3858be495d2b300fb4a029a5f2a3ff9b3fbf31752392848），可直接本地装配；云端未读其字节不作交付前置。本方不继续2D新开发，清理与交接继续。


## 本机后置实测（2026-10-30）
Git128 事务已完成，remaining_approved_oids 为空，移除128数据对象；当前 HEAD `dd249e94dda60e103bb8ffed643163961dca45b5`，映射 `handover/git-cleanup-20261030T060601Z/ID-MAPPINGS.json`。旧数据不能由映射恢复；旧 05:55 等待状态已失效。
