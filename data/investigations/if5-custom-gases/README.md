# IF-5 自定义气体种类：实施记录与实测原始输出

日期：2026-09-18。分支：`worktree-agent-a9d7a16537d6635b2`。
工作树：`~/Documents/Dev/BalloonSpace/.claude/worktrees/agent-a9d7a16537d6635b2`。

需求来源：`PROJECT_STATUS.md`「接口变更请求」IF-5（需求方2026-09-17需求6「补全气体类型配置」的后半，
决策159只做了「逐气体摩尔质量可改」）。编排者指示：放在需求队列最后，现在轮到它。

## 1. 改法

### 1.1 `GasSpecies`：枚举到值类型（`Sources/BalloonCore/GasRegistry.swift`，新建）

```swift
public struct GasSpecies: RawRepresentable, Hashable, Codable, Sendable {
    public let rawValue: String
    public init?(rawValue: String)   // 只接受已注册的名字，语义与原枚举一致
    init(unchecked id: String)       // 内置常量、槽位表与容缺解码用
}
```

- 只存标识；摩尔质量、显示名、是否液体、颜色标记全部到注册表 `GasSpecies.registry: [GasDefinition]` 里查。
- 内置五种保留同名静态常量与同样的 `rawValue`（`air`、`helium`、`hydrogen`、`carbonDioxide`、`liquidWater`），
  `Codable` 仍然是「单值容器里的一个字符串」，所以 IPC 协议、`world.json`、`settings.json` 的键**逐字节兼容**。
- **解码不校验注册表**：存档里可能有这次启动没注册的名字，要留住原名给上层打日志、容缺退到 `air`
  （`WorldPersistence.restoreCommands`）。
- `allCases` / `selectable` 语义改为「当前注册表」；`registerCustomGases(_:)` 是唯一注册入口，
  非法项（空名、与内置重名、摩尔质量非正或非有限、自定义之间重名）忽略。
- 摩尔质量热路径：`molarMassOverride` 改成带 setter 的计算属性，改动时重算与槽位同序的
  `slotMolarMass: [Double]` 缓存，`GasMixture.meanMolarMass` 直接按下标读，不在每子步做字符串哈希。

### 1.2 `GasMixture`：定长数组到按注册表顺序的可扩容数组（`Sources/BalloonCore/GasNetwork.swift`）

- `GasMixture.gases` 由 `[.air, .helium, .hydrogen, .carbonDioxide]` 改为 `GasSpecies.gasSlots`。
- **槽位只增不减**：删除一种气体只把它从 `registry` 去掉，槽位保留（那一格此后恒为 0）。
  如果删除时把后面的下标前移，已经存在的 `moles` 向量会集体错位（第 5 槽的气突然变成第 4 种气）。
  摩尔向量本来就不持久化（存档只存主内容物），所以留下的空槽活不过这次运行。
- 长度不一致的容错：`add`/`merge`/`take` 前先 `growToSlots`，补出来的是 0。
- 逐位不变的依据：只有内置气体时 `gases` 与改动前同序同长，`meanMolarMass` 的累加次序不变；
  即便注册了新气体，末尾多出来的槽位是 `+0.0`，对 `totalMoles` 也是精确无损的。

### 1.3 契约面

- `PhysicsSettings.customGases: [GasDefinition]`（默认空）→ `PhysicsWorld.updateSettings` 里
  `GasSpecies.registerCustomGases(...)`，随后「下一次充入的气体」若已被删掉则退回 `air`。
- `WorldSnapshot.gasSpeciesInUse: [GasSpecies]`（默认空）：世界里还装着的内容物（含混气时的少数派），
  设置页据此**禁止删除仍被使用的气体**（编排者口径）。

### 1.4 应用层

- `AppSettings.customGases: [CustomGas]`（名字＝标识、摩尔质量 g/mol、可选颜色标记），容缺解码，
  `schemaVersion` 不升；`clamped()` 只夹范围**不删行**（删行会把用户改名改到一半的那一行吞掉）。
- `SettingsStore`：`settings.didSet` 与 `init` 都同步注册表（菜单不等世界起来就要能列出自定义气体）；
  `physicsSettings` 里覆盖表只留内置五种的键，自定义气体的摩尔质量走 `customGases`。
- `SettingsTabs`：「气体类型配置」列内置五种（只改摩尔质量），新加一节「自定义气体」（新增／删除／改名／
  摩尔质量／颜色标记），删除与改名在「还有气球装着」或「正被用作环境介质」时禁用。
- 右键菜单（`ContextMenuController` 用 `GasSpecies.selectable`）与菜单栏（`AppDelegate.gasItems` 用
  `GasSpecies.allCases`）不必改代码，跟着注册表走；两处菜单都是弹出时现建的。
- `balloonctl` 用法字符串改为「内置五种或已注册的自定义名」；IPC 的 `gas` 动作与 `list` 应答口径不变。

