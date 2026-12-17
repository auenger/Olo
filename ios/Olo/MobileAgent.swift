import Foundation
import JavaScriptCore
import CryptoKit
import Security

enum PhoneSecrets {
    private static func query(_ name: String) -> [String:Any] {
        [kSecClass as String:kSecClassGenericPassword, kSecAttrService as String:"local.olo.mobile",
         kSecAttrAccount as String:name]
    }

    static func read(_ name: String) -> String {
        var q = query(name)
        q[kSecReturnData as String] = true
        var value: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &value) == errSecSuccess,
              let data = value as? Data else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    static func save(_ name: String, _ value: String) -> Bool {
        let q = query(name)
        if value.isEmpty {
            let status = SecItemDelete(q as CFDictionary)
            return status == errSecSuccess || status == errSecItemNotFound
        }
        let data: [String:Any] = [kSecValueData as String:Data(value.utf8),
            kSecAttrAccessible as String:kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        let status = SecItemUpdate(q as CFDictionary, data as CFDictionary)
        if status == errSecItemNotFound {
            return SecItemAdd(q.merging(data) { _,v in v } as CFDictionary,nil) == errSecSuccess
        }
        return status == errSecSuccess
    }
}

final class PrivateTransport: NSObject, URLSessionTaskDelegate {
    static let shared = URLSession(configuration:.ephemeral, delegate:PrivateTransport(), delegateQueue:nil)
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

// Both phones run the same bundled Pi loop. The JS realm can request model completions
// but has no filesystem, credential or arbitrary networking interface.
final class MobilePi {
    struct Result: Decodable {
        let reply: String
        let cue: String
        let session: Session
        let compactFailed: Bool
        let memoryAction: String
    }
    struct Session: Codable {
        var turns: [[String]] = []
        var summary = ""
        var compactions = 0
        var profile: String?
        var tokens: Int?
        var contextSize: Int?
        var facts: [String]?
        var bank: [String:[String]]?

        func save() -> Bool {
            guard let data = try? JSONEncoder().encode(self) else { return false }
            return PhoneSecrets.save("thread", String(decoding:data,as:UTF8.self))
        }

        func forgetting(_ index: Int, for id: String) -> Session {
            var next = self
            guard var items = bank?[id], items.indices.contains(index) else { return next }
            let old = items.remove(at: index)
            next.bank?[id] = items
            if profile == id {
                next.turns.removeAll { pair in pair.contains { $0.contains(old) } }
                next.summary = ""
                next.tokens = nil
            }
            return next
        }
    }
    static let persona = "你是小欧，活泼、好奇的桌面伙伴。称呼我为老板，日常尽量用一句话回答。"
    static var enabled: Bool { UserDefaults.standard.object(forKey:"piEnabled") as? Bool ?? true }
    static var saved: Session {
        (try? JSONDecoder().decode(Session.self, from:Data(PhoneSecrets.read("thread").utf8))) ?? Session()
    }
    static func profile(_ endpoint: ChatEndpoint) -> String {
        Data(SHA256.hash(data:Data((endpoint.base+"\n"+endpoint.model).utf8))).base64EncodedString()
    }

    private var context: JSContext?
    private var request: URLSessionDataTask?
    private var completion: ((Swift.Result<Result,VoiceFailure>)->Void)?
    private var token = UUID()

    func cancel() {
        token = UUID()
        request?.cancel()
        request = nil
        context = nil
        completion = nil
    }

    private func finish(_ result: Swift.Result<Result,VoiceFailure>) {
        let callback = completion
        cancel()
        callback?(result)
    }

