#!/usr/bin/env bash
# Run on your LOCAL Mac. Stops whichever remote-df container run-local.sh
# started (classic 'df' or steam 'df-steam'). Saves are untouched — they live
# on disk at DF_SAVES_DIR (default ./saves), not in the container.
set -euo pipefail

STOPPED=0
for NAME in df df-steam; do
  if container list -a --format json 2>/dev/null | grep -q "\"id\":\"$NAME\""; then
    echo "==> Stopping '$NAME'"
    container stop "$NAME" >/dev/null 2>&1 || true
    container rm "$NAME" >/dev/null 2>&1 || true
    STOPPED=1
  fi
done

if [ "$STOPPED" = 0 ]; then
  echo "No running remote-df container found."
fi
