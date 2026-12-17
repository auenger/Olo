[简体中文](README.md) · **English**

<p align="center">
  <img src="docs/images/olo.gif" width="100%" alt="Olo follows a firefly with its eyes, then smiles.">
</p>

<h1><img src="docs/images/olo-logo.png" width="52" height="52" align="absmiddle" alt=""> Olo · 小欧</h1>

**Give your AI a face.** Set your iPhone on its side next to your keyboard. Olo looks up at you, dozes off and occasionally chases a firefly. Pair it with your Mac and it can tell you when Codex finishes a task.

[Quick start](#quick-start) · [Connect Codex](#connect-codex) · [Try the local API](#try-the-local-api) · [Logo and screenshots](docs/LAUNCH.md#项目素材)

| Chasing a firefly | Snow | A smile |
| :---: | :---: | :---: |
| ![Olo follows a point of light](docs/images/firefly.png) | ![Snowflakes drift around Olo’s eyes](docs/images/snow.png) | ![Olo smiles](docs/images/happy.png) |

## Hear when a task is done

You ask Codex to refactor a screen and step away for a glass of water. If Codex needs approval, Olo can call you back to your desk. You still review the request in Codex. When the task ends, Olo Hub asks a local Qwen model to turn the final reply into one short sentence.

> The screen’s ready, and all 128 tests passed!

Olo reads the update aloud and celebrates. For each event, you can choose silence, text or speech and add an animation. This example is translated from Chinese. Summaries can miss details, so check your test logs for the actual results.

![Olo Hub showing Codex tasks, notification preferences and local summaries](docs/images/hub-monitor.png)

*Both Mac screenshots use sample data. The iPhone screenshots were captured on an iPhone 11.*

## Start with just an iPhone

- **Expressive eyes.** Olo Eyes draws the eyes in SwiftUI. Drag a finger to guide their gaze or enable the front camera for on-device face tracking with Apple Vision. The idle rotation includes 55 movements, expressions, weather effects and holiday themes.
- **Voice chat.** Connect an OpenAI-compatible endpoint directly on the phone. With foreground wake listening enabled, say “小欧小欧” (Xiǎo Ōu, Xiǎo Ōu). Olo listens for a follow-up after speaking and returns to standby after a quiet interval. You can change the wake phrase.
- **Power controls.** Choose separate active and idle frame rates and set how often Olo checks for a face when nobody is nearby. The animations work offline without camera or microphone access.

| Eye styles and preview | Adaptive power settings |
| :---: | :---: |
| ![Six eye styles in Olo Eyes](docs/images/eyes.png) | ![Frame rate and face detection settings](docs/images/power.png) |

## Pair with Olo Hub on Mac

Once paired, the Mac handles speech recognition and model requests. The iPhone captures audio, shows replies and plays speech. Olo Hub can talk to Pi, Codex or a model endpoint directly. In **主动控制** (Direct Control), send a message, make it snow or start a focus timer with a spoken reminder.

![Olo Hub showing a message, snow effect and countdown controls](docs/images/hub-push.png)

## Quick start

You'll need a Mac with Xcode 16 or later and an iPhone running iOS 17 or later. Olo Hub targets macOS 13 or later. The apps use Chinese labels, and the voice examples below use Mandarin.

### Run Olo on your iPhone

```sh
git clone https://github.com/auenger/Olo.git
cd Olo
open ios/Olo.xcodeproj
```

Select the **Olo** target in Xcode. Under **Signing & Capabilities**, choose your team and a unique bundle identifier. Select your iPhone and press **⌘R**. Turn the phone sideways and try **设置 → 互动与动效 → 待机 → 萤火虫** (Settings → Interactions → Idle → Firefly).

### Start the Mac app

From the repository root, run

```sh
./mac/build.sh
open "mac/build/Olo Hub.app"
```

Connect both devices to the same trusted network. Start pairing under **连接设备** (Devices) on the Mac. On the iPhone, open **设置 → 连接 Mac**, enter the four-digit code and approve the connection on the Mac. Return to the eyes and keep Olo in the foreground.

### Try the local API

Turn on **朗读回复** (Read replies aloud) on the phone. On the Mac, check the status first. When both `online` and `pushReady` are `true`, send the second request. It says “It’s snowing! Time for a break.” The API uses the Chinese reaction names returned by the status endpoint.

```sh
curl -sS http://127.0.0.1:18766/v1/status
curl -sS http://127.0.0.1:18766/v1/push \
  -H 'Content-Type: application/json' \
  -d '{"text":"下雪啦，休息一下吧。","speak":true,"reaction":"下雪"}'
```

### Connect Codex

1. In Olo Hub, enable **本机 HTTP API** under **主动控制** and **监听 Codex** under **Agent 监听**.
2. Review the [bridge](mac/codex_hook.py) and [installer](mac/install_codex_hooks.py). From the repository root, run `/usr/bin/python3 -I mac/install_codex_hooks.py`. This installs six user-level hooks that apply to projects loading those hooks.
3. Review and trust the six Olo entries in Codex Settings → Hooks or via `/hooks`. In Olo Hub, select **已完成** (Completed) and **文字和播报** (Text and speech). Try a short task in a new Codex session and check the delivery receipt in Olo Hub.
4. You can turn off summaries or monitoring independently. To remove the hook registrations, run `/usr/bin/python3 -I mac/install_codex_hooks.py --remove`.

### Optional local services

- **Summaries.** Olo Hub calls `local-qwen-mlx` through Magpie at `127.0.0.1:3425`. If the service is unavailable or the summary fails validation, Olo uses a short generic notification.
- **Speech.** IndexTTS on the Mac can synthesize one sentence at a time so the phone can start playing the first sentence while the rest are generated. The phone can use system speech if synthesis fails. Model weights and external services are separate downloads.

**Privacy and network access.** [Olo Link](ios/Olo/OloLink/) currently sends audio and text unencrypted over the LAN. The HTTP API listens on loopback without authentication, so other local processes can call it. Use trusted devices and networks only. Check the endpoints and logging policies of the services that receive your speech or text. With task summaries enabled, filtered excerpts of final Codex replies go to the local model.

Detailed guides in Chinese · [iPhone](ios/README.md) · [Olo Hub](mac/README.md) · [Codex events and data handling](mac/AGENT_MONITOR.md) · [HTTP API](mac/CONTROL.md)

## Thanks to Orbit

Thank you to **Mike Warren ([dinosaurmike](https://github.com/dinosaurmike)) and the [Orbit](https://github.com/dinosaurmike/Orbit) contributors** for the blinks, smiles and little glances that make the firefly chase so delightful.

We ported the eye drawing, expressions and idle animations from [Orbit v0.1.2](https://github.com/dinosaurmike/Orbit/tree/v0.1.2) in Kotlin to Swift and SwiftUI for [Olo Eyes](ios/Olo/OloEyes/). We adjusted the motion trails and reduced flicker on iPhone. See the [porting notes](ios/README.md#源码对应与范围) for the mapping to the original code.

## Copyright and license

Olo is available under the [MIT License](LICENSE).

- **Original Olo code and modifications** © 2026 [auenger](https://github.com/auenger) and the Olo contributors. This includes iPhone interactions, Olo Hub, Olo Link, voice chat and agent monitoring.
- **Original Orbit work** © 2026 Mike Warren (dinosaurmike) and the Orbit contributors.
