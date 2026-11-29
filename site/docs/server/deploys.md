# Home server deploys

Watchy's servers (htv, the Watchy account service and the website) run as Docker containers on a home server such as a Raspberry Pi. Every update follows the same steps, so a bad build can be undone in a minute.

## Before the update

1. **Tag the running image as a rollback point**, for example:
   ```bash
   docker tag ghcr.io/htv-watchy/htv:latest htv:rollback-$(date +%Y%m%d)
   ```
2. **Back up what the update can change:** the compose file, the reverse proxy config, and any database or settings file in the data volume (for example `htv-config.json` or the account database). Copy them into a dated backup folder.

## The update

```bash
docker compose pull          # or build the image from source
docker compose up -d
```

If you edited the Caddyfile and it is mounted into the container as a single file, restart Caddy (`docker restart <caddy-container>`). `caddy reload` doesn't see a file that was replaced on the host.

## Health checks

- `docker compose ps` shows each container as **Up (healthy)**.
- htv: `curl -fsS http://127.0.0.1:8787/health` returns `"ok": true`.
- The public sites answer over HTTPS, and a test sign-in works.

## Roll back if a check fails

```bash
docker tag htv:rollback-<date> ghcr.io/htv-watchy/htv:latest
docker compose up -d
```

Put the backed-up config files back, restart the affected containers and run the health checks again.

## Ask first

Some steps can't be undone this way: deleting data or volumes, `docker system prune`, DNS changes, opening new ports to the internet and retiring a domain. Agree on these with the server owner before running them.
