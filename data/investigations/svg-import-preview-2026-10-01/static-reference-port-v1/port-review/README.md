# round静态参考受控移植候选

本轮所有权：scripts/ssf_reference/及本port-review目录。候选基线由Root提供为f25ba659c0a4e0cf6376684e04e6355ddb62880b。9份原版源码均按依赖清单SHA核对后复制，原版未修改，精确改动见exact-port.patch，原版与移植SHA见source-manifest.json。新增纯bytesAPI和安全CLI共3份，SHA及AST审查见static-audit.json。本代理仅执行源码读取、SHA和AST检查，没有导入数值依赖、生成资产、执行认证、旧main、实测或安装依赖。数值等价和红控由Root统一执行，本页不提供passed结论。

## 最小真实参考

生成闭包为build_round_final、neckchain、closing_nc、closing_v32、ncasset、ncmesh、areatable_replica，共7模块；静态认证追加nc_cert和ssf_certifier_rn3，共9模块。round-final生成从冻结round-v3mesh开始，使用真实原Δ和三态，而非执行SSF通用生成器或MeshPipeline。保留theta0=80°、q=1.2、k_e=17、W_rule=top、sm_pow=6和MAX_SCALE=0.99。17cm是预缩放的结口到肩部全颈量度，不是纯颈管长度参数。本移植没有颈长倍率，也不声称任意SVG或真实局部充盈物理认证。

原build_round_final只生成mesh。API要求显式提供冻结round-v3mesh/sidecar、round-final参考mesh/sidecar、Q67参考mesh/sidecar共6份bytes并检查固定SHA。生成输出sidecar为caller提供的冻结round-finalbytes完整复制，标为reference-copy，不声称重新生成。round-v3sidecar和Q67sidecar在原round生成闭包中并不参与公式，受控API仍将它们作为显式配对证据绑定。Q67mesh是96边界参考，而round-v3及round-final为166边界；不能把Q67误传为base certifier的normal-compile同索引参考。原无孔round分支不调用ref_stretch，报告明确其不适用，仍记录Q67输入SHA。

## API与输出

`from scripts.ssf_reference.api import generate_round, certify_round`

`generate_round(*, source_mesh: bytes, source_sidecar: bytes, round_final_reference_mesh: bytes, round_final_sidecar: bytes, q67_reference_mesh: bytes, q67_reference_sidecar: bytes)`返回dict，其mesh、sidecar为bytes，report为dict，另含inputSHA256与sidecarProvenance。函数不读写文件。严格冻结源SHA，不能通过shape改名接收custom。

`certify_round(*, mesh: bytes, sidecar: bytes, round_final_reference_mesh: bytes, q67_reference_mesh: bytes, q67_reference_sidecar: bytes)`允许同一round拓扑的mesh红控变异；sidecar与参考均按冻结SHA验证。原shape必须为round，边界必须为原166点无孔单外环，Δ必须存在、同长、有限且非全零，三态坐标必须有限。这里拒绝缺失或全零Δ，不以certifier原零fallback产生可用结果。一般坏拓扑和数值变异可能由原算法抛异常，调用者应保留异常为失败，不转换为passed。

report中originalV3Report为base certifier完整原报告的deepcopy，包括C1至C12、failed、passedAll、passedAllWithC2和report。v32Report为原nc_cert替代规则完整报告，包括v3Rules、C8的v3Passed、C11的v3Passed、C12的v3OK和适用的替代依据。不能仅展示v32PassedAllWithC2而抹去原C8/C11/C12失败。C2仍保持原规则身份，v32PassedAll与v32PassedAllWithC2各自保留。

供Root原红控runner调用的低层形式为`nc_cert.certify(mesh_dict, sidecar_dict, q67_reference=q67_dict, round_bbox_reference=round_final_dict)`。结果兼容原nc_cert字段，并新增originalV3Report。此低层调用不执行输入bytesSHA绑定，应由runner事先绑定原输入和变异记录；不作为产品入口。

## 隐含路径和副作用审查

