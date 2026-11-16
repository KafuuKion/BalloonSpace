# 脚本与资源入口

## 艺术源到App资源

`balloon-assets/`保存正面SVG、对应PNG、形状override及manifest。历史`balloonc`读取SVG和override，生成`Resources/meshes/*.balloonmesh`以及预览和报告。当前Package没有`balloonc` target；现行构建使用已有mesh，`package_resources.sh`将其与图标、菜单栏图像及profile选定的NC7/R141Owned资源复制到App。Wallpaper是独立视觉材料，其manifest所列生成脚本当前缺失。

`Sources/balloonc`及`RenderPreview.swift`保留资产生成与预览依据；`balloonbench`保留性能诊断依据；`balloonctl`保留IPC诊断依据。它们当前未列入Package，相关用途及构建身份见[源码和资源核对](../data/investigations/project-cleanup-audit-20261115/followup-review/source-assets-review.md)。

`ssf_standard`是自定义形状原生生成源码中的条件性依赖，需结合实际provider、manifest和运行环境核对；[standard说明](ssf_standard/README.md)记录其受控接口和来源。[ssf_reference](ssf_reference/README.md)保留历史静态参考。两者与当前App的实际启用状态以对应源码和交付证据为准。

## 动作分类

- **只读或路径检查：** `dev/storage_check.py`读取项目状态；`run_app.sh --dry-run`只解析所选profile和输出路径。具体参数与输出以脚本帮助为准。
- **生成或修改资源：** 历史`balloonc`生成mesh与预览；`dev/compose_icon.py`写入图标资源。`package_resources.sh`复制现有资源到指定目标。
- **构建和运行：** `build_app.sh`构建App；`run_app.sh`默认先构建再启动。
- **历史维护和实验：** `dev/freeze_nc7_source.py`、`dev/export_source_handoff.py`、World2工具及`dev/*owned*`维护脚本有各自的历史输入和动作范围；先阅读脚本参数和来源。近期修复及验证见[脚本修改记录](../data/investigations/project-cleanup-audit-20261115/followup-review/implementation-20261116/tool-changes.md)。
