**简体中文** · [English](README.en.md)

<p align="center">
  <img src="docs/images/olo.gif" width="100%" alt="Olo · Give your AI a face. 一双眼睛追着萤火虫，最后笑了起来。">
</p>

<h1><img src="docs/images/olo-logo.png" width="52" height="52" align="absmiddle" alt=""> Olo · 小欧</h1>

**给你的 AI 一双眼睛。** 把 iPhone 横放在电脑旁，小欧会转动眼睛看你、打盹，偶尔追一只萤火虫。连上 Mac，等 Codex 跑完任务，它还会笑着告诉你结果。

[安装 iPhone 版](ios/README.md) · [运行 Olo Hub](mac/README.md) · [接入 Codex](mac/AGENT_MONITOR.md) · [本机 HTTP API](mac/CONTROL.md) · [Logo 与截图](docs/LAUNCH.md#项目素材)

| 追萤火虫 | 下雪 | 开心 |
| :---: | :---: | :---: |
| ![眼睛追踪光点](docs/images/firefly.png) | ![眼睛周围飘落雪花](docs/images/snow.png) | ![小欧笑弯了眼睛](docs/images/happy.png) |

## 让任务结束时有个回应

你让 Codex 重构一个页面，起身去倒杯水。需要授权时，小欧可以提醒你回来确认。等任务结束，Olo Hub 把最后一段回复交给本机 Qwen，提炼成一句适合朗读的话。

> 老板，页面改好啦，128 个测试全部通过！

这时 iPhone 播放庆祝动效，念出这句话。你可以为每类事件分别选静音、文字或语音，再配一个表情。授权仍在 Codex 里完成。上面是播报示例，实际测试结果请以项目日志为准。

![Olo Hub 的 Agent 监听界面，展示任务状态、播报策略和本地摘要](docs/images/hub-monitor.png)

*Olo Hub 演示数据。想用自己的任务验证播报？参见 [Codex 实机验证](mac/AGENT_MONITOR.md#实机验证)。*

## 一部 iPhone 就能开始

- **陪伴**　Olo Eyes 用 SwiftUI 绘制眼睛。手指拖动可以引导视线，打开相机后用 Vision 在设备上跟随人脸。待机时从 55 种动作、表情、天气和节日主题中轮换。
- **对话**　手机独立使用时可以连接自定义 OpenAI 兼容服务。手动开启前台唤醒后，说「小欧小欧」即可开始。回答结束后可继续说话，安静一段时间再回到待唤醒状态。
- **节能**　可以分别设置活跃和待机帧率、无人时的检测间隔。只看动画无需联网，也无需开放相机或麦克风。

| 眼睛样式与预览 | 自适应节能 |
| :---: | :---: |
| ![Olo Eyes 设置中可选的六种眼睛样式](docs/images/eyes.png) | ![常驻与节能设置](docs/images/power.png) |

## 连上 Mac，让小欧主动开口

配对后，Olo Hub 接管语音识别和模型调用，iPhone 负责收音、显示和播放。Mac 可以使用 Pi、Codex 或直接访问模型。你也能在「主动控制」里发一句话、放一场雪，或设置一个到点开口提醒的番茄钟。

![Olo Hub 主动控制窗口](docs/images/hub-push.png)

*Olo Hub 主动控制界面使用演示数据。手机截图来自 iPhone 11 实机。*

## 快速上手

准备一台装有 Xcode 16 或更新版本的 Mac 和一部 iOS 17 或更新版本的 iPhone。Olo Hub 的部署目标为 macOS 13 及以上。

```sh
git clone https://github.com/auenger/Olo.git
cd Olo
open ios/Olo.xcodeproj
```

1. 在 Xcode 的 Olo 目标中选择签名团队，换成自己的 Bundle Identifier，选择 iPhone 后按 ⌘R。横放手机，在「设置 → 互动与动效 → 待机」点一下「萤火虫」。
2. 在仓库根目录执行以下命令启动 Mac 端。

```sh
./mac/build.sh
open "mac/build/Olo Hub.app"
```

3. 两端接入同一可信局域网。在 Mac「连接设备」开始配对，手机打开「设置 → 连接 Mac」，输入四位码，在 Mac 上允许连接。手机回到眼睛画面并保持前台。
4. 在 Mac 终端试一次主动推送。状态中的 `online` 和 `pushReady` 都为 `true` 时即可发送。要听见语音，请在手机打开「朗读回复」。

```sh
curl -sS http://127.0.0.1:18766/v1/status
curl -sS http://127.0.0.1:18766/v1/push \
  -H 'Content-Type: application/json' \
  -d '{"text":"下雪啦，休息一下吧。","speak":true,"reaction":"下雪"}'
```

### 可选的语音和 Agent 服务

- **任务播报**　按 [Codex 接入说明](mac/AGENT_MONITOR.md) 安装并审核六项用户级 Hooks。它们会作用于加载这些 Hooks 的项目。可以单独关闭摘要或监听。
- **本地摘要**　通过 Magpie 在 `127.0.0.1:3425` 调用 `local-qwen-mlx`。模型不可用或摘要校验失败时，改用简短提示。
- **语音合成**　Mac 可用 IndexTTS 分句合成，第一句就绪后手机开始播放。合成失败时，手机可用系统语音接着读。模型权重和外部服务需另行准备，详见 [Olo Hub 配置](mac/README.md)。

**测试环境说明**　[Olo Link](ios/Olo/OloLink/) 在局域网内传输音频和文字，当前未加密。本机 HTTP API 只监听回环地址，未设鉴权。仅在可信设备和网络上使用。语音和摘要内容会发送到对应的模型服务，请先检查服务地址和日志设置。

## 致敬 Orbit

感谢 **Mike Warren（[dinosaurmike](https://github.com/dinosaurmike)）和 [Orbit](https://github.com/dinosaurmike/Orbit) 的所有贡献者**。小欧追着萤火虫转动眼睛、眨眼、笑起来的这些小动作，都源自 Orbit。

我们把 [Orbit v0.1.2](https://github.com/dinosaurmike/Orbit/tree/v0.1.2) 中的眼睛绘制、表情和待机动画从 Kotlin 移植到 Swift 和 SwiftUI，组成了 [Olo Eyes](ios/Olo/OloEyes/)，并针对 iPhone 调整了残影和闪烁效果。[移植说明](ios/README.md#源码对应与范围) 记录了原作与实现的对应关系。

## 版权与许可

Olo 采用 [MIT 许可](LICENSE)。

- **Olo 原创代码及对上游的修改**　© 2026 [auenger](https://github.com/auenger) 和 Olo 贡献者，涵盖 iPhone 交互、Olo Hub、Olo Link、语音对话与 Agent 监听等功能。
- **Orbit 原作**　© 2026 Mike Warren（dinosaurmike）和 Orbit 贡献者。
