# f72联合源：从Git冻结及原生构建交接

原生接续任务为`01a13383-1c30-77ba-b9ce-bb314647f082`。源码固定于Git commit `d1d3436e25cac4d4d44ff9138fd551e96b9bccce`，source identity `f72f25bf3fc9ed57b09187c399312e79b45346acf6ff2b1f0f19929234d09f2c`。455非生成pins加3生成叶，共458个project文件；原分支已直接包含七个源码提交，无待合并长期fork。

这次从Git逐叶验真的gas product profile identity为`15af0f916ba74966537ed7bf6677dfa7aa0afdcf6dee33897b2a6b0bbbe5d9fe`，cold test profile identity为`7155018d5fb140b4766f50bc8db83067f77e767869fcef6a653151e8d14bcaec`。两者已包含新增实验flag的禁止项，不能使用91973旧profile hash替代。

## 从Git复现

在BalloonSpace根运行，先只读验真：

```bash
python3 -B scripts/dev/freeze_nc7_source.py
```

由native任务选择一个尚不存在的owned目录，将精确Git blob恢复为独立project；不读dirty working tree，不带`.git`、cache、视频或inactive候选：

```bash
python3 -B scripts/dev/freeze_nc7_source.py --destination exports/quota-window-20261013/gas-product-native-build/frozen-f72 > exports/quota-window-20261013/gas-product-native-build/FROZEN-SOURCE.json
```

若该目录已由native任务创建，选新的唯一owned目录，不能覆盖。输出project保持精确458叶；receipt写在project之外。调用脚本从现有repo共享Git对象读源，不新建worktree或复制大型构建目录。完整编译所需非Git源码/fixture输入为空：Package、455来源叶、3生成叶、两profile、八个resource和cold测试均在该commit内。Apple compiler/SDK是独立环境输入，按profile SHA/version核对；旧编译缓存、旧二进制、Drive电影/历史轨迹不是这次source freeze或cold测试的构建依赖。

现有dirty仅`.gitignore`、`PROJECT_MAP.md`、`PROJECT_STATUS.md`，均不在f72 closure内。Git-visible旧untracked、ignored exports/缓存、近期native-baseline worktree原件也不读取或替代任何f72叶。将来如Root source dirty，不可盲目拿working tree称f72；本工具仍只读上述commit的精确blob。新修复由native任务留在其owned candidate，形成明确delta/新identity后与root协调。

## 完整Release编译

以下是具体源编译入口，不执行App、不生成bundle、不签名、不安装。native任务须把其源/scratch路径代入，先确认共享重编译归属、实际memory pressure/RSS、4GiB scratch与至少10GiB空闲磁盘；本接续不沿用已经结束的Notes旧锁或旧result作为fresh admission。

```bash
BALLOONSPACE_BUILD_PROFILE=nc7-ordinary1x-gas-product CLANG_MODULE_CACHE_PATH="$NATIVE_SCRATCH/module-cache" SWIFTPM_MODULECACHE_OVERRIDE="$NATIVE_SCRATCH/module-cache" xcrun swift build --package-path "$FROZEN_PROJECT" --scratch-path "$NATIVE_SCRATCH" --cache-path "$NATIVE_SCRATCH/swiftpm-cache" --config-path "$NATIVE_SCRATCH/swiftpm-config" --security-path "$NATIVE_SCRATCH/swiftpm-security" --disable-sandbox --sdk "$VERIFIED_MACOS_SDK" --jobs 1 --configuration release --product BalloonSpace -Xswiftc -j1 -Xswiftc -whole-module-optimization -Xswiftc -assert-config -Xswiftc Release
```

源码实际编译Core→MeshKit及World2依赖→完整App（包括真实`main.swift`），GAS产品运行authority是normal1.x PhysicsWorld/SoftBalloon/GasNetwork，World2只链接。CLI产物为SwiftPM `release/BalloonSpace`；未来DAILY bundle内部exe应为`BalloonSpaceNC7Ordinary1x`，bundle ID为`com.balloonspace.nc7-ordinary1x-daily`。不能用普通`scripts/build_app.sh`打这个专用profile；它已在任何Swift调用前拒绝此误用。老exports/gas-product-profile/compile_plan.py绑定91973及其旧project，不可把其成功计划或verify结果冒充f72，只参考已审核command形状。

