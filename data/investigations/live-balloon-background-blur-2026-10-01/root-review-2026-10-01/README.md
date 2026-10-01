# 背景模糊原型的原生检查记录

2026-10-01用户实屏反馈：系统材质路线能看到模糊，深/浅色模式分别带dark/light tint；切CALayer后模糊消失、完全透明，模糊量选项没有可见效果。当前原型不满足透明气球与可调模糊量的目标，暂不接入产品；不把当前CALayer配置的结果推广成所有公开配置均无效。动态背景、轮廓/孔洞和成本尚未确认。半径选项只接CALayer，系统材质/无模糊模式现已禁用该选项，radius-control-v4源码独立编译通过，未重新启动；已运行App包仍是v3，用户自行启动的实例不操作。用户原文见data/investigations/live-balloon-background-blur-2026-10-01/root-review-2026-10-01/user-visual-observation.json。

日期：2026-10-01。三次拥有的独立原型运行均有启动及正常退出事件，runner最终未找到对应进程，runner退出码均为0。正式BalloonSpace、用户设置和世界存档未被这些原型读写。原型只测试公开系统材质与背景滤镜，不捕获屏幕像素作为模糊输入，不执行性能采样。

首轮的无模糊对照截图也无法呈现已知的另一个彩色窗口，因此本轮工具截图不足以判定桌面合成、背景更新、颜色保持、孔洞及半径效果。第二轮确认了控件布局，同时发现旧滤镜承载层没有父层。第三轮将滤镜放到显式子图层，窗口显示1秒后的事件证明其父层正是覆盖视图根层。该结构条件已成立，跨窗口模糊效果仍待人工目检，不能记作成功或失败。切换路线及正常退出已有真实Cua输入证据。

最新源码SHA和编译记录见[编译结果](../system-prototype/compile-result-filter-layer-v3.json)，三轮原始事件见[运行目录](../system-prototype/native-runs/)，合并复核见[native-review.json](native-review.json)，处理脚本为[review_native_runs.py](review_native_runs.py)。App由Launch Services启动，原型App进程退出码不可读取；runner退出码与App退出事件分别记录，不混同。

下一步只需短时人工查看两个原型窗口。先选「No blur」，确认彩色背景、移动圆形与网格确实可见；这一步不成立时，后续模糊比较无效。再切换「NSVisualEffectView」，查看效果是否随背景更新、仅在气球轮廓内且孔洞清晰，记录颜色被系统材质改变的程度。最后选「CALayer backgroundFilters」，比较0px、6px和18px：检查是否能看到另一个窗口、背景持续更新、孔洞清晰及模糊量递增。原型参数不是产品默认值，也没有声称对应Liquid Glass的公开半径。结束后退出原型；直接启动最多300秒自动退出，runner可设置更短时间。

尚未确认目标效果，因此未接入产品，也未测量多球、多显示器、动态轮廓、CPU/GPU或内存成本。本轮不恢复暂停的本地性能研究，不请求其他应用权限。
