# A7渲染平滑门禁基线

基线提交：`d58af7c51e7cc68ca6209c7d4f779d29d22da561`。本次只读取产品代码并运行独立离屏产物，没有修改产品代码、资产或`data/tests/amalgam.swift`，没有启动主应用或调用Chrome。

## 环境

- 机器：MacBook Air，Apple M5，10核（4性能核、6能效核），16GB内存
- 系统：macOS 26.5.1，Build 25F80
- Swift：Apple Swift 6.3.3（swift-driver 1.148.6）
- 编译：`swiftc -O`，arm64，独立可执行文件写入`/private/tmp`

## A到E参考门禁

先按开发指南§2、§3.2、§3.3、§11读取规则和脚本用法，执行：

```bash
python3 scripts/dev/amalgamate.py -o /private/tmp/balloon-a7-guards-harness.swift
swiftc -O /private/tmp/balloon-a7-guards-harness.swift -o /private/tmp/balloon-a7-guards-harness
/private/tmp/balloon-a7-guards-harness A B C D E --time > /private/tmp/balloon-a7-guards-ae.json
cp /private/tmp/balloon-a7-guards-ae.json data/investigations/deflated-render-smoothing/guards-before/swift-reference-run-A-E.json
python3 scripts/dev/compare_reference.py data/investigations/deflated-render-smoothing/guards-before/swift-reference-run-A-E.json -o data/investigations/deflated-render-smoothing/guards-before/compare-reference.md
```

`compare_reference`结果为68项通过、0项失败。去掉`elapsedSeconds`后，两种JSON规范化MD5均与门禁基线一致：`json.dumps(sort_keys=True,separators=(',',':'))`为`5f3d81379cfd2a76207b7d702f27de96`，`json.dumps(sort_keys=True)`为`bdcf5a12deee0385682f45ed7305dacd`。A到E耗时分别为A`0.1108s`、B`0.3030s`、C`0.0182s`、D`0.0357s`、E`0.1009s`。

## press门禁

执行：

```bash
python3 scripts/dev/amalgamate.py --harness scripts/dev/press_main.swift -o /private/tmp/balloon-a7-guards-press.swift
swiftc -O /private/tmp/balloon-a7-guards-press.swift -o /private/tmp/balloon-a7-guards-press
/private/tmp/balloon-a7-guards-press --quasi --grab 5
```

结果：内陷`20.09mm`，`max_lambda=5.957`，质心漂移`27.78mm`，面积比`0.9962`。运行耗时real`0.15s`。
