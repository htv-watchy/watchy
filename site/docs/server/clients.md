# Jellyfin and IPTV apps

Every htv URL needs the access token, as `?token=<token>` or `Authorization: Bearer <token>`. You find the token in htv's web UI under **Settings → Access**. Replace `<server>` with an address the app can reach (the server's LAN address at home, or your public HTTPS name), never `localhost`: channel URLs in a playlist are built from the address it was fetched from.

## Jellyfin Live TV

In Jellyfin, open **Dashboard → Live TV**.

1. **Tuner devices → +**: type **M3U Tuner**, URL `http://<server>:8787/api/m3u?token=<token>`.
2. **TV guide data providers → + → XMLTV**: URL `http://<server>:8787/api/xmltv?token=<token>`.
3. Under **Scheduled tasks → Refresh Guide**, run it every few hours. The channel list changes as games are added each day.

Thumbnails: put `AWAY_vs_HOME.png` files (NHL tricodes, for example `CHI_vs_BUF.png`, 16:9) in htv's logos folder. Channels with a matching file get it as their image.

## TiviMate and other IPTV apps

1. Add an **M3U playlist** with `http://<server>:8787/api/m3u-edge?token=<token>`. Its channels point at MediaMTX, so many viewers share one pull.
2. Add the guide (EPG) `http://<server>:8787/api/xmltv?token=<token>`.
3. Channels come in groups: **Live now**, **Upcoming**, **Finished**. Refresh the playlist every few hours.

A channel starts when its first viewer tunes in (about 6 seconds cold), later viewers share it, and it stops 60 seconds after the last one leaves.

## VLC and browsers

- VLC: open a network stream at `http://<server>:8888/ch_<id>/index.m3u8`, or open the whole `/api/m3u-edge` playlist. Channel ids are in the playlist.
- Browser: MediaMTX's player page is at `http://<server>:8888/ch_<id>/`.
- Channels with several audio tracks play from the fMP4 server on port `8898` instead.

## Endpoints

| Endpoint | What |
|---|---|
| `GET /health` | `{ ok, version, setUp }`, no token |
| `GET /api/m3u`, `/api/xmltv` | Jellyfin tuner and guide |
| `GET /api/m3u-edge` | Playlist whose channels point at MediaMTX |
| `GET /api/channels` | Per-channel health, no mirror URLs |
| `GET /api/summary` | Flat numbers for dashboards |
| `GET /live/<channel>.m3u8` | A channel's playlist, always from a working mirror |
