2026-10-01当前检查点：图案组件真实GUI检查已完成。原横排「生成时」选项裁切「指定」，仅将SettingsTabs.swift的selectionPicker改为原生菜单，四项完整显示；指定图层、随机若干数量范围、随机一个保存重开均通过。宽度/旋转保存恢复、图层切换及预览颜色也已观察。受控子进程均exit0，未操作用户App或存档；完整产品菜单与World2材质体验仍未验收。来源修正和边界见data/investigations/stretch-opacity-pattern-ux-2026-10-01/native-component-review-2026-10-01/。2.1.0build20已由59f7b8f构建完成，16项包装检查通过，旧build19完整保留，未启动主App；正式发布仍等待外部性能候选。新增deflated中心透明度过高修复已排入本地渲染队列：复用既有放气态高光适配的拉伸状态逻辑，当前仅审查留档，不改物理或Notes；具体透明度幅度需画面对照，不能声称已修复。

# 图案编辑与实时背景模糊复核

2026-10-01用户实屏反馈：系统材质路线能看到模糊，深/浅色模式分别带dark/light tint；切CALayer后模糊消失、完全透明，模糊量选项没有可见效果。当前原型不满足透明气球与可调模糊量的目标，暂不接入产品；不把当前CALayer配置的结果推广成所有公开配置均无效。动态背景、轮廓/孔洞和成本尚未确认。半径选项只接CALayer，系统材质/无模糊模式现已禁用该选项，radius-control-v4源码独立编译通过，未重新启动；已运行App包仍是v3，用户自行启动的实例不操作。用户原文见data/investigations/live-balloon-background-blur-2026-10-01/root-review-2026-10-01/user-visual-observation.json。

2026-10-01最新决定：用户排除屏幕捕获后自行模糊，仅将NSVisualEffectView背窗遮罩与CALayer.backgroundFilters两条路线低优先级排原型；先完成不依赖物理/算法优化的部分。原型未启动，本文下面的「当前不实现」是调研阶段取舍，不是用户取消这两条原型。不得依据旧后备方案申请屏幕录制或加入捕获实现。

日期：2026-10-01。基线：`5621d86ab84daa4de6357b1df440e40b59c2c19a`（2.1.0 build17）。本页记录只读复核结论及官方API证据；画布拖动候选按更新决策撤回，不属于建议实施的修复。资料见[data调查目录](../../data/investigations/pattern-and-background-blur-followup-2026-10-01/evidence.md)。

图案批次1至6的图像库、配置、Metal预览和既有气球图案菜单均有当前实现与测试依据。设置页签和「气球配置」跳转入口也已接线。旧截图是离屏设置预览，不能证明当前真实窗口排版、画布手感、菜单是否容易发现或保存后重开结果。现有验收清单保留这些真实App目检项目是恰当的；没有证据判定保存链路故障。

拖动决策的原始记录：`PROJECT_STATUS.md`第880行摘要为「右侧定位点（十字手柄）遮挡图案且没有实际作用，只保留图案本身」，未明确取消图案拖动；决策218见`docs/development-guide.md`第881行，明确决定「画布不再支持拖拽（与真管线节流冲突）」。决策218替代早期`docs/pattern-overlay-design.md`§6.2-6.3的交互设计。故当前无画布拖动不作为缺口，本轮候选已撤回，未应用集成补丁和候选位置见[data调查目录](../../data/investigations/pattern-canvas-drag-2026-10-01/README.md)。真实App布局、菜单发现性和保存后重开仍需目检验收；画布拖拽手感不在当前交互要求内。

实时桌面背景模糊建议当前不实现。`NSVisualEffectView`可模糊窗口后的桌面/其它App，并以alpha遮罩范围，但没有公开半径参数，也未保证保色。`CALayer.backgroundFilters`及`CIGaussianBlur`有半径参数，却没有官方保证能从BalloonSpace独立透明窗口稳定取得其它App桌面帧。ScreenCaptureKit可供自有处理但要求用户授予屏幕录制权限，本次不申请。Liquid Glass没有公开小半径数值。因此，现有公开API证据不能证明有低成本方案同时满足每只气球背景、真实轮廓mask、保色、可调半径与可接受性能。未知项包括窗口合成下的刷新、色彩表现、mask更新成本及多球性能。

本轮资料调研完成，当前不加入产品，但不能据此认定公开API做不到。用户要求的是可调「模糊量」，不限定必须直接调整高斯半径；`NSVisualEffectView`的mask alpha或混合强度是待验证的候选，不能将它们宣称为已经可用的调节方案。后续最小原生验证应优先检查系统背窗效果与气球轮廓遮罩，再检查`CALayer.backgroundFilters`的跨窗口行为；只有这些路线不足时，才评估ScreenCaptureKit。没有原型、实机性能数据或证据证明屏幕捕获是唯一可调路线，Liquid Glass半径数值不得猜测。2026-10-01再次核对的Apple原始文档和下载记录保存在[data复核目录](../../data/investigations/live-balloon-background-blur-2026-10-01/official-recheck-2026-10-01/fetch.json)。

本轮没有未完成的授权内资料审查工作。真实App目检属于用户明确保留的后续验收，不在本轮启动App的范围内。
