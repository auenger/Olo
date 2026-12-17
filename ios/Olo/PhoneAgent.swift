import Foundation
import Security
import SwiftUI

// An API key is bound to the saved endpoint and never sent over OloLink.
enum PhoneModel {
    static var base: String { UserDefaults.standard.string(forKey: "phoneBase") ?? "" }
    static var model: String { UserDefaults.standard.string(forKey: "phoneModel") ?? "" }
    static var configured: Bool { ChatEndpoint(base: base, model: model).url != nil }
    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "local.olo.eyes.model",
         kSecAttrAccount as String: "standalone"]
    }

    static func read() -> ChatEndpoint? {
        var search = query
        search[kSecReturnData as String] = true
        var item: CFTypeRef?
        let status = SecItemCopyMatching(search as CFDictionary, &item)
        var key = ""
        if status == errSecSuccess, let data = item as? Data,
           let saved = try? JSONDecoder().decode([String: String].self, from: data), saved["base"] == base {
            key = saved["key"] ?? ""
        } else if status != errSecItemNotFound { return nil }
        return ChatEndpoint(base: base, model: model, key: key)
    }

    static func save(_ config: ChatEndpoint) -> Bool {
        guard config.url != nil else { return false }
        if config.key.isEmpty {
            let status = SecItemDelete(query as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else { return false }
        } else {
            guard let data = try? JSONEncoder().encode(["base": config.base, "key": config.key]) else { return false }
            let values: [String: Any] = [kSecValueData as String: data,
                kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
            let status = SecItemUpdate(query as CFDictionary, values as CFDictionary)
            if status == errSecItemNotFound {
                let fields = query.merging(values) { _, new in new }
                guard SecItemAdd(fields as CFDictionary, nil) == errSecSuccess else { return false }
            } else if status != errSecSuccess { return false }
        }
        UserDefaults.standard.set(config.base, forKey: "phoneBase")
        UserDefaults.standard.set(config.model, forKey: "phoneModel")
        return true
    }
}

struct PhoneModelEditor: View {
    @State private var base = PhoneModel.base
    @State private var model = PhoneModel.model
    @State private var key = ""
    @State private var note = ""
    @State private var testing = false
    @State private var service = VoiceService()
    let focus: FocusState<SettingsField?>.Binding
    let saved: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(uiText("独立模式 · OpenAI 兼容接口"), systemImage: "iphone").font(.headline)
            Group {
                SettingsInput(field: .service, hint: "https://example.com/v1", value: $base, focus: focus)
                    .onChange(of: base) { key = ""; note = "" }
                SettingsInput(field: .model, hint: "填写服务提供的模型名称", value: $model, focus: focus)
                SettingsInput(field: .secret, hint: "可选，留空保存可清除", value: $key, focus: focus)
            }.disabled(testing)
            Text(uiText("中文语音在手机上识别。查时间、日期和切换表情由手机处理，其他问题仅发送文字。密钥保存在本机钥匙串。"))
                .foregroundStyle(.secondary).font(.footnote)
            if base.hasPrefix("http://") {
                Text(uiText("HTTP 会明文传输文字和密钥，仅限可信内网测试。")).foregroundStyle(.orange)
            }
            HStack {
                Button(uiText("保存配置")) { save(test: false) }
                Button(uiText(testing ? "测试中…" : "保存并测试")) { save(test: true) }
            }.buttonStyle(.bordered).disabled(testing)
            if !note.isEmpty { Text(uiText(note)).font(.footnote) }
        }
        .oloPanel()
        .onAppear { key = PhoneModel.read()?.key ?? "" }
        .onDisappear { service.cancel() }
    }

    private func save(test: Bool) {
        focus.wrappedValue = nil
        let config = ChatEndpoint(base: base.trimmingCharacters(in: .whitespacesAndNewlines),
                                  model: model.trimmingCharacters(in: .whitespacesAndNewlines),
                                  key: key.trimmingCharacters(in: .whitespacesAndNewlines))
        guard config.url != nil else { note = "请填写 HTTPS 或局域网服务地址和模型 ID"; return }
        guard PhoneModel.save(config) else { note = "钥匙串写入失败，配置未保存"; return }
        saved()
        note = "配置已保存"
        guard test else { return }
        testing = true
        service.answer("请只回复你好", route: .model(config)) { result in
            testing = false
            switch result {
            case .success(let text): note = "测试成功 · " + text
            case .failure(let error): note = error.rawValue
            }
        }
    }
}
