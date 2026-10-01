# 源码交付与private push授权

2026-10-01需求方确认外部平台agent不能访问GitHub private repo，因此本轮交付高压缩率源码包，包含已发布1.x和当前2.x的独立commit快照，密钥/凭据及构建产物排除。首次GitHub建库和推送由需求方执行；需求方同时授权此后在达到可验证的里程碑时自主private push。后续执行者必须先核对项目remote及private可见性，记录里程碑、推送commit及远程结果，不向public repo推送或改可见性。外部平台的独立探索任务不因此取得主分支推送权限。

1.x基线为已发布1.2.2build16，完整commit为`d9075a688d43ab5ba6e7992a0513fe8756ee8e26`。本机正式包的BuildInfo.txt实际记录revision=d9075a6、built_at=2026-09-20T02:18:17Z、configuration=release；`data/tests/release-1.2.2-build-2026-09-20.md`与对应Git tree相符。较后的开发日志中也曾使用1.2.2build16版本字段，不能只据版本号选基线。

2.x基线为2.1.0build5源码，完整commit为`372efc0111ea73e6f90eb63f1a8595b0048c2fa7`。所有核心源码从Git对象导出，当前未提交研究与最新交接资料放在current-research-overlay中并逐文件记录SHA，不覆盖提交快照。应用持续约30次/秒，性能仍是发布阻塞；压缩包交付不是正式发版。

导出脚本为`scripts/dev/export_source_handoff.py`。使用xz的LZMA2极高压缩设置`-9e`，4路压缩、每块64MiB、压缩内存上限3GiB。源码包保留资源、测试夹具、脚本、文档和明文数值记录；排除Git目录/历史、编译产物及缓存、用户状态bytes、data截图/视频、嵌套压缩包和废弃目录。对凭据文件名、私钥/token签名及含认证信息的URL做内容检查，命中文件不写入包，不记录凭据值。核心源码若命中则停止导出并要求本地审阅。排除清单和所有纳入文件的原始SHA256在export-manifest.json中。

解包后的性能探索入口是START_HERE.md与overlay内的external-performance-review.md。只读静态探索不需要运行App。macOS框架与Accelerate路径需要macOS验证；Linux上的源码审查和算法原型不能替代Mac原生测量。已有部分研究runner硬编码本机路径及完整Git HEAD，外部应独立适配runner并保留输入SHA，不能原样运行后掩盖前置失败。

本轮导出与校验结果写在`data/source-handoff-2026-10-01/`，最终压缩包在`exports/`，该目录作为导出产物已加入.gitignore。本地原件不删除、不改写，超大Notes轨迹仍以本地原始记录和处理脚本留档，不进入GitHub常规Git对象。

UTC00:43:36已只读核对用户配置的origin为`https://github.com/KafuuKion/BalloonSpace.git`，GitHub返回visibility=PRIVATE。此次defaultBranchRef.name为空，尚不能据此确认首次推送完成。原始readback见`data/source-handoff-2026-10-01/remote-private-readback.json`。Root本轮未进行远程推送。

2026-10-01 UTC01:40只读复核：`git ls-remote --heads`exit0且没有任何远程分支，`gh repo view`仍为PRIVATE、默认分支名为空。首次推送尚未完成；保留需求方自行首次推送的边界，未执行push。功能里程碑本地提交`859bb58`已完成，不向未初始化远程抢先推送。
