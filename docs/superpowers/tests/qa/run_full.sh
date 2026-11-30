#!/bin/sh
# One full QA run (layers 1, 2, 3, 5 and the crash paths) from a freshly built QA project, unattended.
# Usage: run_full.sh <tag>        e.g. run_full.sh full1
# Each step is its own runner start (open -a REAPER <runner>: no MCP bridge needed). A run that ends early
# (aborted: fatal window, guard) is started again from its resume_from; a run whose heartbeat stalls (the script
# crashed and took the runner with it) has its windows captured and swept, then goes on from the case after the
# one that was running. Writes out/<tag>.statuses (one "suite/name status" line per case) and out/<tag>.log.
# The terminal cases (suites/90_terminal.lua) need the runner's action started twice: they are run by hand.
# Requires: python3, osascript, the reaper-screenshot scripts. REAPER must stay the front application.
set -u
[ $# -eq 1 ] || { sed -n '2,9p' "$0" >&2; exit 64; }
TAG="$1"
QA="$(cd "$(dirname "$0")" && pwd)"
S="$(cd "$QA/../../../.." && pwd)/.agents/skills/reaper-screenshot/scripts"
OUT="$QA/out"
LOG="$OUT/$TAG.log"
mkdir -p "$OUT"
# a tag used before would mix its old run folders and statuses with this run's: refused
[ -e "$OUT/$TAG.statuses" ] && { echo "run_full.sh: tag $TAG was used before ($OUT/$TAG.statuses): pick another" >&2; exit 65; }
: > "$LOG"
: > "$OUT/$TAG.statuses"
log() { echo "$(date '+%H:%M:%S') $*" | tee -a "$LOG"; }

# start <run-id> <request json> -> waits; prints the exit of wait_run.sh
start() {
  id="$1"; req="$2"
  printf '%s\n' "$req" > "$OUT/request.json"
  "$S/sweep.sh" --list-only >> "$LOG" 2>&1 || { log "strays before $id:"; capture_strays "$id-before"; "$S/sweep.sh" >> "$LOG" 2>&1; }
  osascript -e 'tell application "REAPER" to activate'
  sleep 1
  open -a REAPER "$QA/pitch_correct_qa_runner.lua"
  "$QA/wait_run.sh" "$id" 240 >> "$LOG" 2>&1
  echo $?
}

capture_strays() {
  mkdir -p "$OUT/$TAG-windows"
  screencapture -x "$OUT/$TAG-windows/$1.png"
  "$S/capture.sh" --list >> "$LOG" 2>&1
}

# py <run-id> <field>: a field of results.json ("" when absent)
py() {
  python3 - "$OUT/$1/results.json" "$2" <<'EOF'
import json, sys
try:
    r = json.loads(open(sys.argv[1], "rb").read().decode("utf-8", "replace"))
except Exception:
    print(""); sys.exit(0)
v = r.get(sys.argv[2])
print("" if v is None else v)
EOF
}

collect() {
  python3 - "$OUT/$1/results.json" >> "$OUT/$TAG.statuses" <<'EOF'
import json, sys
try:
    r = json.loads(open(sys.argv[1], "rb").read().decode("utf-8", "replace"))
except Exception:
    sys.exit(0)
for c in r.get("cases", []):
    if c.get("status") != "running":
        print(f"{c['suite']}/{c['name']} {c['status']}")
EOF
}

# the case running when a run stalled, and the case after it in registration order (from the stalled results)
next_after_stall() {
  python3 - "$OUT/$1/heartbeat" <<'EOF'
import sys
line = open(sys.argv[1]).read().split(" ", 1)
print(line[1].strip() if len(line) > 1 else "")
EOF
}

# seq <base-id> <suites json> [from]: runs the suites to their end, resuming after aborts and stalls
seq_run() {
  base="$1"; suites="$2"; from="${3:-}"; after=""; n=1
  while :; do
    id="$TAG-$base-$n"
    if [ -n "$after" ]; then req="{\"run_id\":\"$id\",\"suites\":$suites,\"after\":\"$after\",\"seed\":1}"
    elif [ -n "$from" ]; then req="{\"run_id\":\"$id\",\"suites\":$suites,\"from\":\"$from\",\"seed\":1}"
    else req="{\"run_id\":\"$id\",\"suites\":$suites,\"seed\":1}"; fi
    log "start $id from=${from:-} after=${after:-}"
    rc=$(start "$id" "$req")
    collect "$id"
    if [ "$rc" = "0" ]; then
      refused=$(py "$id" refused); resume=$(py "$id" resume_from)
      [ -n "$refused" ] && { log "$id refused: $refused"; return 1; }
      if [ -n "$resume" ]; then log "$id aborted: $(py "$id" aborted); resume at $resume"; from="$resume"; after=""; n=$((n+1)); continue; fi
      log "$id done"; return 0
    fi
    running=$(next_after_stall "$id")
    log "$id stalled or REAPER gone (exit $rc) during: $running"
    case "$running" in */*) echo "$running stall" >> "$OUT/$TAG.statuses" ;; esac
    capture_strays "$id"
    "$S/sweep.sh" >> "$LOG" 2>&1
    if ! pgrep -x REAPER >/dev/null; then
      log "REAPER is gone: relaunching on the QA project"
      open -a REAPER "$HOME/Documents/Reaper/Projects/Pitch Detection Analysis/Pitch Detection Analysis.RPP"
      sleep 15; "$S/sweep.sh" >> "$LOG" 2>&1
    fi
    # go on with the case after the one that stalled. A stall while finishing: the run had ended (an abort after a
    # fatal window leaves resume_from) or was done
    case "$running" in
      */*) from=""; after="$running" ;;
      *)
        resume=$(py "$id" resume_from)
        if [ -n "$resume" ]; then log "$id ended while $running; resume at $resume"; from="$resume"; after=""
        else log "$id ended while $running: done"; return 0; fi ;;
    esac
    n=$((n+1))
    [ $n -gt 12 ] && { log "too many restarts"; return 1; }
  done
}

log "full run $TAG"
rc=$(start "$TAG-build" "{\"run_id\":\"$TAG-build\",\"mode\":\"build\"}")
log "build: exit $rc, built=$(py "$TAG-build" built) refused=$(py "$TAG-build" refused)"
seq_run main '["smoke","analyze","note_edits","key_scale","clear_sync","audio_truth","edge_load","random"]'
seq_run crash '["crash_paths"]'
# the settings are restored by the next start after a crash: one last short run makes sure
seq_run settle '["smoke"]' "smoke/ext_snapshot_roundtrip"
log "full run $TAG finished"
sort -u "$OUT/$TAG.statuses" -o "$OUT/$TAG.statuses"
