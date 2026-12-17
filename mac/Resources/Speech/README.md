# Olo 预置语音 · Built-in speech

这五段音频由本地 IndexTTS 2.5 合成，格式为 22.05 kHz 单声道 WAV。仅包含下列固定文案。仓库不含参考录音、语音模型或运行时缓存目录。

These five mono 22.05 kHz WAV clips were synthesized with IndexTTS 2.5. The reference recording, model weights and runtime cache are excluded.

| Clip | Spoken text |
| --- | --- |
| [Codex question](codex-question.wav) | 老板，Codex 有个问题等你回答，请回到电脑查看。 |
| [Codex approval](codex-approval.wav) | 老板，Codex 有个操作需要你确认一下。 |
| [Greeting](greeting.wav) | 老板，你好呀！我是小欧。 |
| [Introduction](intro.wav) | 你好，我是小欧。 |
| [Hello](hello.wav) | 你好。 |

Hub uses these clips when the synthesis profile matches or no profile is available. A different known voice, emotion or speed keeps its own cache. Clearing the runtime cache leaves these bundled clips intact.
