"""Olo CLI event relay. No command execution, approval decisions or transcript reads."""
import http.client
import json
import os
import re
import sys


def relay(payload, port=18766, source="codex"):
    name = payload.get("hook_event_name")
    if source not in ("codex", "claude", "pi"):
        return
    if source == "claude":
        # Claude does not provide a common turn ID. Hub groups the session
        # by UserPromptSubmit. Never use transcript_path or tool_input.
        if payload.get("agent_id"):
            return
        if name == "PreToolUse":
            if payload.get("tool_name") != "AskUserQuestion":
                return
            name = "Question"
        elif name == "PermissionRequest" and payload.get("tool_name") == "AskUserQuestion":
            return  # Already signalled by PreToolUse.
        elif name == "PostToolUseFailure":
            name = "PostToolUse"
        elif name == "Elicitation":
            name = "Question"
        elif name == "ElicitationResult":
            name = "PostToolUse"
    if name == "PreToolUse":
        tool = payload.get("tool_name")
        if not isinstance(tool, str) or not re.fullmatch(r"(functions[.])?request_user_input(_async)?", tool):
            return
        # An async question returns immediately, before the user has answered.
        name = "QuestionAsync" if tool.endswith("_async") else "Question"
    elif name not in ("Question", "StopFailure", "UserPromptSubmit", "PermissionRequest", "PostToolUse", "Stop", "Interrupt", "SessionEnd"):
        return
    if name == "Interrupt":
        origin = payload.get("source")
        reason = payload.get("reason")
        if origin in ("system", "session", "agent") or reason in ("error", "timeout", "failed"):
            name = "StopFailure"
        elif origin == "user" or (source == "codex" and not origin and not reason):
            # Codex documents Interrupt for an active user interruption.
            name = "UserInterrupt"
    session = payload.get("session_id")
    turn = None if source == "claude" else payload.get("turn_id")
    if not session or not (turn or name == "SessionEnd" or source == "claude"):
        return
    event = {"kind": name, "session": session, "turn": turn or "",
             "project": os.path.basename((payload.get("cwd") or "").rstrip("/"))[:80] or source}
    if source != "codex":
        event["source"] = source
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
        active = source in status.get("agentSources", []) if source != "codex" else status.get("codexEnabled")
        if not active:
            return
        if status.get("codexSummary" if source == "codex" else "agentSummary"):
            raw = payload["last_assistant_message"]
            raw = re.sub(r"(?s)(```|~~~).*?(?:\1|$)", "", raw)
            raw = re.sub(r"\[([^\]]+)\]\([^)]*\)|`[^`]*`", "", raw)
            sensitive = re.compile(r"(?i)https?://|[/\\][\w.-]+/|token|password|secret|api[_ -]?key|bearer|authorization|密钥|密码|凭据|令牌|sk-|[a-z0-9_=-]{28,}|[{};]|^\s*(\$|>|at |error:|warning:|\[\d)")
            event["result"] = " ".join(line for line in raw.splitlines() if not sensitive.search(line))[:1800]
    return request("POST", "/v1/codex" if source == "codex" else "/v1/agent", json.dumps(event, ensure_ascii=False).encode())


if __name__ == "__main__":
    try:
        relay(json.load(sys.stdin), source=sys.argv[1] if len(sys.argv) > 1 else "codex")
    except Exception:
        pass  # The controller may be closed. Never interfere with the CLI.
    print("{}")
