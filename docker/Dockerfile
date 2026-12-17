# Native amd64 image for Dwarf Fortress (Classic or Steam/premium).
#
# The DF engine (dwarfort) is a closed-source x86-64 ELF. This image runs it
# natively on amd64 Linux, renders through TigerVNC's Xvnc (software SDL2), and
# streams the display over noVNC. Build/run on an amd64 host.
#
# Editions:
#   classic (default) — free download from Bay12 Games
#   steam             — premium version via SteamCMD (requires valid purchase)
#     Build with:
#       echo "myuser" > /tmp/steam_user && echo "mypass" > /tmp/steam_pass
#       docker build --build-arg DF_EDITION=steam \
#         --secret id=steam_user,src=/tmp/steam_user \
#         --secret id=steam_pass,src=/tmp/steam_pass ...
#
# host_ca (optional, any edition): an extra CA cert to ADD (not replace) to
# curl's trust store for the downloads below, for networks that TLS-intercept
# (corporate proxies) — the build environment doesn't inherit the host's
# trust store. A no-op when omitted or empty. Passed as a build secret, so
# it's used only in-process for each curl call and never written into an
# image layer: --secret id=host_ca,src=/path/to/ca-bundle.pem

# --- stage 1: build SDL2 with XInput2 compiled out -------------------------
# DF's SDL2 reads the mouse via XInput2 *raw* events, which VNC-injected input
# does not produce — so the cursor never registers and clicks/keys are ignored
# (libsdl-org/SDL#8827, ocornut/imgui#7217). There is no runtime switch for
# this, so we build SDL2 with SDL_X11_XINPUT=OFF: it then uses core X input,
# which VNC input DOES generate. DF loads it via LD_LIBRARY_PATH=/opt/df.
FROM debian:bookworm-slim AS sdlbuild
ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update && apt-get install -y --no-install-recommends \
      build-essential cmake ca-certificates curl pkg-config \
      libx11-dev libxext-dev libxcursor-dev libxrandr-dev libxfixes-dev \
      libxi-dev libxss-dev libxkbcommon-dev libgl1-mesa-dev \
    && rm -rf /var/lib/apt/lists/*
ARG SDL2_VER=2.32.10
# host_ca (optional secret, see scripts/run-local.sh): see the note above.
RUN --mount=type=secret,id=host_ca \
    CAFILE=/etc/ssl/certs/ca-certificates.crt; \
    [ -s /run/secrets/host_ca ] && { CAFILE=/tmp/rdf-ca.pem; cat /etc/ssl/certs/ca-certificates.crt /run/secrets/host_ca > $CAFILE; }; \
    curl -fsSL --cacert "$CAFILE" "https://github.com/libsdl-org/SDL/releases/download/release-${SDL2_VER}/SDL2-${SDL2_VER}.tar.gz" -o /tmp/sdl.tgz \
    && tar -xzf /tmp/sdl.tgz -C /tmp \
    && cmake -S "/tmp/SDL2-${SDL2_VER}" -B /tmp/b -DCMAKE_BUILD_TYPE=Release \
         -DSDL_X11_XINPUT=OFF -DSDL_SHARED=ON -DSDL_STATIC=OFF -DSDL_TEST=OFF \
    && cmake --build /tmp/b -j"$(nproc)" \
    && cmake --install /tmp/b --prefix /sdl \
    && cp -L /sdl/lib/libSDL2-2.0.so.0 /sdl/libSDL2-2.0.so.0

# --- stage 2: runtime ------------------------------------------------------
FROM debian:bookworm-slim

ENV DEBIAN_FRONTEND=noninteractive
# Preseed icecast2 so its postinst doesn't open an interactive debconf prompt.
RUN echo "icecast2 icecast2/icecast-setup boolean false" | debconf-set-selections
RUN apt-get update && apt-get install -y --no-install-recommends \
      libsdl2-2.0-0 libsdl2-image-2.0-0 \
      libgl1 libglu1-mesa libgl1-mesa-dri \
      tigervnc-standalone-server tigervnc-common x11-utils x11-apps \
      websockify novnc nginx \
      procps iproute2 imagemagick \
      curl ca-certificates bzip2 \
      pulseaudio ffmpeg icecast2 \
    && rm -rf /var/lib/apt/lists/*

# A tiny window manager so the SDL window gets input focus (keyboard) and is
# maximized to fill the screen. xdotool is for scripted demos/tests.
RUN apt-get update && apt-get install -y --no-install-recommends \
      matchbox-window-manager xdotool \
    && rm -rf /var/lib/apt/lists/*

# Game files — classic from Bay12, or steam via SteamCMD.
ARG DF_EDITION=classic
ARG DF_VERSION=53_17
ARG DF_URL=https://www.bay12games.com/dwarves/df_${DF_VERSION}_linux.tar.bz2

# Classic edition: download from Bay12. host_ca: see the SDL2 curl above.
RUN --mount=type=secret,id=host_ca \
    if [ "$DF_EDITION" = "classic" ]; then \
      CAFILE=/etc/ssl/certs/ca-certificates.crt; \
      [ -s /run/secrets/host_ca ] && { CAFILE=/tmp/rdf-ca.pem; cat /etc/ssl/certs/ca-certificates.crt /run/secrets/host_ca > $CAFILE; }; \
      mkdir -p /opt/df && \
      curl -fsSL --cacert "$CAFILE" "$DF_URL" -o /tmp/df.tar.bz2 && \
      tar -xjf /tmp/df.tar.bz2 -C /opt/df && \
      rm /tmp/df.tar.bz2; \
    fi

# Steam edition: download via SteamCMD (requires build secrets).
# If Steam Guard (2FA) is enabled, also pass the steam_guard secret.
RUN --mount=type=secret,id=steam_user \
    --mount=type=secret,id=steam_pass \
    --mount=type=secret,id=steam_guard \
    --mount=type=secret,id=host_ca \
    if [ "$DF_EDITION" = "steam" ]; then \
      set -e && mkdir -p /opt/df && \
      CAFILE=/etc/ssl/certs/ca-certificates.crt; \
      [ -s /run/secrets/host_ca ] && { CAFILE=/tmp/rdf-ca.pem; cat /etc/ssl/certs/ca-certificates.crt /run/secrets/host_ca > $CAFILE; }; \
      dpkg --add-architecture i386 && \
      apt-get update && \
      apt-get install -y --no-install-recommends lib32gcc-s1 && \
      mkdir -p /tmp/steamcmd /root && \
      curl -fsSL --cacert "$CAFILE" "https://steamcdn-a.akamaihd.net/client/installer/steamcmd_linux.tar.gz" \
        | tar -xz -C /tmp/steamcmd && \
      GUARD_ARG="" && \
      if [ -f /run/secrets/steam_guard ] && [ -s /run/secrets/steam_guard ]; then \
        GUARD_ARG="+set_steam_guard_code $(cat /run/secrets/steam_guard)"; \
      fi && \
      HOME=/root /tmp/steamcmd/steamcmd.sh \
        +@sSteamCmdForcePlatformType linux \
        +force_install_dir /opt/df \
        $GUARD_ARG \
        +login "$(cat /run/secrets/steam_user)" "$(cat /run/secrets/steam_pass)" \
        +app_update 975370 validate \
        +quit && \
      rm -rf /tmp/steamcmd /var/lib/apt/lists/*; \
    fi

# Validate we got the game binary.
RUN if [ ! -f /opt/df/dwarfort ]; then \
      echo "ERROR: /opt/df/dwarfort not found. Check DF_EDITION=$DF_EDITION" >&2; \
      exit 1; \
    fi
# DFHack — mod framework for Dwarf Fortress (classic edition only).
# Extracted over the DF directory; provides the ./dfhack launcher script.
ARG DFHACK_VERSION=53.17-r2
RUN --mount=type=secret,id=host_ca \
    if [ "$DF_EDITION" = "classic" ]; then \
      CAFILE=/etc/ssl/certs/ca-certificates.crt; \
      [ -s /run/secrets/host_ca ] && { CAFILE=/tmp/rdf-ca.pem; cat /etc/ssl/certs/ca-certificates.crt /run/secrets/host_ca > $CAFILE; }; \
      curl -fsSL --cacert "$CAFILE" "https://github.com/DFHack/dfhack/releases/download/${DFHACK_VERSION}/dfhack-${DFHACK_VERSION}-Linux-64bit.tar.bz2" \
        -o /tmp/dfhack.tar.bz2 && \
      tar -xjf /tmp/dfhack.tar.bz2 -C /opt/df && \
      rm /tmp/dfhack.tar.bz2; \
    fi
LABEL df.version="${DF_VERSION}" df.edition="${DF_EDITION}" dfhack.version="${DFHACK_VERSION}"

# Store edition so start.sh knows how to launch the game.
RUN echo "$DF_EDITION" > /opt/df/.edition

# Override the bundled/system SDL2 with our XInput2-free build (see stage 1).
# DF loads this first via LD_LIBRARY_PATH=/opt/df; ABI-compatible with the
# apt libSDL2_image it links against.
COPY --from=sdlbuild /sdl/libSDL2-2.0.so.0 /opt/df/libSDL2-2.0.so.0

# Runtime config. The engine reads overrides from prefs/init.txt, but we also
# patch the shipped defaults so the settings apply no matter which file wins.
#   PRINT_MODE:2D  -> software-capable SDL2 renderer (no real GPU needed)
#   SOUND:YES      -> audio via PulseAudio virtual sink, streamed over HTTP
#   WINDOWED:YES   -> fixed window, maximized by the WM to fill the screen
RUN mkdir -p /opt/df/prefs && \
    sed -i \
      -e 's/\[PRINT_MODE:[^]]*\]/[PRINT_MODE:2D]/' \
      -e 's/\[SOUND:[^]]*\]/[SOUND:YES]/' \
      -e 's/\[WINDOWED:[^]]*\]/[WINDOWED:YES]/' \
      /opt/df/data/init/init_default.txt && \
    printf '[PRINT_MODE:2D]\n[SOUND:YES]\n[WINDOWED:YES]\n[FPS_CAP:30]\n[G_FPS_CAP:20]\n[VOLUME:200]\n' \
      > /opt/df/prefs/init.txt

COPY docker/start.sh /usr/local/bin/start.sh
RUN chmod +x /usr/local/bin/start.sh

# Icecast: audio fan-out server (see start.sh + docker/icecast.xml).
COPY docker/icecast.xml /etc/icecast2/icecast.xml

# nginx: unified reverse proxy serving noVNC + WebSocket + audio + saves/logs
# under port 6080. Run workers as root so they can read the saves dir (under
# /root) and the log dir for the /saves and /logs browse endpoints. Safe here:
# the port is loopback-only and reached over an SSH tunnel by a single user.
COPY docker/nginx.conf /etc/nginx/conf.d/df.conf
RUN rm -f /etc/nginx/sites-enabled/default \
    && sed -i 's/^user .*/user root;/' /etc/nginx/nginx.conf
RUN mkdir -p /opt/novnc-custom
COPY docker/index.html /opt/novnc-custom/index.html

EXPOSE 5900 6080
ENV DISPLAY=:99 \
    TERM=xterm \
    SDL_VIDEODRIVER=x11 \
    SDL_AUDIODRIVER=pulse \
    SDL_RENDER_DRIVER=software \
    LD_LIBRARY_PATH=/opt/df
ENTRYPOINT ["/usr/local/bin/start.sh"]
