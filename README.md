# claude-telegram-guard

Stop losing Telegram messages to ghost Claude Code sessions.

> **Workaround** for [anthropics/claude-code#38098](https://github.com/anthropics/claude-code/issues/38098) — until Anthropic fixes plugin loading in non-channel sessions.

<!-- TODO: Replace with a terminal recording. Recommended: vhs or asciinema. -->
<p align="center"><img src="demo.gif" alt="Terminal output showing orphaned processes being killed on session start" /></p>

## Install

**1. Copy the hook:**

```bash
curl -fsSL https://raw.githubusercontent.com/patrick-yip/claude-telegram-guard/main/kill-orphan-telegram.sh \
  -o ~/.claude/hooks/kill-orphan-telegram.sh
chmod +x ~/.claude/hooks/kill-orphan-telegram.sh
```

**2. Register in `~/.claude/settings.json`:**

```json
{
  "hooks": {
    "SessionStart": [
      {
        "matcher": "",
        "hooks": [
          {
            "type": "command",
            "command": "~/.claude/hooks/kill-orphan-telegram.sh"
          }
        ]
      }
    ]
  }
}
```

## Usage

No configuration needed. On each session start:

```
# Orphaned processes killed:
Notice: Killed 2 orphaned Telegram plugin process(es) from previous sessions.

# Multiple legit sessions — oldest killed:
Notice: Multiple Telegram sessions detected. Kept session PID 12345, killed 1 older process(es).

# Nothing to do (silent exit):
(no output)
```

## Why

Claude Code loads installed plugins in every session — even those started without `--channels`. This means:

```
Session A: claude --channels plugin:telegram   ← intended consumer
Session B: claude -c                           ← no channels flag, but still spawns bun
```

Both poll your bot token simultaneously. Telegram routes each message to one process at random, so ~50% of messages silently land in the wrong session.

This hook kills the stray processes on every session start.

## How It Works

1. Finds all `bun` processes matching `telegram`.
2. Traces each back to its parent Claude process.
3. Kills **orphans**: processes whose parent is dead or has no `--channels` flag.
4. If multiple legitimate sessions exist, keeps the newest by start time.

> Tested on macOS only. Uses BSD `ps` and `date -j` syntax.

## License

MIT © 2026 Patrick Yip

<!-- topics: claude-code, telegram, hook, workaround, session-management, macos, bash, plugin -->
