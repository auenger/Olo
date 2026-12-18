"""Install selected Olo user integrations without changing trust or permissions."""
import argparse
import json
import os
from pathlib import Path
import shlex
import shutil
import subprocess
import sys
import tempfile
import time

root = Path(__file__).resolve().parent


def write(path, data):
    path.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as f:
        f.write(data)
    os.replace(f.name, path)


def managed(path, src, remove):
    data = (root / src).read_bytes()
    if path.exists():
        current = path.read_bytes()
        if current == data:
            if remove:
                path.unlink()
            return
        if remove or not current.startswith(data.splitlines()[0]):
            raise RuntimeError("Review modified file: " + str(path))
        shutil.copy2(path, path.with_name(path.name + ".bak-" + str(time.time_ns())))
    if not remove:
        write(path, data)


def claude(remove):
    home = Path(os.environ.get("CLAUDE_CONFIG_DIR") or Path.home() / ".claude").expanduser().resolve()
    path = home / "settings.json"
    bridge = home / "olo" / "relay.py"
    before = path.read_bytes() if path.exists() else b"{}"
    config = json.loads(before)
    hooks = config.setdefault("hooks", {})
    command = "/usr/bin/python3 -I " + shlex.quote(str(bridge)) + " claude"
    for name in ("UserPromptSubmit", "PreToolUse", "PermissionRequest", "PostToolUse",
                 "PostToolUseFailure", "Elicitation", "ElicitationResult", "Stop", "StopFailure", "Interrupt", "SessionEnd"):
        group = {"hooks": [{"type": "command", "command": command, "timeout": 2}]}
        if name == "PreToolUse":
            group["matcher"] = "^AskUserQuestion$"
        entries = hooks.get(name, [])
        if remove:
            if group in entries:
                entries.remove(group)
                if not entries:
                    del hooks[name]
        elif group not in entries:
            hooks.setdefault(name, []).append(group)
    if remove and not hooks:
        config.pop("hooks", None)
    if not remove:
        managed(bridge, "codex_hook.py", False)
    if config != json.loads(before):
        if path.exists():
            if path.is_symlink() or path.read_bytes() != before:
                raise RuntimeError("Review settings path or concurrent change")
            backup = path.with_name("settings.json.olo-backup-" + str(time.time_ns()))
            write(backup, before)
            print("Backup:", backup)
        write(path, (json.dumps(config, indent=2, ensure_ascii=False) + "\n").encode())
    if remove and command not in json.dumps(config, ensure_ascii=False):
        managed(bridge, "codex_hook.py", True)
    print("Claude Code:", "removed" if remove else "installed, check /hooks")


def pi(remove):
    home = Path(os.environ.get("PI_CODING_AGENT_DIR") or Path.home() / ".pi/agent").expanduser()
    directory = home / "extensions" / "olo-hub"
    managed(directory / "relay.py", "codex_hook.py", remove)
    managed(directory / "index.ts", "pi_hook.ts", remove)
    if remove and directory.is_dir() and not any(directory.iterdir()):
        directory.rmdir()
    print("Pi:", "removed" if remove else "installed, use /reload")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--remove", action="store_true")
    parser.add_argument("--source", choices=["codex", "claude", "pi", "all"], default="all")
    args = parser.parse_args()
    if args.source in ("codex", "all"):
        subprocess.run([sys.executable, "-I", str(root / "install_codex_hooks.py")]
                       + (["--remove"] if args.remove else []), check=True)
    if args.source in ("claude", "all"):
        claude(args.remove)
    if args.source in ("pi", "all"):
        pi(args.remove)
