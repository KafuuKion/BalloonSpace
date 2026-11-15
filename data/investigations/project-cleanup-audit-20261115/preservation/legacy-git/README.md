# Oct03旧Git源码版本提取

来源：`manifest.json`中candidate和readback两个原生Git库，使用`GIT_NO_REPLACE_OBJECTS=1`读取所有物理commit，包含不可达提交，不改变原库。`commits/<oid>`为原始commit对象内容，含作者、时间、完整parents及消息；`commits.jsonl`绑定source store、tree、parents和shallow边界；`manifest.json`保存两库全部refs和shallow文件。`snapshots/<tree>.jsonl`记录每个选入路径、mode、原Git blob ID、内容SHA256及大小；实际字节保存在`pool/<sha前2位>/<sha>`。

按旧提交读取：`python3 read-source.py <commit或唯一前缀> '<源码相对路径>' [candidate|readback]`。跨库相同OID代表同一Git对象；指定store可限定来源。此内容池保存源码版本和输入定义，不重建旧仓库、缺失父提交或完整运行环境。dirty/untracked工作区不属于Git提交，由并行工作区提取任务负责。

选择规则以`manifest.json`和相邻`../export_legacy_git_sources.py`为准：源码/脚本/补丁、配置/文本、报告、SVG及不大于16MiB的fixture、不大于8MiB的balloonmesh及小型NPZ输入入池；普通配置限2MiB、代码限8MiB。排除vendor、SDK、构建缓存、二进制和视频图像、明显轨迹/帧/结果数组。初次review按tree列出重复项；最终去重判断见`../legacy-review-decisions.json`。其中小型输入、原始设置、世界状态和无法识别的文档均已进入池；大事件序列的条件/结果摘要保存在`event-summaries/`；两份艺术源核对主树同内容，引用主树。被规则归为大型结果/缓存的对象只靠已有条件摘要和专题报告。运行收据和池校验结果另见`manifest.json`与`verification.json`。
