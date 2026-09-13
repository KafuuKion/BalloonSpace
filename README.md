# BalloonBoard

BalloonBoard 是一个 macOS 桌面气球工具原型。当前版本为 Spike A，只验证窗口边界追踪、碰撞、双层透明窗口与基础性能，不代表最终视觉效果。

## 当前可体验内容

- 一个鼠标穿透的圆形气球在所有显示器组成的桌面范围内运动。
- 应用约每 100ms 读取一次当前可见的标准窗口矩形，不采集屏幕像素，也不请求屏幕录制权限。
- 气球以显示刷新节奏运行物理模拟；碰到窗口会被弹开。
- 严重挤压时，气球会切换到普通窗口后方；致压窗口离开后返回前方。
- 菜单栏显示帧率、检测到的窗口数量或「后方」状态，并提供「重置气球」和「退出」。

## 唯一推荐启动方式

在终端运行：

```bash
~/Documents/Dev/BalloonBoard/scripts/run_app.sh
```

该脚本会先重新构建，再核验并启动唯一产物：

```text
~/Documents/Dev/BalloonBoard/build/BalloonBoard.app/Contents/MacOS/BalloonBoard
```

不要直接运行 `.build` 中的旧二进制。退出时点击菜单栏的气球图标，再选择「退出 BalloonBoard」。

## 验证重点

1. 拖动普通应用窗口接近气球，观察气球是否及时弹开。
2. 用窗口把气球推向屏幕边缘，观察菜单栏是否显示「后方」。
3. 移开窗口，观察气球是否回到窗口前方。
4. 测试多显示器、Stage Manager、不同 Space 和原生全屏场景，并记录异常。
5. 确认系统没有出现屏幕录制指示器。

## 已知边界

- 首版使用约 10Hz 的 Core Graphics 窗口元数据轮询，尚未接入辅助功能事件，因此快速拖窗时可能有约一个采样周期的延迟。
- 当前前方表面使用 floating 层，目标是先验证「始终可见」；尚未验证严格 normalWindow 同层方案。
- 当前气球是程序绘制的圆形占位物，尚未接入 SVG、软体网格、充放气和光照。
- 多 Space、原生全屏、Stage Manager、桌面显示动画仍需人工实测。

## 开发命令

```bash
cd ~/Documents/Dev/BalloonBoard
swift test
./scripts/build_app.sh debug
```
