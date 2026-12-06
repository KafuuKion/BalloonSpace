# 脚本与资源入口

## 艺术源到App资源

`balloon-assets/`保存正面SVG、对应PNG、形状override及manifest。历史`balloonc`读取SVG和override，生成`Resources/meshes/*.balloonmesh`以及预览和报告。当前Package没有`balloonc` target；现行构建使用已有mesh，`package_resources.sh`将其与图标、菜单栏图像及profile选定的NC7/R141Owned资源复制到App。Wallpaper是独立视觉材料，其manifest所列生成脚本当前缺失。

`Sources/balloonc`保留资产生成依据，当前未列入Package；需要重新生成mesh时再加target。`balloonctl`是Package产品，提供CLI（R19），随App打包。2026-12-03删除了未编译的`RenderPreview.swift`和`balloonbench`。

自定义形状生成脚本的唯一来源是`packaging/liquid/Resources/CustomShapeAuthoringRuntime/scripts/ssf_standard/`（随App打包）；原`scripts/ssf_standard`重复副本和历史`scripts/ssf_reference`已于2026-12-03删除，旧版本可从Git历史恢复。

## 动作分类

- **只读或路径检查：** `dev/storage_check.py`读取项目状态；`run_app.sh --dry-run`只解析所选profile和输出路径。具体参数与输出以脚本帮助为准。
- **生成或修改资源：** 历史`balloonc`生成mesh与预览；`dev/compose_icon.py`写入图标资源。`package_resources.sh`复制现有资源到指定目标。
- **构建和运行：** `build_app.sh`构建App；`run_app.sh`默认先以`build_app.sh debug dev`构建再启动（只有 Command Line Tools 的 Mac 上 2D 线只用 release 构建，命令见[接手指引](../docs/handoff/takeover-guide.md)第 3 节）。`dev/run_release_tests.sh`以release跑Package的三个test target（BalloonCoreTests、BalloonMeshKitTests、BalloonSpaceAppTests；用`--filter`只跑相关套件；构建目录默认在系统临时目录）。
- **2D 线开发工具：** `dev/gates/`是默认路径逐位不变与手感数值的闸门脚本（见其[README](dev/gates/README.md)）；`dev/sidepress-probe/`是Package中的无界面探针target，闸门都用它；`dev/visible-spike/`用`swiftc`单独构建，按App实际绘制的轮廓测可见尖刺。`physics/`是2D算法的Python数值试验和默认值推导，不是产品代码。
- **历史维护：** `dev/freeze_nc7_source.py`、`dev/refresh_nc7_source_identity.py`、`dev/restore_app_cold_link_output.py`有各自的历史输入和动作范围；先阅读脚本参数和来源。2026-12-03删除了无调用者的一次性实验harness（`*_main.swift`、amalgamate）、World2采样、存储preflight及已完成的清理批次脚本，可从Git历史恢复。近期修复及验证见[脚本修改记录](../data/investigations/project-cleanup-audit-20261115/followup-review/implementation-20261116/tool-changes.md)。
