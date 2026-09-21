# notes大外力穿越与交错验证协议

日期：2026-09-21。用户要求将notes在大外力下的穿越与交错列为2.x验证目标，1.x仍为非阻塞历史问题。本页只复用已记录的项目场景，不定义新的极端测试；CCD及首帧接触验证已完成，notes强外力尚未实测；先修径向测试暴露的材料与静态几何问题。

## 可复用的核心场景

来源`data/investigations/notes-drag-intersection/README.md`：2.317×1.506m显示器、无窗口、重力0。notes贴左墙或右墙后静置180帧，抓离墙音符头的外缘顶点，以恒定光标速度沿横向朝靠墙音符头的头心推，然后保持120帧。旧扫掠覆盖0.30到1.50m/s和100到300mm：贴墙100mm未交错，150mm起会交错，200mm起抓取力常到2.000N；自由空间同一30格不交错。左或右墙提供横向反作用力，上下墙不构成同一折叠。既有命令路径是`scripts/dev/notes_fold_main.swift`，模式为`--sweep`、`--shapes`、`--stages`、`--follow`，构建调用`python3 scripts/dev/amalgamate.py --harness scripts/dev/notes_fold_main.swift`。

现有2.x固定支撑加有限柔度grab原型可先复现「离支撑瓣抓取，横向压向另一瓣，保持，再释放」这一负载方向，并量实际抓力、边界交错、去刚体形变和释放恢复。它不等同真实墙：墙、窗口与ground反作用及其观测尚未接入当前原型，须在相应接触能力完成后复用原场景，不能把CCD只阻止一次穿越当成功。

## 后续接触环境

Fable C2的notes非阻塞残留来自`data/investigations/deflated-idle-vibration/fable-release/NOTES-A4.md`：场景a为重力落地静置600帧，场景b为窗口压到50%后移开，场景c为沿地板拖300mm。这三项分别依赖ground、window和ground拖动，当前不在固定支撑原型可复现范围。历史命令与输入说明见该目录`before/COMMANDS.md`、`after/COMMANDS.md`及`tools/b3-penetration_main.swift`；不把其旧计数或legacy位移当2.x硬门。

## 待办与判读

2.x在接入对应接触后，按上述核心手势和a到c场景记录实际抓力、真交错、局部形变、释放后的恢复或衰减。真交叉、拓扑非法或释放后不恢复均为失败证据；仅因CCD阻止一次候选pair或限制抓取位移不构成通过。需与跟手、柔软弹性、局部形变和松手回弹一起评估。
