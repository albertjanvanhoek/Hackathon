#!/usr/bin/env python3
"""PreToolUse hook for agent harnesses (Claude Code wiring in claude-code-settings.example.json).

This is a SPEED BUMP, not a lock. It matches text in the submitted tool call; it cannot
resolve what a shell command will actually touch, so a determined process can get past
it. The protections that hold are: harness integrity checks (detect any change to inputs,
code or validated outputs) and OS-level read-only permissions (prevent it). See
framework/TOOL_POLICY.md.

Exit code 2 blocks the call; the message on stderr is shown to the agent.
"""
import json
import re
import sys

# paths an agent must never write to (relative to epi-pipeline/)
PROTECTED = [
    r"data/raw\b", r"(^|/)input/", r"(^|/)outputs/", r"evals/cases/", r"evals/baseline\.json",
    r"(^|/)framework/", r"contracts\.yaml", r"dictionary\.yaml", r"requirements\.yaml",
    r"scripts/validate\.R", r"(^|/)tests/",
    r"run_pipeline\.R", r"\.github/",
]
# commands that are human-only, whatever the arguments
HUMAN_ONLY = [r"framework/approve\.R", r"\bapprove\.R\b", r"score\.R\b.*--promote"]
# anything that can write, delete or change permissions
WRITE_SIGNS = re.compile(
    r"(\brm\b|\bmv\b|\bcp\b|\bln\b|>|\btee\b|\btruncate\b|\bdd\b|\bsed\b[^|;&]*\s-i|\bchmod\b|\bchown\b|"
    r"\bpython[0-9.]*\b|\bperl\b|\bruby\b|\bnode\b|Rscript\s+-e|\bR\s+-e|\bgit\s+(checkout|restore|reset|clean|rm|mv)\b|"
    r"\bunzip\b|\btar\b|\brsync\b|\binstall\b|\bwrite|open\()")
CD_PROTECTED = re.compile(r"\bcd\s+[\"']?[^\s;&|]*(data/raw|input|outputs|evals/cases|framework|tests|scripts)\b")

call = json.load(sys.stdin)
tool, args = call.get("tool_name", ""), call.get("tool_input", {}) or {}

def block(msg: str) -> None:
    sys.stderr.write("Blocked by epi-pipeline tool policy: " + msg + "\n")
    sys.exit(2)

def protected(text: str) -> bool:
    return any(re.search(p, text) for p in PROTECTED)

# file-editing tools: every path-like argument counts (file_path, notebook_path, path, ...)
if tool not in ("Bash", "Read", "Grep", "Glob", "LS"):
    for key, val in args.items():
        if isinstance(val, str) and ("path" in key or key in ("file", "target")) and protected(val):
            block(f"{val} is protected (raw data, run folders, evaluation truth, framework, validators, tests). "
                  "Change the spec or the stage's run.R instead.")

if tool == "Bash":
    cmd = args.get("command", "")
    if any(re.search(p, cmd) for p in HUMAN_ONLY):
        block("approving checkpoints and promoting evaluation baselines are human-only actions.")
    if CD_PROTECTED.search(cmd) and WRITE_SIGNS.search(cmd):
        block("command changes into a protected folder and may modify files there.")
    if protected(cmd) and WRITE_SIGNS.search(cmd):
        block("command may modify protected files.")

sys.exit(0)
