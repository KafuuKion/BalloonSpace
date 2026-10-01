# Round静态参考冻结v1

本目录按`static-reference-dependencies-v1/manifest.json`冻结9个实际round生成/静态认证模块，并冻结round-v3、round-final、Q67两项mesh和sidecar，以及round-final历史认证JSON。没有复制`build_shape.py`、`build_heart.py`、`ssf_generator_rn3.py`、`hole_bem.py`等七形状路径代码。生产资源`Resources/meshes/round.balloonmesh`仅在原路径核对SHA和字节数，没有复制。

`source/`与`references/`内的副本在复制前核对源文件SHA/字节数，复制后核对冻结文件SHA/字节数，均与输入manifest一致。`freeze-manifest.json`记录冻结路径、来源路径、角色、字节数和SHA；`source-map.json`仅列9个源码模块；`copy_references.py`为受控复核/重建脚本，输出复制清单到stdout。

源码和研究资产来自被忽略的旧worktree，哈希只绑定采集时的本地文件状态，不能据此声称这些内容由当前HEAD复现。输入manifest记录的HEAD是`9da6f288d4250f48c64f47198c5a37af50b52c72`，本任务要求的主源码HEAD为`f25ba659c0a4e0cf6376684e04e6355ddb62880b`。`references/history/round-final-cert.json`只作历史证据，不能作为本轮认证通过结果。`round-final/assets/round.pycert.json`缺失是清单记录的可选历史输出，不属于代码或运行输入依赖。

本次只静态冻结和探测Python包可导入情况，没有导入、执行生成器/认证器，没有运行数值、benchmark或App。8至9核与大内存步骤错峰的运行安排留待后续工作，本次不执行。
