#!/bin/sh
# Wait for a QA run of the Fancy Pitch Correct runner to end.
# Usage: wait_run.sh <run-id> [stall_s=60]
# Exit 0: the run wrote "done".            -> read out/<run-id>/results.json
# Exit 2: the heartbeat is older than stall_s (a hang, or a window that blocks REAPER).
# Exit 3: no REAPER process is running (it crashed or was quit).
# Prints the last heartbeat line ("<unix time> <suite/name or phase>").
# Requires: pgrep, stat, date. See README.md for what to do on each exit.
[ $# -ge 1 ] || { sed -n '2,8p' "$0" >&2; exit 64; }
dir="$(cd "$(dirname "$0")" && pwd)/out/$1"
stall="${2:-60}"
started="$(date +%s)"
while :; do
  if [ -f "$dir/done" ]; then
    [ -f "$dir/heartbeat" ] && cat "$dir/heartbeat"
    exit 0
  fi
  if ! pgrep -x REAPER >/dev/null 2>&1; then
    [ -f "$dir/heartbeat" ] && cat "$dir/heartbeat"
    echo "wait_run.sh: no REAPER process" >&2
    exit 3
  fi
  now="$(date +%s)"
  if [ -f "$dir/heartbeat" ]; then
    beat="$(stat -f %m "$dir/heartbeat")"
  else
    beat="$started"   # the runner has not written one yet: count from when the wait began
  fi
  if [ $((now - beat)) -gt "$stall" ]; then
    if [ -f "$dir/heartbeat" ]; then cat "$dir/heartbeat"; else echo "wait_run.sh: no heartbeat was ever written in $dir" >&2; fi
    echo "wait_run.sh: heartbeat is $((now - beat)) s old (limit $stall s)" >&2
    exit 2
  fi
  sleep 1
done
