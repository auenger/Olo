"""Merge Olo's user hooks without modifying other handlers or trust settings."""
import json
import os
import pathlib
import shlex
import shutil
import sys
import tempfile
import time

home = pathlib.Path(os.environ.get("CODEX_HOME") or pathlib.Path.home() / ".codex")
path = home / "hooks.json"
target = home / "olo" / "codex_hook.py"
command = "/usr/bin/python3 -I " + shlex.quote(str(target))
legacy_command = "/usr/bin/python3 -I " + shlex.quote(str(home / "orbit" / "codex_hook.py"))
remove = "--remove" in sys.argv
home.mkdir(mode=0o700, parents=True, exist_ok=True)
before = path.read_bytes() if path.exists() else b"{}"
config = json.loads(before)
hooks = config.setdefault("hooks", {})
for name in ("UserPromptSubmit", "PreToolUse", "PermissionRequest", "PostToolUse", "Stop", "Interrupt", "SessionEnd"):
    # An ephemeral CLI can cancel background Stop hooks on shutdown. Only
    # wait for the local receipt, never for model inference or audio.
    group = {"hooks": [{"type": "command", "command": command, "timeout": 2,
                        "async": name not in ("SessionEnd", "Stop")}]}
    if name == "PreToolUse":
        group["matcher"] = r"^(functions[.])?request_user_input(_async)?$"
    entries = hooks.get(name, [])
    # Migrate only this bridge's exact previous definitions, in place.
    for previous in (legacy_command, command):
        for background in (True, False):
            old = {"hooks": [dict(group["hooks"][0], command=previous, **{"async": background})]}
            if "matcher" in group:
                old["matcher"] = group["matcher"]
            if old != group and old in entries:
                if group in entries:
                    entries.remove(old)
                else:
                    entries[entries.index(old)] = group
    if remove:
        if group in entries:
            entries.remove(group)
    elif group not in entries:
        hooks.setdefault(name, []).append(group)

def replace(dest, data):
    with tempfile.NamedTemporaryFile(dir=dest.parent, delete=False) as temp:
        temp.write(data)
    os.replace(temp.name, dest)

if not remove:
    target.parent.mkdir(mode=0o700, exist_ok=True)
    replace(target, pathlib.Path(__file__).with_name("codex_hook.py").read_bytes())
if config != json.loads(before):
    if path.exists():
        if path.read_bytes() != before:
            raise RuntimeError("hooks.json changed during install")
        backup = path.with_name("hooks.json.olo-backup-" + str(time.time_ns()))
        shutil.copy2(path, backup)
        print("Backup:", backup)
    replace(path, (json.dumps(config, indent=2, ensure_ascii=False) + "\n").encode())
print("Olo hook entries removed." if remove else "Olo hooks installed. Review in Codex Settings > Hooks or /hooks.")
