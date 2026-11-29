# Run htv

[htv][htv-repo] is the headless server behind Watchy. It reads the NHL schedule, opens every stream link in headless Chromium to check that it plays, and serves each game as an M3U playlist with an XMLTV guide. A channel is a set of mirrors: htv plays a working one and swaps to another if it dies, so the player doesn't notice. MediaMTX ships in the same image and re-streams each channel to many viewers from one pull.

Run it on an always-on machine at home (a Raspberry Pi 4/5 or any small x86 box works). Stream hosts often block data-centre addresses, so a cloud server is a poor fit.

## Install with Docker

```yaml title="docker-compose.yml"
services:
  htv:
    image: ghcr.io/htv-watchy/htv:latest
    container_name: htv-server
    restart: unless-stopped
    ports:
      - "8787:8787"   # htv: web UI, playlists, guide, /live
      - "8888:8888"   # MediaMTX HLS (MPEG-TS)
      - "8898:8898"   # MediaMTX HLS (fMP4)
    volumes:
      - ./htv-data:/data
    shm_size: 512m    # Chromium needs more than Docker's 64 MB default
```

The image is built for `linux/amd64` and `linux/arm64`.

```bash
docker compose up -d
docker logs htv-server     # prints a one-time setup code
```

## Set it up

1. Open `http://<server>:8787/` and enter the setup code from the log.
2. The setup wizard walks through **Access**, **Network**, **Sources**, **Streaming** and **Review**. It creates the access token and saves everything to `htv-data/htv-config.json`.
3. htv restarts with the new settings, which takes a few seconds.

Until setup is done, htv serves only the setup page: feeds answer 503 and no link is checked. Afterwards the same address shows **Status** (htv, MediaMTX, Byparr, schedule, link checks, recent log) and **Settings** (every setting, searchable). Sign in with the access token.

!!! warning "Keep the data volume private"
    `htv-config.json` holds the access token and any other secrets (file mode 600). Never copy it into an image or a public repo.

Settings that an image can't change stay in `docker-compose.yml`: published ports and addresses, the data volume, `shm_size`, CPU and memory limits, restart policy and logging. If you change a port in the web UI, change the matching `ports:` line too. The image has its own health check (htv's `/health` plus both MediaMTX listeners), so compose needs none.

An environment variable with the same name as a setting (for example `HTV_TEAM=EDM`) wins over the saved value, and the web UI shows that setting as locked. The full list of settings is in the [htv README](https://github.com/htv-watchy/htv#settings).

## Optional: Byparr

Some schedule and stream pages sit behind a captcha or Cloudflare check. htv can ask a [Byparr](https://github.com/ThePhaseless/Byparr) (FlareSolverr-style) solver for help: set its address in **Settings → Sources** and use **Test** next to it. The image `ghcr.io/htv-watchy/htv-byparr` is built from a pinned Byparr release. Leave the address empty to run without it.

## Put it on the internet

Use a reverse proxy with HTTPS in front of htv and MediaMTX. With Caddy, turn off buffering so streams aren't held back:

```caddy
htv.example.com {
  reverse_proxy 127.0.0.1:8787 {
    flush_interval -1
  }
}
```

When a proxy runs on the same host, publish the ports on localhost only (`"127.0.0.1:8787:8787"`). HLS and WebRTC on MediaMTX are open to anyone who knows a channel URL; the ids only appear in the token-protected playlist, so keep the token long.

## Without Docker

```bash
npm install
npx playwright-core install chromium
node src/server.js
```

Settings go to `./htv-data/htv-config.json`, and MediaMTX is then yours to run (see [MEDIAMTX.md](https://github.com/htv-watchy/htv/blob/main/MEDIAMTX.md)).

## Updating

```bash
docker compose pull
docker compose up -d
```

Settings live in the data volume, so they survive the update. Before updating a server other people use, follow [Home server deploys](deploys.md).
