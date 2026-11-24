#!/usr/bin/env python3
"""PreToolUse hook: block agent writes to raw data and to the validators.

Harness-agnostic idea, Claude Code wiring (see claude-code-settings.example.json).
Reads the tool call as JSON on stdin; exit code 2 blocks the call and the message on
stderr is shown to the agent. The runner's checksum check is the second line of defence.
"""
import json
import re
import sys

PROTECTED = [r"data/raw/", r"evals/cases/[^/]+/(raw|truth)", r"scripts/validate\.R$",
             r"CONTRACTS\.md$"]
WRITE_TOOLS = {"Write", "Edit", "MultiEdit", "NotebookEdit"}
SHELL_WRITE = re.compile(r"(\brm\b|\bmv\b|\bcp\b|>|\bsed\s+-i|\btruncate\b|\btee\b)")

call = json.load(sys.stdin)
tool, args = call.get("tool_name", ""), call.get("tool_input", {})

def protected(text: str) -> bool:
    return any(re.search(p, text) for p in PROTECTED)

if tool in WRITE_TOOLS and protected(args.get("file_path", "")):
    sys.stderr.write(f"Blocked: {args['file_path']} is protected (raw data, truth, "
                     "validators or contracts). Change the spec or the stage code instead.\n")
    sys.exit(2)

if tool == "Bash":
    cmd = args.get("command", "")
    if SHELL_WRITE.search(cmd) and protected(cmd):
        sys.stderr.write("Blocked: shell command may modify protected files "
                         "(raw data, truth, validators or contracts).\n")
        sys.exit(2)

sys.exit(0)
