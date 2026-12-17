import Foundation

enum ReplyRoute: String, CaseIterable {
    case pi = "Pi Agent"
    case magpie = "Magpie"
    case codex = "Codex CLI"

    static var selected: Self {
        Self(rawValue: UserDefaults.standard.string(forKey: "replyRoute") ?? "") ?? .pi
    }
}

// The phone supplies text only. Executable and arguments are chosen on this Mac.
final class CodexRuntime {
    static var executable: URL? { RuntimePath.executable("codex") }

    private var process: Process?

    func cancel() {
        guard let task = process else { return }
        process = nil
        if task.isRunning { task.terminate() }
    }

    func run(_ text: String, completion: @escaping (Result<String, VoiceFailure>) -> Void) {
        cancel()
        guard let binary = Self.executable else { return completion(.failure(.missingCodex)) }
        let task = Process()
        task.executableURL = binary
        task.currentDirectoryURL = FileManager.default.temporaryDirectory
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = binary.deletingLastPathComponent().path + ":/opt/homebrew/bin:/usr/local/bin:" + (env["PATH"] ?? "/usr/bin:/bin")
        task.environment = env
        task.arguments = ["exec", "--ignore-user-config", "--ephemeral", "--sandbox", "read-only",
                          "--skip-git-repo-check", "--disable", "apps", "--disable", "hooks",
                          "--disable", "shell_tool", "--color", "never", "-"]
        let input = Pipe(), output = Pipe()
        task.standardInput = input
        task.standardOutput = output
        task.standardError = FileHandle.nullDevice
        do { try task.run() } catch { return completion(.failure(.codex)) }
        process = task
        let prompt = SpeechPlan.guidance + "不使用工具，不访问文件，不执行命令。用户说：\n" + text
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            try? input.fileHandleForWriting.write(contentsOf: Data(prompt.utf8))
            try? input.fileHandleForWriting.close()
            let data = output.fileHandleForReading.readDataToEndOfFile()
            task.waitUntilExit()
            let reply = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            DispatchQueue.main.async {
                guard let self, self.process === task else { return }
                self.process = nil
                guard task.terminationStatus == 0, !reply.isEmpty else { return completion(.failure(.codex)) }
                completion(.success(String(reply.prefix(500))))
            }
        }
    }
}

enum RuntimePath {
    static func executable(_ tool: String) -> URL? {
        let fs = FileManager.default
        let home = fs.homeDirectoryForCurrentUser
        let configured = UserDefaults.standard.string(forKey: tool + "Path")?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        var candidates = ["/opt/homebrew/bin/\(tool)", "/usr/local/bin/\(tool)",
                          home.appendingPathComponent(".local/bin/\(tool)").path]
        let nvm = home.appendingPathComponent(".nvm/versions/node")
        let versions = (try? fs.contentsOfDirectory(atPath: nvm.path)) ?? []
        for version in versions.sorted(by: { $0.localizedStandardCompare($1) == .orderedDescending }) {
            candidates.append(nvm.appendingPathComponent(version + "/bin/\(tool)").path)
        }
        if !configured.isEmpty { candidates = [(configured as NSString).expandingTildeInPath] }
        for path in candidates where path.hasPrefix("/") && fs.isExecutableFile(atPath: path) {
            let url = URL(fileURLWithPath: path)
            if tool != "codex" { return url }
            // Prefer the native executable so cancellation reaches the actual runtime.
            let package = url.resolvingSymlinksInPath().deletingLastPathComponent().deletingLastPathComponent()
            #if arch(arm64)
            let arch = "arm64", target = "aarch64"
            #else
            let arch = "x64", target = "x86_64"
            #endif
            let native = package.appendingPathComponent("node_modules/@openai/codex-darwin-\(arch)/vendor/\(target)-apple-darwin/bin/\(tool)")
            return fs.isExecutableFile(atPath: native.path) ? native : url
        }
        return nil
    }

}

