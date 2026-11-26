#!/usr/bin/env bash
# Wrapper for project-local orchestrate hook (PreToolUse Agent|Task & SubagentStop).
# Skips automatically if the user's global ~/.claude/settings.json already wires orchestrate/orch.py
# (avoids double-firing on machines that installed claude-orchestrate globally).
set -u

if [ -f "$HOME/.claude/settings.json" ] && grep -q "orchestrate/orch.py" "$HOME/.claude/settings.json" 2>/dev/null; then
  exit 0
fi

repo="${CLAUDE_PROJECT_DIR:-$(pwd)}"
script="$repo/.claude/skills/orchestrate/orch.py"
[ -f "$script" ] || exit 0

if command -v python3 >/dev/null 2>&1; then
  exec python3 "$script" hook
elif command -v python >/dev/null 2>&1; then
  exec python "$script" hook
elif command -v py >/dev/null 2>&1; then
  exec py -3 "$script" hook
fi
exit 0
