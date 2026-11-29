<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="brand/wordmark-dark-bg.svg">
    <img src="brand/wordmark-light-bg.svg" alt="watchy" height="56">
  </picture>
</p>

# Watchy

Watchy lets you watch live NHL games on your TV, computer or phone. Pick a game, choose a
broadcast, or browse what's on in a TV-style guide. The streams come from
[htv](https://github.com/htv-watchy/htv), a small server you run at home.

📖 **Docs, downloads and setup guides: [htv.zuxi.me](https://htv.zuxi.me)**

This repo holds what all the Watchy apps share: the docs site, the user guide, brand marks,
design tokens, the sign-in backend and the Flutter app's shared code. The apps are in their own repos:

| Repo | What it holds | Get it |
|---|---|---|
| [watchy-app](https://github.com/htv-watchy/watchy-app) | Mac, Windows and Linux app: the desktop runners and installers around [core/](core/) | [Download](https://htv.zuxi.me/downloads/) |
| [watchy-mobile](https://github.com/htv-watchy/watchy-mobile) | iPhone, iPad and Android phone/tablet app around [core/](core/) | [Phones](https://htv.zuxi.me/downloads/mobile/) |
| [watchy-tv](https://github.com/htv-watchy/watchy-tv) | Android TV / Google TV (`android/`) and Samsung Tizen (`tizen/`) apps | [TVs](https://htv.zuxi.me/downloads/tv/) |
| watchy-web (private) | The website: Next.js web app and self-hosted Docker image | |
| [htv](https://github.com/htv-watchy/htv) | The stream server the apps play from | [Run htv](https://htv.zuxi.me/server/htv/) |

## In this repo
- [core/](core/docs/app-map.md): `watchy_core`, the Flutter package with every screen, service and
  model of the desktop and phone apps, plus their fonts and art. watchy-app and watchy-mobile build
  it (`flutter analyze --no-fatal-infos && flutter test` in `core/`; CI: `.github/workflows/core.yml`).
- [site/](site/README.md): the docs site at [htv.zuxi.me](https://htv.zuxi.me): downloads, install and
  setup guides, htv server setup and release paths, published to GitHub Pages.
- [APPS.md](APPS.md): how to install and use the apps. The release notes in watchy-tv and
  watchy-app link here.
- [docs/pi-auth-service.md](docs/pi-auth-service.md): the shared sign-in contract (v2). The contract and the
  key backend live on `https://key.zuxi.me`, and every client, the website included, signs in
  through it: passkeys first, username and
  password as the fallback, device tokens, TV sign-in by QR code, and the v1 `/auth/key` shim.
- [server/](server/README.md): the key backend that serves `https://key.zuxi.me`, built as the
  image `ghcr.io/htv-watchy/watchy-key`.

## Shared artwork
Team logos, provider logos and matchup art live in `public/` in watchy-web and watchy-tv and in
`core/assets/public/` here (for the desktop and phone apps). Each has its own copy so it builds on
its own. When you change the art, change it in all three. A change in `core/assets/` ships to
phones as a full release, not a code-push patch.

## Design
- Figma: [Watchy](https://www.figma.com/design/p5OUFkxEnG3T8aSXC7Gpf9/Watchy), the shared palette and tokens every app uses.
- Fonts and icons: [docs/design/foundations/fonts-and-icons.md](docs/design/foundations/fonts-and-icons.md). Barlow Condensed + PT Sans, Phosphor icons (Regular; Bold on TV). The Figma Theme page holds the matching text styles and icon components.
- Each app repo links its own Figma file in its README and `AGENTS.md`.
- All files: the [HTV Watchy folder](https://www.figma.com/files/folder/700345167) in Figma.
