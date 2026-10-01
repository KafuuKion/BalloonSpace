# SVG静态参考依赖清单v1

采集日期：2026-10-01。目标基线：HEAD `9da6f288d4250f48c64f47198c5a37af50b52c72`。此清单只做本地文件读取、SHA-256、`git ls-files`跟踪状态核对和Python AST导入解析；没有导入或执行任何生成器/认证器，没有运行构建、物理或App。机器可读明细见[manifest.json](manifest.json)。

## 实际round定稿链

`neckchain.py`中的`ROUND_FINAL`定义为`theta0=80.0`、`q=1.2`、`k_e=17`、`W_rule='top'`、`sm_pow=6.0`。`build_round_final.py`以round v3资产为三态源，经`ncasset.apply_v32_max`和`ncmesh.ladder`构造最终mesh；round-final mesh及同名SSF sidecar已单独记录并绑定本次本地字节SHA。`closing_nc.py`调用v3.2闭合代码，最终mesh参数和历史认证输出也有分项记录。

## 最小代码文件集

未来受控移植round定稿生成所需的本地Python代码：`build_round_final.py`、`neckchain.py`、`closing_nc.py`、`closing_v32.py`、`ncasset.py`、`ncmesh.py`、`areatable_replica.py`。依赖边由AST定位行号列在manifest。AST也检查了`sys.path`动态添加路径和常规文件读取调用，round生成闭包没有发现额外的本地Python import或本地输入文件。静态认证另需`nc_cert.py`和`ssf_certifier_rn3.py`，以及前述`areatable_replica.py`。`build_shape.py`、`build_heart.py`、`ssf_generator_rn3.py`及`hole_bem.py`是七形状完整生成路径的导入依赖，不构成任意SVG生成能力；清单仍列入，便于识别实际静态runner边界。源码中可见round最小生成链的numpy、scipy、shapely导入；较宽的build_shape.py路径另有matplotlib导入。这里只记录源码import，不表示这些包在本机已安装或版本兼容；本次没有核验运行环境。

## 参考资产与缺件

清单区分round-final冻结参考、v3输入、v3.2中间对照、Q67标准round比较、生产Resources比较和历史认证输出。缺失的`round-final/round.pycert.json`是历史可选认证输出，不属于round生成的代码或输入依赖，不构成生成缺件。它列于`missingOrOptional`且无哈希。历史认证JSON仅作研究输出记录，不作为本次认证通过证据。

重要来源边界：研究源码与参考资产位于`.claude/worktrees/`，该路径被`.gitignore`忽略。`git ls-files --error-unmatch`逐文件核对显示这些文件没有纳入当前HEAD；其当前磁盘SHA只绑定此工作区现状，不能证明从HEAD可复现。生产比较资产`Resources/meshes/round.balloonmesh`则有git对象记录。

## 执行风险和历史写入路径

不要以导入或运行研究脚本的方式探测依赖。`build_shape.py`的`main()`固定写入其`BASE/assets/<shape>/<shape>.balloonmesh`，并覆盖同名`.ssf.json`与`-v3law.balloonmesh`；它还会创建临时normal mesh并调用生成器。`build_round_final.py`默认写入`../assets/round-final/round.balloonmesh`。`nc_cert.py`的`--out`可写认证JSON。未来移植应采用独立staging目录和只接收输入/输出数据的接口，不能指向历史目录。

文件摘要及路径现状在采集时计算。任何缺失、路径变化或哈希变化都需要重新绑定；本文件不表示当前执行过生成或认证。
