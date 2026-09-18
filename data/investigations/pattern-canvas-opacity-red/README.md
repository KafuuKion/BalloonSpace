# `PatternCanvasPreviewTests` 不透明度那一条的红线：根因与修法

编排者追加派工（2026-09-18）：查修 `testCanvasPreviewFollowsEverySlotParameter`
第 149 行「不透明度降下来，纯红像素应当变少」的 7884 对 7884。
worktree `agent-ac6c53ada7f477b0f`，不开窗口、不截屏。

## 一句话根因

**判据错了，实现没错**：`isRed` 是一条固定门限（`r > 0.45`），而画布底色是
`NSColor.controlBackgroundColor` ——深色外观下是 0.118 的近黑；纯红以 alpha 0.35
压上去实测得到 **(0.485, 0.099, 0.081)**，红通道 0.485 刚好还在 0.45 那条线之上，
于是每个贴图像素仍然算「红」，像素数一个不少。
alpha 本身是生效的（同一批像素红通道 1.0 → 0.485，`Sources/BalloonSpace/OverlayCanvasView.swift:494`
的 `ctx.setAlpha(CGFloat(Swift.min(Swift.max(slot.opacity, 0), 1)))`）。

## 编排者给的二分线索不成立（实测）

派工假设「图案分支基线 `8b4abc5` 上 9/9 绿，合进 main 后红，是中间某次合并造成的」。
**实测否定**：`git archive 51733a1`（图案分支自己的分支尖，就是那次 9/9 绿的那一版）
解到 scratch 目录单跑这一条，**同样以 7884 对 7884 失败**：

```
at-51733a1 …/PatternCanvasPreviewTests.swift:149: error: XCTAssertLessThan failed:
("7884") is not less than ("7884") - 不透明度降下来，纯红像素应当变少
Executed 9 tests, with 1 failure
```

另外两条旁证，说明合并本来也不可能是原因：
`git diff 51733a1 47a55d7 -- Sources/BalloonSpace/OverlayCanvasView.swift` 与
同一条命令对测试文件都是**空**（两处逐字节相同）。所以没有「哪一步让它红」这回事，
二分到此为止。

## 真正的变量是**明暗外观**，不是提交

同一份实现、同一台机器，只把 `view.appearance` 换一下（探针实测，探针查完即删）：

| `view.appearance` | 画布底色 | opacity=1 的红像素数 | opacity=0.35 的红像素数 | 原判据 |
|---|---|---|---|---|
| `NSAppearanceNameAqua`（浅） | (1.0, 1.0, 1.0) | 7884 | **0** | 绿 |
| `NSAppearanceNameDarkAqua`（深） | (0.118, 0.118, 0.118) | 7884 | **7884** | 红 |

浅色底得到 (1, 0.70, 0.65)，绿蓝都超过 0.35，`isRed` 判 false，像素数掉到 0，判据成立；
深色底就是上面那条。**那条判据量的是「底色够不够暗」，不是「alpha 有没有生效」。**
图案分支那次 9/9 绿，是在浅色外观下跑的；本机默认深色（无 `NSApp` 时
`controlBackgroundColor` 解析成 0.118），所以一跑就红。

## 修法：改判据，并且两种外观各验一遍

按派工的规矩「若判据本身对该参数不成立，写清理由再改测试」——理由如上，写在
`Tests/BalloonSpaceTests/PatternCanvasPreviewTests.swift` 的 `inkDelta` 文档注释里。

新判据 `inkDelta(_:against:)`：与「同一个叠加位、不透明度 0」那一张逐像素求三通道差的
绝对值之和，也就是**这一层在画布上留下了多少痕迹**。「半透明＝更接近底色」与底色是什么无关，
两种外观下都成立。参照系特意取 opacity=0 那张而不是「没有叠加位」那张：手柄圆点是逐叠加位画的
（`drawHandles` 不看 `enabled` 与 `opacity`），拿后者当参照会把手柄那一坨算进差值里
（第一版就是这么错的，实测差值 735.9／1119.1，全是手柄）。

断言（`.aqua` 与 `.darkAqua` 各跑一遍）：
`full > 0`、`dim > full * 0.05`（还看得见）、`dim < full * 0.8`（明显变淡）；
不透明度 0 仍用像素数判「整层不见」（压根没有墨压上去，与底色无关）。

## 恒真检查（判据真的拦得住）

把实现改成 `ctx.setAlpha(1)`（故意忽略 `opacity`）后重跑：

```
:196: error: XCTAssertLessThan failed: ("14718.51") is not less than ("11774.81")
      - NSAppearanceNameAqua：不透明度降到0.35，这一层留下的痕迹应当明显变淡
:196: error: XCTAssertLessThan failed: ("8207.62") is not less than ("6566.10")
      - NSAppearanceNameDarkAqua：不透明度降到0.35，这一层留下的痕迹应当明显变淡
```

**两种外观都判红**；而原判据在深色下对这个突变**一声不吭**（7884 对 7884，与未突变时一模一样），
浅色下才拦得住。新判据严格强于旧的。随后把实现改回原样（`git status` 只剩测试文件）。

## 改前红／改后绿

改前（本 worktree，`f835695`）：

```
…/PatternCanvasPreviewTests.swift:149: error: XCTAssertLessThan failed:
("7884") is not less than ("7884") - 不透明度降下来，纯红像素应当变少
Test Suite 'PatternCanvasPreviewTests' failed. Executed 9 tests, with 1 failure
```

改后：

```
Test Suite 'PatternCanvasPreviewTests' passed. Executed 9 tests, with 0 failures (23.101 秒)
Test Suite 'OverlayEditorTests' passed.       Executed 29 tests, with 0 failures
Test Suite 'PatternImageTests' passed.        Executed 12 tests, with 0 failures
```

应用层整轨见提交说明。

## 没动的东西

- `Sources/BalloonSpace/OverlayCanvasView.swift`、`OverlayConfig.swift`、
  `PatternImageLibrary.swift` **一个字没改**（除恒真检查时临时改后复原）。
  实现是对的，不该为了让一条量错东西的断言变绿去动它。
- 画布底色跟随系统明暗（`controlBackgroundColor`）这件事**没有改**：那是设置页该有的行为，
  不是缺陷。本次只是让测试不再依赖它。
- 同文件其余断言（贴图出现、裁到轮廓、旋转、着色、启用）都在满不透明度下判定，
  两种外观下都稳，没有动。
