# 脚本修改记录

2026-11-16。修改前原字节保存在`tool-before/`对应路径，SHA-256见`tool-before/SHA256.json`。本批只修改批准的九个脚本。

- 启动入口按构建脚本的profile、Info模板和正常App命名解析路径；构建后读取产物Info中的主程序。`--dry-run`只输出解析结果。
- 普通测试路径使用`tempfile.gettempdir()/balloonspace-test-data/<task>`；高价值和已确认极高价值的既有晋升逻辑保留。
- NC7冻结及历史交接导出调用`history_identity.resolve_commit(root, oid)`读取当前Git对象，输出保留原身份并额外记录解析后的提交。解析器由主owner提供，缺失或歧义由其抛出`ValueError`。
- World2历史工具在旧原型或registry缺失时指出来源：原型通过保全读取器检索，registry的可读Git版本为`a81a3a732f6633d500de2555be1d8ee6a5713b74^`及对应原路径；不提示合并到现行源码。
- 红控资源采样要求明确`--job-path`和`--output`。两个历史owned维护脚本的项目根改为脚本所在仓库根，保留原动作语义。

验证：两个shell脚本通过`bash -n`，七个Python脚本通过AST解析；当前profile dry-run得到`BalloonSpace-SVGNextCandidate-1.5.17.app/Contents/MacOS/BalloonSpaceSVGFuture`；默认和高价值测试路径分别指向系统tmp和项目untracked；采样帮助显示两个必填参数。缺失原型及registry提示已小样验证；registry Git对象在上述父提交可读。未运行构建、启动、历史维护或资源生成。解析器接口联测由主owner在文件落地后完成。

追加文档：新建`scripts/README.md`作为单一入口，记录艺术源、mesh、打包、未编译工具、SSF条件依赖及动作分类。检查时`scripts/README.md`、`balloon-assets/README`和`Resources/README`均不存在，故无原字节可备份；保留既有子目录README。新文件SHA-256：`f1a311c20d3a6b8c123a299e8c9562ab91f54776b91ddc9c64e6f52d1615a59f`。

## 历史身份解析器联测

解析器落地后执行只读联测：`freeze_nc7_source.py`无destination运行成功，原身份`d1d3436e25cac4d4d44ff9138fd551e96b9bccce`解析为`624ee117087b7821a03cac124b21a28fd16316db`；清单身份`f72f25bf3fc9ed57b09187c399312e79b45346acf6ff2b1f0f19929234d09f2c`及455个普通项、两项生成身份和manifest合计458项均通过脚本校验。

交接导出的`export_snapshot`分别对原固定身份`d9075a688d43ab5ba6e7992a0513fe8756ee8e26`、`372efc0111ea73e6f90eb63f1a8595b0048c2fa7`运行，输出流写入`/dev/null`；解析到`869ad59b11e1f3104ebdc61dbf746dae6204d25d`、`83ad70f306d0ed2c7ec354dff0474f5ecacc663c`，原始身份与解析身份均载入各自manifest。分别读取1572和20523个筛选后文件，导出过程成功。

快速审阅解析器逐阶段映射与按类型收集候选的短ID逻辑；无匹配的完整ID实测抛出`ValueError`。现有映射表中未发现七位commit前缀碰撞，故该碰撞拒绝分支本次只做代码审阅。上述联测未写入源码或生成交接文件。

## 主owner收口修订

启动脚本开发运行改为build_app.sh的debug dev产物，沿实际profile选择BalloonSpaceDev或BalloonSpaceNC7DailyDev；避免未来一次普通开发启动覆盖当前保留的版本化1.5.17交付包。早期dry-run的版本化路径记录保留为实施中间结果，最终dry-run按dev路径。未构建或启动。

## 副本最终位置

修改前tool-before及metadata-before工作副本已在独立恢复后转为before-copies.tar.xz，成员与hash见before-copies.json；早期tool-before路径仅保留形成时记录。
