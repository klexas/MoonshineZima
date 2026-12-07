# Moonshine for ZimaBoard 2 / ZimaOS

A Docker image and ZimaOS app definition for
[Moonshine](https://github.com/hgaiser/moonshine), a streaming server for
[Moonlight](https://moonlight-stream.org/) clients. Each stream runs in its own headless
Wayland compositor and is encoded on the GPU with Vulkan Video.

The image installs the official Moonshine `.deb` release (checked against the release's
`SHA256SUMS`) on Debian 13 (trixie). It also includes Mesa's Vulkan drivers, bubblewrap,
Firefox ESR and the `foot` terminal, so you have something to stream right away.

## Repository layout

| File | Purpose |
| --- | --- |
| `Dockerfile` | Builds the image (`MOONSHINE_VERSION` build arg, default `0.22.0`) |
| `entrypoint.sh` | Loads kernel modules, creates the config on first start, starts D-Bus, runs Moonshine |
| `config/default-config.toml` | Template for the first-start config |
| `docker-compose.yml` | ZimaOS custom-app definition (with `x-casaos` metadata) |
| `.github/workflows/docker-publish.yml` | Builds the image and pushes it to `ghcr.io/klexas/zima-moonshine` |

## 1. The image

Every push to `main` runs the **Build and publish image** workflow, which publishes
`ghcr.io/klexas/zima-moonshine:latest`. A tag such as `v0.22.0` also publishes `:0.22.0`.
The package must be **Public** (GitHub → Packages → zima-moonshine → Package settings) so the
ZimaBoard can pull it without logging in.

## 2. Install on the ZimaBoard 2

ZimaOS dashboard → **App Store** → **+** (top right) → **Install a customized app** →
**Import** → paste the contents of `docker-compose.yml` → **Submit**.

You can also use the command line (SSH into ZimaOS):

```sh
mkdir -p /DATA/AppData/moonshine && cd /DATA/AppData/moonshine
# copy docker-compose.yml here, then:
docker compose up -d
docker logs -f moonshine
```

## 3. Pair Moonlight

1. Open the control panel at `http://<zimaboard-ip>:47990`.
2. In Moonlight (v6.0.0 or newer), add the ZimaBoard. It is usually found automatically. If
   not, add it by IP. Moonlight then shows a PIN.
3. Enter the PIN on the control panel's **Clients** page, or at `http://<zimaboard-ip>:47989/pin`,
   or from a shell:
   ```sh
   curl -X POST "http://<zimaboard-ip>:47989/submit-pin" -d "pin=1234"
   ```

## Configuration

On first start the container writes `/DATA/AppData/moonshine/data/.config/moonshine/config.toml`.
After that, edit this file directly. The environment variables below only apply to the first
start.

| Variable | Default | Meaning |
| --- | --- | --- |
| `MOONSHINE_NAME` | `ZimaBoard` | Host name shown in Moonlight |
| `MOONSHINE_ALLOWED_NETWORKS` | private ranges + Tailscale | CIDRs that may open the control panel (it has **no password**) |
| `MOONSHINE_LOG` | `moonshine=info` | Log filter (`moonshine=debug` for more detail) |

Applications are `[[application]]` entries in the config. Their commands run **inside the
container**. To stream something other than Firefox or the terminal, install it in the image:
add it to the `apt-get install` line in the `Dockerfile` and rebuild. See Moonshine's
[README](https://github.com/hgaiser/moonshine#configuration) and
[SCANNERS.md](https://github.com/hgaiser/moonshine/blob/main/SCANNERS.md) for all options.

## Why the container is privileged and uses host networking

- **Host network**: Moonlight finds the server through mDNS. The stream uses UDP 47998–48000 and
  the browser stream uses UDP 47990. Moonshine also listens to the host's udev events (netlink)
  for the virtual gamepads it creates.
- **Privileged + `/dev` + `/run/udev`**: the container needs the iGPU (`/dev/dri`), `uinput`,
  `uhid` and `cuse` for keyboard, mouse and gamepads. Gamepads created during a stream must
  appear inside the container. Moonshine also starts every application in a bubblewrap sandbox,
  which needs user namespaces.
- **`/lib/modules` (read-only)**: lets the container `modprobe uinput uhid cuse` if ZimaOS has not
  loaded them.

Ports used: TCP 47984, 47989, 47990, 48010 and UDP 47990, 47998, 47999, 48000, 5353.
Moonshine is not meant to be exposed to the internet. For remote play, use a VPN such as
Tailscale.

## ZimaBoard 2 hardware notes

Upstream Moonshine lists *NVIDIA RTX, AMD RDNA2+ or Intel Arc* as supported GPUs. The
ZimaBoard 2's Intel N150 has an Intel UHD (Xe-LP, Gen12) iGPU. Mesa's ANV driver supports
Vulkan Video **H.264/HEVC encoding** on that generation, but **not AV1**. This setup is outside
upstream's tested hardware, so expect modest performance (1080p60 H.264/HEVC is a realistic
target). The image sets `ANV_DEBUG=video-decode,video-encode`, which exposes Vulkan Video on
older Mesa releases.

To check the GPU from inside the container:

```sh
docker exec moonshine vulkaninfo --summary
docker exec moonshine moonshine /data/.config/moonshine/config.toml healthcheck
```

Moonshine also prints a health report at every start (`docker logs moonshine`). Some warnings
are expected in a container: *Sleep inhibit*, since there is no logind, and possibly *Gamepad
isolation*.

## Updating Moonshine

Change `ARG MOONSHINE_VERSION` in the `Dockerfile`, push, and then in ZimaOS update or recreate
the app (`docker compose pull && docker compose up -d`).
