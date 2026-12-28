#!/usr/bin/env bash
# Runs when Claude tries to finish. Cloud sessions only; on your Mac it does nothing.
# Check passes -> Claude may stop. Check fails -> Claude is sent back, up to 3 times.
#
# It answers with JSON instead of "exit 2" on purpose: Claude Code can ignore an
# exit 2 whose error text contains "No such file", which failing tests often print.

[ "${CLAUDE_CODE_REMOTE:-}" = "true" ] || exit 0

root="${CLAUDE_PROJECT_DIR:-$PWD}"
key=$(printf '%s' "$root" | cksum | cut -d' ' -f1)
tries_file="${TMPDIR:-/tmp}/claude-check-$key.tries"
log="${TMPDIR:-/tmp}/claude-check-$key.log"
max=3

if ( cd "$root" && bash scripts/check.sh ) >"$log" 2>&1; then
  rm -f "$tries_file"
  exit 0
fi

tries=$(( $(cat "$tries_file" 2>/dev/null || echo 0) + 1 ))
echo "$tries" >"$tries_file"
[ "$tries" -gt "$max" ] && rm -f "$tries_file"

# Windows can have a fake python3 that only opens the Store, so try each one for real.
PY=""
for p in python3 python py; do
  if "$p" -c "import json" >/dev/null 2>&1; then PY=$p; break; fi
done
if [ -z "$PY" ]; then  # can't build the JSON answer; fall back to exit 2 (stderr goes to Claude)
  [ "$tries" -gt "$max" ] && { echo "scripts/check.sh still fails after $max tries. This work is NOT done. Log: $log" >&2; exit 0; }
  echo "scripts/check.sh failed (try $tries of $max). No Python found to show the log here; read $log" >&2
  exit 2
fi

"$PY" - "$tries" "$max" "$log" <<'PY'
import json, sys
tries, limit, log = int(sys.argv[1]), int(sys.argv[2]), sys.argv[3]
tail = open(log, errors="replace").read()
if len(tail) > 7000:  # keep the start and the end; the full log stays on disk
    tail = tail[:3500] + f"\n\n... middle cut, full log: {log} ...\n\n" + tail[-3500:]
if tries > limit:
    print(json.dumps({"systemMessage":
        f"scripts/check.sh still fails after {limit} tries. This work is NOT done."}))
else:
    print(json.dumps({"decision": "block", "reason":
        f"scripts/check.sh failed (try {tries} of {limit}). Fix every failure below, and the cause, not the check.\n\n{tail}"}))
PY
