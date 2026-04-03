#!/usr/bin/env bash
# SessionStart hook: enforce single active Telegram plugin session.
#
# Logic:
# 1. Find all bun processes running the Telegram plugin.
# 2. For each, trace back to its parent Claude process.
# 3. Classify as "legitimate" if parent is an alive claude process with --channels plugin:telegram.
# 4. If multiple legitimate sessions found, keep only the newest (by start time), kill the rest.
#    NOTE: Do NOT use PID for ordering — macOS PIDs cycle and a newer session can have a lower PID.
# 5. Kill all orphaned bun processes (parent dead or no --channels flag).

TELEGRAM_BUN_PIDS=$(pgrep -f "bun.*telegram" 2>/dev/null)

if [ -z "$TELEGRAM_BUN_PIDS" ]; then
  exit 0
fi

declare -a LEGITIMATE_CLAUDE_PIDS
declare -a ORPHAN_BUN_PIDS

for bun_pid in $TELEGRAM_BUN_PIDS; do
  # Get parent PID of the bun process
  parent_pid=$(ps -o ppid= -p "$bun_pid" 2>/dev/null | tr -d ' ')

  if [ -z "$parent_pid" ] || [ "$parent_pid" -le 1 ]; then
    ORPHAN_BUN_PIDS+=("$bun_pid")
    continue
  fi

  # Check if parent is an alive claude process with --channels plugin:telegram
  parent_cmd=$(ps -o command= -p "$parent_pid" 2>/dev/null)

  if echo "$parent_cmd" | grep -q "claude" && echo "$parent_cmd" | grep -q "\-\-channels.*plugin:telegram"; then
    LEGITIMATE_CLAUDE_PIDS+=("$parent_pid")
  else
    ORPHAN_BUN_PIDS+=("$bun_pid")
  fi
done

KILLED=0

# Kill all orphaned bun processes
for pid in "${ORPHAN_BUN_PIDS[@]}"; do
  kill "$pid" 2>/dev/null && KILLED=$((KILLED + 1))
done

# If multiple legitimate sessions, keep only the newest (by start time), kill the rest
if [ "${#LEGITIMATE_CLAUDE_PIDS[@]}" -gt 1 ]; then
  # Sort by process start time (Unix epoch) descending, keep first (newest)
  # ps -o lstart= returns human-readable time; use stat or etime as proxy via /proc not available on macOS
  # Use ps -o lstart= and convert to epoch with date
  NEWEST_PID=""
  NEWEST_EPOCH=0

  for claude_pid in "${LEGITIMATE_CLAUDE_PIDS[@]}"; do
    lstart=$(ps -o lstart= -p "$claude_pid" 2>/dev/null | sed 's/^ *//;s/ *$//')
    if [ -n "$lstart" ]; then
      epoch=$(date -j -f "%a %d %b %T %Y" "$lstart" "+%s" 2>/dev/null)
      if [ -n "$epoch" ] && [ "$epoch" -gt "$NEWEST_EPOCH" ]; then
        NEWEST_EPOCH=$epoch
        NEWEST_PID=$claude_pid
      fi
    fi
  done

  # Fallback to highest PID if date parsing fails
  if [ -z "$NEWEST_PID" ]; then
    NEWEST_PID=$(printf '%s\n' "${LEGITIMATE_CLAUDE_PIDS[@]}" | sort -rn | head -1)
  fi

  KEEP_PID="$NEWEST_PID"

  for claude_pid in "${LEGITIMATE_CLAUDE_PIDS[@]}"; do
    [ "$claude_pid" = "$KEEP_PID" ] && continue
    # Find and kill the bun child of this claude process
    for bun_pid in $TELEGRAM_BUN_PIDS; do
      parent_pid=$(ps -o ppid= -p "$bun_pid" 2>/dev/null | tr -d ' ')
      if [ "$parent_pid" = "$claude_pid" ]; then
        kill "$bun_pid" 2>/dev/null && KILLED=$((KILLED + 1))
      fi
    done
  done

  echo "Notice: Multiple Telegram sessions detected. Kept session PID $KEEP_PID, killed $KILLED older process(es)."
elif [ "$KILLED" -gt 0 ]; then
  echo "Notice: Killed $KILLED orphaned Telegram plugin process(es) from previous sessions."
fi
