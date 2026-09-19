# EDR 4×MSAA轮廓覆盖复核

## 结论

`rgba16Float`下原先的CV=1.150不是已证实的渲染缺陷。旧量具直接在成品气球的alpha通道找0.5交叉，而水晶材质的alpha本身随球皮厚度、边界距离和高光变化。EDR保留了这些连续值，8位SDR量化会合并部分阈值交叉，因此旧CV把材质透明度和扫描线相对轮廓的夹角量进了「覆盖质量」。本轮不修改`BalloonRenderer`或着色器。

新的B10判据使用生产已有的金属材质，放气态快照的内部alpha固定为1，alpha只表示轮廓覆盖。对同一冻结heart，SDR4×为1.6846px，EDR4×为1.6876px，差0.0030px。七形状EDR4×均值为1.6345px到1.6988px，和SDR的差为0.0020px到0.0030px。因此EDR没有覆盖质量分叉，原始CV异常属于量具口径错误。

## 证据

- `opaque-raw-alpha-matching-points.md`：同一冻结heart、同一像素坐标。EDR原始alpha量化回8位后与SDR逐像素完全相同，812个0.5交叉点均可一一对应，宽度绝对差均值0.004864px、最大0.015625px。
- `crystal-alpha-threshold-probe.md`：首轮水晶材质量测。EDR回量化后全像素最大差仅1/255，但因内部透明度穿越0.5，EDR旧CV为1.3127，说明该CV会被材质值污染。
- `opaque-coverage-metric.md`：金属材质下关闭MSAA为1.0000px，SDR4×为1.6846px，EDR4×为1.6876px。
- `seven-frozen-shapes-coverage.md`：round、heart、bunny、donut、treble、notes、rabbit-cookie均使用A7冻结快照，未重新推进物理。
- `msaa-disabled-red.log`：故意把EDR样本数改为1后，4×门槛失败，实际值1.0000px。随后恢复4×并跑绿测。

## 判据与运行

`Tests/BalloonSpaceTests/EDRMSAACoverageTests.swift`中的最终判据要求金属材质下4×MSAA的过渡宽度均值大于1.50px，且同形状SDR与EDR均值差小于0.05px。它直接捕获关闭MSAA和EDR覆盖分叉，不再把水晶材质透明度当作轮廓覆盖。

最终实跑：

`BALLOON_EDR_MSAA_OUTPUT_DIR='data/investigations/edr-msaa-coverage' swift test --scratch-path /private/tmp/balloon-c4-build --filter EDRMSAACoverageTests`

结果：3项通过，2.436秒。故意关闭EDR MSAA的红检详见`msaa-disabled-red.log`，该次预期失败后已恢复测试源码的4×设置。

机器与构建：macOS26.5.1（25F80），Apple Silicon arm64，Apple Swift6.3.3，以`swift test`的debug构建运行，scratch路径为`/private/tmp/balloon-c4-build`。补充8位alpha误差断言后的单项绿测在`raw-alpha-assertion-green.log`，0.530秒。
