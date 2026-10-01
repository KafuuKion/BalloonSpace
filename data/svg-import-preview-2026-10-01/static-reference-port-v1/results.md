# 受控round静态移植实际结果

日期：2026-10-01。基线f25ba659c0a4e0cf6376684e04e6355ddb62880b。GPT-6Luna冻结9份原始源码和7份参考/历史文件，生产round仅核对原路径；GPT-6.1Sol移植9模块并新增bytesAPI/CLI，Root独立审查patch、全部冻结摘要与实际执行。代理的语法检查和Root本机数值执行分开记录。

## 执行与等价结果

Root实际执行run_validation.py，系统Python3.14.6、numpy2.5.1、scipy1.18.1、shapely2.1.2均实际import成功。没有安装包或联网。正例先串行，10红控及输入检查随后最多9个独立进程，各BLAS/OpenMP线程为1。总墙钟约2.880064秒，正例CLI约0.732秒；这些是静态验证耗时，不是App或物理性能数据。

生成mesh和冻结round-final完整JSON、全部数值及bytes逐项相等，差异0，SHA256=719c32043bfbc8c777c28e6caf27145a50c3c11e05dc4f760e5e48ed895c9eb3。不需要数值容差。三态、真实Δ、面积表、气嘴、loops、内点/MVC/三角和nc7元数据都包含于完整比较。sidecar是caller提供的冻结round-final bytes完整复制，不声称重新生成。

原v3完整C1至C12报告保存，C8/C11/C12失败仍可见；v3.2完整报告的适用门及C2全部通过。没有改原阈值或以弱门替代失败。10项历史round红控各自达到原目标：no_headroom→C8，delta_v3→C11，closing_v3/funnel→closingShapeOK，kink→kinkOK，knot_scale→knotOK，thin_tube→classOK及neckUniformOK，gathered→onlyStretchOK，top_ear→renderFlipOK，tube_dip→waistOK。body_sliver原main明确跳过round，孔洞红控不适用，没有将未运行项算通过。

6个输入SHA漂移、伪造shape、缺Δ、全零Δ共9项API拒绝全部成立；已有输出目录被CLI拒绝且4份结果文件SHA不变。12个进程案例全部exit0且断言通过，另有一次预期非0的覆盖拒绝。拒绝测试和目标门变红分别计数，不能混同认证成功。更多有限值、symlink和失败目录保留检查仍是port-review中的后续计划，本轮不称已执行。

所有生产Sources/Tests/Resources/Package、受控12份Python、冻结输入及17个原路径在运行前后无漂移；Root当前回读再次匹配。详细command、开始结束、进程耗时、完整日志、候选与双报告、差异清单和摘要在validation-run-v1。所有子进程正常结束，未启动App或改用户设置/存档。

## 当前界限与后续

只支持冻结166点无孔round参考，生成入口严格绑定6份真实输入SHA。不能把任意SVG改名round、补零Δ、借用内置round完成导入。旧研究main、sys.path和资产默认路径已移除，只接受显式输入；CLI须caller指定全新目录，不覆写已有目录。原较大bbox分支的临时全局阈值行为保持，认证必须隔离进程，不能共享线程调用。

本轮没有接CustomShapeCandidateBundle/Store、菜单或世界，没有动态目录、任意SVG气嘴切口/孔保护、颈长倍率、完整SSF附属文件生成、运动学门或真实局部充盈认证。当前Bundle仍pending/unvalidated。下一项可独立推进任意轮廓颈框架与切口几何，随后实际通用SSF生成；局部物理及动态注册等待外部Notes方案。完整SVG不加入2.1发布卡点。

最新可体验App仍2.1.0build22，来源7ed2f5e；未重包。已通过的86项Swift验证不重复，外部性能/Notes不改，EDR及菜单栏暂停。背景模糊仍无满足目标的公开配置，水启动条件未满足。正式2.0/2.1发布仍等待外部性能及本机体验。
