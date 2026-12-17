# Olo · 给你的 AI 一双眼睛

**Give your AI a face.** A little companion for your iPhone that speaks up when Codex needs you.

## 仓库简介

把 iPhone 变成桌上的 AI 伙伴。小欧会看你、听你说话，也能在 Codex 需要授权或完成任务时，用表情和语音提醒你。

## 发布文案

我把桌边闲着的 iPhone 横了过来，给它画上了一双眼睛。

平时它会打哈欠，追一只萤火虫。写代码的时候，我让它帮忙盯着 Codex。需要我确认权限，它会叫我。任务跑完，它笑起来，说一句「老板，页面改好啦，128 个测试全部通过！」

这就是 Olo，小欧。

只用 iPhone 就能玩。连上 Mac 后，Olo Hub 可以用本地 Qwen 把长回复讲成一句话，再交给 IndexTTS 朗读。还留了一个本机 HTTP API，你可以让自己的脚本在构建成功时，给桌上下场雪。

感谢 [Orbit](https://github.com/dinosaurmike/Orbit) 的作者和贡献者。小欧的眼睛动画从这个项目移植而来，我最喜欢的还是它追光点的那几秒。

[查看源码和安装说明](https://github.com/auenger/Olo) · [预览动画](images/olo.gif) · [任务播报示例](images/hub-monitor.png)

## 项目素材

[<img src="images/olo-logo.png" width="112" alt="Olo 萤火虫双眼 Logo">](images/olo-logo.png)

[圆角 Logo · 1024 × 1024](images/olo-logo.png) · [iPhone 原始图标](../ios/Olo/Assets.xcassets/AppIcon.appiconset/OloIcon.png) · [动态横幅](images/olo.gif) · [生成说明](../design/README.md)

### iPhone 11 实机截图

| 萤火虫 | 下雪 | 开心 |
| --- | --- | --- |
| ![萤火虫](images/firefly.png) | ![下雪](images/snow.png) | ![开心](images/happy.png) |

| 眼睛样式 | 常驻与节能 |
| --- | --- |
| ![眼睛样式](images/eyes.png) | ![常驻与节能](images/power.png) |

### Olo Hub 原生界面 · 演示数据

| Codex 任务监听 | 主动推送与倒计时 |
| --- | --- |
| ![深色模式下的 Agent 监听](images/hub-monitor.png) | ![浅色模式下的主动控制](images/hub-push.png) |
