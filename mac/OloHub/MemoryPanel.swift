import SwiftUI

struct MemoryPanel: View {
    @ObservedObject var memory: PiMemory
    let colors: Palette
    let busy: Bool
    @State private var persona = ""
    @State private var notes = ""
    @State private var base = ""
    @State private var automatic = false
    @State private var confirm = false
    @State private var cacheStatus = ""

    private func reload() {
        persona = memory.state.persona
        base = memory.state.notes
        notes = base
        automatic = memory.state.automatic
    }

    private var changed: Bool {
        persona != memory.state.persona || notes != base || automatic != memory.state.automatic
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(uiText("Pi 人格与记忆"), systemImage: "brain.head.profile").font(.headline)
            Text(uiText("同一台 Mac 的配对手机共用这份记忆。人格、记忆和最近 12 轮文字会提供给所选 Pi 模型。"))
                .font(.callout).foregroundStyle(colors.secondary)
            field("人格与说话风格", text: $persona, limit: 1000)
            field("长期记忆", text: $notes, limit: 2000)
            Text(uiText("可逐行修改，清空后保存即可删除。若旧对话也提到这些内容，请再点「新对话」。"))
                .font(.caption).foregroundStyle(colors.secondary)
            Toggle(uiText("自动提取长期记忆"), isOn: $automatic)
                .toggleStyle(.switch).tint(colors.switchOn)
            Text(uiText("开启后，本机 Qwen 会从新一轮的用户原话中摘录偏好和个人事实。建议定期检查。"))
                .font(.caption).foregroundStyle(colors.secondary)
            if base != memory.state.notes {
                Text(uiText("记忆已更新，请重新载入后编辑。")).foregroundStyle(.orange)
            }
            HStack {
                Button(uiText("保存设置")) {
                    if memory.configure(persona: persona, notes: notes, automatic: automatic) { reload() }
                }.buttonStyle(ActionStyle(primary: true))
                    .disabled(busy || !changed || base != memory.state.notes)
                if changed || base != memory.state.notes {
                    Button(uiText("重新载入")) { reload() }
                }
                Spacer()
                Text(uiText("已保存 \(memory.state.turns.count) 轮")).foregroundStyle(colors.secondary)
                Button(uiText("新对话")) { confirm = true }
                    .disabled(busy || changed || memory.state.turns.isEmpty)
            }
            if !memory.error.isEmpty { Text(uiText(memory.error)).foregroundStyle(.orange) }
            else if !memory.status.isEmpty && !changed { Text(uiText(memory.status)).foregroundStyle(colors.secondary) }
        }
        .padding(16).background(colors.raised, in: RoundedRectangle(cornerRadius: 14))
        .onAppear { reload() }
        .onChange(of: memory.state.notes) { value in
            if notes == base { notes = value; base = value }
        }
        .alert(uiText("开始新对话？"), isPresented: $confirm) {
            Button(uiText("取消"), role: .cancel) {}
            Button(uiText("清除并开始"), role: .destructive) {
                let current = memory.state
                memory.configure(persona: current.persona, notes: current.notes, automatic: current.automatic, clear: true)
            }
        } message: { Text(uiText("删除 Hub 的对话历史，保留人格和长期记忆。")) }

        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(uiText("常用语音缓存"), systemImage: "waveform").font(.headline)
                Spacer()
                Button(uiText("清除缓存")) {
                    Task {
                        do { try await PhraseCache.shared.clear(); cacheStatus = "缓存已清除" }
                        catch { cacheStatus = "清除失败" }
                    }
                }
            }
            Text(uiText("仅缓存固定的 Codex 提醒和常用问候语。更改音色、语速或情绪后自动区分。"))
                .font(.callout).foregroundStyle(colors.secondary)
            if !cacheStatus.isEmpty { Text(uiText(cacheStatus)).font(.caption) }
        }
    }

    private func field(_ title: String, text: Binding<String>, limit: Int) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(uiText(title)).fontWeight(.medium)
                Spacer()
                Text("\(text.wrappedValue.count) / \(limit)").font(.caption).foregroundStyle(colors.secondary)
            }
            TextField(uiText(title), text: text, axis: .vertical).lineLimit(2...6)
                .textFieldStyle(.plain).padding(10)
                .background(colors.chip, in: RoundedRectangle(cornerRadius: 8))
                .onChange(of: text.wrappedValue) { value in
                    if value.count > limit { text.wrappedValue = String(value.prefix(limit)) }
                }
        }
    }
}
