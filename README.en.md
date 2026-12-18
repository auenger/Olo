[简体中文](README.md) · **English**

![Olo follows a firefly and smiles. Available for iPhone, Android and Mac.](docs/images/olo.gif)

# <img src="docs/images/olo-logo.png" width="46" align="absmiddle" alt=""> Olo

**Give your AI a face.** Place a spare phone sideways on your desk. Olo follows your face, yawns and sometimes chases a firefly. Say “小欧小欧” (Xiǎo Ōu, Xiǎo Ōu) to start a conversation. Pair it with your Mac and it can tell you when Codex needs an answer.

[Android](android/README.md) · [iPhone](ios/README.md) · [Olo Hub](mac/README.md) · [Agent hooks](mac/AGENT_MONITOR.md) · [HTTP API](mac/CONTROL.md) · [Gallery](docs/LAUNCH.md)

| Firefly | Snow | Happy |
| :---: | :---: | :---: |
| ![Following a firefly](docs/images/firefly.png) | ![Snowfall](docs/images/snow.png) | ![Smiling eyes](docs/images/happy.png) |

## Start with a phone

Long-press to replay the opening animation or drag to guide Olo’s gaze. The controls fade after a few seconds. The animations work offline without camera or microphone access.

- **Eyes.** Olo cycles through 55 idle movements, expressions, weather effects and seasonal themes. Optional on-device face tracking slows down when nobody is around. You can also lower the idle frame rate.
- **Voice.** Configure an OpenAI-compatible model under Voice chat. Hold to talk or enable foreground wake listening. Olo can listen for a follow-up after speaking, then return to standby when the room goes quiet.
- **Memory.** The mobile Pi assistant supports a persona, editable notes, conversation summaries and expression calls. Bring your own model endpoint. The interface supports English and Simplified Chinese. Speech recognition is designed for Mandarin.

### Try a little snow in Settings

Tap the gear and open **Interactions**. Choose **Idle → Firefly**, then **Weather & themes → Snow**. The eyes in the top-left preview follow the light, then fill with snowflakes. The active button lights up. Tap it again to replay the effect. The preview stays in place as you scroll through the menu below it.

| iPhone 11 · Firefly | Android · Snow |
| :---: | :---: |
| ![A firefly plays in the pinned preview with the action list still open](docs/images/ios-motion.png) | ![Snow selected in the weather tab and playing in the preview](docs/images/android-snow.png) |

### Customize looks, memory and speech

Pi can summarize long conversations as the context window fills up. Opt in to let it add, revise or forget preferences. Only you can edit your manual notes. Choose separate voices for standalone and paired use. If external speech synthesis fails, Olo tries the phone’s system voice. You can adjust the timeout and retry interval.

| iPhone 11 · Eye styles | Android · Idle effects |
| :---: | :---: |
| ![iPhone styles](docs/images/eyes.png) | ![Android effects](docs/images/android-motion.png) |
| **iPhone · Pi assistant** | **Android · Speech** |
| ![Pi settings](docs/images/ios-pi.png) | ![Speech sources](docs/images/android-speech.png) |

## What changes when you pair a Mac?

| | Phone only | Paired with Olo Hub |
| --- | --- | --- |
| Speech recognition and chat | Phone recognition, lightweight Pi or direct model access | Mac recognition, Pi Agent, Codex CLI or Magpie |
| Memory | Usage-based context compaction and optional Pi-managed long-term memory | Hub Pi restores summaries and recent turns. Optional local Qwen organizes memories after conversations |
| Speech output | System voice or external TTS with system fallback | Adds sentence-by-sentence IndexTTS playback from Mac |
| Controls | Touch, speech and idle animations | Adds push messages, speech, effects, timers and task alerts |

The phone and Mac keep separate conversations. Pairing leaves mobile history on the phone. Hub accepts one phone at a time. Phones paired with the same Mac share its Pi memory. Edit notes or start a new chat under **Settings → Pi persona and memory**.

### Hear updates from Codex, Claude Code and Pi

> Codex has a question for you. Come back to your computer to answer it.

[Question alert in Mandarin](mac/Resources/Speech/codex-question.wav) · [Approval alert](mac/Resources/Speech/codex-approval.wav) · [All five built-in clips](mac/Resources/Speech/README.md)

Review the [installer](mac/install_agent_hooks.py), [relay](mac/codex_hook.py) and [Pi extension](mac/pi_hook.ts). Run `/usr/bin/python3 -I mac/install_agent_hooks.py` from the project root. Check `/hooks` in Codex and Claude Code, review any trust prompts and run `/reload` in Pi. Approvals stay in the original tool.

