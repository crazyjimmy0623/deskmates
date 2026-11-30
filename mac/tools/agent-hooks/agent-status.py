#!/usr/bin/env python3
"""Translate Codex and Antigravity lifecycle hooks into Deskmates status files."""
import fcntl
import hashlib
import json
import os
from pathlib import Path
import sys
import tempfile
import time


def report(provider, event, payload):
    if event == "SessionStart":
        return  # Opening an idle conversation is not a running turn.
    session = payload.get("session_id") if provider == "codex" else payload.get("conversationId")
    if not isinstance(session, str) or not session:
        return
    directory = Path.home() / ".cache/claude-status"
    directory.mkdir(parents=True, exist_ok=True)
    key = hashlib.sha256(session.encode()).hexdigest()[:32]
    target = directory / f"hook-{provider}-{key}"
    locks = directory.parent / "deskmates-hook-locks"
    locks.mkdir(parents=True, exist_ok=True)
    with (locks / target.name).open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        if event == "SessionEnd":
            target.unlink(missing_ok=True)
            return
        previous = target.read_text().rstrip("\n").split("\t") if target.exists() else []
        state = "working"
        note = ""
        if event == "PermissionRequest":
            state = "waiting"
            tool_input = payload.get("tool_input") or {}
            note = tool_input.get("description", "") if isinstance(tool_input, dict) else ""
            note = note or "等待授權"
        elif event == "Interrupt":
            state, note = "done", "已中斷"
        elif event == "Stop":
            if provider == "agy" and not payload.get("fullyIdle", False):
                return
            state = "done"
            if payload.get("error") or payload.get("terminationReason") in ("error", "max_steps_exceeded"):
                note = "執行結束，請查看錯誤"
        roots = payload.get("workspacePaths") or []
        cwd = payload.get("cwd") or (roots[0] if roots else "")
        title = Path(cwd).name if cwd else (previous[3] if len(previous) > 3 else provider)
        agent = "GPT · Codex" if provider == "codex" else "Gemini · agy"
        if provider == "agy":
            model = str(payload.get("modelName", ""))
            if "claude" in model:
                agent = "Claude · agy"
            elif "gpt" in model:
                agent = "GPT · agy"
        app = "com.openai.chat" if provider == "codex" else "com.google.antigravity"
        terminal = os.environ.get("TERM_PROGRAM", "")
        app = {"Apple_Terminal": "com.apple.Terminal", "iTerm.app": "com.googlecode.iterm2",
               "ghostty": "com.mitchellh.ghostty"}.get(terminal, app)
        fields = [state, str(time.time()), cwd, title, "s", "-", app, note, agent]
        line = "\t".join(str(value).replace("\t", " ").replace("\n", " ").replace("\r", " ")[:500]
                         for value in fields) + "\n"
        fd, temporary = tempfile.mkstemp(prefix=".hook-", dir=directory)
        try:
            with os.fdopen(fd, "w") as output:
                output.write(line)
            os.replace(temporary, target)
        finally:
            if os.path.exists(temporary):
                os.unlink(temporary)


if __name__ == "__main__":
    try:
        report(sys.argv[1], sys.argv[2], json.load(sys.stdin))
    except (OSError, ValueError, IndexError, TypeError):
        pass  # A display hook must not interrupt the agent.
    print("{}")
