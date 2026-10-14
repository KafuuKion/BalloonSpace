# 历史v3标准态、deflated/max参考冻结包

冻结日期：2026-10-01。基线提交见`manifest.json`。此包供standard→D/M规则AST移植和Root审查使用；所有`payload/`文件均从Git跟踪的历史路径逐字节复制，未运行或修改历史脚本。原始大小合计517461字节，低于5MiB。逐文件Git状态、SHA-256、大小和原路径见`manifest.json`及`SHA256SUMS`。

## 可得输入和recipe

`payload/`内保留v3 generator、关键依赖、round-v3标准轮廓构造/build入口、原始SVG和balloonc override，以及持久的round-v3生成mesh和配对sidecar。sidecar是实际参数recipe：其中`params`记录v3 generator参数，`candidate.design`记录round轮廓参数及最终`L_cyl`，`candidate.tuning`记录从初始长度到目标肩长的迭代；`candidate.shoulderLength_mm`是历史sidecar声明。历史README记录默认调用`python3 build_v3.py --name round-v3`。具体值和文件关联证据都在`manifest.json`，请以原始sidecar bytes为准。

## normal输入的限制

没有找到独立的`round.normal.balloonmesh`或`normal.json`。历史`build_v3.compile_normal()`把normal输出放在临时目录，`build_v3.build()`结束前又把它复制到另一个临时目录内的`normal.json`；两处会在临时目录退出时清理。旧freeze manifest也只冻结round-v3生成mesh/sidecar，没有冻结normal输入。因此manifest将normal列为`not found`，不把生成mesh改名成normal。生成mesh本身有`keyframes.standard`，历史generator从normal资产深拷贝并保留standard keyframe，但缺少独立normal bytes，无法完成原始normal与该standard关键帧的字节比较。

Sidecar同时写有`normalSource`、generator、参数和候选recipe，build源码显示mesh及sidecar由同次调用写入；sidecar本身没有asset SHA来密码学绑定mesh。故本冻结可以证明两个持久文件在历史目录中配对、参数和来源声明具体为何，不能声称重建验证了临时normal输入到当前golden的完整字节链。历史source/build/readme说明不等于本次重新生成或认证。

不含历史认证结果，不运行生成器、认证器、App、benchmark或求解器。