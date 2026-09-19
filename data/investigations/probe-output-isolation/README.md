# B12探针输出隔离

根因：`FullscreenCornerAreaTests`把报告硬编码写到项目`data/perf`，`OutlineAndSilhouetteAliasingInvestigationTests`把PNG和数字表硬编码写到项目`data/investigations/outline-and-silhouette-aliasing`。探针再次运行时会覆盖项目历史留档。

修改范围只包含这两个测试文件：默认目录改为系统临时目录并带当前进程号；显式设置环境变量时使用指定目录。支持路径如下：

- `BALLOON_FULLSCREEN_CORNER_AREA_OUTPUT_DIR`：FullscreenCornerAreaTests输出目录
- `BALLOON_OUTLINE_ALIASING_OUTPUT_DIR`：OutlineAndSilhouetteAliasingInvestigationTests输出目录

未增加通用输出框架、hash、兼容包装或其他开关。失败时应修改对应测试文件的输出路径解析，不修改产品渲染或物理代码。

## 最小实测

只运行了路径相关的Fullscreen小测试，没有重跑Outline的几十秒到分钟级形态与抗锯齿调查：

```bash
BALLOON_SLOW_TESTS=1 \
BALLOON_FULLSCREEN_CORNER_AREA_OUTPUT_DIR=/private/tmp/balloon-b12-fullscreen-output \
swift test --disable-sandbox \
  --scratch-path /private/tmp/balloon-b12-build \
  --filter FullscreenCornerAreaTests.testCornerAreaVersusBalloonSize
```

结果：执行1项，0失败，耗时约0.08秒。实际输出为`/private/tmp/balloon-b12-fullscreen-output/fullscreen-corner-area-2026-09-17.md`。原始命令输出：[fullscreen-corner-test.log](fullscreen-corner-test.log)。项目历史路径`data/perf/fullscreen-corner-area-2026-09-17.md`在测试前已存在，测试后历史文件内容保持不变；实际写入目标由运行时显式输出路径和测试代码支持的路径解析共同确定。

默认路径解析由代码静态核对：未设置环境变量时分别使用系统临时目录下的`balloon-probe-fullscreen-corner-area-<pid>`和`balloon-probe-outline-silhouette-aliasing-<pid>`。显式目录测试已覆盖第一个入口，第二个入口未因路径改动重跑完整调查。

未修改Sources、产品渲染代码、物理代码、runner或主文档；未提交。
