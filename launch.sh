#!/usr/bin/env bash
# SPDX-License-Identifier: AGPL-3.0-or-later
# deps: chromium, python3 (http.server), index.html
# Bench launcher: serves the probe console on :8093 and opens a dedicated Chromium
# profile with Web Bluetooth enabled. --remote-debugging-port lets tooling attach
# (e.g. to read live samples out of the page) — local-only, port 9222.
set -euo pipefail
cd "$(dirname "$0")"

if ! curl -sf -o /dev/null http://127.0.0.1:8093/; then
  python3 -m http.server 8093 --bind 127.0.0.1 >/dev/null 2>&1 &
  echo "serving soilprobe/ on http://localhost:8093 (pid $!)"
fi

exec chromium \
  --enable-features=WebBluetooth \
  --user-data-dir="${XDG_CACHE_HOME:-$HOME/.cache}/soilprobe-chromium" \
  --remote-debugging-port=9222 \
  --no-first-run \
  http://localhost:8093
