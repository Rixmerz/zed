# Zed diagnostics hook for Claude Code

Feeds Zed's LSP diagnostics back to Claude Code after every edit, independent of
language. After an `Edit`/`Write`, the hook runs `zed --diagnostics <file>`,
which queries the diagnostics of the **already-running Zed instance** (the same
language servers you see in the editor) and returns them as JSON. The hook then
injects those diagnostics into the agent's context.

This works the same whether you authenticate Claude Code with a subscription or
an API key: the billing method does not affect tool/context access. Claude Code
has no native LSP; this hook bridges that gap by reusing Zed's running servers.

## How it works

```
Edit/Write ──▶ PostToolUse hook ──▶ zed --diagnostics <file> ──▶ running Zed ──▶ LSP
                     ▲                                                            │
                     └──────────── JSON diagnostics injected as context ◀────────┘
```

`zed --diagnostics` talks to the running instance over the existing CLI IPC
channel. If Zed is not running with the project open, the command returns an
error and the hook stays silent (it never blocks or fails the tool call).

## Output shape

Per-file query (`zed --diagnostics path/to/file.rs`):

```json
[
  {
    "path": "path/to/file.rs",
    "refreshed": true,
    "diagnostics": [
      {
        "severity": "error",
        "line_start": 42,
        "column_start": 5,
        "line_end": 42,
        "column_end": 9,
        "message": "mismatched types",
        "source": "rustc",
        "code": "E0308"
      }
    ]
  }
]
```

Project-wide summary (`zed --diagnostics`, no path):

```json
[
  { "path": "/abs/path/file.rs", "error_count": 2, "warning_count": 1 }
]
```

`refreshed` is `true` when fresh diagnostics were pulled from the language
server; `false` means the server did not support a pull or timed out, so the
diagnostics may be stale or empty.

## Requirements

- The `zed` CLI on `PATH` (install via Zed: `Cmd-Shift-P` -> `cli: install`).
- `jq` on `PATH`.
- Zed running with the relevant project open.

## Install

1. Copy or symlink `zed-diagnostics-hook.sh` somewhere stable and ensure it is
   executable:

   ```bash
   chmod +x zed-diagnostics-hook.sh
   ```

2. Register it as a `PostToolUse` hook in your Claude Code settings
   (`~/.claude/settings.json`), matching the edit tools:

   ```json
   {
     "hooks": {
       "PostToolUse": [
         {
           "matcher": "Edit|Write",
           "hooks": [
             {
               "type": "command",
               "command": "/absolute/path/to/zed-diagnostics-hook.sh"
             }
           ]
         }
       ]
     }
   }
   ```

3. Restart Claude Code (or reload settings). After the next edit, diagnostics
   for the touched file are added to the agent's context automatically.

## Manual check

With this repo open in Zed, introduce an error in a Rust file and run:

```bash
zed --diagnostics crates/zed/src/main.rs
```

You should get a JSON array describing the current diagnostics for that file.
