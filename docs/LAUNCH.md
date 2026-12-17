# Olo · 给你的 AI 一双眼睛

**Give your AI a face.** Turn a spare iPhone or Android phone into a desk companion that speaks up when Codex needs you.

## 发布文案

我把闲置的小米手机横放在电脑旁，给它画上了一双眼睛。

平时它会打哈欠，追一只萤火虫。我在厨房泡茶的时候，它突然说「老板，Codex 有个问题等你回答，请回到电脑查看。」原来一直等我做决定的，是电脑上那段还没写完的代码。

这就是 Olo，小欧。iPhone 和 Android 都能独立运行。连上 Mac 后，可以让它播报任务、提醒休息，或者在测试通过的时候给桌上下场雪。

[项目主页](https://github.com/auenger/Olo) · [English](../README.en.md) · [试听固定语音](../mac/Resources/Speech/README.md)

## 项目素材

[<img src="images/olo-logo.png" width="104" alt="Olo 萤火虫双眼 Logo">](images/olo-logo.png)

[圆角 Logo](images/olo-logo.png) · [iPhone 图标](../ios/Olo/Assets.xcassets/AppIcon.appiconset/OloIcon.png) · [Android 图标](../android/app/src/main/res/drawable-nodpi/olo.png) · [动态横幅](images/olo.gif) · [素材说明](../design/README.md)

### 在手机上预览动效

打开齿轮菜单，选「互动与动效」。右侧点选动作，左上角播放预览。重复点击可以重播，滚动下方菜单时小窗保持原位。预览天气、提醒或倒计时只会播放动画。

以下设置页面来自 iPhone 11 和 Android 12 模拟器，使用默认配置。

| iPhone 11 · 构建 23 | Android · 0.2.3 |
| --- | --- |
| ![iPhone 追萤火虫](images/ios-motion.png) | ![Android 追萤火虫](images/android-motion.png) |
| ![iPhone 下雪](images/ios-snow.png) | ![Android 下雪](images/android-snow.png) |

### 外观、Pi、语音与节能

手机独立运行时，可以分别管理手填笔记和 Pi 自动记忆。连接 Hub 后使用 Mac 的会话和记忆。两种模式可分别指定语音来源。

| iPhone | Android |
| --- | --- |
| ![iPhone 眼睛样式](images/eyes.png) | ![Android 眼睛样式](images/android-eyes.png) |
| ![iPhone Pi 助手](images/ios-pi.png) | ![Android Pi 助手](images/android-pi.png) |
| ![iPhone 语音播报](images/ios-speech.png) | ![Android 语音播报](images/android-speech.png) |
| ![iPhone 常驻与节能](images/power.png) | ![Android 常驻与节能](images/android-power.png) |

### 主画面与动效

![小米 MIX 2S 实机横屏待机](images/android-home.png)

| 萤火虫 | 下雪 | 开心 |
| --- | --- | --- |
| ![萤火虫](images/firefly.png) | ![下雪](images/snow.png) | ![开心](images/happy.png) |

### Olo Hub 原生界面 · 演示数据

| Codex 任务监听 | 主动推送与倒计时 |
| --- | --- |
| ![深色模式下的 Agent 监听](images/hub-monitor.png) | ![浅色模式下的主动控制](images/hub-push.png) |

![Olo Hub 人格、记忆和语音缓存](images/hub-memory.png)

眼睛动画源自 [Orbit](https://github.com/dinosaurmike/Orbit)。感谢原作者 Mike Warren 和贡献者。
