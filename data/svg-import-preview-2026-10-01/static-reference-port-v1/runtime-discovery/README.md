# 现有Python环境查找

查找范围限于当前仓库、`git worktree list`列出的worktree、静态参考源目录和项目内已有记录；只枚举`.venv`/`venv`与已知旧worktree内Python可执行文件，没有全盘搜索、网络访问或安装包。没有在仓库/已知worktree中发现项目venv。

BundledPython为Python3.12.14，numpy2.3.5可导入；scipy、shapely、matplotlib未安装且不可导入，因此不能满足round最小闭包。当前系统`python3`解析到`/Library/Frameworks/Python.framework/Versions/3.14/bin/python3`，Python3.14.6；通过`importlib.metadata`和`importlib.util.find_spec`只读探测确认numpy2.5.1、scipy1.18.1、shapely2.1.2、matplotlib3.11.1均已安装且可导入。由此已找到一套具备round最小闭包所需包的现有解释器；本任务没有运行脚本或验证包间运行兼容性。

历史README给出的命令均为`python3`执行：在研究目录运行`python3 scripts/build_round_final.py`，以及`python3 scripts/nc_cert.py ASSET SIDECAR`。该记录用于识别历史命令，不代表本次执行。七形状完整路径额外使用matplotlib，但round最小闭包不依赖它。

后续若安排多核8至9核测试，应把高内存步骤错峰。本次没有运行数值任务，因此这只是任务约束记录，不是测试结果。