    func run(_ question: String, endpoint: ChatEndpoint, effects: [String],
             completion: @escaping (Swift.Result<Result,VoiceFailure>)->Void) {
        let defaults = UserDefaults.standard
        let session = Self.saved
        let id = Self.profile(endpoint)
        let autoMemory = defaults.bool(forKey:"autoMemory")
        var prior: [String:Any] = [:]
        if session.profile == id {
            prior = ["turns":session.turns, "summary":session.summary, "compactions":session.compactions,
                     "tokens":session.tokens ?? 0, "contextSize":session.contextSize ?? 8192]
        }
        if autoMemory { prior["facts"] = session.bank?[id] ?? [] }
        let args: [String:Any] = [
            "question": String(question.prefix(2000)), "model": endpoint.model, "effects": effects,
            "persona": defaults.string(forKey:"persona") ?? Self.persona,
            "memory": PhoneSecrets.read("memory"),
            "tools": defaults.object(forKey:"piTools") as? Bool ?? true,
            "compact": defaults.object(forKey:"autoCompact") as? Bool ?? true,
            "autoMemory": autoMemory, "session": prior
        ]
        start(args) { [weak self] payload, resolve in
            self?.send(payload, to:endpoint, resolve:resolve)
        } completion: { result in
            if case .success(let output) = result {
                var saved = output.session
                saved.profile = id
                saved.bank = session.bank ?? [:]
                if autoMemory { saved.bank?[id] = saved.facts ?? [] }
                saved.facts = nil
                let ok = saved.save()
                if !ok && !output.memoryAction.isEmpty {
                    defaults.set("记忆未保存",forKey:"piNote")
                    completion(.success(Result(reply:uiText("记忆未保存"),cue:"",session:session,
                        compactFailed:output.compactFailed,memoryAction:"")))
                    return
                }
                let status = ["remember":"已添加一条记忆","update":"已更新自动记忆","forget":"已遗忘一条记忆"]
                defaults.set(!ok ? "记忆未保存" : status[output.memoryAction] ??
                    (output.compactFailed ? "摘要失败，暂用最近几轮，下轮重试" : ""), forKey:"piNote")
            }
            completion(result)
        }
    }

    func start(_ args:[String:Any], model:@escaping (String,@escaping (String)->Void)->Void,
               completion:@escaping (Swift.Result<Result,VoiceFailure>)->Void) {
        cancel()
        guard let js = JSContext(), let url = Bundle.main.url(forResource:"PiAgent.js",withExtension:"txt"),
              let script = try? String(contentsOf:url,encoding:.utf8),
              let input = try? JSONSerialization.data(withJSONObject:args) else { completion(.failure(.model)); return }
        let id = token
        self.completion = completion
        context = js
        let inputFn: @convention(block) () -> String = { String(decoding:input,as:UTF8.self) }
        let modelFn: @convention(block) (String,JSValue) -> Void = { [weak self] payload,resolve in
            guard self?.token == id else { return }
            model(payload) { [weak self] value in
                DispatchQueue.main.async {
                    guard self?.token == id else { return }
                    resolve.call(withArguments:[value])
                }
            }
        }
        let finishFn: @convention(block) (String) -> Void = { [weak self] json in
            guard let self, self.token == id else { return }
            if let value = try? JSONDecoder().decode(Result.self,from:Data(json.utf8)) { self.finish(.success(value)) }
            else { self.finish(.failure(.model)) }
        }
        js.setObject(inputFn,forKeyedSubscript:"oloInput" as NSString)
        js.setObject(modelFn,forKeyedSubscript:"nativeCompletion" as NSString)
        js.setObject(finishFn,forKeyedSubscript:"oloDone" as NSString)
        js.evaluateScript(script + """
        \nglobalThis.oloModel = payload => new Promise(resolve => nativeCompletion(payload,resolve));
        oloTurn().then(oloDone,()=>oloDone(""));
        """)
        if js.exception != nil { finish(.failure(.model)) }
    }

    private func send(_ payload:String,to config:ChatEndpoint,resolve:@escaping (String)->Void) {
        guard var body = try? JSONSerialization.jsonObject(with:Data(payload.utf8)) as? [String:Any],
              var req = config.request("") else { finish(.failure(.invalid)); return }
        body["model"] = config.model
        req.httpBody = try? JSONSerialization.data(withJSONObject:body)
        let id = token
        let mayRetry = body["tools"] != nil
        request = PrivateTransport.shared.dataTask(with:req) { [weak self] data,response,_ in
            let code = (response as? HTTPURLResponse)?.statusCode
            DispatchQueue.main.async {
                guard let self, self.token == id else { return }
                if mayRetry && (code == 400 || code == 422),
                   var retry = try? JSONSerialization.jsonObject(with:Data(payload.utf8)) as? [String:Any] {
                    retry.removeValue(forKey:"tools")
                    if let bytes = try? JSONSerialization.data(withJSONObject:retry) {
                        self.send(String(decoding:bytes,as:UTF8.self),to:config,resolve:resolve)
                        return
                    }
                }
                if code == 401 || code == 403 { self.finish(.failure(.auth)); return }
                guard code == 200, let data, data.count <= 1_048_576,
                      let json = try? JSONSerialization.jsonObject(with:data) as? [String:Any],
                      let choices = json["choices"] as? [[String:Any]], var message = choices.first?["message"] as? [String:Any] else { resolve("{}"); return }
                message["usage"] = json["usage"]
                message["context_window"] = json["context_window"]
                guard let bytes = try? JSONSerialization.data(withJSONObject:message) else { resolve("{}"); return }
                resolve(String(decoding:bytes,as:UTF8.self))
            }
        }
        request?.resume()
    }
}
