# Dwarf Fortress in the Browser, on your Mac

Play [Dwarf Fortress](https://www.bay12games.com/dwarves/) (Classic or Steam) in
your browser, running locally on an Apple Silicon Mac via an
[Apple container](https://github.com/apple/container). 

The DF binary is closed-source and amd64-only. The `container` runs the image
under Rosetta 2 translation (`--arch amd64`) rather than emulating a whole
x86 machine, so is reasonably fast. Nothing is exposed publicly; the container binds
to `127.0.0.1` only.

Based on http://github.com/Sessa93/remote-df for Linux

Alternatively consider using [GPTK-DwarfFortress-SteamEdition](http://github.com/L3G/GPTK-DwarfFortress-SteamEdition) if that better meets your needs.

| Classic                                             | Steam (Premium)                                 |
| --------------------------------------------------- | ----------------------------------------------- |
| ![Classic title](docs/screenshots/classic-1.png)    | ![Steam title](docs/screenshots/steam-1.png)    |
| ![Classic gameplay](docs/screenshots/classic-2.png) | ![Steam gameplay](docs/screenshots/steam-2.png) |

## Prerequisites

- An Apple Silicon Mac (M1 or later) Tahoe or newer. Intel Macs aren't supported by Apple's
  `container` tool.
- [Homebrew Package Manager](https://brew.sh/) installed
- [Apple's container CLI](https://github.com/apple/container) installed —
  `brew install container` or the official `.pkg` from that repo's releases.

## Install with Homebrew

```bash
brew install nateProjects/tap/mac-dwarf
mac-dwarf start     # build + start; opens http://localhost:6080/
mac-dwarf stop
```

Saves and backups are kept in `~/Library/Application Support/mac-dwarf`
(`mac-dwarf saves` prints the path). Other commands: `status`, `open`.
Homebrew installs Apple's `container` CLI as a dependency.

## Quickstart (from a checkout)

```bash
./scripts/run-local.sh    # build + start; opens http://localhost:6080/ when ready
./scripts/stop-local.sh   # stop and remove the container (saves are untouched)
```

First run downloads and builds everything (DF, DFHack, a patched SDL2) —
**it can take around 10 minutes**, since it all runs as amd64 under Rosetta.
After that it starts within seconds: `container build` caches layers, so
unless `DF_VERSION`/`DFHACK_VERSION`/`DF_EDITION` changed it just replays the
cache and restarts. (If Apple's `container` is upgraded its builder cache may
be reset, so expect one slow build again.)

`run-local.sh` always rebuilds and restarts the container from scratch — it
doesn't check whether one's already running. That means any *in-memory* game
state is lost each time you run it (a fresh title screen), though saved
games on disk are unaffected since they live in a bind-mounted directory, not
in the container itself.

The default memory is 4GB, see below for how to increase this.

### Steam edition

```bash
DF_EDITION=steam STEAM_USER=you STEAM_PASS=pw ./scripts/run-local.sh
# add STEAM_GUARD=CODE if you use 2FA
```

Credentials are passed straight through as build-time secrets (never written
to disk) and are never baked into the built image.

## Features

- Browser play over noVNC with audio (Ogg/Opus via Icecast at `/audio`).
- Saves on disk (`./saves`) + periodic backups (`./backups`); browse them at
  `/saves`, `/backups`, and view logs at `/logs`.
- Idle auto-pause: DF is paused when nobody's connected (`DF_AUTOPAUSE=0` to
  keep it running).
- Classic edition includes [DFHack](https://github.com/DFHack/dfhack).

## Configuration

Set as environment variables before the command, e.g.
`DF_VERSION=53_16 DFHACK_VERSION=53.16-r3 ./scripts/run-local.sh`.

| Variable                 | Default      | Description                     |
| ------------------------ | ------------ | -------------------------------- |
| `GEOM`                   | `1280x800`   | Display resolution               |
| `WEB_PORT`               | `6080`       | Browser port                     |
| `VNC_PORT`               | `5900`       | Raw VNC port                     |
| `DF_VERSION`             | `53_17`      | DF version                       |
| `DFHACK_VERSION`         | `53.17-r2`   | DFHack version (must match DF)   |
| `DF_EDITION`             | `classic`    | `classic` or `steam`             |
| `DF_SAVES_DIR`           | `./saves`    | Where saves live on disk         |
| `DF_BACKUPS_DIR`         | `./backups`  | Where save backups live on disk  |
| `DF_AUTOPAUSE`           | `1`          | Pause DF when idle (`0` = off)   |
| `DF_CPUS`                | `2`          | Container CPU limit (whole number) |
| `DF_MEMORY`              | `4g`         | Container memory limit — see [Known limitations](#known-limitations) |
| `BACKUP_INTERVAL`        | `1800`       | Seconds between save backups (`0` disables) |
| `BACKUP_KEEP`            | `48`         | Number of backup tarballs to keep |
| `SAVE_SYNC_INTERVAL`     | `30`         | Seconds between mirroring completed saves to `./saves` |

## How it works

- `container build --arch amd64` builds `docker/Dockerfile` targeting amd64,
  with BuildKit-style secrets for Steam credentials and an optional
  corporate-proxy CA (see below).
- `container run --arch amd64` starts it with port bindings on `127.0.0.1`
  only, and bind mounts for saves/backups.
- Saves persist on disk at `./saves` (or `DF_SAVES_DIR`).

### Corporate networks (TLS-inspecting proxies)

If your Mac is on a network that TLS-intercepts (common on corporate
laptops — a firewall/proxy re-signs HTTPS traffic under its own internal
root CA), the build's `curl` calls (downloading DF, DFHack, SDL2) will fail
with a certificate error, because the ephemeral Linux build VM doesn't trust
that CA the way macOS does.

`run-local.sh` works around this automatically: before building, it probes
the live TLS chain for the DF download host and extracts just its root CA to
a temp file *outside* this repo, then passes it as a BuildKit secret
(`host_ca`). The Dockerfile only *adds* this to curl's default trust store
for that one build — never replacing it, never written into an image layer —
so it's a safe no-op on a normal network and never ends up in the repo or in
a shared image. See the comments at the top of `scripts/run-local.sh` and
the `host_ca` note in `docker/Dockerfile` if you want the details.

## Known limitations

- **No `--restart` policy or healthcheck.** `container` (as of 1.2.0)
  doesn't support either yet. If the container process itself dies, re-run
  `run-local.sh`; dwarfort crashing *inside* the container still
  auto-restarts on its own (that part is unchanged — see `docker/start.sh`).
- **`--cpus` must be a whole number.** `container run -c` rejects fractional
  values; `run-local.sh` truncates `DF_CPUS` automatically if you set one.
- **The live save directory is not bind-mounted directly.** Earlier versions
  of this project mounted `./saves` straight onto DF's save directory, which
  caused a reliable crash back to the title screen right after embark:
  dwarfort writes some save files write-only (mode `0200`, e.g. the region
  snapshot during the world-save/embark write) and reopens them itself
  later — real Linux root bypasses that via DAC override, but on a
  host-bind-mounted (virtiofs) path the actual I/O is done by the
  unprivileged macOS account running `container`, and not even a file's own
  owner can read back a `0200` file without root. DF gets `EACCES` ("Error
  during region export: cannot copy file: Permission denied" in its
  `errorlog.txt`), `SIGABRT`s, and restarts fresh at the title screen —
  indistinguishable from a random crash. This is unrelated to `DF_MEMORY`
  (reproduced at 8g with <1GB actually in use).

  The fix: DF's save dir lives inside the container's own filesystem, and
  `docker/start.sh` mirrors completed save folders (anything not ending in
  `_tmp`) out to the host `./saves` bind mount every `SAVE_SYNC_INTERVAL`
  seconds (default 30) and right after dwarfort exits. Saves are imported
  back from `./saves` on container start, so they still survive
  `run-local.sh` rebuilds.

### Recovering from a stuck world-save

If dwarfort crashes mid-save now, the in-progress `region1_tmp/` stays
internal to the container (it's never synced to `./saves`), so the host
`saves/` dir should only ever contain complete, loadable forts. If a fort
still doesn't show a "Continue playing" option after a crash, clear the
stale internal temp dir directly:

```bash
container exec df rm -rf "/root/.local/share/Bay 12 Games/Dwarf Fortress/save/region1_tmp"
```

then create the world again.

## Security

Single user over loopback: the VNC server has no password and no TLS, which
is fine bound to `127.0.0.1`. Do **not** expose the port publicly.

## License

Project scripts, Dockerfile, and config: [MIT](LICENSE). **Dwarf Fortress** is
© Tarn Adams / Bay 12 Games and is downloaded at build time, not included here.
