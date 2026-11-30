#!/usr/bin/env python3
"""Install Deskmates lifecycle hooks while preserving unrelated hooks."""
import json
from pathlib import Path
import shlex
import shutil
import sys
import tempfile
import os

home = Path.home()
destination = home / ".deskmates/hooks/agent-status.py"
destination.parent.mkdir(parents=True, exist_ok=True)
shutil.copy2(Path(__file__).with_name("agent-status.py"), destination)
command = shlex.quote(sys.executable) + " " + shlex.quote(str(destination))
codex_events = ["SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse",
                "PermissionRequest", "Stop", "Interrupt", "SessionEnd"]
agy_events = ["SessionStart", "PreInvocation", "PreToolUse", "PostToolUse", "Stop"]

for provider, path, events in [
    ("codex", home / ".codex/hooks.json", codex_events),
    ("agy", home / ".gemini/config/hooks.json", agy_events),
]:
    data = json.loads(path.read_text()) if path.exists() else {}
    backup = path.with_suffix(".json.deskmates-backup")
    if path.exists() and not backup.exists():
        shutil.copy2(path, backup)
    if provider == "codex":
        hooks = data.setdefault("hooks", {})
        for event in events:
            groups = hooks.setdefault(event, [])
            for group in groups:
                group["hooks"] = [h for h in group.get("hooks", [])
                                  if str(destination) not in h.get("command", "")]
            groups[:] = [g for g in groups if g.get("hooks")]
            groups.append({"hooks": [{"type": "command",
                                      "command": f"{command} codex {event}", "timeout": 3}]})
    else:
        group = {}
        for event in events:
            handler = {"type": "command", "command": f"{command} agy {event}"}
            group[event] = [{"matcher": ".*", "hooks": [handler]}] if event in (
                "PreToolUse", "PostToolUse") else [handler]
        data["deskmates"] = group
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, temporary = tempfile.mkstemp(dir=path.parent)
    with os.fdopen(fd, "w") as output:
        json.dump(data, output, ensure_ascii=False, indent=2)
        output.write("\n")
    os.replace(temporary, path)
    print(f"Installed {path}")
print("Codex requires reviewing the new definitions in /hooks before they run.")
