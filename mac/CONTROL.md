# Olo 主动控制

Mac 在「连接设备」批准配对后，手机点「完成」回到眼睛画面并保持前台。在 Mac 侧栏或菜单栏打开「主动控制」，输入文字、选择动效、按需启用朗读，点「发送」或按 ⌘↩。只选动效即可单独播放。无需手机先提问。

## Agent 调用

控制器默认启动本机 HTTP 服务。关闭窗口后仍然可用，在「主动控制」可关闭。只绑定 IPv4 回环地址，无密钥，本机任何能访问该端口的进程都可调用。适用于可信测试机。请使用本机命令行或程序发起请求。控制器拒绝带 Origin 的浏览器请求，不提供跨域接口。使用标准 HTTP 请求和 Content-Length，JSON 正文最多 12 KiB。

查询配对和动效列表

```sh
curl -sS http://127.0.0.1:18766/v1/status
```

只有 online 和 pushReady 均为 true 才能发送。busy 表示 Mac 正在处理请求，手机是否可以接收以发送回执为准。配对后 reactions 来自手机，包含表情、待机动作、天气和主题的可用名称。离线时仅列出内置的常用名称。

状态中的 `agentSources` 列出已启用来源，`agentActionOnly` 表示只放行授权和提问，`agentSummary` 表示是否启用本地摘要。任务事件使用 `POST /v1/agent`，来源为 `codex`、`claude` 或 `pi`，旧入口 `/v1/codex` 仍可用。事件走[监听规则](AGENT_MONITOR.md)，直接调用 `/v1/push` 则按请求发送。

发送文字

```sh
curl -sS http://127.0.0.1:18766/v1/push -H 'Content-Type: application/json' -d '{"text":"测试已通过。"}'
```

单独播放动效

```sh
curl -sS http://127.0.0.1:18766/v1/push -H 'Content-Type: application/json' -d '{"reaction":"萤火虫"}'
```

组合播报

```sh
curl -sS http://127.0.0.1:18766/v1/push -H 'Content-Type: application/json' -d '{"text":"任务完成啦。","speak":true,"reaction":"庆祝"}'
```

动态内容请用 JSON 序列化，避免把模型输出直接拼进 shell 命令。Pi 或 Codex 需具备本机命令或 HTTP 调用权限。控制器自带的语音 Pi 会话仍保持原来的工具限制。

| 字段 | 类型 | 说明 |
|---|---|---|
| text | 字符串 | 左上角半透明显示。最多 1000 字且不超过 6000 UTF-8 字节 |
| speak | 布尔值 | 默认 false。为 true 时需提供 1 到 100 字的 text。Mac 用 IndexTTS 合成，失败时由手机系统朗读。手机需开启「朗读回复」 |
| reaction | 字符串 | 使用 status 返回的名称。立即推送时与 text 至少提供一项 |
| countdownSeconds | 整数 | 1 到 86400 表示启动或替换倒计时。单独传 0 取消 |

## 倒计时

在 Mac「主动控制 → 倒计时」设置时长和到点动作，也可以通过同一个 API 触发。手机顶部显示进度和剩余时间，到点亮起 8 秒提醒。动效菜单中的「倒计时环（预览）」仅用于预览。以下示例启动 5 分钟倒计时，到点朗读文字并显示提醒动效。

```sh
curl -sS http://127.0.0.1:18766/v1/push -H 'Content-Type: application/json' -d '{"countdownSeconds":300,"text":"时间到啦，休息一下吧。","speak":true,"reaction":"提醒提示"}'
```

取消当前倒计时和未触发的动作

```sh
curl -sS http://127.0.0.1:18766/v1/push -H 'Content-Type: application/json' -d '{"countdownSeconds":0}'
```

倒计时请求返回 200 表示手机已接收计时指令。附带的 text、speak、reaction 仅在到点后发送。可通过 GET /v1/status 的 supportsCountdown、countdownRemaining 和 countdownStatus 查看支持情况、剩余秒数和提醒结果。Mac 在结束前最多 20 秒开始准备 IndexTTS，未及时完成时由手机朗读。设备忙时最多再等 10 秒重试，回执超时不重复发送。需保持 Olo Hub运行和手机前台配对，断开会取消计时。

## 回执

普通 POST 同步等待回执，语音会先等待合成。返回 JSON 含 ok 与 message。200 表示手机已接收或已开始播放，并不保证播完。400 表示参数错误，403 表示来源不允许，409 表示忙碌、朗读关闭或版本不支持，503 表示连接不可用，504 表示发出后 8 秒内未收到手机确认。超时或断线时可能已送达，避免自动重发。没有离线队列。

手机在设置、睡眠、拖动、全文阅读、收音、等待回复或播报中会拒绝新请求。主动播报不会开启连续对话。手机进入后台会断开配对。

## 验证

在仓库根目录执行 `./mac/build.sh test` 做基础回归。启动本机 IndexTTS 后执行 `./mac/build.sh push`，测试使用临时回环端口和模拟手机，不占用正式端口。覆盖配对、动效列表、参数校验、文字、动效、真实 WAV 解码和接收回执。真机验证时依次执行上述命令，确认屏幕淡显、动效和扬声器播放。
