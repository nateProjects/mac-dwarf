#!/usr/bin/env bash
# Run on your LOCAL Mac (Apple Silicon). Builds and starts remote-df directly
# on this machine using Apple's native `container` CLI (github.com/apple/container)
# instead of Docker + a remote x86-64 host. The DF binary is amd64-only; the
# container CLI runs it under Rosetta translation (`--arch amd64`), and Apple
# froze `container build`'s secret handling on BuildKit's syntax, so the same
# Dockerfile used for remote deploys works here unchanged.
#
#   ./scripts/run-local.sh                                        # classic
#   DF_EDITION=steam STEAM_USER=x STEAM_PASS=y ./scripts/run-local.sh
#   DF_EDITION=steam STEAM_USER=x STEAM_PASS=y STEAM_GUARD=ABC123 ./scripts/run-local.sh
#
# Overrides (env or .env-style export before running): DF_VERSION, DFHACK_VERSION, GEOM,
# WEB_PORT, VNC_PORT, DF_SAVES_DIR, DF_BACKUPS_DIR, DF_CPUS, DF_MEMORY,
# BACKUP_INTERVAL, BACKUP_KEEP, DF_AUTOPAUSE.
#
# Differences from the remote/docker-compose setup:
#   - No --restart policy or healthcheck: `container` (as of 1.2.0) doesn't
#     support either. If the container itself dies you need to re-run this
#     script; dwarfort crashing inside it still auto-restarts (see start.sh).
#   - Steam credentials are passed straight through as build secrets (never
#     written to disk), unlike scripts/deploy.sh which stages secret files.
#   - --cpus must be a whole number (`container` rejects "2.0"), unlike
#     Docker Compose's fractional cpus; DF_CPUS is truncated if needed.
#   - DF_MEMORY defaults to 4g here (docker-compose.yml still defaults to
#     3g). NOTE: the SIGABRT-during-embark crash previously blamed on this
#     was actually a host-bind-mount permissions bug, not memory — see the
#     comment above SAVE_DIR in docker/start.sh. DF_MEMORY is still a real
#     resource knob, just not what fixes that crash.
set -euo pipefail

if ! command -v container >/dev/null 2>&1; then
  echo "error: the 'container' CLI is not installed. See https://github.com/apple/container" >&2
  exit 1
fi

if ! container system status >/dev/null 2>&1; then
  echo "==> Starting container services"
  container system start
fi

HERE="$(cd "$(dirname "$0")/.." && pwd)"
DF_VERSION="${DF_VERSION:-53_17}"
# DFHack is version-locked to DF: override both together (e.g. 53_16 + 53.16-r3).
DFHACK_VERSION="${DFHACK_VERSION:-53.17-r2}"
DF_EDITION="${DF_EDITION:-classic}"
SAVES_DIR="${DF_SAVES_DIR:-$HERE/saves}"
BACKUPS_DIR="${DF_BACKUPS_DIR:-$HERE/backups}"
mkdir -p "$SAVES_DIR" "$BACKUPS_DIR"

# On networks that TLS-intercept (corporate proxies), the build VM's curl
# won't trust the intercepting root the way macOS does, so DF/DFHack/SDL2
# downloads fail. Probe the actual TLS chain for the DF download host and
# capture just its root CA to a temp file OUTSIDE the repo; the Dockerfile
# only *adds* it to curl's default trust store for that build (never
# replacing it, never written into an image layer), so this is a no-op
# when there's no interception and safe to share with anyone — it never
# touches the repo and the root captured is specific to this network, not
# a secret.
HOST_CA_FILE="$(mktemp -t remote-df-host-ca)"
trap 'rm -f "$HOST_CA_FILE"' EXIT
echo | openssl s_client -connect www.bay12games.com:443 -servername www.bay12games.com -showcerts 2>/dev/null \
  | awk '/-----BEGIN CERTIFICATE-----/{buf=""; incert=1} incert{buf=buf $0 "\n"} /-----END CERTIFICATE-----/{incert=0; last=buf} END{if (last != "") printf "%s", last}' \
  > "$HOST_CA_FILE"

BUILD_ARGS=(--build-arg "DF_VERSION=$DF_VERSION" --build-arg "DFHACK_VERSION=$DFHACK_VERSION" --build-arg "DF_EDITION=$DF_EDITION" --secret "id=host_ca,src=$HOST_CA_FILE")
if [ "$DF_EDITION" = "steam" ]; then
  : "${STEAM_USER:?Set STEAM_USER}"
  : "${STEAM_PASS:?Set STEAM_PASS}"
  export STEAM_USER STEAM_PASS STEAM_GUARD="${STEAM_GUARD:-}"
  BUILD_ARGS+=(
    --secret "id=steam_user,env=STEAM_USER"
    --secret "id=steam_pass,env=STEAM_PASS"
    --secret "id=steam_guard,env=STEAM_GUARD"
  )
  NAME="df-steam"
  IMAGE="remote-df:df-${DF_VERSION}-steam"
else
  NAME="df"
  IMAGE="${IMAGE:-remote-df:df-${DF_VERSION}}"
fi

echo "==> Building '$IMAGE' for linux/amd64 (Rosetta) — this downloads DF at build time"
container build --arch amd64 \
  -f "$HERE/docker/Dockerfile" \
  -t "$IMAGE" \
  "${BUILD_ARGS[@]}" \
  "$HERE"

if container list -a --format json 2>/dev/null | grep -q "\"id\":\"$NAME\""; then
  echo "==> Removing existing '$NAME' container"
  container stop "$NAME" >/dev/null 2>&1 || true
  container rm "$NAME" >/dev/null 2>&1 || true
fi

# `container run -c` wants a whole number, unlike Docker Compose's fractional
# cpus (e.g. "2.0") — truncate to an integer.
CPUS="${DF_CPUS:-2}"
CPUS="${CPUS%%.*}"

echo "==> Starting '$NAME'"
container run -d --arch amd64 --name "$NAME" \
  -p "127.0.0.1:${WEB_PORT:-6080}:6080" \
  -p "127.0.0.1:${VNC_PORT:-5900}:5900" \
  -v "${SAVES_DIR}:/saves-host" \
  -v "${BACKUPS_DIR}:/backups" \
  -e "GEOM=${GEOM:-1280x800}" \
  -e "BACKUP_INTERVAL=${BACKUP_INTERVAL:-1800}" \
  -e "BACKUP_KEEP=${BACKUP_KEEP:-48}" \
  -e "DF_AUTOPAUSE=${DF_AUTOPAUSE:-1}" \
  -c "$CPUS" \
  -m "${DF_MEMORY:-4g}" \
  "$IMAGE"

URL="http://localhost:${WEB_PORT:-6080}/"
echo "==> Done. Saves persist on disk at $SAVES_DIR"
echo "    Opening $URL"
( command -v open >/dev/null && open "$URL" ) || echo "    Open this URL: $URL"