工具链以冻结profile内实际pin为准：Apple Swift6.3.3、frontend171036592B/SHA256`2ed38571e92c0283091838c1649e27650ad9c99950288e883c7b2dc6c4ce89fb`，macOS SDK26.5 settings7774B/SHA256`f8d005f09381389167f9e0aeaa169bc9e7dff162ef22ca2fd8e98df7ff1acafe`，target arm64-apple-macosx14.0、Swift5、Release assertions、无DEBUG/testability。若观测变化，保留失败并形成明确profile后继，不能静默换工具链或沿用旧SHA。

## Cold XCTest

使用新的独立scratch和test profile，不能混用shipping binary/flags或旧91973模块：

```bash
BALLOONSPACE_BUILD_PROFILE=nc7-ordinary1x-gas-product-tests ORDINARY_BOUNDED_RESOURCES="$FROZEN_PROJECT/Resources" CLANG_MODULE_CACHE_PATH="$COLD_SCRATCH/module-cache" SWIFTPM_MODULECACHE_OVERRIDE="$COLD_SCRATCH/module-cache" xcrun swift test --package-path "$FROZEN_PROJECT" --scratch-path "$COLD_SCRATCH" --cache-path "$COLD_SCRATCH/swiftpm-cache" --config-path "$COLD_SCRATCH/swiftpm-config" --security-path "$COLD_SCRATCH/swiftpm-security" --disable-sandbox --sdk "$VERIFIED_MACOS_SDK" --jobs 1 --configuration release -Xswiftc -j1 -Xswiftc -whole-module-optimization -Xswiftc -assert-config -Xswiftc Release --filter NC7SelectedColdCompatibilityTests
```

已编译后相同source/profile/scratch才可用`--skip-build`复用，测试执行并发与编译并发分开调度。18个cold physical方法未运行。先前五birth单step设置及generated-selector provenance缺陷已在91973 frozen source修复并被本同步继承；不要重复改判据。测试source仍要求bounded零时步排空batch、精确ordinal/ID/publication之后才捕获cold state。

## 必须记录的实际结果与剩余门

产物receipt绑定Git source commit、f72 source、实际module source response输入、compiler/SDK、真实defines与Release/testability策略、最终binary/object pin。Core/App实际嵌入的`toolchainPinsJSON.profileId`及capability/source pairing必须核对；只看`profileIdentifier`字符串无效（历史daily的文字标签可能相同但capability仍关闭）。保存编译错误、resource stop、真实test starts/passes/skips与所属scratch，不把syntax/leaf检查当完整产品通过。

本整合已通过：458叶Git可恢复性、455非生成pins、3生成身份、九profile/embedded JSON一致；窗口helper真实Swift叶编译及15synthetic断言；tracker解析与5个Core/App off/raw/mixed/192语法组合；三类DAILY误用普通builder在Swift前拒绝。未通过/未执行：完整same-source App Release compile/link、18个cold physical XCTest、候选Notes fixed0.2 native/GPU、C1动态、normal1x hole adapter与Donut129/Treble120完整修复、七形态/Metal/selection/interaction/最终bundle验收。当前实验flags默认关闭，gas profile明确禁止混入；C1仅在data inactive候选，Root production Notes仍80b96e…。

七个源码提交依次为`6ad6a921939a472f5ee0bc456aab2312524b5d7f`、`cf4cfddcf190bd9b9a15be7f7cef101e0af4cec5`、`407f722d39d2402389eb299d4eb565a025e9485a`、`7cb3a408eff0311d0ffd762c6d7f058a21b1391d`、`97a8a332a88bd997896bb223b0cd6bad8f9f0460`、`d3308cb52412bde859306a2859635699ca3c4d42`、`d1d3436e25cac4d4d44ff9138fd551e96b9bccce`。后续freeze工具/交接元数据提交不改变f72 closure。旧refs及worktree保留；工作树清理另需用户审批，不是native build前置。
