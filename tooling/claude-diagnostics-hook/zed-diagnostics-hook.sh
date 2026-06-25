#!/usr/bin/env bash
#
# Claude Code PostToolUse hook that feeds Zed's LSP diagnostics back to the
# agent after each Edit/Write. It calls `zed --diagnostics <file>` which queries
# the diagnostics of the already-running Zed instance (the same language servers
# you see in the editor) and returns them as JSON.
#
# Requirements:
#   - `zed` CLI on PATH (Zed must be running with the project open).
#   - `jq` on PATH.
#
# Install: see README.md in this directory.
#
# Contract: Claude Code sends the PostToolUse event as JSON on stdin. We read
# the edited file path from `.tool_input.file_path`, query diagnostics, and emit
# the result as `hookSpecificOutput.additionalContext` so the agent sees it.

set -euo pipefail

# Read the hook event payload from stdin.
payload="$(cat)"

# Extract the edited file path. Edit/Write tools expose `.tool_input.file_path`.
file_path="$(printf '%s' "$payload" | jq -r '.tool_input.file_path // empty')"

# Nothing to inspect (e.g. a tool without a file path): exit quietly.
if [[ -z "$file_path" ]]; then
  exit 0
fi

# Resolve the `zed` CLI; if it is not installed, do nothing rather than failing
# the tool call.
if ! command -v zed >/dev/null 2>&1; then
  exit 0
fi

# Query diagnostics from the running Zed instance. On any failure (Zed not
# running, file not open in a window, timeout) we stay silent so the hook never
# blocks or nags the agent.
diagnostics_json="$(zed --diagnostics "$file_path" 2>/dev/null)" || exit 0

if [[ -z "$diagnostics_json" ]]; then
  exit 0
fi

# Only surface context when there is at least one diagnostic, to avoid adding
# noise on clean files. The CLI returns an array of per-file reports.
diagnostic_count="$(
  printf '%s' "$diagnostics_json" \
    | jq '[.[]?.diagnostics // [] | length] | add // 0' 2>/dev/null
)" || exit 0

if [[ "${diagnostic_count:-0}" -eq 0 ]]; then
  exit 0
fi

# Build the hook response. `additionalContext` is injected into the agent's
# context for the next turn.
context="Zed LSP diagnostics for ${file_path} after this edit:\n${diagnostics_json}"

jq -n --arg ctx "$context" '{
  hookSpecificOutput: {
    hookEventName: "PostToolUse",
    additionalContext: $ctx
  }
}'
