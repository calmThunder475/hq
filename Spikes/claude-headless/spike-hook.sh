#!/usr/bin/env bash
# Spike-only hook. Logs each payload to $SPIKE_OUT/hooks/, then decides by the mode in $SPIKE_OUT/mode:
#   allow-bash  allow Bash, defer everything else to the CLI's own rules
#   deny-all    deny every PreToolUse
#   hold:<sec>  sleep, then deny with the approval-pending reason (deny-and-end test)
# Never used by HQ itself; hq-hook replaces it in M3.
set -uo pipefail
OUT="${SPIKE_OUT:?}"; mkdir -p "$OUT/hooks"
payload="$(cat)"
event="$(printf '%s' "$payload" | plutil -extract hook_event_name raw -o - - 2>/dev/null || echo unknown)"
n="$(ls "$OUT/hooks" | wc -l | tr -d ' ')"
printf '%s\n' "$payload" > "$OUT/hooks/$(printf '%03d' "$n")-$event.json"
[ "$event" = "SessionStart" ] && { date +%s > "$OUT/handshake"; echo '{}'; exit 0; }
[ "$event" != "PreToolUse" ] && { echo '{}'; exit 0; }
tool="$(printf '%s' "$payload" | plutil -extract tool_name raw -o - - 2>/dev/null)"
mode="$(cat "$OUT/mode" 2>/dev/null || echo deny-all)"
decide() { printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"%s","permissionDecisionReason":"%s"}}\n' "$1" "$2"; }
case "$mode" in
  gstack)
    if [ "$tool" = "Bash" ]; then
      printf '%s' "$payload" | plutil -extract tool_input.command raw -o - - >> "$OUT/bash.log"; printf '\n\0\n' >> "$OUT/bash.log"
      decide allow "spike: logged"
    elif [ "$tool" = "AskUserQuestion" ]; then
      mkdir -p "$OUT/questions"; printf '%s\n' "$payload" > "$OUT/questions/$(printf '%03d' "$n").json"
      decide deny "Question sent to the owner. End your turn."
    else echo '{}'; fi ;;
  allow-bash) if [ "$tool" = "Bash" ]; then decide allow "spike: allowed"; else echo '{}'; fi ;;
  hold:*) sleep "${mode#hold:}"; echo "$tool" >> "$OUT/held"; decide deny "Waiting for owner approval. Stop and end your turn now." ;;
  *) decide deny "spike: denied" ;;
esac
