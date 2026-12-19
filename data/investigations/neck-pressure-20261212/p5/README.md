# P5颈部贴地复核

2026-12-12 12:44按同一Release scratch、`--skip-build`重跑`NeckGroundTests.rabbitCookieWindowPress`，只为导出frame30、33、36、37、38、40各阶段轮廓。重跑结果与P5日志一致：该测试仍失败，峰值贴地外伸7.958mm（frame37），28帧超过3mm；受压面积比例0.821、释放后1.000、结口反折峰值4.392mm，均通过原判据。

## 结论

P5仍有真实可见的颈部折返和自交，贴地颈壁持续向身体方向横滑。frame37末帧的颈壁贴地外伸7.958mm，较frame30的结口位置向左移动3.493mm；全轮廓出现2处离地自交，交点高于地面2.659mm和4.262mm。frame38最低点低于地面0.134mm，且有3处离地自交。按run.json既有定义，统计结口横向25mm内、离地至少0.54mm的非相邻边横穿，排除贴地边重叠。

P4同一轮廓在frame37有5处自交、frame38最低点低于地面0.830mm；P5减少了自交和穿地，但峰值外伸仍比6mm判据多1.958mm，超过3mm的持续时间仅从29帧减到28帧。仅调整旧阈值会掩盖仍可见的折返。

直接原因在受压后的局部接触修正没有保持到子步终点：P5的`resolveAreaLocalContacts`紧接面积修正运行；后续附着和墙隙投影仍会改变颈壁位置。frame37末次`3面积后`横穿边182-194、196-200，之后`6.7墙隙`和末帧改为边183-201、185-188两处。建议的最小修法是在最后一个会移动轮廓的墙隙/附着投影之后，再做一次受地面及窗面约束的局部自接触闭合，并以原阈值重验；本轮没有改生产代码或测试。

P5的双窗肩颈测试9组（3形状×3柔软度）全部通过。候选的颈中段反折量9组均下降1.01-4.90mm，肩部宽度8组增加，平均增加1.41mm；Rabbit-Cookie柔软度0的肩宽差为-0.096mm。这一结果支持受压时肩部随颈部一起鼓起，但没有消除单窗下压的贴地折返。

## 文件

- [floor-roll-comparison.png](floor-roll-comparison.png)：P4/P5真实末帧同尺度对照，展示frame30、37、40。
- [floor-roll-metrics.csv](floor-roll-metrics.csv)：P4/P5六帧的地面间隙、横向移动、外伸、根部越界、结口反折及离地自交。
- [floor-roll-contours.csv](floor-roll-contours.csv)：上述P4/P5真实末帧外轮廓坐标。
- [shoulder-outline-comparison.png](shoulder-outline-comparison.png)：P5三形状、三柔软度的肩颈轮廓对照，结口对齐并使用毫米坐标。
- [shoulder-test-metrics.csv](shoulder-test-metrics.csv)：9组基线和候选的测试指标。
- [shoulder-contours.csv](shoulder-contours.csv)：生成肩部对照图所用的外轮廓坐标。
- [analyze_p5.py](analyze_p5.py)：从本轮导出重建对照图与指标的脚本。

P5日志：`$TMPDIR/bs-dec12-shared/release-tests-p5-codex-20261212T123526+0800.log`。末帧导出文件：`$TMPDIR/bs-dec12-shared/p5-roll-frames/window-press.production.csv`，由同一`$TMPDIR/bs-dec12-release`产物使用`--skip-build`完成；P4源CSV为`$TMPDIR/balloonspace-test-data/neck-ground-dec12-p4/window-press.production.csv`。本地脚本与图表使用的P5肩部CSV在`$TMPDIR/balloonspace-test-data/neck-ground-dec12/`。

P2的原始轮廓样本保存在专题根目录的`shoulder-outline-samples.json`；P3与P4轮廓样本分别保存在对应子目录。
