#!/usr/bin/env bash
# .claude/hooks/lint-edited.sh
# PostToolUse on Edit|Write, run with async: true. Lints the file Claude just
# edited with the linters that cover it (scripts/lint.sh --only) and, on a
# failure, hands the output to Claude on its next turn. A pass says nothing.
#
# Why: lint was the most common CI failure (13 of 25 failed CI runs, 2026-11-22
# to 2026-12-01: shellcheck, yamllint line length, markdownlint, actionlint,
# tofu), each one something lint.sh finds locally, and each one a CI round
# trip of about 18 minutes. This is feedback, not a gate: CI's
# `lint.sh --require-all` still is.
#
# Runs one at a time (flock), so a burst of edits queues rather than starting
# a container per edit. Never fails: an async hook cannot block anything.
# A project thread does not run repository hooks at all; CLAUDE.md says what
# replaces this there.
set -uo pipefail
cd "${CLAUDE_PROJECT_DIR:-.}" 2>/dev/null || exit 0
command -v jq >/dev/null || exit 0

file=$(jq -r '.tool_input.file_path // empty' 2>/dev/null) || exit 0
[ -n "$file" ] || exit 0
root=$(pwd -P)
case "$file" in
  "$root"/*) rel=${file#"$root"/} ;;
  /*) exit 0 ;;
  *) rel=$file ;;
esac
[ -f "$rel" ] || exit 0

tools=editorconfig-checker
case "$rel" in
  *.sh) tools+=,shellcheck ;;
  *.md) tools+=,markdownlint-cli2 ;;
  *.py) tools+=,ruff ;;
  *.yml|*.yaml) tools+=,yamllint ;;
esac
case "$rel" in
  .github/workflows/*) tools+=,actionlint,zizmor ;;
  ansible/*) tools+=,ansible-lint ;;
  tofu/*) tools+=,tofu ;;
  packer/*) tools+=,packer ;;
esac

# --also: a file Write just created is untracked, and shellcheck and
# editorconfig-checker are handed tracked files only.
out=$(flock -w 300 /tmp/homelab-lint-edited.lock \
      ./scripts/lint.sh --only "$tools" --also "$rel" 2>&1) && exit 0
# Strip colour codes and keep the tail: the failing linter prints its own
# output just before its FAIL line.
msg=$(printf '%s\n' "$out" | sed 's/\x1b\[[0-9;]*m//g' | tail -n 40)
jq -nc --arg msg "Lint failed after editing ${rel} (scripts/lint.sh --only ${tools}). Fix it before committing:
${msg}" '{hookSpecificOutput: {hookEventName: "PostToolUse", additionalContext: $msg}}'
exit 0
