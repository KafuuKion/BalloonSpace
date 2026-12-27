# 脚本与资源入口

## 艺术源到App资源

`balloon-assets/`保存艺术源和生成参数。现行`package_resources.sh`逐个核对并打入`Resources/meshes-v2/`中的网格、App图标和菜单栏图像。

`Sources/balloonc`保留资产生成依据，当前未列入Package；需要重新生成mesh时再加target。`balloonctl`是Package产品，提供CLI（R19），随App打包。2026-12-03删除了未编译的`RenderPreview.swift`和`balloonbench`。

自定义SVG由[原生作者流程](../Sources/BalloonSpace/CustomShapeAuthoringProvider.swift)调用[SVGv2Pipeline](../Sources/BalloonMeshKit/SVGv2Pipeline.swift)生成网格。

## 动作分类

- **只读或路径检查：** `dev/storage_check.py`读取项目状态；`run_app.sh --dry-run`只解析所选profile和输出路径。具体参数与输出以脚本帮助为准。
- **生成或修改资源：** 历史`balloonc`生成mesh与预览；`dev/compose_icon.py`写入图标资源。`package_resources.sh`复制现有资源到指定目标。
- **构建和运行** 运行`bash scripts/build_app.sh release`生成版本化App。运行`bash scripts/dev/run_release_tests.sh`串行测试Core、网格、V3求解器和App，支持`--filter`。
- **开发工具** 现行验证工具为`dev/v3-verify/`。旧版`dev/gates/`脚本依赖当时的源码和工具，历史说明见[README](dev/gates/README.md)。
- **历史维护：** `dev/freeze_nc7_source.py`、`dev/refresh_nc7_source_identity.py`、`dev/restore_app_cold_link_output.py`有各自的历史输入和动作范围；先阅读脚本参数和来源。2026-12-03删除了无调用者的一次性实验harness（`*_main.swift`、amalgamate）、World2采样、存储preflight及已完成的清理批次脚本，可从Git历史恢复。近期修复及验证见[脚本修改记录](../data/investigations/project-cleanup-audit-20261115/followup-review/implementation-20261116/tool-changes.md)。
