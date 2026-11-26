#!/usr/bin/env bash
# PreToolUse(Edit|Write|MultiEdit) hook: block editing code files (src/, tests/, default.project.json)
# while checked out on `main`, forcing Claude to create a feature branch (`friend/<topic>` or `owner/<topic>`) first.
# Works on macOS, Linux, and Windows (Git Bash / MSYS2) even without jq or python3.
# Escape hatch for intentional lead edits on main: ALLOW_MAIN_EDIT=1 or `git config --bool badminton.allowMainEdit true`.
set -u

repo="${CLAUDE_PROJECT_DIR:-$(pwd)}"

if [ "${ALLOW_MAIN_EDIT:-0}" = "1" ]; then
  exit 0
fi
if [ "$(git -C "$repo" config --bool badminton.allowMainEdit 2>/dev/null || echo false)" = "true" ]; then
  exit 0
fi

branch="$(git -C "$repo" symbolic-ref --short HEAD 2>/dev/null || true)"
if [ "$branch" != "main" ]; then
  exit 0
fi

input="$(cat)"
file_path=""
if command -v jq >/dev/null 2>&1; then
  file_path="$(printf '%s' "$input" | jq -r '.tool_input.file_path // .tool_input.path // empty' 2>/dev/null || true)"
elif command -v python3 >/dev/null 2>&1; then
  file_path="$(printf '%s' "$input" | python3 -c 'import json,sys; d=json.load(sys.stdin).get("tool_input",{}); print(d.get("file_path") or d.get("path") or "")' 2>/dev/null || true)"
else
  file_path="$(printf '%s' "$input" | sed -n 's/.*"file_path"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1)"
  if [ -z "$file_path" ]; then
    file_path="$(printf '%s' "$input" | sed -n 's/.*"path"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1)"
  fi
fi

[ -z "$file_path" ] && exit 0

normalize_path() {
  local p="$1"
  # Convert JSON-escaped double backslashes and Windows backslashes to forward slashes
  p="${p//\\\\/\/}"
  p="${p//\\//}"
  if command -v cygpath >/dev/null 2>&1; then
    case "$p" in
      [A-Za-z]:/*) p="$(cygpath -u "$p" 2>/dev/null || printf '%s' "$p")" ;;
    esac
  fi
  p="${p%/}"
  printf '%s' "$p"
}

repo_norm="$(normalize_path "$repo")"
path_norm="$(normalize_path "$file_path")"
repo_lc="$(printf '%s' "$repo_norm" | tr '[:upper:]' '[:lower:]')"
path_lc="$(printf '%s' "$path_norm" | tr '[:upper:]' '[:lower:]')"

if [ "${path_norm#"$repo_norm"/}" != "$path_norm" ]; then
  rel="${path_norm#"$repo_norm"/}"
elif [ "${path_lc#"$repo_lc"/}" != "$path_lc" ]; then
  rel="${path_norm:${#repo_norm}+1}"
else
  case "$path_norm" in
    /*|[A-Za-z]:/*) exit 0 ;; # outside this repo
    *) rel="${path_norm#./}" ;;
  esac
fi

case "$rel" in
  src/*|tests/*|default.project.json)
    cat >&2 <<EOF
Blocked: cannot edit '$rel' directly on branch 'main'.
Create a task branch first before editing code:
  1. Pull latest main: git fetch origin && git pull --ff-only origin main
  2. Create a branch: git switch -c friend/<short-topic>  (or owner/<short-topic>)
  3. Check open PRs (gh pr list) and .coord/PROGRESS.md for overlapping files, declare your exact file scope, then edit.
(Lead override if intentionally editing main: ALLOW_MAIN_EDIT=1)
EOF
    exit 2
    ;;
  *)
    exit 0
    ;;
esac
