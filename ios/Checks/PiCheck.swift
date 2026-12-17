import Foundation
@main struct PiCheck {
    static let engine = MobilePi()
    static func main() {
        var retry = SpeechRetry()
        retry.failure(now:1)
        precondition(!retry.paused(seconds:60,now:2))
        retry.failure(now:2)
        precondition(retry.paused(seconds:60,now:61))
        precondition(!retry.paused(seconds:60,now:62))
        precondition(!retry.paused(seconds:30,now:33))
        retry.failure(now:63)
        retry.success()
        precondition(!retry.paused(seconds:60,now:64))
        print("Apple speech retry and recovery passed")
        let args: [String:Any] = ["question":"下雪吧","tools":true,"effects":["下雪"],
          "session":["tokens":7200,"turns":[["1","甲"],["2","乙"],["3","丙"],["4","丁"]]]]
        engine.start(args) { payload,resolve in
            if payload.contains("max_tokens") { resolve(#"{"content":"前情"}"#); return }
            precondition(payload.contains("前情") && payload.contains("丙"))
            resolve(#"{"tool_calls":[{"function":{"name":"play_expression","arguments":"{\"name\":\"下雪\",\"reply\":\"下雪啦\"}"}}]}"#)
        } completion: { output in
            guard case .success(let r) = output, r.reply == "下雪啦", r.cue == "下雪",
                  r.session.compactions == 1, r.session.turns.count == 3 else { print("FAIL"); exit(1) }
            print("Apple Pi summary, history and tool passed")
            let saved = MobilePi.Session(turns:[["我喜欢茶","好"]],summary:"爱喝茶",profile:"a",bank:["a":["我喜欢茶"],"b":["我喜欢咖啡"]])
            let next = saved.forgetting(0,for:"a")
            precondition(next.turns.isEmpty && next.summary.isEmpty && next.bank?["b"] == ["我喜欢咖啡"])
            engine.start(["question":"我喜欢绿茶","autoMemory":true,"session":[:],"effects":["下雪"]]) { payload,resolve in
                precondition(payload.contains("manage_memory"))
                resolve(#"{"tool_calls":[{"function":{"name":"manage_memory","arguments":"{\"action\":\"remember\",\"quote\":\"我喜欢绿茶\",\"id\":0,\"reply\":\"记住了\"}"}}]}"#)
            } completion: { result in
                guard case .success(let output) = result, output.session.facts == ["我喜欢绿茶"] else { exit(1) }
                print("Apple Pi memory and isolation passed")
                exit(0)
            }
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+6) { exit(2) }
        dispatchMain()
    }
}
