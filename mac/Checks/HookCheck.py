import importlib.util
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
from unittest.mock import patch

root = Path(__file__).resolve().parent.parent
with tempfile.TemporaryDirectory() as home:
    path = Path(home) / "hooks.json"
    initial = {"hooks":{"Stop":[{"hooks":[{"type":"command", "command":"echo original"}]}]}}
    path.write_text(json.dumps(initial))
    def install(*args):
        subprocess.run([sys.executable, str(root / "install_codex_hooks.py"), *args],
            env={**os.environ, "CODEX_HOME":home}, check=True, stdout=subprocess.DEVNULL)
    install()
    install()
    config = json.loads(path.read_bytes())
    assert len(config["hooks"]["Stop"]) == 2
    assert config["hooks"]["Stop"][0] == initial["hooks"]["Stop"][0]
    assert len(config["hooks"]) == 7
    assert not config["hooks"]["Stop"][1]["hooks"][0]["async"]
    for entries in config["hooks"].values():
        cmd = entries[-1]["hooks"][0]
        cmd["command"] = cmd["command"].replace("/olo/", "/orbit/")
    config["hooks"]["Stop"][1]["hooks"][0]["async"] = True
    path.write_text(json.dumps(config))
    install()
    upgraded = json.loads(path.read_bytes())
    assert len(upgraded["hooks"]["Stop"]) == 2
    assert json.dumps(upgraded).count("/olo/codex_hook.py") == 7
    assert not upgraded["hooks"]["Stop"][1]["hooks"][0]["async"]
    install("--remove")
    assert json.loads(path.read_bytes())["hooks"]["Stop"] == initial["hooks"]["Stop"]

spec = importlib.util.spec_from_file_location("bridge", root / "codex_hook.py")
bridge = importlib.util.module_from_spec(spec)
spec.loader.exec_module(bridge)
with patch.object(bridge.http.client, "HTTPConnection") as connection:
    client = connection.return_value
    client.getresponse.return_value.status = 200
    client.getresponse.return_value.read.return_value = b'{"codexEnabled":true,"codexSummary":true}'
    event = dict(session_id="abc",turn_id="123",cwd="/private/Example",hook_event_name="Stop",
                 last_assistant_message="测试通过\n```\nprint(123)\n```\nAPI_KEY=should_not_send\n/Users/example/a.py",
                 prompt="private request", tool_input={"command":"private command"})
    bridge.relay(event)
    data = json.loads(client.request.call_args.args[2])
    assert data["result"].strip() == "测试通过" and data["project"] == "Example"
    assert not {"prompt","tool_input","cwd"} & set(data)
    event["hook_event_name"] = "PermissionRequest"
    bridge.relay(event)
    assert "result" not in json.loads(client.request.call_args.args[2])
    for tool in ("request_user_input", "functions.request_user_input_async"):
        event.update(hook_event_name="PreToolUse",tool_name=tool,tool_use_id="q1",
                     tool_input={"questions":[{"title":"sensitive question","options":["secret"]}]})
        bridge.relay(event)
        question = json.loads(client.request.call_args.args[2])
        assert question["kind"] == ("QuestionAsync" if tool.endswith("async") else "Question")
        assert question["call"] == "q1" and "sensitive" not in str(question) and "secret" not in str(question)
    client.reset_mock()
    bridge.relay(dict(event,tool_name="Bash"))
    client.request.assert_not_called()
print("PASS: hook merge, idempotence, removal, private input and code filtering")

with tempfile.TemporaryDirectory() as temp:
    home = Path(temp)
    settings = home / "settings.json"
    settings.write_text(json.dumps(initial))
    for remove in (False, False, True):
        subprocess.run([sys.executable, "-I", str(root / "install_agent_hooks.py")] + (["--remove"] if remove else []),
                       env={**os.environ, "CODEX_HOME": str(home/"codex"), "CLAUDE_CONFIG_DIR":temp,
                            "PI_CODING_AGENT_DIR":temp}, check=True, stdout=subprocess.DEVNULL)
        config = json.loads(settings.read_bytes())
        assert (home/"extensions/olo-hub/index.ts").exists() != remove
        if remove:
            assert config == initial
        else:
            assert len(config["hooks"]["Stop"]) == 2
            assert config["hooks"]["PreToolUse"][0]["matcher"] == "^AskUserQuestion$"
with patch.object(bridge.http.client, "HTTPConnection") as connection:
    client = connection.return_value
    client.getresponse.return_value.status = 200
    client.getresponse.return_value.read.return_value = b'{"agentSources":["claude","pi"],"agentSummary":true}'
    bridge.relay(dict(event, tool_name="Bash"),source="claude")
    client.request.assert_not_called()
    bridge.relay(dict(event, tool_name="AskUserQuestion",turn_id=None),source="claude")
    notice = json.loads(client.request.call_args.args[2])
    assert notice["kind"] == "Question" and notice["source"] == "claude" and not notice["turn"]
    assert "sensitive" not in str(notice)
    bridge.relay(dict(event,hook_event_name="Stop"),source="pi")
    notice = json.loads(client.request.call_args.args[2])
    assert notice["source"] == "pi" and notice["result"].strip() == "测试通过"
print("PASS: Claude and Pi installation, removal, routing and privacy")

with patch.object(bridge.http.client, "HTTPConnection") as connection:
    client = connection.return_value
    client.getresponse.return_value.status = 200
    client.getresponse.return_value.read.return_value = b'{}'
    for source, origin, expected in [("claude","system","StopFailure"),("claude","session","StopFailure"),
                                    ("claude","user","UserInterrupt"),("pi",None,"Interrupt"),
                                    ("codex",None,"UserInterrupt"),("codex","agent","StopFailure")]:
        bridge.relay(dict(event,hook_event_name="Interrupt",source=origin),source=source)
        notice = json.loads(client.request.call_args.args[2])
        assert notice["kind"] == expected and "result" not in notice
print("PASS: user cancellation, explicit failure and unknown interruption")
