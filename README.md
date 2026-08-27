# Dwarf Fortress in the Browser, on your Mac

Play [Dwarf Fortress](https://www.bay12games.com/dwarves/) (Classic or Steam) in
your browser, running locally on an Apple Silicon Mac via an
[Apple `container`](https://github.com/apple/container). 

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
- [Homebrew Pakcage Manager](https://brew.sh/) installed
- [Apple's `container` CLI](https://github.com/apple/container) installed —
  `brew install container` or the official `.pkg` from that repo's releases.

## Quickstart

```bash
./scripts/run-local.sh    # build + start; opens http://localhost:6080/ when ready
./scripts/stop-local.sh   # stop and remove the container (saves are untouched)
```

First run downloads and builds everything (DF, DFHack, a patched SDL2) —
expect several minutes. Re-runs are fast; `container build` caches layers, so
unless `DF_VERSION`/`DF_EDITION` changed it just replays the cache and
restarts.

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
`DF_VERSION=53_16 ./scripts/run-local.sh`.

| Variable                 | Default      | Description                     |
| ------------------------ | ------------ | -------------------------------- |
| `GEOM`                   | `1280x800`   | Display resolution               |
| `WEB_PORT`               | `6080`       | Browser port                     |
| `VNC_PORT`               | `5900`       | Raw VNC port                     |
| `DF_VERSION`             | `53_14`      | DF version                       |
| `DF_EDITION`             | `classic`    | `classic` or `steam`             |
| `DF_SAVES_DIR`           | `./saves`    | Where saves live on disk         |
| `DF_BACKUPS_DIR`         | `./backups`  | Where save backups live on disk  |
| `DF_AUTOPAUSE`           | `1`          | Pause DF when idle (`0` = off)   |
| `DF_CPUS`                | `2`          | Container CPU limit (whole number) |
| `DF_MEMORY`              | `4g`         | Container memory limit — see [Known limitations](#known-limitations) |
| `BACKUP_INTERVAL`        | `1800`       | Seconds between save backups (`0` disables) |
| `BACKUP_KEEP`            | `48`         | Number of backup tarballs to keep |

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
- **`DF_MEMORY` needs to be at least ~4g** (the default). Under that,
  dwarfort reliably `SIGABRT`s partway through the world-save/embark write —
  confirmed unrelated to CPU count, architecture, DFHack, file permissions,
  or the save-directory bind mount. If you still hit a crash specifically
  when creating a world, bump it further (e.g.
  `DF_MEMORY=6g ./scripts/run-local.sh`).

### Recovering from a crashed world-save

If dwarfort crashes mid-save, you'll see a leftover `saves/region1_tmp/`
directory and no "Continue playing" option on the title screen — the save
never got renamed from its temporary name because the process didn't exit
cleanly. It's safe to delete:

```bash
rm -rf saves/region1_tmp saves/current
```

then create the world again.

## Security

Single user over loopback: the VNC server has no password and no TLS, which
is fine bound to `127.0.0.1`. Do **not** expose the port publicly.

## License

Project scripts, Dockerfile, and config: [MIT](LICENSE). **Dwarf Fortress** is
© Tarn Adams / Bay 12 Games and is downloaded at build time, not included here.
