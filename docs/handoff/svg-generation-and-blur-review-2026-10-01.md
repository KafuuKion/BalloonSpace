# SVG生成准备与背景模糊复核

日期：2026-10-01。复用build22及其成功检查，没有重跑包装、性能或Notes。最新App仍为2.1.0build22，完整SVG导入及正式发布未完成。

SVG草稿之后的生成需要真实二维三态参考几何与定稿标准颈部，旧MeshPipeline/balloonc流程不能代替。当前七份生产资源不含对应三态附属数据，现有草稿Store也未保存完整附属文件包。逐文件定位及计划见data/svg-import-preview-2026-10-01/generation-boundary-review/，Root独立回查35份来源与原型/官方资料SHA全部一致。静态三态与颈部认证、局部充盈物理认证保留不同含义，任何静态通过都不能冒充局部物理通过。

坐标转换组件已独立接入，不改物理或Notes。Root决定新自定义生成预备输入沿用12英寸圆的净材料面积π×0.1524²m²，在替换或新增颈之前按主体外环减孔计算，严格正值，不沿用旧CLI的面积下限截断。主体外环bounds中心作为原点，单球尺寸倍率留运行时。这是本轮自主实施决定，不记成需求方此前确认的新口径。版本、实际frame、原点与缩放均已进入转换配方。非方形预览的方向先按width/height分别还原再翻转y，来源或frame变化拒绝旧选择。只新增坐标组件及12项测试，现有源码/测试/资源未改；实际4路Release编译、9路62项检查全部通过，输入无漂移。结果见data/svg-import-preview-2026-10-01/geometry-input-preparation-v1/root-results.md及integration-release-v10-geometry-input/。没有接入生成器、存储配方或附属文件包，没有重新包装；完整SVG生成仍未完成。

背景模糊公开配置复核结束，见data/investigations/live-balloon-background-blur-2026-10-01/public-options-review-v2/。已用配置包含背窗材质、轮廓mask、显式滤镜子layer与Core Image layer开关。材质、mask alpha或整体透明度不构成可调实际模糊半径的证明；现有资料没有给出同时解决系统tint和跨窗可调模糊的新增配置。本轮不穷举材质、不复跑已完成原型、不集成产品、不宣称性能成本低。保留以后出现新公开能力或可复现实证时继续的边界，不恢复用户排除的屏幕捕获路线。

设置入口新增只读原生检查使用实际Release AppDelegate对象，独立进程入口不执行产品启动，物理/渲染/追踪/IPC未启动。编译成功，Mach-O入口已核对；生产openSettings调用得到可见普通设置窗口及regular身份。桌面工具绑定夹具时返回-10005超时，未执行SVG按钮或关闭动作，不能称多窗口流程通过。夹具180秒自动退出，exit0；设置与世界SHA逐字节不变，自定义草稿目录仍不存在，进程核对无残留。编译失败、预检失败、实际事件和退出证据均保存在data/svg-import-preview-2026-10-01/app-entry-native-readonly/。不因工具超时判定产品卡死，不重复盲目调用已退出夹具，完整App与多窗口体验仍待后续。

外部继续先性能后Notes，本地不恢复这两组算法或测量。EDR和菜单栏继续挂起；液体水启动条件未满足。
