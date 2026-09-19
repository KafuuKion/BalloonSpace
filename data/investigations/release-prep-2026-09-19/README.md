# 1.2.1发布准备记录

## 当前结论

用户已调整发布边界：notes交错优先级降低，基础行为合理即可带已知bug发布；排水时长不作为硬门禁，保留当前较好的水方案发一版；未来重构水不是本轮硬需求，可保留workaround或后续删水。本轮不改产品源码，不把液体候选合入，不把约10秒排水体验目标写成发布门禁。液体调查显示main现状donut降到2%约需50.65秒，候选共享边几何在120秒仍有25.44%到35.10%残留并触发1次不可恢复复位，候选否决。

notes的接受范围是交错bug可带发布，不能扩写成所有notes静置和所有形状接触都已通过。现有notes静置回归仍按0.002m/s形变速度RMS和0.0001m位移二阶差RMS口径维护，相关结果由Sol负责核对。

## 版本与打包

本轮正式包为1.2.1 build15。`BuildInfo` revision为`81525ad`，产品集成提交为`8b362b0`，正式release验证留档提交为`7dd6d0c`。版本源文件和正式bundle已由Sol完成，当前文档只记录结果。

正式出包入口是scripts/build_app.sh release，脚本会执行release构建、组装build/BalloonSpace.app、复制七形状资产和图标、写入BuildInfo revision/configuration并完成ad hoc签名。已有记录data/tests/release-1.2.0-build-2026-09-19.md可作checklist模板，出包前须按当前HEAD重新记录版本、revision、七个mesh、图标和codesign --verify --deep --strict。

## 正式包后的离屏烟雾入口

这些命令只使用正式包内的诊断参数，激活策略为prohibited，不打开第二个可见主实例。执行前先完成正式release打包，输出目录使用新的临时目录，不写入历史留档：

```bash
SMOKE=/private/tmp/balloonspace-release-smoke
mkdir -p "$SMOKE"
build/BalloonSpace.app/Contents/MacOS/BalloonSpace --render-preview "$SMOKE/render-preview"
build/BalloonSpace.app/Contents/MacOS/BalloonSpace --settings-preview "$SMOKE/settings-preview"
build/BalloonSpace.app/Contents/MacOS/BalloonSpace --render-bench 20 "$SMOKE/render-bench-20"
```

render-preview按现有入口输出七形状三状态PNG，适合核对锯齿和轮廓；这些是静态关键帧，不能证明C2动态稳定性或水位渲染。settings-preview输出设置页PNG，覆盖「显示水位」等设置的基本绘制；render-bench只输出性能记录，不替代真实桌面验收。上述命令使用新的临时输出目录时不会覆盖历史留档。

## 发布前真正阻塞

1. Fable X已集成提交8b362b00b7435e5ef48f97dd87854434e584e6de，38项直接测试通过，A到E68/68及两种md5一致；full `test_fast.sh --slow`已完成并通过，完整报告见`data/tests/release-1.2.1-2026-09-19/`。
2. 正式包已完成版本、BuildInfo、七形状资产、图标和签名核对；release验证提交为`7dd6d0c68b16e5bdf996cbc483028a9c2846517c`。
3. 正式release用户验收：七形状柔软、自然回弹、拖拽跟随、放气后再充气恢复、水命令、锯齿修复、窗口光照和状态恢复。
4. notes交错和水排水偏慢作为已知边界记录，不把它们误报为本版全部物理通过。Fable X的pair个别格峰速0.596升至2.415m/s列为用户测试重点和B1遗留。其他视觉未知项等待用户实测，不自动升级为发布阻塞。

液体完整排水、统一压力驱动力、喉道和非气嘴附肢库存属于后续工作，不阻止本轮按用户新边界发版。真实桌面验收应以正式release为准，现有离屏和探针不能代替。

## C2当前边界

已有C2记录出现非notes回归测例由0.596升至2.415m/s，不能写成「其他形状无回归」。该数字只作为待Sol有界核对的输入，当前不据此宣称产品已合入或全绿。后续核对限制为现成C2、pair和再充气场景，以及保留旧rGuard近端、仅用max(g,2t0)封顶的一个公式候选，不做参数扫描。

## 中文用户测试指引草稿

请先创建七个形状：round、heart、bunny、donut、notes、treble、rabbit-cookie。依次观察未充气、标准充气和极限充气状态，确认球皮柔软、拖动时能跟随、松手后会自然回弹，形状保持完整，气嘴和颈部连接自然。正式包版本为1.2.1 build15，BuildInfo revision为81525ad。

对每个形状执行一次拖拽、松手、再次拖拽。重点看是否出现明显跳变、永久自转、卡住或不可恢复复位。notes的交错属于已知问题，本次记录发生位置和是否影响继续操作即可。

对气球执行放气，再执行单次充气、平滑充气和长按充气，确认状态能继续变化且不会卡死。使用水命令时观察液体是否能加入、移除和恢复，记录水球是否明显过慢、停滞或形态异常。排水速度不是本轮硬门禁，但现象需要留档。

切换窗口遮挡和光照场景，确认锯齿边缘、窗口边缘光和气球选中态没有明显断裂或异常实心块。退出并重新启动应用，确认气球数量、形状、颜色、位置和连接按现有设置恢复。

请记录系统版本、应用版本、形状、操作步骤、是否可继续使用、截图或短视频。notes交错和水排水偏慢请分别记录，不要用它们推断其他形状全部失败。
