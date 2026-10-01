# 「生成时」选择器裁切复核

日期：2026-10-01。按最新真实目检结果做只读代码、需求与测试复核；未改Sources/Tests，未编译或启动GUI。

## 结论

四种选择语义必须保留：「全部叠加」「随机一个」「随机若干」「指定」。没有查到要求它们必须以四段segmented control同时横向展示的产品裁决。当前`.pickerStyle(.segmented)`是实现选型，不是交互合同。左栏固定上限300点、展开行还额外缩进20点，四段按钮在中文下被裁切；普通和放大窗口均未消除，符合当前固定左栏设计，不能依赖放大窗口修复。最小产品改动建议是在同一`selectionPicker`上改用窄栏友好的原生菜单Picker，保留「生成时」标签及四个现有tag/Binding；随机若干的数量范围控件、指定模式下叠加位选择呈现和模式切换时保存selection的逻辑不动。

## 代码落点

- `Sources/BalloonSpace/SettingsTabs.swift:701-712`：`PatternSettingsLayout.leftColumnMaxWidth = 300`；左栏内容行上限276点，叠加位列表另缩进20点。`shapeRow`在约1083-1117行展开所选类型，`selectionPicker`再额外`.padding(.leading, 20)`。
- `Sources/BalloonSpace/SettingsTabs.swift:1153-1166`：当前Picker标签「生成时」、四个`SelectionMode` tag以及写回`OverlaySelection`的Binding；唯一限定四段外观的是末尾`.pickerStyle(.segmented)`。
- `Sources/BalloonSpace/SettingsTabs.swift:1167`起：随机若干模式继续显示数量范围Stepper。切换模式经`makeSelection`保留已有随机范围；离开再进入randomSubset时恢复既有范围。建议只换Picker style，不重建这段逻辑。
- `docs/pattern-overlay-design.md:338-350`：数据模型规定all、randomOne、randomSubset、fixed四态及含义；§6.2约定左栏「selection选择器（全部叠加／随机一个／随机若干／指定）」，没有规定必须为segmented control或同时显示四个横排选项。
- `docs/development-guide.md:872`决策211及`:881`决策218记录左栏宽度预算和图案页布局修正；决策218明确固定`PatternSettingsLayout`按620点窗口核对，但未把四段样式列为合同。`docs/handoff/stretch-opacity-pattern-ux-current-readiness-2026-10-01.md`将排版列为待真实App目检，不包含必须保留分段样式的决定。

## 测试是否锁错行为

`Tests/BalloonSpaceTests/PatternCanvasPreviewTests.swift:347-359`的`testColumnWidthBudgetFitsMinimumWindow`只要求左栏上限+右栏下限不超过Settings窗口最小宽度，并核对行/画布尺寸关系；它没有约束Picker样式，也不应为此放宽300点上限。约`298-325`的两项只约束图像行和叠加位行不随长文本撑宽。约`327-345`只测右栏属性面板宽度。

`OverlayEditorTests.swift`覆盖指定ID删除后的引用修复、图像移除及编辑器状态；`SettingsTests.swift`覆盖OverlaySelection序列化往返和randomSubset边界。检索没有发现测试断言`.segmented`或Picker的横向宽度。因此当前测试没有把旧布局workaround误锁为产品行为，但也没有UI级检查来证明四个选项在左栏中都可读可选。

## 最小修正与验收要点

只把`selectionPicker`末尾的`.pickerStyle(.segmented)`换成`.pickerStyle(.menu)`，不改`PatternSettingsLayout`、选择模型、文案或设计页签。窄栏下原生下拉选择更适配单行空间，并让完整当前值可读；仍须在真实窗口确认标签与选择值均可见，菜单能选四态，randomSubset调过范围后切走再切回时范围不丢，fixed选择逻辑仍可用。若menu在当前macOS样式下仍裁切，次选是在这个单一控件处按可用宽度做compact menu/segmented自适应；不要扩大左栏或重构编辑器布局。