// One Pi RPC process per active conversation. No transcript on the command line.
final class PiRuntime {
    private var process: Process?
    #if SMOKE
    var pid: Int32? { process?.processIdentifier }
    #endif
    private var input: FileHandle?
    private var completion: ((Result<String, VoiceFailure>) -> Void)?
    private var model = ""
    private var reply = ""
    private var partial: ((String) -> Void)?
    private var draft = ""
    private var requestID = ""
    private var contextID: UUID?
    private var pendingEdit: PiMemory.Edit?
    private var badEdit = false
    private var memoryEnabled = false
    private var tokens = 0
    private var window = 8192

    private var memoryTool: URL? {
        if let url = Bundle.main.url(forResource: "olo-memory", withExtension: "mjs") { return url }
        #if OLO_MEMORY_CHECK
        return URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/olo-memory.mjs")
        #else
        return nil
        #endif
    }

    func cancelPending() {
        if completion != nil { close() }
    }

    func close() {
        completion = nil
        partial = nil
        draft = ""
        reply = ""
        let task = process
        process = nil
        try? input?.close()
        input = nil
        if let task, task.isRunning {
            task.terminate()
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                if task.isRunning { task.terminate() }
            }
        }
    }

    func run(_ text: String, model: String, memory: PiMemory? = nil, partial: ((String) -> Void)?, completion: @escaping (Result<String, VoiceFailure>) -> Void) {
        if self.model != model || self.completion != nil || contextID != memory?.revision { close() }
        memory?.beginTurn()
        pendingEdit = nil
        badEdit = false
        memoryEnabled = memory?.state.automatic == true
        tokens = 0
        let fresh = process == nil
        contextID = memory?.revision
        if process == nil {
            guard let binary = RuntimePath.executable("pi") else { return completion(.failure(.missingPi)) }
            let task = Process(), stdin = Pipe(), stdout = Pipe()
            task.executableURL = binary
            task.currentDirectoryURL = FileManager.default.temporaryDirectory
            var env = ProcessInfo.processInfo.environment
            env["PATH"] = binary.deletingLastPathComponent().path + ":/opt/homebrew/bin:/usr/local/bin:" + (env["PATH"] ?? "/usr/bin:/bin")
            task.environment = env
            window = 8192
            var toolArgs = ["--no-tools"]
            var guidance = SpeechPlan.guidance + Reaction.guidance
            if memoryEnabled, let url = memoryTool {
                toolArgs = ["--tools","manage_memory","-e",url.path]
                guidance += "\n根据本轮用户原话主动调用 manage_memory 工具维护长期偏好。当前已有的自动记忆按编号列出。更新或遗忘须使用对应编号，新增才用 0。quote 必须是本轮的连续原文片段。普通对话只回复自然语言。不要模拟工具，不要在调用前回复。"
            }
            task.arguments = ["--mode", "rpc", "--provider", "magpie", "--model", model,
                              "--offline", "--no-mcp", "--no-extensions", "--no-skills",
                              "--no-prompt-templates", "--no-context-files", "--no-approve", "--no-session",
                              "--system-prompt", guidance] + toolArgs
            task.standardInput = stdin
            task.standardOutput = stdout
            task.standardError = FileHandle.nullDevice
            do { try task.run() } catch { return completion(.failure(.pi)) }
            self.model = model
            process = task
            input = stdin.fileHandleForWriting
            let reader = stdout.fileHandleForReading
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                var buffer = Data()
                while true {
                    let chunk = reader.availableData
                    if chunk.isEmpty { break }
                    buffer.append(chunk)
                    if buffer.count > 2_000_000 { break }
                    while let end = buffer.firstIndex(of: 10) {
                        let line = Data(buffer[..<end])
                        buffer.removeSubrange(...end)
                        DispatchQueue.main.async {
                            guard let self, self.process === task else { return }
                            self.receive(line)
                        }
                    }
                }
                DispatchQueue.main.async {
                    guard let self, self.process === task else { return }
                    self.failed()
                }
            }
        }
        requestID = UUID().uuidString
        self.completion = { [weak self] result in
            if let self, let memory, case .success(let raw) = result {
                guard memory.revision == self.contextID, !self.badEdit else {
                    self.close()
                    return completion(.success("这次没有修改长期记忆。"))
                }
                let saved = memory.record(text, reply: Reaction.extract(raw).text, model: model,
                                          edit:self.pendingEdit,tokens:self.tokens,window:self.window)
                if !saved && self.pendingEdit != nil { return completion(.success("这次没有修改长期记忆。")) }
            }
            completion(result)
        }
        self.partial = partial
        draft = ""
        reply = ""
        do {
            if fresh {
                try input?.write(contentsOf: Data("{\"type\":\"get_state\",\"id\":\"olo-context\"}\n".utf8))
            }
            let message = fresh ? memory?.prompt(text, model: model) ?? text : text
            let command = ["id": requestID, "type": "prompt", "message": message]
            let line = try JSONEncoder().encode(command) + Data([10])
            try input?.write(contentsOf: line)
        } catch { failed() }
    }

    private func failed() {
        let callback = completion
        close()
        callback?(.failure(.pi))
    }

    private func receive(_ line: Data) {
        guard completion != nil, let event = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { return }
        switch event["type"] as? String {
        case "response":
            if event["id"] as? String == "olo-context", let data = event["data"] as? [String:Any],
               let info = data["model"] as? [String:Any], let size = info["contextWindow"] as? Int, size > 0 {
                window = size
            }
            if event["id"] as? String == requestID && event["success"] as? Bool == false { failed() }
        case "message_update":
            guard let partial, draft.count < 500,
                  let update = event["assistantMessageEvent"] as? [String: Any],
                  update["type"] as? String == "text_delta",
                  let delta = update["delta"] as? String else { return }
            draft += delta
            if !draft.trimmingCharacters(in:.whitespacesAndNewlines).hasPrefix("{"), delta.contains(where: { "。！？!?；;\n.".contains($0) }) {
                partial(String(draft.prefix(500)))
            }
        case "message_end":
            guard let message = event["message"] as? [String: Any], message["role"] as? String == "assistant",
                  let blocks = message["content"] as? [[String: Any]] else { return }
            tokens = (message["usage"] as? [String:Any])?["totalTokens"] as? Int ?? 0
            reply = blocks.filter { $0["type"] as? String == "text" }
                .compactMap { $0["text"] as? String }.joined().trimmingCharacters(in: .whitespacesAndNewlines)
        case "tool_execution_end":
            guard event["toolName"] as? String == "manage_memory" else { return }
            guard memoryEnabled, pendingEdit == nil, event["isError"] as? Bool != true,
                  let result = event["result"] as? [String:Any], let details = result["details"] as? [String:Any],
                  let data = try? JSONSerialization.data(withJSONObject:details),
                  let edit = try? JSONDecoder().decode(PiMemory.Edit.self,from:data),
                  let line = edit.reply?.trimmingCharacters(in:.whitespacesAndNewlines),
                  (1...180).contains(line.count) else { badEdit = true; return }
            pendingEdit = edit
        case "agent_settled":
            // Some providers echo a simulated tool call as text. Never execute or read it aloud.
            if memoryEnabled, pendingEdit == nil, reply.hasPrefix("{"),
               reply.contains("manage_memory") || reply.contains("\"quote\"") { badEdit = true }
            if badEdit { reply = "这次没有修改长期记忆。" }
            else if let line = pendingEdit?.reply { reply = line }
            guard !reply.isEmpty, event["aborted"] as? Bool != true else { return failed() }
            let callback = completion
            completion = nil
            partial = nil
            draft = ""
            callback?(.success(String(reply.prefix(500))))
        default: break
        }
    }
}
