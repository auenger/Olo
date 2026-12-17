"""Codex event relay. No command execution, approval decisions or transcript reads."""
import http.client
import json
import os
import re
import sys


def relay(payload, port=18766):
    name = payload.get("hook_event_name")
    if name == "PreToolUse":
        tool = payload.get("tool_name")
        if not isinstance(tool, str) or not re.fullmatch(r"(functions[.])?request_user_input(_async)?", tool):
            return
        # An async question returns immediately, before the user has answered.
        name = "QuestionAsync" if tool.endswith("_async") else "Question"
    elif name not in ("UserPromptSubmit", "PermissionRequest", "PostToolUse", "Stop", "Interrupt", "SessionEnd"):
        return
    session = payload.get("session_id")
    turn = payload.get("turn_id")
    if not session or not (turn or name == "SessionEnd"):
        return
    event = {"kind": name, "session": session, "turn": turn or "",
             "project": os.path.basename((payload.get("cwd") or "").rstrip("/"))[:80] or "Codex"}
    if name in ("PermissionRequest", "PostToolUse", "Question", "QuestionAsync"):
        event["call"] = payload.get("tool_use_id")
    def request(method, path, body=None):
        connection = http.client.HTTPConnection("127.0.0.1", port, timeout=0.45)
        try:
            connection.request(method, path, body, {"Content-Type": "application/json"})
            response = connection.getresponse()
            if response.status == 200:
                return json.loads(response.read(16384))
        finally:
            connection.close()
        return {}

    if name == "Stop" and payload.get("last_assistant_message"):
        status = request("GET", "/v1/status")
        if not status.get("codexEnabled"):
            return
        if status.get("codexSummary"):
            raw = payload["last_assistant_message"]
            raw = re.sub(r"(?s)(```|~~~).*?(?:\1|$)", "", raw)
            raw = re.sub(r"\[([^\]]+)\]\([^)]*\)|`[^`]*`", "", raw)
            sensitive = re.compile(r"(?i)https?://|[/\\][\w.-]+/|token|password|secret|api[_ -]?key|bearer|authorization|密钥|密码|凭据|令牌|sk-|[a-z0-9_=-]{28,}|[{};]|^\s*(\$|>|at |error:|warning:|\[\d)")
            event["result"] = " ".join(line for line in raw.splitlines() if not sensitive.search(line))[:1800]
    return request("POST", "/v1/codex", json.dumps(event, ensure_ascii=False).encode())


if __name__ == "__main__":
    try:
        relay(json.load(sys.stdin))
    except Exception:
        pass  # The controller may be closed. Never interfere with Codex.
    print("{}")