9模块已清除所有sys.path插入与HERE/BASE/PROTO/RV32/ASSET默认值，localimports均为package-relative；没有模块级文件读写或数值生成。原生成main、closing扫描main、认证main已移除。closing_v32.load、ssf_certifier.Asset和nc_cert._load只接受显式dict。neckchain.round_spec必须显式source_asset，ladder必须显式mesh_asset，Model必须显式ShapeSpec，故旧隐式研究资产调用会明确拒绝。nc_cert取消邻接v3law自动发现和按shape名字找Q67路径。round bbox改为显式参考计算并核对原标定常数0.13263122460256524，原阈值和计算保持。

数值公式核验以AST逐函数/类比较留档。closing_nc、ncasset、ncmesh、areatable_replica的全部函数AST相同；ssf_certifier全部认证与数值函数AST相同，只改Asset的path读取分支；closing_v32只改load和移除main；neckchain只改round_spec输入及Model隐式加载；build只改输入deepcopy；nc_cert仅改显式输入、限定round、校准参考和保存原报告。全部精确差异保存在patch。本轮未通过运行证明浮点结果一致。

nc_cert保留原较大bbox分支临时修改CERT.RENDER_EPS_REL再finally恢复的行为，不能多线程共享该模块。Root应为每个认证/红控使用独立进程。原ssf_certifier.certify仍有mode、design、sigma_b、advected、reference等研究参数，受控API不公开这些可控参数，只调用原generator/default设计；这些低层研究函数的存在不构成其他shape或自定义策略获准。

## CLI安全边界

`python -m scripts.ssf_reference --source-mesh PATH --source-sidecar PATH --round-final-reference-mesh PATH --round-final-sidecar PATH --q67-reference-mesh PATH --q67-reference-sidecar PATH --output-directory NEW_DIRECTORY`

6输入和输出均required，无默认路径。caller输出的父目录须存在，最终目录须全新，以mkdir(exist_ok=False)预留；已有目录或symlink拒绝。没有原研究路径写入默认，9旧模块本身没有输出能力。所有文件以xb独占创建并逐文件bytes回读；失败保留attempt目录和failure.json。成功落round.balloonmesh、round.ssf.json、static-report.json和generation-manifest.json。CLI退出0仅表示本次v3.2静态含C2成功，原v3失败同步显示；仍不代表局部物理、App准入或任意SVG成功。严格JSON编码拒绝非有限报告值和未知对象，不用strfallback悄悄降低结构。

安全范围是单caller新目录，不承诺能抵御有权并发替换父目录的恶意进程，也未设置CPU/RAM/时长上限。Root负责隔离进程与资源参数。本轮不引入安装、网络、App目录或注册行为。

## Root运行与验收计划

1. 固定当前12源码SHA和冻结6输入SHA，记录实际解释器/依赖版本、command、环境、开始结束/耗时、exit、原始stdout/stderr。先单进程正例。禁止调用旧main。
2. 对生成mesh与冻结round-final做完整JSON结构/数值逐字段比较，先要求完全值相等；出现浮点差异逐点报告，不自行放宽。原bytes编码可因原文件排版而不同，bytesSHA和数值等价分别记录。sidecar必须bytes完整相等。比较三态、真实Δ、面积表、nozzle、loops、interior MVC/triangles、nc7元数据。
3. 保留base原C1至C12完整结果，确认原C8/C11/C12失败仍可见；单独确认v3.2全部适用门和C2，所有失败、异常、缺项保持原貌。
4. 原round10红控由Root提取原变异函数，分别独立进程9路执行，BLAS每进程1thread。包含no_headroom、delta_v3、closing_v3、funnel、kink、knot_scale、thin_tube、gathered、top_ear、tube_dip；比较原目标失败门，不为结果修改原变异或门。holed/body_sliver不适用于本round范围，不运行后假称通过。
5. 验证缺输入、SHA漂移、非round/孔、缺Δ、全零Δ、非有限值、已有输出目录/symlink及失败目录保留。确认所有原资产及源文件SHA不变、输出仅在caller新目录。记录静态成功与实际执行失败分开。
6. 真实局部行为、产品接线、泛化SVG及颈长倍率仍未实施。候选等价失败时继续审查移植，不降低门或替换来源。

所有权归还Root后由Root更新统一状态与Git；本代理不修改Sources、Tests、Resources、Package、Physics、Notes、性能、状态文件、冻结目录或Git。
