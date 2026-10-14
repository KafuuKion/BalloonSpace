# SVG草稿只读恢复接口实施记录

日期：2026-10-01

## 范围与接口

本次为`CustomShapeStore`增加只读草稿盘点和来源恢复，不把草稿转成可注册资产。`CustomShapeDraftInspection`提供ID、可选record、issues与isReadable；可读只表示manifest、schema/ID/revision、选项、源SVG及SHA完整。认证状态和生成资产状态独立记录，不影响读取有效来源。`CustomShapeDraftFiles`只包含record与已校验的sourceSVG字节。

`inspectDrafts()`对显式root加共享写锁后枚举UUID目录。root不存在时返回空，不创建目录；非标准目录名略过，目录读取错误继续抛出。每条记录复用统一的来源读取校验，再附加生成资产和认证状态issues。

`loadDraft(id:expectedRevision:)`在同一共享锁内读当前指针、manifest和源文件。可选expectedRevision不匹配时报conflict；来源或资料损坏时报明确的unavailable/integrity错误，不返回部分文件。源字节在锁内再次按record.sourceSHA256核对后才组成返回值。

## 与认证/生成边界

原`inspectAll(policy:)`和`loadEligible(id:policy:)`仍走带显式policy的认证资格合同。新增草稿接口不接受或构造伪policy，也不产生生成资产或注册许可字段。无认证、缺生成资产、生成资产校验失败只说明不能使用已有生成结果；只要schema、ID/revision、选项和原SVG可读，用户仍可恢复来源并保存为新草稿revision。原目录保留，损坏文件不被修复或覆盖。

根路径缺失返回空集合。坏manifest、未知schema、身份/revision不一致、非法选项、源SVG缺失或SHA不匹配都会令草稿不可读；相应issues仍保留供列表显示。测试写入每例独立`FileManager.temporaryDirectory`目录，不删除、不移动用户文件。

## 新增测试覆盖

`Tests/BalloonSpaceTests/CustomShapeDraftStoreTests.swift`覆盖新Store实例枚举并恢复完整未认证草稿、缺失root不创建、源SVG改变和manifest损坏显式失败、过时revision拒绝、未认证草稿仍无法通过loadEligible注册门，以及损坏的既有生成资产不挡来源恢复和新revision保存且旧revision源目录保留。测试没有执行。

## 受限验证

按Root安排只运行Swift frontend语法parse；未运行SwiftPM build或test。未修改App身份、设置、世界存档、物理、Notes或性能路径。
