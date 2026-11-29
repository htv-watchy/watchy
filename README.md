# Watchy

Watchy lets you watch live hockey games on a TV, computer or browser. This repo holds the
information all the Watchy apps share. The apps themselves are in their own repos.

| Repo | What it holds |
|---|---|
| [watchy](https://github.com/htv-watchy/watchy) (this one) | User guide, sign-in contract, the key backend (`server/`) |
| [watchy-web](https://github.com/htv-watchy/watchy-web) | Next.js web app and self-hosted Docker image |
| [watchy-tv](https://github.com/htv-watchy/watchy-tv) | Android TV (`android/`) and Samsung Tizen (`tizen/`) apps |
| [watchy-app](https://github.com/htv-watchy/watchy-app) | Flutter desktop app (`mac/`: macOS, Windows, Linux), with mobile to come |

## In this repo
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
Team logos, provider logos and matchup art live in `public/` in watchy-web, watchy-tv and
watchy-app. Each repo has its own copy so it builds on its own. When you change the art,
change it in all three.

## Design
- Figma: [Watchy](https://www.figma.com/design/p5OUFkxEnG3T8aSXC7Gpf9/Watchy), the shared palette and tokens every app uses.
- Fonts and icons: [docs/design/foundations/fonts-and-icons.md](docs/design/foundations/fonts-and-icons.md). Barlow Condensed + PT Sans, Phosphor icons (Regular; Bold on TV). The Figma Theme page holds the matching text styles and icon components.
- Each app repo links its own Figma file in its README and `AGENTS.md`.
- All files: the [HTV Watchy folder](https://www.figma.com/files/folder/700345167) in Figma.
