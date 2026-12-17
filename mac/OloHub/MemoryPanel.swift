import SwiftUI

struct MemoryPanel: View {
    @ObservedObject var memory: PiMemory
    let colors: Palette
    let busy: Bool
    @State private var persona = ""
    @State private var notes = ""
    @State private var base = ""
    @State private var automatic = false
    @State private var compact = true
    @State private var organize = true
    @AppStorage("voiceModel") private var model = ReplyRoute.defaultModel
    @State private var confirm = false
    @State private var cacheStatus = ""

    private func reload() {
        persona = memory.state.persona
        base = memory.state.notes
        notes = base
        automatic = memory.state.automatic
        compact = memory.state.compactEnabled
        organize = memory.state.organizeEnabled
    }

    private var changed: Bool {
        persona != memory.state.persona || notes != base || automatic != memory.state.automatic ||
            compact != memory.state.compactEnabled || organize != memory.state.organizeEnabled
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(uiText("Pi 人格与记忆"), systemImage: "brain.head.profile").font(.headline)
            Text(uiText("配对手机共用 Hub 人格与手动笔记。自动记忆按 Pi 模型分别保存。"))
                .font(.callout).foregroundStyle(colors.secondary)
            field("人格与说话风格", text: $persona, limit: 1000)
            field("我写的记忆", text: $notes, limit: 2000)
            Text(uiText("只有你能修改这部分。清空并保存可删除，点「新对话」可清除历史中的相关内容。"))
                .font(.caption).foregroundStyle(colors.secondary)
            Toggle(uiText("允许 Pi 管理长期记忆"), isOn: $automatic)
                .toggleStyle(.switch).tint(colors.switchOn)
            Text(uiText("Pi 可摘录、更新和遗忘自动记忆。关闭后不再提供这些条目给 Pi。"))
                .font(.caption).foregroundStyle(colors.secondary)
            if automatic {
                Toggle(uiText("对话后由本地 Qwen 整理记忆"),isOn:$organize)
                    .toggleStyle(.switch).tint(colors.switchOn)
                Text(uiText("只在新对话轮次结束后按需整理，合并重复和过时的自动记忆。"))
                    .font(.caption).foregroundStyle(colors.secondary)
            }
            if let items = memory.state.bank?[model], !items.isEmpty {
                DisclosureGroup(uiText("自动记忆") + " · " + String(items.count)) {
                    ForEach(items.indices,id: \.self) { i in
                        HStack {
                            Text(items[i]).textSelection(.enabled)
                            Spacer()
                            Button(uiText("遗忘"),role:.destructive) { memory.forget(i,model:model) }
                                .disabled(busy || changed)
                        }
                    }
                }
            }
            Divider()
            Toggle(uiText("自动压缩上下文"),isOn:$compact).toggleStyle(.switch).tint(colors.switchOn)
            Text(uiText("本地 Qwen 按上下文用量生成摘要，关闭后仅持久化最近 48 轮。"))
                .font(.caption).foregroundStyle(colors.secondary)
            if let summary = memory.state.summary, !summary.isEmpty {
                DisclosureGroup(uiText("查看摘要") + " · " + String(memory.state.compactions ?? 0)) {
                    Text(summary).textSelection(.enabled)
                }
            }
            if base != memory.state.notes {
                Text(uiText("记忆已更新，请重新载入后编辑。")).foregroundStyle(.orange)
            }
            HStack {
                Button(uiText("保存设置")) {
                    if memory.configure(persona: persona, notes: notes, automatic: automatic, compact:compact, organize:organize) { reload() }
                }.buttonStyle(ActionStyle(primary: true))
                    .disabled(busy || !changed || base != memory.state.notes)
                if changed || base != memory.state.notes {
                    Button(uiText("重新载入")) { reload() }
                }
                Spacer()
                Text(uiText("已保存 \(memory.state.turns.count) 轮")).foregroundStyle(colors.secondary)
                Button(uiText("新对话")) { confirm = true }
                    .disabled(busy || changed || (memory.state.turns.isEmpty && memory.state.summary == nil))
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