Choose which agents to monitor and how each event should sound. Agent failures trigger alerts by default. Manual cancellations, unexplained interruptions and routine tool calls stay quiet. The action-only filter limits phone alerts to explicit questions and approvals. Optional local Qwen turns the final reply into a short spoken update. Standard alerts and greetings can play from bundled audio. Dynamic replies need speech synthesis.

| Agent monitor · Sample data | Direct control and countdown |
| :---: | :---: |
| ![Codex alerts](docs/images/hub-monitor.png) | ![Sending speech and snow](docs/images/hub-push.png) |

## Build from source

```sh
git clone https://github.com/auenger/Olo.git
cd Olo
```

### 1. Choose a mobile app

Both phones use the [Kotlin Multiplatform module](shared/README.md) for the wire protocol, PIN pairing, automatic reconnection and push receipts. The UI stays native with SwiftUI on iPhone and Jetpack Compose on Android.

**[Android 9+](android/README.md)** requires JDK 17, Android SDK Platform 37.0, Build Tools 36.0.0, Platform Tools, Node.js and npm. Set `ANDROID_HOME` if needed. The default ARM64 debug build downloads and verifies the Vosk Mandarin model on first use.

```sh
./android/build.sh
adb install -r android/app/build/outputs/apk/debug/app-debug.apk
```

**[iOS 17+](ios/README.md)** requires JDK 17 and Xcode 16 or later. Open `ios/Olo.xcodeproj`, choose your signing team and bundle ID, select your iPhone and press ⌘R.

### 2. Add Olo Hub if you want Mac control

On macOS 13 or later with Xcode installed, run this command.

```sh
./mac/install.sh
```

The same command builds, installs and launches the Release app in `/Applications`. Updates keep preferences and Pi memory. Pair once after upgrading both apps. Olo reconnects on the same LAN when Hub restarts or the phone app returns to the foreground. **Settings → Open Olo Hub at login** is optional.

Join the same trusted LAN. Start pairing in Hub, then select the computer under **Settings → Connect Mac** on the phone. Enter the four-digit code and approve on the Mac. Return to the eyes and keep Olo in the foreground.

#### Will Olo reconnect after I quit the phone app?

Yes. Both iPhone and Android remember the last paired Mac. Once the phone confirms it has saved the pairing, you can quit Olo completely and reopen it. With Hub running on the same LAN, Olo automatically looks for it in the foreground. You can stay on the eyes screen and skip the four-digit code. Returning from the background also restarts discovery if the connection dropped.

- **Disconnect** or **Pause reconnecting** temporarily stops automatic connections. Choose **Resume connection** to try again.
- **Forget** removes the credential on that device. Pair manually to reconnect. Hub remembers one phone at a time.

### 3. Send a greeting

Check the status on your Mac. Once both `online` and `pushReady` are true, enable speech on your phone and try the bundled greeting. The API uses Chinese effect identifiers in both interface languages.

```sh
curl -sS http://127.0.0.1:18766/v1/status
curl -sS http://127.0.0.1:18766/v1/push \
  -H 'Content-Type: application/json' \
  -d '{"text":"老板，你好呀！我是小欧。","speak":true,"reaction":"挥手"}'
```

See the [HTTP API examples](mac/CONTROL.md) and [Hub configuration](mac/README.md) for Pi, Magpie, Qwen and IndexTTS. Model weights are excluded. External providers may charge for usage.

## Privacy and limitations

Olo Link currently sends speech and text over the LAN without encryption. The unauthenticated HTTP API listens on loopback only. Use trusted devices and networks. Model and external speech providers receive the text needed for your requests. Hub stores Pi conversation text in a local plaintext file under your Mac account. Automatic memory extraction is off by default. Keep the mobile app in the foreground to receive alerts.

## Credits and license

Thank you to [Mike Warren](https://github.com/dinosaurmike) and the [Orbit v0.1.2](https://github.com/dinosaurmike/Orbit/tree/v0.1.2) contributors for the eye rendering, expressions and idle animations. Olo reuses the Kotlin animations on Android and ports them to [SwiftUI](ios/Olo/OloEyes/) on iPhone.

[MIT License](LICENSE). Olo © 2026 auenger and the Olo contributors. Orbit © 2026 Mike Warren and the Orbit contributors. See also the [Pi](android/pi/LICENSE.pi) and [TypeBox](ios/Olo/Resources/typebox-LICENSE.txt) notices.
