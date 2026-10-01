# 图案组件原生复核与选择控件裁切修正

日期：2026-10-01。真实PatternSettingsTab的私有存储夹具完成三次受控GUI检查，两次使用原横排选择控件，一次使用菜单样式。原控件的「指定」被裁切，窗口放大后仍被固定宽度的左栏裁切。生产变更仅是Sources/BalloonSpace/SettingsTabs.swift中selectionPicker的.pickerStyle(.segmented)改为.pickerStyle(.menu)，保留全部叠加、随机一个、随机若干、指定四种语义及既有绑定。

修正后原生菜单四项完整显示；「指定」勾选第一个图层写入相应ID，「随机若干」显示1至2数量范围，「随机一个」保存并重开后仍保持。原控件检查中宽度0.20、旋转27.50保存后新进程可恢复，两个图层切换分别显示各自参数，预览改为粉色可见。实际Cua动作和视觉观察在cua-observations.json，运行事件及保存结果由review_native_events.py复算到native-review.json。该复算脚本不启动App。

受控GUI子进程18063、25205、42271均exit0并已退出。PID18063由240秒定时器退出，后两次由CmdQ退出。PID9586是Root在输入核验失败后错误启动的实例，立即以私有stop结束，未做Cua验收；原始记录保留。v7事件另有PID29294的开始、定时结束事件，但无runner清单，不计入受控验收。v7旧来源字段错误及聚合输入SHA证据缺口见../native-component-fixture-v7/README-provenance-correction.md，旧清单未改。v8已准确记录字符/UTF8字节边界、完整聚合源码和main来源，Root输入核验通过。

本次夹具只写各自runtime内的合成图案和设置，不加载产品AppDelegate、IPC或WorldPersistence。完整App的页面跳转、气球右键菜单、真实生成观感和World2拉伸透明度仍需后续验收，不能由独立组件代替。没有性能采样或物理算法修改。
