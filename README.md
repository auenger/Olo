**简体中文** · [English](README.en.md)

![Olo 追着萤火虫眨眼微笑。支持 iPhone、Android 和 Mac。](docs/images/olo.gif)

# <img src="docs/images/olo-logo.png" width="46" align="absmiddle" alt=""> Olo · 小欧

**给你的 AI 一双眼睛。** 把闲置的手机横放在桌上，小欧会跟着你的脸转动眼睛，偶尔打个哈欠，或追一只萤火虫。说声「小欧小欧」就能聊天。连上 Mac，Codex 需要你回答问题时，它还会开口叫你。

[Android](android/README.md) · [iPhone](ios/README.md) · [Olo Hub](mac/README.md) · [Agent 监听](mac/AGENT_MONITOR.md) · [HTTP API](mac/CONTROL.md) · [截图与素材](docs/LAUNCH.md)

| 追萤火虫 | 下雪 | 开心 |
| :---: | :---: | :---: |
| ![萤火虫](docs/images/firefly.png) | ![下雪](docs/images/snow.png) | ![开心](docs/images/happy.png) |

## 一部手机就能开始

打开 Olo，长按重播开场，拖动屏幕引导视线。几秒不碰屏幕，控件就会淡出。看动画无需联网，也无需开启相机和麦克风。

- **陪伴**　从 55 种待机动作、表情、天气和节日效果中随机轮换。可选本机人脸跟随，没人时降低检测频率和动画帧率。
- **对话**　在「语音对话」中配置 OpenAI 兼容模型。按住说话，或开启前台关键词唤醒。回答后可继续收音，安静一段时间再回到待唤醒状态。
- **记忆**　手机版 Pi 助手支持人格、手动记忆、对话摘要和表情调用。模型服务需另行配置。界面支持简体中文和英文，语音识别以中文为主。

### 在设置里试一场雪

点右上角齿轮，打开「互动与动效」。先在「待机」里点「萤火虫」，再切到「天气与主题」点「下雪」。左上角的眼睛会跟着光点移动，再映出雪花。正在播放的按钮会高亮，点同一项可以重播。小窗固定在菜单上方，向下滚动找其他设置时也能看到它。

| iPhone 11 · 萤火虫 | Android · 下雪 |
| :---: | :---: |
| ![左上角小窗中的眼睛追着萤火虫，右侧动作列表保持打开](docs/images/ios-motion.png) | ![在天气与主题中点选下雪，在小窗里预览](docs/images/android-snow.png) |

### 调整外观、记忆和声音

在「Pi 助手」中，自动压缩会根据上下文用量整理长对话。打开长期记忆管理后，Pi 可以新增、修订和遗忘偏好，手填笔记仍由你编辑。「语音播报」可分别选择独立和配对时的声音。外部 TTS 不可用时，手机会尝试系统朗读，超时和重试间隔都可调。

| iPhone 11 · 眼睛样式 | Android · 待机动效 |
| :---: | :---: |
| ![iPhone 眼睛样式](docs/images/eyes.png) | ![Android 动效选择](docs/images/android-motion.png) |
| **iPhone · Pi 助手** | **Android · 语音播报** |
| ![Pi 上下文设置](docs/images/ios-pi.png) | ![独立和配对模式的语音来源](docs/images/android-speech.png) |

## 连接 Mac 后，谁负责什么？

| | 手机独立运行 | 配对 Olo Hub |
| --- | --- | --- |
| 识别与对话 | 手机识别，精简 Pi 或直连模型 | Mac 识别，Pi Agent、Codex CLI 或 Magpie |
| 会话与记忆 | 按上下文用量自动压缩，可选 Pi 自主管理长期记忆 | Hub Pi 恢复摘要和近期问答，可选本地 Qwen 在对话后整理自动记忆 |
| 回复语音 | 手机系统或外部 TTS，外部失败时回退系统朗读 | 可再选 Mac IndexTTS 分句播放 |
| 主动控制 | 触摸、语音和待机动画 | 加入文字、语音、动效、倒计时和任务提醒 |

手机和 Mac 分别保存会话，配对时不会上传手机历史。Hub 一次连接一部手机，先后配对的手机共用这台 Mac 的 Pi 记忆。可在「设置 → Pi 人格与记忆」编辑、删除记录或开始新对话。

### 让小欧播报 Codex、Claude Code 和 Pi 的任务进展

> 老板，Codex 有个问题等你回答，请回到电脑查看。

[试听提问提醒](mac/Resources/Speech/codex-question.wav) · [试听授权提醒](mac/Resources/Speech/codex-approval.wav) · [全部 5 条预置语音](mac/Resources/Speech/README.md)

