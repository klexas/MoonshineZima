#!/bin/bash
# Container entrypoint for Moonshine on ZimaOS / ZimaBoard 2.
#
# 1. Loads the kernel modules Moonshine needs (uinput, uhid, cuse) when the host's
#    /lib/modules is mounted and they are not loaded yet.
# 2. Seeds /data/.config/moonshine/config.toml on first start.
# 3. Starts a D-Bus session bus for the streamed applications.
# 4. Runs Moonshine (it logs its own health check report on start).
set -euo pipefail

log() { echo "[moonshine-docker] $*" >&2; }

CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/moonshine"
CONFIG_FILE="${MOONSHINE_CONFIG:-$CONFIG_DIR/config.toml}"

# --- 1. Kernel modules --------------------------------------------------------
for mod in uinput uhid cuse; do
	if [ -d "/sys/module/$mod" ]; then
		continue
	fi
	if modprobe "$mod" 2>/dev/null; then
		log "Loaded kernel module $mod."
	else
		log "WARNING: kernel module $mod is not loaded and could not be loaded."
		log "         Mount /lib/modules (read-only) or run 'sudo modprobe $mod' on the host."
	fi
done

# Keyboard, mouse and touch go straight into Moonshine's compositor and need none of these.
[ -e /dev/uinput ] || log "WARNING: /dev/uinput is missing: Xbox/Switch-type gamepads cannot be created (PlayStation-type pads use /dev/uhid)."
[ -e /dev/uhid ] || log "WARNING: /dev/uhid is missing: PlayStation-type gamepads cannot be created."
[ -e /dev/cuse ] || log "NOTE: /dev/cuse is missing: Steam Input's virtual devices inside the sandbox are unavailable."

if ! ls /dev/dri/renderD* >/dev/null 2>&1; then
	log "ERROR: no GPU render node in /dev/dri. Moonshine needs the GPU for encoding."
	log "       Pass /dev to the container (see docker-compose.yml)."
fi
if [ -n "${MOONSHINE_RENDER_NODE:-}" ] && [ ! -e "$MOONSHINE_RENDER_NODE" ]; then
	log "ERROR: MOONSHINE_RENDER_NODE=$MOONSHINE_RENDER_NODE does not exist. Available:"
	ls -l /dev/dri/by-path/ >&2 || true
fi

# --- 2. Configuration ---------------------------------------------------------
mkdir -p "$CONFIG_DIR" "$XDG_DATA_HOME"

if [ ! -f "$CONFIG_FILE" ]; then
	name="${MOONSHINE_NAME:-ZimaBoard}"
	# Comma separated CIDRs -> TOML array.
	networks="${MOONSHINE_ALLOWED_NETWORKS:-127.0.0.1/32,::1/128,10.0.0.0/8,172.16.0.0/12,192.168.0.0/16,100.64.0.0/10}"
	toml_networks="[$(echo "$networks" | tr -d ' ' | sed 's/[^,][^,]*/"&"/g; s/,/, /g')]"
	log "Creating $CONFIG_FILE (name: $name, control panel open to: $networks)."
	sed -e "s|__MOONSHINE_NAME__|${name//|/}|" \
	    -e "s|__MOONSHINE_ALLOWED_NETWORKS__|${toml_networks}|" \
	    /usr/share/moonshine-docker/default-config.toml >"$CONFIG_FILE"
fi

# --- 3. Runtime dir and D-Bus session bus -------------------------------------
mkdir -p "$XDG_RUNTIME_DIR"
chmod 0700 "$XDG_RUNTIME_DIR"
rm -f "$XDG_RUNTIME_DIR/bus"

mkdir -p /run/dbus
dbus-daemon --session --address="unix:path=$XDG_RUNTIME_DIR/bus" --nofork --nopidfile &
export DBUS_SESSION_BUS_ADDRESS="unix:path=$XDG_RUNTIME_DIR/bus"
for _ in $(seq 1 50); do
	[ -S "$XDG_RUNTIME_DIR/bus" ] && break
	sleep 0.1
done

# --- 4. Start -----------------------------------------------------------------
log "Starting Moonshine with $CONFIG_FILE"
log "Control panel: http://<zimaboard-ip>:47990   PIN page: http://<zimaboard-ip>:47989/pin"
exec moonshine "$CONFIG_FILE" "$@"
