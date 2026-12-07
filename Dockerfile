# Moonshine game-streaming server (https://github.com/hgaiser/moonshine) packaged for
# ZimaBoard 2 / ZimaOS (x86_64, Intel N150 iGPU) and any other x86_64 Docker host.
#
# Moonshine needs glibc >= 2.39 and a Mesa recent enough for Vulkan video encoding,
# so the image is based on Debian 13 (trixie).

FROM debian:trixie-slim

ARG MOONSHINE_VERSION=0.22.0
ARG DEBIAN_FRONTEND=noninteractive

LABEL org.opencontainers.image.title="Moonshine for ZimaOS" \
      org.opencontainers.image.description="Moonshine streaming server (Moonlight-compatible) in a container for ZimaBoard 2 / ZimaOS" \
      org.opencontainers.image.licenses="BSD-2-Clause" \
      org.opencontainers.image.version="${MOONSHINE_VERSION}"

# Runtime dependencies:
#  - Vulkan drivers (Intel ANV, AMD RADV, ...) + loader: Moonshine encodes with Vulkan Video
#  - bubblewrap: every streamed application runs in a bwrap sandbox
#  - dbus: a session bus for the streamed applications
#  - kmod: to load uinput/uhid/cuse from the host's /lib/modules when they are missing
#  - foot + firefox-esr + fonts: something to stream out of the box
RUN apt-get update \
 && apt-get install -y --no-install-recommends \
        ca-certificates curl \
        mesa-vulkan-drivers libvulkan1 libgl1-mesa-dri libgbm1 libegl1 \
        vulkan-tools \
        bubblewrap dbus-daemon dbus-session-bus-common kmod iproute2 procps tini \
        xwayland libwayland-client0 libxkbcommon0 libevdev2 libopus0 \
        foot firefox-esr \
        fonts-dejavu-core fonts-noto-color-emoji \
 && rm -rf /var/lib/apt/lists/*

# Install the official Moonshine .deb release, verified against the release's SHA256SUMS.
# The package's postinstall (modprobe/udevadm/apparmor) is harmless here: it ignores failures.
RUN set -eux; \
    base="https://github.com/hgaiser/moonshine/releases/download/v${MOONSHINE_VERSION}"; \
    deb="moonshine_${MOONSHINE_VERSION}-1_amd64.deb"; \
    cd /tmp; \
    curl -fsSLO "${base}/${deb}"; \
    curl -fsSLO "${base}/SHA256SUMS"; \
    grep " ${deb}\$" SHA256SUMS | sha256sum -c -; \
    apt-get update; \
    apt-get install -y --no-install-recommends "./${deb}"; \
    rm -rf /var/lib/apt/lists/* /tmp/*; \
    moonshine --version

# Moonshine runs as root in the container (it is privileged anyway); give root the groups that
# Moonshine's health check looks for.
RUN groupadd -f input && groupadd -f moonshine && usermod -aG input,moonshine root

COPY config/default-config.toml /usr/share/moonshine-docker/default-config.toml
COPY entrypoint.sh /usr/local/bin/entrypoint.sh
RUN chmod +x /usr/local/bin/entrypoint.sh

# /data is the persistent home: config, pairing state, certificates, app profiles.
ENV HOME=/data \
    XDG_CONFIG_HOME=/data/.config \
    XDG_DATA_HOME=/data/.local/share \
    XDG_RUNTIME_DIR=/run/user/0 \
    MOONSHINE_LOG=moonshine=info \
    # Intel ANV (Mesa 25.0) exposes its Vulkan Video queues only with these set.
    # Verified on an Arc A380: without them Moonshine finds no encoder.
    ANV_VIDEO_DECODE=1     ANV_VIDEO_ENCODE=1

VOLUME ["/data"]

# Informational only: the container is meant to run with host networking (mDNS discovery
# and the GameStream UDP ports need it).
#   TCP 47984 (HTTPS), 47989 (HTTP/pairing), 47990 (control panel), 48010 (RTSP)
#   UDP 47990 (browser stream), 47998-48000 (video/control/audio), 5353 (mDNS)
EXPOSE 47984/tcp 47989/tcp 47990/tcp 48010/tcp 47990/udp 47998-48000/udp

ENTRYPOINT ["/usr/bin/tini", "--", "/usr/local/bin/entrypoint.sh"]
