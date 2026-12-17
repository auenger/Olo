# Codex 任务播报

Olo Hub 的「Agent 监听」通过本机 HTTP API 接收 Codex 用户级钩子事件。适用于本机所有加载这些钩子的 Codex 项目。手机复用现有推送接收端。控制器发起的内置 Codex 语音会话禁用 Hooks，避免重复播报。

## 启用

1. 构建并启动控制器，保持「主动控制 → 本机 HTTP API」和「Agent 监听 → 监听 Codex」开启。
2. 首次安装或迁移时，从仓库根目录运行 `/usr/bin/python3 -I mac/install_codex_hooks.py`。脚本复制桥接文件至 `$CODEX_HOME/olo/codex_hook.py`，在用户级 hooks.json 追加六个处理程序，修改前会备份。默认 CODEX_HOME 为 ~/.codex。会迁移已识别的旧版桥接命令，保留 notify、其他钩子和原有信任设置。
3. 在 Codex 设置的 Hooks 页面或 CLI 的 `/hooks` 中核对并信任六个 Olo 条目。命令为 `/usr/bin/python3 -I …/.codex/olo/codex_hook.py`。若未列出，请重新启动 Codex 后检查。参考 [Codex Hooks 文档](https://developers.openai.com/codex/hooks/)。
4. 配对 iPhone 并回到眼睛画面。语音需要手机开启「朗读回复」。在 Codex 发起新任务，检查控制器中的最近事件、任务行和手机回执。「测试摘要」只测试本机 Qwen，不会推送。
5. 停用监听可在控制器中关闭开关。彻底撤销注册可运行 `/usr/bin/python3 -I mac/install_codex_hooks.py --remove`，仅移除对应条目。

从旧路径迁移后，请重新审核六个 Olo 条目。CLI 关闭时可能取消尚未执行的后台钩子，所以 Stop 等待控制器本机回执，最多 2 秒。Qwen 和 IndexTTS 在控制器内异步运行。

## 事件和通知

| Codex 事件 | 处理 |
|---|---|
| UserPromptSubmit | 记录新轮次，默认静音 |
| PermissionRequest | 提醒用户回到 Codex 查看，绝不批准或拒绝操作 |
| PostToolUse | 对应工具执行后清除等待授权状态，不播报工具输出 |
| Stop | 汇总最终回复，按已完成、需要关注、本轮结束三类分别应用通知规则 |
| Interrupt | 明确中断，默认静音 |
| SessionEnd | 静默关闭尚未收到结果的轮次，保留已完成状态，仍接受迟到的 Stop |

一轮以 session_id 和 turn_id 区分。状态反映已收到的事件，不能替代构建或测试系统的真实退出结果。后台钩子可能乱序或因客户端退出而被取消。模型判别可能出错。控制器保留最多 40 条内存记录，重启清除。每类事件可以选择关闭、文字、文字和播报，以及独立动效。手机离线不补发，忙时最多重试约 10 秒，未收到回执不自动重复发送。

## 数据范围

桥接脚本不读取会话文件，不发送用户提示、命令、工具返回或完整路径。通过 127.0.0.1:18766/v1/codex 传送事件类型、会话与轮次标识、项目目录名和用于匹配授权的工具调用标识。启用摘要时只从最终回复提取最多 1800 个字符，过滤围栏代码、路径、常见日志及疑似凭据。过滤可能漏掉敏感内容，敏感项目可关闭摘要或监听。该接口与现有控制器一样仅限可信本机程序，未鉴权。

摘要固定请求本机 Magpie 127.0.0.1:3425 的 local-qwen-mlx 模型，不跟随语音聊天模型切换。对中文数字和阿拉伯数字先比较数值，拒绝新增数字。无法生成或未通过校验时只用简短提示，记录中保留降级原因。IndexTTS 优先合成，失败时由手机朗读。请注意本机模型服务自身的日志设置。

## 回归

- `/usr/bin/python3 -B mac/Checks/HookCheck.py` 使用临时目录测试合并、重复安装、移除和敏感字段过滤。
- `./mac/build.sh test` 运行基础测试。启动本机 Magpie、Qwen、IndexTTS 后运行 `./mac/build.sh push`，通过模拟手机验证通知链路、授权提醒、重复事件、摘要播报和关闭监听。
