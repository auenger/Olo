import SwiftUI

struct EnergyPanel: View {
    @ObservedObject var controls: Interaction

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle(isOn: $controls.deskMode) { Label(uiText("桌面常驻"), systemImage: "display") }
            note("前台保持亮屏。切到后台暂停相机，返回时恢复本次开启的人脸跟随。常亮会增加耗电。")
            Divider()
            Toggle(isOn: $controls.energy.adaptive) { Label(uiText("自适应节能"), systemImage: "leaf") }
            if controls.energy.adaptive {
                choice("无人等待时间", $controls.energy.quietAfter, [10, 30, 60, 120], "秒")
                choice("无人检测间隔", $controls.energy.searchMS, [500, 1000, 1500, 2000], "毫秒")
            }
            LabeledContent(uiText("正常检测间隔")) {
                Picker(uiText("正常检测间隔"), selection: $controls.trackingInterval) {
                    ForEach(TrackingInterval.allCases, id: \.self) { value in
                        Text(uiText("\(value.rawValue) 毫秒")).tag(value)
                    }
                }.pickerStyle(.menu).labelsHidden()
            }
            if controls.energy.adaptive {
                choice("待机帧率", $controls.energy.idleFPS, [10, 15, 20], "FPS")
            }
            choice("互动帧率", $controls.energy.activeFPS, [24, 30, 60], "FPS")
            note(controls.energy.adaptive
                 ? "检测到人脸立即恢复正常间隔。语音互动、跟随和播放动效时使用互动帧率。"
                 : "主画面使用互动帧率，相机使用正常检测间隔。")
        }.oloPanel()

        VStack(alignment: .leading, spacing: 10) {
            Label(uiText("异常恢复"), systemImage: "arrow.clockwise").font(.headline)
            Toggle(uiText("相机自动恢复"), isOn: $controls.energy.cameraRecovery)
            Toggle(uiText("唤醒麦克风自动恢复"), isOn: $controls.energy.micRecovery)
            choice("数据中断超时", $controls.energy.stallSeconds, [5, 8, 12], "秒")
            if controls.energy.cameraRecovery || controls.energy.micRecovery {
                LabeledContent(uiText("连续重试间隔")) {
                    Picker(uiText("连续重试间隔"), selection: $controls.energy.retry) {
                        ForEach(EnergySettings.Retry.allCases, id: \.self) { Text(uiText($0.rawValue)).tag($0) }
                    }.pickerStyle(.menu).labelsHidden()
                }
            }
            note("连续失败时逐步延长间隔。仅恢复已开启的前台监听，中断的录音会取消。进入后台或 Mac 断开后需重新开启唤醒。")
        }.oloPanel()

        VStack(alignment: .leading, spacing: 12) {
            Label(uiText("运行状态"), systemImage: "chart.bar").font(.headline)
            Toggle(uiText("在眼睛画面显示状态"), isOn: $controls.energy.showStatus)
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                VStack(alignment: .leading, spacing: 10) {
                    let camera = controls.cameraHealth
                    let interval = Int((controls.effectiveInterval * 1000).rounded())
                    status("前置相机", camera, controls.enabled && camera.started != nil
                           ? "\(controls.cameraNote) · \(interval) 毫秒" : controls.cameraNote)
                    Divider()
                    status("唤醒麦克风", controls.micHealth, controls.wakeEnabled
                           ? "设置中暂停" : "已关闭")
                }
            }
        }.oloPanel()
        Button(uiText("恢复默认节能与重试参数")) {
            controls.energy = EnergySettings(showStatus: controls.energy.showStatus)
            controls.trackingInterval = .balanced
        }.frame(minHeight: 44)
    }

    private func choice(_ title: String, _ value: Binding<Int>, _ choices: [Int], _ unit: String) -> some View {
        LabeledContent(uiText(title)) {
            Picker(uiText(title), selection: value) {
                ForEach(choices, id: \.self) { n in Text(uiText("\(n) \(uiText(unit))")).tag(n) }
            }.pickerStyle(.menu).labelsHidden()
        }
    }

    private func note(_ text: String) -> some View {
        Text(uiText(text)).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private func status(_ title: String, _ health: InputHealth, _ state: String) -> some View {
        let now = ProcessInfo.processInfo.systemUptime
        let seconds = health.uptime(at: now)
        return VStack(alignment: .leading, spacing: 5) {
            Text(uiText(title)).font(.subheadline.bold())
            note(state)
            note("累计 \(seconds / 60) 分 \(seconds % 60) 秒 · 重试 \(health.retries) 次").monospacedDigit()
            if let reason = health.lastFailure { note("上次异常 · " + reason.rawValue) }
        }
    }
}
