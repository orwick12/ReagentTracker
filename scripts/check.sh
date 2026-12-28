#!/usr/bin/env bash
# The one definition of "done". The cloud stop hook and GitHub both run this file.
# It must work from a fresh Linux copy of the repo, with no .env and no real keys.
set -euo pipefail
cd "$(dirname "$0")/.."

# --- 1. Install what the check needs: LuaJIT, the only dependency ---
if ! command -v luajit >/dev/null; then
  if ! command -v apt-get >/dev/null; then
    echo "check: luajit is missing. Mac: brew install luajit" >&2
    exit 1
  fi
  sudo=""; [ "$(id -u)" = 0 ] || sudo="sudo"
  $sudo apt-get update -qq
  $sudo env DEBIAN_FRONTEND=noninteractive apt-get install -y -qq luajit make >/dev/null
fi

# --- 2. Run the gate (-k = keep going, so every failing part is reported) ---
make -k check
