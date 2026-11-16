# 项目脚本逐文件只读审计

2026-11-16。`scripts/`共84个普通文件，排除.DS_Store、pyc、README、JSON及fixture二进制后有65个代码文件（45 Python、14 Swift、6 shell）；两条fixture符号链接另计。根据入口、参数、路径构造、函数及作用归类，未执行脚本。固定输出指无参数或代码默认，调用者显式参数可改变。

关键发现：旧prototype依赖、历史commit直接解析失败、旧专项root计算错误，以及固定旧测试包或job路径失效，详见各行；旧输入能否恢复应通过preservation索引按具体文件/SHA查询。历史专项不得直接改常量后重跑；保留原条件和用途。

|文件|用途|默认输入|输出与动作|状态|
|---|---|---|---|---|
| `scripts/build_app.sh` | 构建签名App | Sources/Resources、packaging profile；默认debug | build对应profile App、SwiftPM缓存；执行构建及签名 | 当前构建入口；profile与run_app交叉核对 |
| `scripts/dev/amalgamate.py` | 合并Core和harness | Sources/BalloonCore，默认harness_main.swift | 默认data/tests/amalgam.swift，可覆盖 | 历史参考工具，固定结果路径 |
| `scripts/dev/band_main.swift` | 窗口横带遮盖与退避离屏harness | 当前工作目录的Resources/meshes与合并的Core | 默认stdout；liquid --draw写data/investigations/liquid-water-outflow/images | 历史诊断，须先通过amalgamate并编译 |
| `scripts/dev/bounded_child.py` | 有界子进程及空间守卫 | 调用者提供argv和output_root | 指定目录写收据并启动/可停止子进程 | 工具模块 |
| `scripts/dev/capture_dock_background.swift` | Dock无障碍背景几何 | 系统Dock的AX窗口 | JSON至stdout | 只读诊断 |
| `scripts/dev/capture_dock_windows.swift` | Dock窗口几何 | 系统Dock窗口列表 | JSON至stdout | 只读诊断 |
| `scripts/dev/check-world2-snapshot.sh` | 比较World2与旧原型 | data/investigations/rehaul-2026-09/behavior-prototype及Sources/BalloonWorld2 | stdout；不写 | 旧prototype根不存在，需查保全后复用 |
| `scripts/dev/check_test_data_tracking.py` | 检查暂存数据与晋升 | Git index和项目路径 | stdout；读取Git | 现行暂存守卫 |
| `scripts/dev/cleanup_verified_batch_20261014.py` | 2026-10-14指定批次核验与用户执行 | 固定config、pin及migrate模块 | 默认只读；--execute删除精确批次 | 旧config现不存在，历史专用 |
| `scripts/dev/compare_reference.py` | Swift与Python参考结果比较 | data/tests/latest或最新run；data/physics/xpbd-experiment-results.json | 默认stdout，-o写报告 | 历史工具；latest缺失，需检查fallback |
| `scripts/dev/compose_icon.py` | 图标合成 | Resources/AppIcon/layers已存在的PNG | 写Resources/AppIcon及MenuBar | 产品资源写入 |
| `scripts/dev/deflated_idle_main.swift` | 放气静置振动离屏harness | 当前工作目录的Resources/meshes与合并的Core | 默认stdout；liquid --draw写data/investigations/liquid-water-outflow/images | 历史诊断，须先通过amalgamate并编译 |
| `scripts/dev/deflated_main.swift` | 放气接触、抓取与自交离屏harness | 当前工作目录的Resources/meshes与合并的Core | 默认stdout；liquid --draw写data/investigations/liquid-water-outflow/images | 历史诊断，须先通过amalgamate并编译 |
| `scripts/dev/ear_capture_main.swift` | Bunny耳间吸附缠绕离屏harness | 当前工作目录的Resources/meshes与合并的Core | 默认stdout；liquid --draw写data/investigations/liquid-water-outflow/images | 历史诊断，须先通过amalgamate并编译 |
| `scripts/dev/export_source_handoff.py` | 历史两个提交与研究overlay导出 | 固定d9075和372ef Git提交及六个专题 | 默认data/exports/BalloonSpace-source-handoff-2026-10-01.tar.xz | 两个旧commit直接解析失败但有两轮映射；历史工具 |
| `scripts/dev/freeze_nc7_source.py` | 按提交导出NC7闭包 | 默认旧d1d343提交及其manifest | 默认stdout；--destination写新data/exports子目录 | 旧commit直接不可解析，可映射624ee117并重新核验pins |
| `scripts/dev/harness_main.swift` | 参考试验A-E离屏harness | 当前工作目录的Resources/meshes与合并的Core | 默认stdout；liquid --draw写data/investigations/liquid-water-outflow/images | 历史诊断，须先通过amalgamate并编译 |
| `scripts/dev/install_test_data_hook.py` | 安装本仓库数据守卫 | 项目路径、Git common dir及已有hook | 写Git hooks | 会修改Git元数据，不是自动规范配置 |
| `scripts/dev/keepalive.sh` | 历史等待提示 | 分钟参数默认55 | sleep后stdout | 历史会话工具 |
| `scripts/dev/liquid_main.swift` | 水模型排放与液面离屏harness | 当前工作目录的Resources/meshes与合并的Core | 默认stdout；liquid --draw写data/investigations/liquid-water-outflow/images | 历史诊断，须先通过amalgamate并编译 |
| `scripts/dev/neck_contact_main.swift` | 颈部窗口与球间接触离屏harness | 当前工作目录的Resources/meshes与合并的Core | 默认stdout；liquid --draw写data/investigations/liquid-water-outflow/images | 历史诊断，须先通过amalgamate并编译 |
| `scripts/dev/neck_main.swift` | 颈部手势按压离屏harness | 当前工作目录的Resources/meshes与合并的Core | 默认stdout；liquid --draw写data/investigations/liquid-water-outflow/images | 历史诊断，须先通过amalgamate并编译 |
| `scripts/dev/notes_fold_main.swift` | Notes运行期抓取交错离屏harness | 当前工作目录的Resources/meshes与合并的Core | 默认stdout；liquid --draw写data/investigations/liquid-water-outflow/images | 历史诊断，须先通过amalgamate并编译 |
| `scripts/dev/notes_spawn_main.swift` | Notes出生重叠交错离屏harness | 当前工作目录的Resources/meshes与合并的Core | 默认stdout；liquid --draw写data/investigations/liquid-water-outflow/images | 历史诊断，须先通过amalgamate并编译 |
| `scripts/dev/preflight-world2-red-patches.py` | 旧World2红控补丁dry-run | 固定旧prototype及registry | 临时复制，写必填output TSV和同名JSON | 旧prototype缺失 |
| `scripts/dev/preserve_owned_first_app_candidate.py` | 保全或恢复特定旧签名App | 默认旧topic/BUILD与旧build目录；--restore指定manifest/destination | 默认会生成xz、移动后删除目标；restore提取到指定新目录 | 原工作树层级假设漂移：在主checkout repo.parents[2]为~；旧专项不可直接复用 |
| `scripts/dev/press_main.swift` | 局部刚度按压离屏harness | 当前工作目录的Resources/meshes与合并的Core | 默认stdout；liquid --draw写data/investigations/liquid-water-outflow/images | 历史诊断，须先通过amalgamate并编译 |
| `scripts/dev/profile_world2_startup.py` | 旧World2启动性能 | 默认固定release XCTest缓存与600帧、workers 1/4 | 运行XCTest，写固定startup专题csv/log/summary | 旧缓存bundle不存在 |
| `scripts/dev/refresh_nc7_source_identity.py` | 重算NC7源清单与标识 | packaging pin及已有源，--add追加 | 默认写manifest和两份Sources；--check只读 | 改产品源码与配置 |
| `scripts/dev/release_owned_cold_app_links.py` | 特定旧无签名链接保全释放 | 旧topic、build receipt和三项旧输出 | 建立压缩备份、实际恢复、移动并删除 | 原工作树层级假设漂移：在主checkout repo.parents[2]为~；旧专项不可直接复用 |
| `scripts/dev/restore_app_cold_link_output.py` | 恢复旧链接输出 | 必填manifest、destination和其相邻载体 | 解压到新destination并校验 | 显式恢复工具；按输入身份判断 |
| `scripts/dev/retreat_flicker_main.swift` | 退避闪动与钻缝离屏harness | 当前工作目录的Resources/meshes与合并的Core | 默认stdout；liquid --draw写data/investigations/liquid-water-outflow/images | 历史诊断，须先通过amalgamate并编译 |
| `scripts/dev/sample_red_resources.py` | 一次red-run资源采样 | 默认固定/private/tmp/balloon-red-full-20260930-29b328d | 默认写固定历史专题报告 | 固定旧job不存在且输出可能覆盖 |
| `scripts/dev/sample_release_runtime.py` | 采样已运行release App IPC | 必填ctl、expected-revision、output-dir | 向已有App发只读诊断IPC，写报告 | 具体App与目录由用户指定 |
| `scripts/dev/sample_world2_startup.py` | 旧启动测试进程采样 | 固定旧release XCTest缓存 | 运行XCTest及sample，写固定日志与采样 | 固定bundle不存在 |
| `scripts/dev/storage_check.py` | 项目存储布局只读检查 | 项目根、索引与默认入口；可指定scratch | stdout JSON，读取Git元数据 | 当前检查工具 |
| `scripts/dev/storage_preflight.py` | 项目空间候选预检 | 必填project-root和candidate；可选baseline/ledger | stdout JSON | 当前只读工具 |
| `scripts/dev/test_fast.sh` | 历史两层Swift测试 | Package.swift、测试、main scratch | 构建并运行测试，写data/tests日志 | 当前Package测试target状态另有审计 |
| `scripts/dev/test_output_paths.py` | 测试数据选址与晋升 | task及价值参数、项目路径 | 可建目录或按promote写晋升载荷 | 旧data/tmp默认与系统tmp最新原则冲突 |
| `scripts/dev/test_storage_check.py` | storage_check单元测试 | 临时fixture及storage_check | 运行测试并生成临时数据 | 测试代码 |
| `scripts/dev/test_storage_preflight.py` | storage_preflight单元测试 | 临时fixture及storage_preflight | 运行测试并生成临时数据 | 测试代码 |
| `scripts/dev/verify_release_app.py` | App包结构检查 | 必填app_path、version、build、revision | 必填output JSON | 不会启动App |
| `scripts/package_resources.sh` | 打包运行资源 | 必填source root、destination、icon；可选NC7/R141 | 复制meshes、图标及指定资源至目标 | 打包工具；不改源Resources |
| `scripts/physics/derive_defaults.py` | 历史物理默认参数推导 | 代码中常量与需求参数 | 写data/physics/derived-defaults JSON/MD | 历史生成工具，可能覆盖 |
| `scripts/physics/xpbd_ring_experiment.py` | 历史2D XPBD数值参考 | data/physics/derived-defaults.json | 写实验结果与图形到data/physics | 历史实验，输入当前存在 |
| `scripts/run_app.sh` | 构建并启动App | build_app及packaging/Info.plist | 启动build/BalloonSpace-版本.app | 已知与当前构建profile名称不一致 |
| `scripts/ssf_reference/__init__.py` | Python包入口 | 同目录模块 | 无默认文件写入 | 静态资产模块 |
| `scripts/ssf_reference/__main__.py` | 显式输入SSF静态CLI | 必填多个输入文件和output-directory | 写指定输出目录 | 受控静态reference入口 |
| `scripts/ssf_reference/api.py` | 受控bytes API | 调用方明确提供bytes与参数 | 返回bytes或对象，无默认文件写入 | 静态资产模块 |
| `scripts/ssf_reference/areatable_replica.py` | 面积映射数值复刻 | 几何与参数 | 返回面积表 | 历史算法模块 |
| `scripts/ssf_reference/build_round_final.py` | 旧Round最终资产生成 | 旧资产/侧文件及历史相对目录 | 按脚本入口写历史输出 | 历史算法模块；恢复输入后独立核验 |
| `scripts/ssf_reference/closing_nc.py` | 圆颈封口几何 | 作者几何及模型参数 | 计算结果；CLI执行依旧输入 | 历史算法模块 |
| `scripts/ssf_reference/closing_v32.py` | v3.2收口计算 | 旧round网格与侧文件 | 扫描stdout或写指定生成结果 | 历史算法模块 |
| `scripts/ssf_reference/nc_cert.py` | 颈链静态认证 | 调用者提供资产及参考参数 | 认证结果；CLI另依旧输入 | 历史算法模块 |
| `scripts/ssf_reference/ncasset.py` | 颈链多态资产构造 | 参考mesh与颈链参数 | 生成资产结果 | 历史算法模块 |
| `scripts/ssf_reference/ncmesh.py` | 颈链与主体网格拼接 | 颈链、主体顶点和边界 | 生成网格结果 | 历史算法模块 |
| `scripts/ssf_reference/neckchain.py` | 通用颈链形状与约束 | 网格和颈参数 | 生成几何 | 历史算法模块 |
| `scripts/ssf_reference/ssf_certifier_rn3.py` | Round v3 SSF认证 | 网格与形态参数 | 返回认证结果 | 历史算法模块 |
| `scripts/ssf_standard/__init__.py` | Python包入口 | 同目录模块 | 无默认文件写入 | Swift生成器绑定的条件性产品依赖；须与独立repository及manifest一起核对 |
| `scripts/ssf_standard/api.py` | 受控bytes API | 调用方明确提供bytes与参数 | 返回bytes或对象，无默认文件写入 | Swift生成器绑定的条件性产品依赖；须与独立repository及manifest一起核对 |
| `scripts/ssf_standard/areatable_replica.py` | 面积映射数值复刻 | 几何与参数 | 返回面积表 | Swift生成器绑定的条件性产品依赖；须与独立repository及manifest一起核对 |
| `scripts/ssf_standard/hole_bem.py` | 孔边界势流计算 | 轮廓和速度参数 | 返回数值结果 | Swift生成器绑定的条件性产品依赖；须与独立repository及manifest一起核对 |
| `scripts/ssf_standard/recipe.py` | 冻结参数与recipe | 模块常量 | 提供不可变参数 | Swift生成器绑定的条件性产品依赖；须与独立repository及manifest一起核对 |
| `scripts/ssf_standard/seed_api.py` | 标准mesh seed边界 | 调用方bytes与参数 | 返回对象；无默认文件写入 | Swift生成器绑定的条件性产品依赖；须与独立repository及manifest一起核对 |
| `scripts/ssf_standard/ssf_generator_rn3.py` | Round v3历史形态生成 | 网格、参数及recipe | 生成结果；历史CLI路径需单查 | Swift生成器绑定的条件性产品依赖；须与独立repository及manifest一起核对 |

待确认：历史模块中独立CLI分支的全部运行时依赖、具体保全载体成员及源码pins，按实际选定任务再逐项验证；本报告不运行构建、产品或脚本。

补充：`Sources/BalloonSpace/CustomShapeNativeGenerationTool.swift:8,97-103,147-148`把`ssf_standard`列为14项闭包并调用driver；Provider使用可配置的独立repository。主树7项存在、7项缺失；旧provider manifest所指独立repository已不存在，1.5.17交付App未发现同名manifest或runtime。源码存在条件性依赖，不据此判断交付包完整性或启用状态。

保全索引补充：上述7个主树缺项及`native_generation_bridge.py`在`preservation/runs/20261115T101325Z-8a8af3c4/source-manifest.jsonl.xz`中均有旧工作树Runtime条目，其各自SHA与保存的旧provider manifest pins一致；本次只比较索引身份，未逐一恢复或运行。