## 2. 实测

### 2.1 参考对照 A 到 E（逐位不变）

流程：`python3 scripts/dev/amalgamate.py` → `swiftc -O data/tests/amalgam.swift -o harness` →
`harness A B C D E` → `python3 scripts/dev/compare_reference.py`。改动前后各跑一次（同一台机、同一工作树）。

```
改动前  md5(原样)                       fac466279576cf551532dbaace026810
改动后  md5(原样)                       7d5359e63a81b487fec1a9f3e2c9715a
改动前  md5(去掉 elapsedSeconds 后规范化) 5f3d81379cfd2a76207b7d702f27de96
改动后  md5(去掉 elapsedSeconds 后规范化) 5f3d81379cfd2a76207b7d702f27de96   ← 相同
逐字段 diff（json 递归比较）：只有 /elapsedSeconds/{A,B,C,D,E} 五项不同（0.119→0.112 秒等墙上时钟），
                              其余每一个浮点数逐位相同。
compare_reference.py：failures=0；报告与改动前逐字相同（只有标题里的文件名不同）。
```

说明：任务书给的基线 md5 `bdcf5a12deee0385682f45ed7305dacd` 在本工作树上对不上，**改动前**就对不上
（改动前实测 `fac466279576cf551532dbaace026810`）。原因是 harness 的输出里带 `elapsedSeconds`，
那是墙上时钟、每次都不一样，整份文件的 md5 本来就不可复现。判定逐位不变用的是「去掉这一项之后的 md5」，
两次一致。

### 2.2 测试

`swift test --disable-sandbox --scratch-path <worktree>/.build --jobs 3 --filter ...`，最终代码状态下实测：

| 套件 | 执行数 | 失败 |
|---|---|---|
| GasNetworkTests | 11 | 0 |
| LatexPropertiesTests | 4 | 0 |
| HydrostaticsTests | 3 | 0 |
| WorldTests | 13 | 0 |
| LegacyPhysicsWorldTests | 5 | 0 |
| ContactTests | 4 | 0 |
| SurfaceForceTests | 13 | 0 |
| GasRegistryTests（新） | 9 | 0 |
| SettingsTests | 35 | 0 |
| PersistenceAndIPCTests | 15 | 0 |
| ContextMenuTests | 13 | 0 |
| InputRouterTests | 13 | 0 |
| CustomGasTests（新） | 11 | 0 |
| 合计 | 149 | 0 |

另跑了一组会碰到快照结构的套件（`WorldSnapshot`新增了字段）：AttachmentTests 10、ConnectionBandTests 4、
DisplayRebuildTests 4、LightingTests 7、MaterialTests 19、MultiDisplayTests 14、PowerGovernorTests 18、
QuietMotionDetectorTests 10、SameFrameSkipTests 9、SelectionOutlineTests 5，全部 0 失败。
`RenderMeshTests.testSmoothingReducesKinks` 有一项失败（面积比 0.9891 对 1.0 ± 0.01），
与本次改动无关（轮廓预平滑，不碰气体），另见下文「§2.4 与本次改动无关的既有失败」。

新增用例：

- `Tests/BalloonCoreTests/GasRegistryTests.swift`（9 项）：内置五种一字未动、注册与非法项过滤、
  混入自定义气体的 `meanMolarMass`、覆盖表对自定义气体生效、删除后槽位不移位、老长度混合物自动补齐、
  `Codable` 与命令 JSON 的字节兼容、世界侧从设置同步（含待充气体退回空气）。
- `Tests/BalloonSpaceTests/CustomGasTests.swift`（11 项）：设置到注册表、覆盖表只装内置、新增自动起名、
  删除被使用／被用作环境介质的气体被拒、名字校验、`clamped()` 不删行、存档往返（含未注册名容缺到空气）、
  IPC `gas --species 自定义名` 往返、旧设置文件与旧存档逐字段不变。

### 2.4 与本次改动无关的既有失败

`RenderMeshTests.testSmoothingReducesKinks`：`XCTAssertEqual(0.989108682847993, 1.0, accuracy: 0.01)`
「预平滑把轮廓缩小了」。本次改动没有碰渲染几何（`BalloonRenderMesh`、`ShapeBuilders` 一行未动），
判定为既有失败，并**已在基线提交 9ea0bd5 上复核**：临时 worktree（`git worktree add --detach`，
独立 scratch-path）跑同一条用例，失败值一字不差（同为 0.989108682847993），随后已把临时 worktree 删掉。

### 2.3 没做的

- `--settings-preview` 的离屏界面截图今晚做不了（编排者已说明），自定义气体那一节只验了编译与模型逻辑。
- `Localization.swift` 没加英日译文（新字串会回退中文原文，`Localization.string` 就是这么设计的）。
  主工作树同时在改这个文件，避免冲突，留给后续统一补。
