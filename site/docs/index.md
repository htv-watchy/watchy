# Watchy docs

Watchy lets you watch live hockey games on your phone, computer or TV. Pick a game, choose a broadcast, or browse what's on now in a TV-style guide.

<div class="watchy-cards" markdown>
[<strong>Download for computers</strong><span>Mac, Windows and Linux</span>](downloads/index.md)
[<strong>Phones</strong><span>iPhone and Android</span>](downloads/mobile.md)
[<strong>TVs</strong><span>Android TV, Google TV and Samsung</span>](downloads/tv.md)
[<strong>Run htv</strong><span>The stream server, with Docker</span>](server/htv.md)
</div>

## Start here

1. **Get an account.** Ask the person who gave you Watchy. You sign in at [watchy.zuxi.me][sign-in] with a passkey or a password.
2. **Install the app** for each device: [Install the apps](watch/install.md).
3. **Watch.** [Use Watchy](watch/using.md) covers Home, the Guide and the player controls.

Every app updates itself after the first install ([Updates](watch/updates.md)). Something not working? See [Troubleshooting](watch/troubleshooting.md).

## For people running the servers

- [Run htv](server/htv.md): the headless server that finds the games, checks every stream and serves them as playlists and a guide.
- [Jellyfin and IPTV apps](server/clients.md): watch htv's channels in Jellyfin, TiviMate, VLC or a browser.
- [Home server deploys](server/deploys.md): how updates are rolled out on a home server, with backups and rollback.
- [Release and update paths](releases/index.md): how each app is released and how installed apps find the new version.
