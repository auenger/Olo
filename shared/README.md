# Olo 移动端共享模块

iOS 和 Android 通过 Kotlin Multiplatform 共用 Olo Link 的手机端实现。Mac 继续运行 Swift 服务端。更新客户端时保持应用标识、签名团队和系统凭据不变，可沿用现有配对。

| 位置 | 职责 |
| --- | --- |
| [Link.kt](src/commonMain/kotlin/local/olo/core/Link.kt) | 消息类型、握手、密钥派生、帧认证、方向和递增序号校验 |
| [PhoneSession.kt](src/commonMain/kotlin/local/olo/core/PhoneSession.kt) | 读取长度、配对等待、心跳响应、能力声明、推送解码和回执 |
| [Reconnect.kt](src/commonMain/kotlin/local/olo/core/Reconnect.kt) | 识别已配对服务、前台与忙碌判断、暂停与忘记、失败退避 |
| [Android](../android/app/src/main/java/local/olo/eyes/Hub.kt) | NSD、Socket、读写线程和用户输入。JVM 密码实现见 [JvmCrypto.kt](src/jvmMain/kotlin/local/olo/core/JvmCrypto.kt) |
| [iOS](../ios/Olo/MobileLink.swift) | Network.framework、CryptoKit、主队列和计时器。[AppleBytes.kt](src/appleMain/kotlin/local/olo/core/AppleBytes.kt) 负责音频缓冲区跨语言复制 |

## 运行流程

1. 系统向应用报告附近的服务。共享模块区分可手动配对的 Hub、已记住的 Hub 和其他设备。自动连接遇到独立对话时延后，失败重试间隔从 1 秒递增到最多 30 秒。
2. 每条 TCP 连接创建独立的 `PhoneSession` 和临时密钥。平台先调用 `readSize` 和必要的 `extendedSize`，按结果读取一条记录交给 `accept`。收到 `needsCode` 时用原生键盘收集四位数字并调用 `submit`。自动重连直接使用已保存的凭据。
3. 手机验证 Hub 批准信息，收到首个有效心跳后依次返回心跳和能力列表。只有收到 Hub 的认证确认帧，才将首次配对凭据交给系统保存。每次会话重新生成帧密钥。此协议认证数据但没有加密音频和正文，请只在可信局域网使用。
4. 同一会话的输出必须按生成顺序发送。Android 在同一把锁下处理心跳和业务写入，iOS 在主队列调度。关闭连接时丢弃会话。持久化和系统权限由平台负责。

## 构建和检查

从仓库根目录执行。Gradle Wrapper 和项目入口保留在 `android/`，通过 `:shared` 引用本目录。Apple 构建使用 `-PoloAppleOnly` 跳过 Android 应用模块。Xcode 按当前配置生成并静态链接 `OloCore.framework`。构建输出不入库。

```sh
./android/gradlew -p android :shared:jvmTest
./android/gradlew -p android -PoloAppleOnly :shared:macosArm64Test
./shared/check-apple.sh
```

第一项用固定 Swift 数据验证 JVM 协议兼容性及错误处理。后两项在 Apple Silicon Mac 上运行，最后一项通过本机 TCP 连接真实 Swift Hub 协议和 iOS 的 Swift 适配层，验证手动配对、凭据、重连、表情、PCM、WAV 和推送回执。测试用临时密钥，不读取个人配对信息。更改协议时也要运行 [Android 文档中的 Swift 向量检查](../android/README.md#模块和验证)。
