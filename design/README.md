# Olo 萤火虫图标

iPhone 主屏与 Mac Finder 使用同一张原生 Olo 萤火虫动画截图。截图来自 `ios/Checks/Preview.swift` 的 `firefly` 输出，不是另画的眼睛，也没有加星星或新增光效。菜单栏采用相同的双环和圆光点作为单色矢量标记。

在仓库根目录运行 iOS README 的本地检查得到 `/tmp/OloFrames/firefly.png`，然后执行：

```sh
xcrun swift design/FireflyIcon.swift /tmp/OloFrames/firefly.png ios/Olo/Assets.xcassets/AppIcon.appiconset/OloIcon.png
./mac/build.sh
```

iPhone 资源是 1024 × 1024 的不透明 PNG；Mac 构建会生成透明外角的多尺寸 ICNS。

## README 素材

在仓库根目录运行 `./design/banner.sh` 生成 [Olo 动图](../docs/images/olo.gif)。需要 Xcode 和 FFmpeg。渲染器直接使用 Olo Eyes 的萤火虫动画。

[图片目录](../docs/images/) 中的 iOS 设置截图来自 iPhone 11，Android 设置截图来自 Android 12 模拟器，Android 待机画面来自小米 MIX 2S。Olo Hub 窗口使用原生 SwiftUI 视图和演示数据，方便展示任务流程并保护会话隐私。

[README 圆角 Logo](../docs/images/olo-logo.png) 直接复用 Olo Hub 的 1024 像素图标。更新图标后，在仓库根目录运行以下命令同步。

```sh
./mac/icons.sh build/OloLogo
cp mac/build/artwork/Mac1024.png docs/images/olo-logo.png
```
