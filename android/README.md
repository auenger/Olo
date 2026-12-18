# Olo for Android

横屏原生 Android 客户端。最低 Android 9（API 28）。与 iPhone 使用同一套 Olo Link 协议。应用 ID 为 `local.olo.companion`，与旧 Android 项目分开安装。

## 构建与安装

使用 Node.js、npm、JDK 17、Android SDK Platform 37.0、Build Tools 36.0.0 和 Platform Tools。在仓库根目录执行以下命令，默认使用 macOS 的 SDK 目录，其他位置可设置 `ANDROID_HOME`。

```sh
cd android
./build.sh
"${ANDROID_HOME:-$HOME/Library/Android/sdk}/platform-tools/adb" install -r app/build/outputs/apk/debug/app-debug.apk
```

脚本生成 ARM64 调试包，首次构建从 [Vosk](https://alphacephei.com/vosk/models) 下载中文小模型 `vosk-model-small-cn-0.22`，校验 SHA-256 后嵌入 APK。模型文件、APK、密钥和个人设置不入库。若只想使用系统识别，先执行 `(cd pi && npm ci --ignore-scripts)`，再执行 `./gradlew :app:assembleDebug`，该版本不内置中文模型，系统识别可能联网，前台唤醒仅在具备端侧识别接口的设备上提供。

## 使用

**自动重连**　升级手机和 Olo Hub 后，首次在「连接 Mac」手动配对并在 Mac 上批准。看到「已记住 Mac」后，完全退出 Olo 再打开，或从后台切回前台时，手机会在尚未连接时自动搜索上次配对的 Mac。Hub 重启或网络恢复后，保持应用在前台即可自动重连。两端仅记住最后配对的设备。手动断开可暂停重连，点「恢复连接」重新启用。点「忘记 Mac」删除手机凭据，下一次需手动配对。

- 轻点屏幕显示控件，约 4 秒后淡出。控件可见时再点切换表情，拖动引导视线，长按重播开场。右上齿轮打开设置，左上角固定显示当前眼睛样式的动态预览，下方菜单可独立滚动。点选「互动与动效」中的项目会在左上角小窗播放，重复点击可重播，设置页保持打开。连接成功后可点 Mac 标识。
- 在 Olo Hub 开始配对。手机打开「设置 → 连接 Mac」，选择服务，输入 Mac 显示的四位码，在 Mac 批准。当前 Hub 一次只接一台设备，部分 Mac 界面仍写着 iPhone。配对期间请让两端处于同一可信局域网，链路未加密。
- 手机独立时默认仅转写。打开「语音对话」可配置 OpenAI 兼容地址、模型 ID 和密钥。密钥使用 Android Keystore 加密保存。连接 Mac 后自动改用 Hub，断开后恢复独立配置。
- 首次使用请授予录音权限后重新按住说话。手机内置中文模型时，前台唤醒在本地运行，默认关闭。开启后可说「小欧小欧」，对话后可设置继续收音 5、8、12 秒或关闭。录音最长 15 秒。相机跟随需手动启用。
- 「Pi 助手」默认使用精简 Pi Agent Core，模型仍需在「语音对话」中配置。独立对话会将人格、手填记忆、摘要和近期问答发给所选模型。默认按上下文用量自动压缩，优先参考上轮 Token 用量，缺失时估算。模型未返回窗口大小时按 8192 Token 预算，最多按 32768 计算。用量约达 75% 或已有 48 轮时触发摘要，保留至多最近 4 轮原文。关闭压缩只保留最近 48 轮。切换模型或服务地址后不沿用旧会话，手填记忆仍会发送。点「新对话」可清空历史和摘要。配对后改用 Mac 的会话，手机历史不随配对传给 Hub。
- 「允许 Pi 管理长期记忆」默认关闭。打开后，支持工具调用的模型可以按需调用 `manage_memory`，从当轮原话摘录、修订或遗忘长期偏好。每次最多处理一条，每个服务地址与模型组合最多 32 条、合计 1600 个字符。可在「自动记忆」逐条遗忘。更新或遗忘会清除旧摘要和含原句的历史轮次，其他转述可能仍在上下文中。要彻底重置当前上下文，再点「新对话」。它会保留长期记忆。手填笔记只能手动更改。关闭开关会停止注入自动记忆，不删除已有条目。
- 「语音播报」分别配置手机独立和配对后的回复来源。独立时默认系统朗读，配对后默认 Mac IndexTTS。两种模式都可选外部 TTS，使用 IndexTTS 的 /synthesize 或 OpenAI 兼容的 /v1/audio/speech 接口。使用手机可访问的地址，127.0.0.1 指手机自身。试听和合成会向该服务发送文字，提供商可能收费。主动推送优先播放 Hub 附带的音频。
- 外部语音请求、解码或播放失败时尝试系统朗读，失败后保留文字。请求超时默认 10 秒，可选 5、10、15、30、60 秒。连续失败两次后暂停外部请求，默认 60 秒，可选 15、30、60、120、300 秒。到期后在下次回复时重试，不在后台轮询。「试听外部语音」会直接测试服务，失败不会改用系统声音。
- 手机系统缺少中文朗读引擎时，请使用 Mac 的 IndexTTS。语音和表情推送请保持眼睛画面在前台。倒计时由双方本地计时，到点播报由 Hub 触发。

## 在设置里预览动效

打开「互动与动效」，依次试试「待机 → 萤火虫」「表情与状态 → 开心」「天气与主题 → 下雪」。选中项在播放期间高亮，换一项会立即切换，切换分类或离开页面会结束预览。小窗独立计时，预览倒计时环不会启动真实倒计时。

| 待机 → 萤火虫 | 天气与主题 → 下雪 |
| :---: | :---: |
| ![在小窗里追萤火虫](../docs/images/android-motion.png) | ![切换到下雪](../docs/images/android-snow.png) |

## 模块和验证

`core/commonMain` 负责协议、配对校验、帧序号、动效目录、随机池、倒计时和语音判断。Android 通过 JVM 目标使用共享代码和平台密码库。KMP 声明了 iOS 目标，尚未接入现有 SwiftUI 客户端。`app` 负责 Compose、NSD、音频、CameraX 和 ML Kit。

- `./gradlew :core:jvmTest` 验证 Swift 互通数据和行为边界。测试数据使用固定测试输入，生产配对每次重新生成随机密钥。
- `./build.sh :app:assembleDebugAndroidTest` 可构建额外测试包。`ScreenTest.pinnedPreview` 检查滚动菜单时小窗的位置，`ScreenTest.settingsAndEffects` 覆盖三个分类、重播和切换设置页。离线识别测试需预先在调试应用 cache 目录放入 16 kHz 单声道有符号 16 位小端合成音频 `wake.pcm`（小欧小欧）和 `question.pcm`（你好，请用一句话介绍自己）。跨设备用例需测试专用 OloQA 服务和临时配对码，常规运行会跳过。
- 在仓库根目录用下列命令验证 Swift 协议样例是否变化。

```sh
swiftc ios/Olo/OloLink/{OloLink,Reaction}.swift android/core/src/jvmTest/resources/main.swift -o /tmp/olo-vectors
/tmp/olo-vectors | diff - android/core/src/jvmTest/resources/swift.properties
```

眼睛绘制和动作复用了 [Orbit v0.1.2](https://github.com/dinosaurmike/Orbit/tree/v0.1.2) 的 EyeDrawing.kt 和 Expressions.kt，保留[原作者及 Olo 贡献者的 MIT 声明](../LICENSE)。

## 两端共享的 Pi 核心

Android 用 QuickJS，iOS 用 JavaScriptCore。修改 pi/agent.mjs 后，从 android/pi 运行下列命令，同步 iOS 内嵌资源。iOS 常规构建不需要 Node.js。

```sh
npm ci --ignore-scripts
npm run build && npm test
cp ../app/build/generated/pi/pi.js ../../ios/Olo/Resources/PiAgent.js.txt
cp ../app/build/generated/pi/*-LICENSE.txt ../../ios/Olo/Resources/
```
