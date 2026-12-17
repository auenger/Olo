import Foundation
@main struct PiCheck {
    static let engine = MobilePi()
    static func main() {
        let args: [String:Any] = ["question":"下雪吧","tools":true,"effects":["下雪"],"limit":4,
          "session":["turns":[["1","甲"],["2","乙"],["3","丙"],["4","丁"]]]]
        engine.start(args) { payload,resolve in
            if payload.contains("max_tokens") { resolve(#"{"content":"前情"}"#); return }
            precondition(payload.contains("前情") && payload.contains("丙"))
            resolve(#"{"tool_calls":[{"function":{"name":"play_expression","arguments":"{\"name\":\"下雪\",\"reply\":\"下雪啦\"}"}}]}"#)
        } completion: { output in
            guard case .success(let r) = output, r.reply == "下雪啦", r.cue == "下雪",
                  r.session.compactions == 1, r.session.turns.count == 3 else { print("FAIL"); exit(1) }
            print("Apple Pi summary, history and tool passed")
            exit(0)
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+6) { exit(2) }
        dispatchMain()
    }
}
