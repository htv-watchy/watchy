# Docs site (htv.zuxi.me)

Install, setup and release docs for Watchy and htv, built with MkDocs Material and published to GitHub Pages by `.github/workflows/docs.yml` on every push to `main` that touches `site/` or `brand/`.

```bash
pip install -r site/requirements.txt
site/build.sh                     # builds site/public
cd site && mkdocs serve           # live preview (run build.sh once first for the brand marks)
```

- Pages: `site/docs/`. Navigation: `nav` in `mkdocs.yml`.
- Shared links (release pages, the phone install page, sign-in): `site/includes/links.md`, appended to every page. Repoint a link there once.
- Downloads: `site/docs/javascripts/downloads.js` asks the GitHub API for the latest watchy-app release and matches assets by suffix, so no version is ever written in the docs.
- Look: Ice colors from `tokens/watchy.tokens.json`, Barlow Condensed + PT Sans, in `site/docs/stylesheets/watchy.css`. Brand marks are copied from `brand/` at build time.
- Never put secrets, tokens, internal addresses or private hostnames in these pages: the site is public.
