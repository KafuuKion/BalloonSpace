# 最终候选索引与SSF依赖定向复核

2026-11-16。浏览physics的69个逐尝试条目及product/asset的98条，按方法时期、用户裁决、当前采用、版本及高影响数值抽查原始回执、实际源码或Git元数据。未逐项独立复验全部试验。候选文件在审阅时的SHA及mtime载于同名JSON；owner继续修订后以新文件重核具体问题。

## SSF条件性依赖

此前脚本审计把`ssf_standard`统一称历史模块有误，已更正`scripts-audit.md/.json`。当前`packaging/liquid/build-profile.json:355-360`列入Provider与NativeGenerationTool；`CustomShapeAuthoringProvider.swift:31-39,92-103,132-153`按编译profile及bundle manifest配置python、driver和repository；`CustomShapeNativeGenerationTool.swift:8,97-103,147-148`对该repository中的14个`ssf_standard`模块计算闭包并使用`python -I -B`运行driver。它们属于条件性的产品作者功能依赖。

主项目`scripts/ssf_standard`有名单中7项，另外7项和driver在旧工作树Runtime的preservation索引里有与旧provider manifest各自SHA一致的成员。保留的`data/investigations/svg-single-cavity-export-20261028/input/CustomShapeAuthoringProvider.json`指向的旧App repository和driver路径现不存在；实际provider可指向独立repository。1.5.17交付App的Resources元数据检查未发现同名provider manifest、Runtime或driver，其BuildInfo是`nc7-ordinary1x-daily-svg`、build43；未运行App，不能据主树7/14判断产品整体损坏或功能已启用。

## 需修正或收窄

- physics `solution-a-1_5_16-step2-suite.goal`称验证build42固定版本，而该条自身method_epoch/unknown和`solution-a/README.md:67-103`把Step2 harness与后续Checkpoint3打包区分；Step2无独立bundle hash绑定。改称「1.5.16候选Checkpoint2固定Core harness」，build42保留给后续打包事实。已通知owner。
- physics `v2-face-only-neck.observations`写产品手感未通过；原始`docs/handoff/v2-membrane-energy-and-pressure-2026-09-23.md:37-39`写固定支撑Notes释放数值比留边对照变差、松手行为未验收。应写明数值变差及手感未验收。已通知owner。
- product `donut-e5af`合列run-02和run-06，身份字段只列e5af；后者使用ordinary-raster overlay，`data/investigations/donut-app-metal-offscreen-e5af649e/README.md:18`记录其独立scope与输入。应分列对应源/overlay身份或拆成两条，不将run-06正结果绑定到无overlay的run-02。已通知owner。

## 支持的限定事实

- Q82四档速率的用户方向选择与隔离分配验证范围，在`LOCAL-SCHEME-SOURCE-CORPUS.md:11954-11958`可定位；它不覆盖其他形状或完整World。
- R28 Dock回执`.../dock-surface-ownership-r28/real-dock-manual-gate/RESULT.json`保存用户「本次已成功」及特定App/场景，索引标为单次实测符合回执。
- Bunny普通气嘴双耳要求撤销及Bunny/Cookie短粗反馈的用户消息，已从保全池按SHA `84efa614bfcca85a90601a935a472b83641a14f66df1e337169e54fd7b35daaa`恢复，分别对应2026-10-28及10-29原话；其他3D艺术批准若仅有云端回执摘要，应继续标为转述。
- 1.5.17三项数值是harness对`world.stepOwned`计时换算的Core等效速率；2.1 ABBA报告的29-31次/秒是诊断开启时normal层每表面presented drawable率。两者时间、环境、分母和身份分开，均按各自证据范围表达。
- 旧f175与c3df分别映射到c853和3a8b，348生产构建输入相同；索引上一版误并映射已修正，不能由此推断两个完整Git树相同。

待确认：每项用户原话与所有167条的逐字段源文本并未全部独立复验；以最终owner修订版本核对上述三处，云端原图及完整运行状态按已列证据边界保留。
