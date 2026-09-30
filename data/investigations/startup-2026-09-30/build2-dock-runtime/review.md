# Dock抓取边界与全屏CG窗口证据

日期：2026-09-30。本文只整理已保存的运行证据，不表示新修复或人工点击验收已完成。

## 两类现象分别处理

1. **后层点击保护范围不足。** `displays.json`保存的4球状态为ID1、ID2处于behind后层，ID3、ID4处于normal层。已有保护不能据此认定normal/front也被保护；本证据说明需要分别核对所有球层的Dock点击行为。它与Dock窗口全屏容器的几何分类是不同问题。
2. **全屏CG窗口不是Dock背景栏几何。** 隐藏时的`cg-dock-windows.json`与用户称Dock「已展开」时的`cg-dock-expanded-windows.json`都记录CG窗口ID40、layer20、边界(0,0,1710,1112)，正好覆盖主屏1710×1112全屏。判定相关状态从`inOnScreenList=false`变为`true`；展开快照的raw记录另有`kCGWindowIsOnscreen=true`。窗口几何仍是整块屏幕，并未变成Dock背景栏本身。旧的CG长条几何判断会漏掉已展开状态，不能因为它出现在on-screen list就把整个全屏矩形当Dock障碍或点击保护区。

当前主显示器保护修复正在改为`newall-layer`点击策略，源码变更尚只有小门验证。`build3-dock-click-release-tests.log`保存了小门运行日志；在取得明确的完整通过摘要前，不记为通过，也不推断真实Dock交互已修复。

## AX几何仍未取得

`ax-dock-background.json`是只读探针：`accessTrusted=false`，Dock进程PID1199的children/role/position/size查询返回`-25211`，没有取得AXList或其geometry。该结果只说明这次探针没有拿到几何；没有请求新的辅助功能权限。BalloonSpace已有AX权限，后续计划在原生新包中后台采样确认AXList读取能力。该验证尚未完成，不能把CG整屏窗口当作AXList栏体，也不能推断真实栏体的几何。

相关原始证据：`cg-dock-windows.json`、`cg-dock-expanded-windows.json`、`ax-dock-background.json`、`displays.json`、`ping.json`、`windows.json`及对应stderr文件。旧CG背景栏长条判定在新快照下仍可能漏判；真实Dock AXList边界、geometry和用户点击结果均待原生新包验证。
