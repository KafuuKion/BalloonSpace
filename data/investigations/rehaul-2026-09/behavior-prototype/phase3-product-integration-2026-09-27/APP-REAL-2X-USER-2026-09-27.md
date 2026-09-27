# 2.x隔离release开发包实机反馈（2026-09-27）

来源：需求方在当前对话中运行`build/BalloonSpaceDev.app`，启动参数为`--world2-authoritative-backend --world2-experimental-connections --world2-isolated-preview`，包内构建`3a4fa67`。本记录保存需求方报告和终端原始数值，不把截图推断成已定位的物理原因。两张原图已复制到`screenshots/bunny-corner-ear-jaggies-user-2026-09-27.png`与`screenshots/round-bunny-nozzle-contact-user-2026-09-27.png`。

需求方观察：bunny没有掉出屏幕；round曾有一次掉出屏幕，一般运行时没有持续掉屏。启动时画面看似暂停，手动点击后才开始运动；release版启动后应自行运行。bunny出生时气嘴可能部分处于窗口外，出现挤压；将bunny拖向屏幕左下角后耳部严重变形并出现锯齿。1.x早期也有这一症状，后期已修复。两只球的气嘴接触时会吸附，并出现持续、无明显外力来源的快速运动，直到自然分离。前1至3次运行较流畅，第4至5次降到约4至8fps且1至2分钟没有恢复；第6次仍卡顿。每次运行的窗口布局和性能读数未全量记录，不能据次数本身归因。

第6次的`balloonctl displays --write false`：时间2026-09-27 21:42:44.346，构建`3a4fa67`；显示器1区域(0,0,3.3203,2.1592)m；追踪窗口3个；节能档位`full`，CADisplayLink距上一帧0.01秒，重建0次；渲染中止否、世界暂停否；显示器诊断「没有发现异常」。round质心(0.4794,0.1238)m，bunny质心(0.1632,0.2166)m，均在region1的normal表面。该读数只报告质心，不证明整条轮廓都在屏幕和窗口外，也不是曾经掉屏的时刻。

同次`balloonctl metrics`原始JSON：`{"balloons":2,"cpuPercent":126.21608909130642,"gpuPercent":5.4763172719433477,"physicsStepMilliseconds":124.43641699999999}`。这证实当时2球、`full`档的物理步远超60Hz的16.67ms预算。第6次测试包的`balloonctl quit`返回`{"quitting":true}`。截图中耳根的内轮廓/光照锯齿与气嘴接触处的结口三角可见，是否由材料折叠、接触约束或渲染插值造成，须用同帧物理顶点与渲染输入核对。

立即排查顺序：先复现气嘴相碰的无输入运动和能量账本，核对是否存在未经命令的共享气嘴连接或排除；同时按球数、窗口表、接触状态拆解124ms物理步。再以1.x后期修正和真实2.x顶点诊断定位bunny角落挤压，补整条轮廓越界门。启动时暂停另由隔离工作树分析。上述均是未验收的产品问题，不因离屏数学门通过而关闭。