按 [Agent 接入说明](mac/AGENT_MONITOR.md) 安装 Hooks 和 Pi 扩展。在 Hub 里可以按来源开关监听，分别设置提问、授权、需要关注、任务完成和中断提醒。Agent 异常中断默认播报，用户取消、原因不明的中断和普通工具调用默认静音。授权仍在原工具中完成。

开启「仅在需要我操作时提醒」后，只有明确提问和授权会推送。可选本地 Qwen 将最终回复压缩成一句口语。固定提醒和问候语可直接播放预置音频，动态回复另行合成。

| Agent 监听 · 演示数据 | 主动控制与倒计时 |
| :---: | :---: |
| ![配置 Codex 提醒](docs/images/hub-monitor.png) | ![发送文字、语音和下雪动效](docs/images/hub-push.png) |

## 从源码运行

```sh
git clone https://github.com/auenger/Olo.git
cd Olo
```

### 1. 选择手机端

手机端共用 [Kotlin Multiplatform 连接模块](shared/README.md)，统一通信协议、四位码配对、自动重连和推送回执。iPhone 保留 SwiftUI，Android 保留 Jetpack Compose。

**[Android 9+](android/README.md)**　准备 JDK 17、Android SDK、Node.js 和 npm。默认构建 ARM64 调试包，首次构建会下载并校验 Vosk 中文模型。

```sh
./android/build.sh
adb install -r android/app/build/outputs/apk/debug/app-debug.apk
```

**[iOS 17+](ios/README.md)**　准备 JDK 17，用 Xcode 16 或更新版本打开 `ios/Olo.xcodeproj`。选择自己的签名团队和 Bundle ID，连接 iPhone 后按 ⌘R。

### 2. 可选安装 Olo Hub

在 macOS 13 或更新版本上安装 Xcode，然后运行以下命令。

```sh
./mac/install.sh
```

首次安装和后续更新使用同一条命令。Release 版安装到 `/Applications` 并自动启动，保留偏好和 Pi 记忆。两端升级后手动配对一次。此后同一局域网内，Hub 重启或手机返回前台时会自动重连。可在「设置」中开启「登录 Mac 时启动 Olo Hub」。

让手机和 Mac 加入同一可信局域网。在 Hub 点「开始配对」，手机打开「设置 → 连接 Mac」并选择电脑。输入四位码，在 Mac 确认，然后让手机回到眼睛画面并保持前台。

#### 退出手机 App 后还能自动连接吗？

可以。iPhone 和 Android 都会记住上次配对的 Mac。看到「已记住 Mac」后，即使完全退出 Olo 再打开，只要 Hub 正在运行、双方在同一局域网，手机就会在前台自动尝试重连，无需进入设置或再输四位码。切回前台时，如果连接已断开，也会重新搜索。

- **断开连接或暂停重连** 会暂时停止自动连接。点「恢复连接」即可继续。
- **忘记设备** 会删除本端凭据。下次需重新手动配对。Hub 同时只记住一部手机。

### 3. 试一次推送

在 Mac 查询状态。`online` 和 `pushReady` 均为 `true` 后，打开手机的朗读开关，发送预置问候语。

```sh
curl -sS http://127.0.0.1:18766/v1/status
curl -sS http://127.0.0.1:18766/v1/push \
  -H 'Content-Type: application/json' \
  -d '{"text":"老板，你好呀！我是小欧。","speak":true,"reaction":"挥手"}'
```

更多示例见 [HTTP API](mac/CONTROL.md)。[Hub 配置](mac/README.md) 介绍 Pi、Magpie、Qwen 和 IndexTTS。仓库不含模型权重，外部服务可能收费。

## 数据与使用边界

Olo Link 当前在局域网内明文传输语音和文字。本机 API 只监听回环地址，未设鉴权。请在可信设备和网络上使用。模型和外部 TTS 会收到处理所需的文字。Hub 在 Mac 用户目录中以明文保存 Pi 文字记录，自动提取默认关闭。手机需保持前台才能接收提醒。

## 致敬与许可

感谢 [Mike Warren](https://github.com/dinosaurmike) 和 [Orbit v0.1.2](https://github.com/dinosaurmike/Orbit/tree/v0.1.2) 的贡献者。小欧的眼睛绘制、表情和待机动画源自 Orbit。Android 沿用了 Kotlin 动画，iPhone 将它们移植到了 [SwiftUI](ios/Olo/OloEyes/)。

Olo 采用 [MIT 许可](LICENSE)。© 2026 auenger 和 Olo 贡献者。Orbit 原作 © 2026 Mike Warren 和 Orbit 贡献者。另见 [Pi](android/pi/LICENSE.pi) 和 [TypeBox](ios/Olo/Resources/typebox-LICENSE.txt) 许可。
