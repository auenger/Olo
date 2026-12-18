import Foundation
import Network

// One bounded HTTP request per loopback connection. No cookies, CORS or LAN listener.
final class ControlAPI {
    private let port: NWEndpoint.Port
    var address: String { "127.0.0.1:\(listener?.port?.rawValue ?? port.rawValue)" }
    private weak var host: OloHost?
    private var listener: NWListener?
    private var clients: [UUID: NWConnection] = [:]

    init(host: OloHost, port: NWEndpoint.Port = NWEndpoint.Port(rawValue: HubBuild.port)!) { self.host = host; self.port = port }

    func start() {
        guard listener == nil else { return }
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: port)
        do {
            let server = try NWListener(using: params)
            listener = server
            server.stateUpdateHandler = { [weak self, weak server] state in
                guard let self, let server, self.listener === server else { return }
                switch state {
                case .ready: self.host?.apiStatus = "http://" + self.address
                case .waiting, .failed: self.stop("监听失败，请检查端口 \(self.port.rawValue)")
                default: break
                }
            }
            server.newConnectionHandler = { [weak self, weak server] conn in
                guard let self, let server, self.listener === server, self.clients.count < 16 else {
                    conn.cancel()
                    return
                }
                let id = UUID()
                self.clients[id] = conn
                conn.start(queue: .main)
                self.read(id, Data())
                DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
                    if self?.reading.contains(id) == true { self?.close(id) }
                }
            }
            server.start(queue: .main)
        } catch { stop("无法启动本机服务") }
    }

    func stop(_ message: String = "已关闭") {
        listener?.cancel()
        listener = nil
        for id in Array(clients.keys) { close(id) }
        host?.apiStatus = message
    }

    private var reading = Set<UUID>()
    private func close(_ id: UUID) {
        reading.remove(id)
        clients.removeValue(forKey: id)?.cancel()
    }

    private func read(_ id: UUID, _ buffer: Data) {
        reading.insert(id)
        clients[id]?.receive(minimumIncompleteLength: 1, maximumLength: 16384) { [weak self] chunk, _, eof, error in
            guard let self, self.clients[id] != nil else { return }
            guard error == nil, let chunk, !chunk.isEmpty else { self.close(id); return }
            let bytes = buffer + chunk
            guard bytes.count <= 16384 else { self.reply(id, 413, "请求过大"); return }
            func more() {
                if eof { self.reply(id, 400, "请求不完整") } else { self.read(id, bytes) }
            }
            guard let split = bytes.range(of: Data("\r\n\r\n".utf8)) else { more(); return }
            let lines = String(decoding: bytes[..<split.lowerBound], as: UTF8.self).components(separatedBy: "\r\n")
            var headers: [String: String] = [:]
            for line in lines.dropFirst() {
                let parts = line.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
                guard parts.count == 2 else { self.reply(id, 400, "无效请求头"); return }
                let key = parts[0].lowercased().trimmingCharacters(in: .whitespaces)
                guard headers[key] == nil else { self.reply(id, 400, "重复请求头"); return }
                headers[key] = parts[1].trimmingCharacters(in: .whitespaces)
            }
            guard headers["host"] == self.address,
                  headers["origin"] == nil, headers["transfer-encoding"] == nil else {
                self.reply(id, 403, "仅支持本机客户端"); return
            }
            guard let host = self.host else { self.close(id); return }
            let route = lines[0].split(separator: " ").prefix(2).joined(separator: " ")
            if route == "GET /v1/status" {
                self.send(id, 200, ["online": host.online, "codexEnabled": host.monitor.listens(.codex),
                                   "agentSources": AgentSource.allCases.filter(host.monitor.listens).map { $0.rawValue },
                                   "agentActionOnly": host.monitor.actionOnly,
                                   "agentSummary": host.monitor.enabled && host.monitor.summarize,
                                   "codexSummary": host.monitor.listens(.codex) && host.monitor.summarize, "pushReady": host.pushReady,
                                   "supportsCountdown": host.supportsCountdown,
                                   "countdownStatus": host.timerStatus,
                                   "countdownRemaining": host.countdown?.remaining() ?? 0,
                                   "busy": host.sending || host.turn.busy, "reactions": host.availableNames])
                return
            }
            guard route == "POST /v1/push" || route == "POST /v1/codex" || route == "POST /v1/agent" else { self.reply(id, 404, "未知路径"); return }
            guard headers["content-type"]?.lowercased().components(separatedBy: ";").first == "application/json",
                  let count = Int(headers["content-length"] ?? ""), (1...12288).contains(count) else {
                self.reply(id, 400, "需要 application/json 与有效 Content-Length"); return
            }
            let body = bytes[split.upperBound...]
            if body.count < count { more(); return }
            if route != "POST /v1/push" {
                guard body.count == count, let event = try? JSONDecoder().decode(AgentEvent.self, from: body), event.valid,
                      route == "POST /v1/codex" ? event.agent == .codex : event.source != nil
                else { self.reply(id, 400, "无效的 Agent 事件"); return }
                host.monitor.receive(event)
                self.reply(id, 200, host.monitor.listens(event.agent) ? "已接收" : "监听已关闭")
                return
            }
            guard body.count == count, let obj = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
                  Set(obj.keys).isSubset(of: ["text", "speak", "reaction", "countdownSeconds"]),
                  let command = try? JSONDecoder().decode(PushCommand.self, from: body) else {
                self.reply(id, 400, "请检查 text、speak、reaction 和 countdownSeconds"); return
            }
            self.reading.remove(id)
            host.push(command, done: { [weak self] code, message in self?.reply(id, code, message) })
        }
    }

    private func reply(_ id: UUID, _ code: Int, _ message: String) {
        send(id, code, ["ok": code == 200, "message": message])
    }

    private func send(_ id: UUID, _ code: Int, _ result: [String: Any]) {
        guard let conn = clients[id], let data = try? JSONSerialization.data(withJSONObject: result) else { close(id); return }
        reading.remove(id)
        let reason = HTTPURLResponse.localizedString(forStatusCode: code)
        let header = "HTTP/1.1 \(code) \(reason)\r\nContent-Type: application/json; charset=utf-8\r\nContent-Length: \(data.count)\r\nConnection: close\r\nCache-Control: no-store\r\n\r\n"
        conn.send(content: Data(header.utf8) + data, completion: .contentProcessed { [weak self] _ in self?.close(id) })
    }
}
