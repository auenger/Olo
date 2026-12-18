import SwiftUI

struct AgentPanel: View {
    @ObservedObject var monitor: AgentMonitor
    @ObservedObject var host: OloHost
    let colors: Palette
    @State private var phase = AgentPhase.question
    @State private var sample = ""
    @State private var testing = false

    private var rule: Binding<AgentRule> {
        let key = phase
        return Binding(get: { monitor.rules[key] ?? key.initial }, set: { monitor.rules[key] = $0 })
    }

    private var effects: [String] {
        var names = host.availableNames
        for name in ["提醒提示", "Agent 等待提示", "思考彗星", "专注提示", rule.wrappedValue.effect]
            where !name.isEmpty && !names.contains(name) { names.append(name) }
        return names
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Toggle(isOn: $monitor.enabled) {
                Label(uiText("监听 Agent"), systemImage: "terminal").font(.headline)
            }
            HStack(spacing: 16) {
                ForEach(AgentSource.allCases, id: \.self) { source in
                    Toggle(source.title, isOn: Binding(get: { !monitor.muted.contains(source) }, set: { on in
                        if on { monitor.muted.remove(source) } else { monitor.muted.insert(source) }
                    }))
                }
            }.toggleStyle(.checkbox).disabled(!monitor.enabled)
            DisclosureGroup(uiText("终端及第三方工具")) {
                Text(uiText("先安装 Olo 桥接脚本。Codex 和 Claude Code 用 /hooks 检查配置，Pi 用 /reload 加载扩展。重启已打开的终端会话后再试。"))
                    .font(.callout).foregroundStyle(colors.secondary).fixedSize(horizontal:false,vertical:true)
            }
            Toggle(uiText("仅在需要我操作时提醒"), isOn: $monitor.actionOnly)
            Text(uiText(monitor.actionOnly ? "只有等待回答和请求授权会推送到手机。其他事件仅显示在 Mac 上。" : "按下方事件规则推送。普通工具调用不会触发通知。"))
                .font(.callout).foregroundStyle(colors.secondary)
            HStack {
                Circle().fill(monitor.lastEvent == nil ? colors.secondary : colors.firefly).frame(width: 7, height: 7)
                if !host.apiStatus.hasPrefix("http") {
                    Text(uiText("请在「主动控制」开启本机 HTTP API"))
                } else if !monitor.enabled {
                    Text(uiText("监听已关闭"))
                } else if let time = monitor.lastEvent {
                    Text(uiText("最近收到事件 · " + time.formatted(date: .omitted, time: .standard)))
                } else {
                    Text(uiText("等待事件 · 请检查对应的 Hooks 或扩展"))
                }
            }.font(.callout).foregroundStyle(colors.secondary)
            HStack {
                Text(uiText("最近任务")).font(.headline)
                Spacer()
                if !monitor.records.isEmpty {
                    Button(uiText("清空记录")) { monitor.clear() }.buttonStyle(.plain).foregroundStyle(colors.secondary)
                }
            }
            if monitor.records.isEmpty {
                Text(uiText("按来源、项目和轮次显示进度。请在原工具中回答问题或确认授权。"))
                    .font(.callout).foregroundStyle(colors.body)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(14)
                    .background(colors.raised, in: RoundedRectangle(cornerRadius: 12))
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        ForEach(monitor.records) { row in
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(row.source.title).font(.caption.bold()).foregroundStyle(colors.firefly)
                                    Text(row.project).fontWeight(.semibold).lineLimit(1)
                                    Text(String(row.turn.suffix(6))).font(.caption.monospaced()).foregroundStyle(colors.secondary)
                                    Spacer()
                                    Text(uiText(row.phase.label)).foregroundStyle(row.phase == .approval || row.phase == .question || row.phase == .attention || row.phase == .failure ? colors.spark : colors.firefly)
                                    Text(row.updated, style: .time).foregroundStyle(colors.secondary)
                                }
                                Text(uiText(row.note)).textSelection(.enabled)
                                Text([row.summaryNote, row.delivery].filter { !$0.isEmpty }.map { uiText($0) }.joined(separator: " · "))
                                    .font(.caption).foregroundStyle(colors.secondary)
                            }
                            Divider()
                        }
                    }.padding(14)
                }
                .frame(height: min(228, CGFloat(monitor.records.count) * 102))
                .background(colors.raised, in: RoundedRectangle(cornerRadius: 12))
            }
            HStack {
                Toggle(uiText("本地 Qwen 口语摘要"), isOn: $monitor.summarize)
                Spacer()
                Button(uiText(testing ? "正在生成…" : "测试摘要")) {
                    testing = true
                    Task {
                        let result = await AgentSummary.generate(AgentSummary.example)
                        sample = result?.speech ?? "摘要不可用 · " + AgentPhase.done.fallback
                        testing = false
                    }
                }.disabled(testing || !monitor.summarize)
            }
            if !sample.isEmpty { Text(uiText(sample)).foregroundStyle(colors.firefly) }
            Text(uiText("通过本机 Magpie 压缩最终回复。任务记录只保存在内存中。"))
                .font(.callout).foregroundStyle(colors.secondary)
            colors.line.frame(height: 1)
            Text(uiText("按事件设置通知")).font(.headline)
            Picker(uiText("事件"), selection: $phase) {
                ForEach(AgentPhase.allCases, id: \.self) { item in Text(uiText(item.label)).tag(item) }
            }
            Picker(uiText("手机通知"), selection: Binding(get: {
                rule.wrappedValue.speak ? 2 : rule.wrappedValue.text ? 1 : 0
            }, set: { value in
                rule.wrappedValue.text = value != 0
                rule.wrappedValue.speak = value == 2
            })) {
                Text(uiText("关闭")).tag(0)
                Text(uiText("文字")).tag(1)
                Text(uiText("文字和播报")).tag(2)
            }.pickerStyle(.segmented)
            Picker(uiText("附加动效"), selection: rule.effect) {
                Text(uiText("无")).tag("")
                ForEach(effects, id: \.self) { name in Text(uiText(name)).tag(name) }
            }
            if !monitor.allows(phase) {
                Text(uiText("设置会保存。关闭「仅在需要我操作时提醒」后，此项才会推送。"))
                    .font(.callout).foregroundStyle(colors.spark)
                Button(uiText("按事件规则推送")) { monitor.actionOnly = false }
            }
            Text(uiText("动效可以单独触发。手机需在眼睛画面，语音需要开启「朗读回复」。"))
                .font(.callout).foregroundStyle(colors.secondary)
            HStack {
                Button(uiText("恢复此项默认值")) { monitor.rules[phase] = phase.initial }.buttonStyle(ActionStyle(primary: false))
                Spacer()
                Text(uiText(host.summary)).foregroundStyle(colors.secondary)
            }
        }
        .toggleStyle(.switch)
        .tint(colors.switchOn)
    }
}
