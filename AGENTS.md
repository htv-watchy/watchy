# AGENTS.md: watchy (shared) facts for every agent

## Design
- Figma file: [Watchy](https://www.figma.com/design/p5OUFkxEnG3T8aSXC7Gpf9/Watchy)
- Figma file key: `p5OUFkxEnG3T8aSXC7Gpf9`; working page: `Foundations`, node `0:1` (specimen frame `6:2`)
- Scope: foundations only (color variables, text styles, focus tokens); no screens
- Token export: `tokens/watchy.tokens.json` (W3C Design Tokens), mapping table `tokens/README.md`
- Design docs: `docs/design/foundations/` (tokens.md, type.md, a11y.md, review.md)
- App palettes the tokens map to: web `../watchy-web/src/app/globals.css` · TV `../watchy-tv/android/app/src/main/res/values/colors.xml`, `../watchy-tv/tizen/css/style.css` · app `../watchy-app/mac/lib/ui.dart` (`C`)
- Figma fields: type → type-designer · color → color-designer · a11y notes → a11y-designer · review notes → design-reviewer · export → token-exporter (read-only)

## Docs
- `APPS.md`: end-user guide; plain words, every step says what to press.
- `docs/pi-auth-service.md`: the shared sign-in contract (v2, on `watchy.zuxi.me`); a change here is a breaking change for every app, so it needs the user and follow-ups in all app repos.

## Commands
- Validate tokens: `python3 -c "import json; json.load(open('tokens/watchy.tokens.json'))"`

## Hard rules
- Never edit the app repos from here; list `FOLLOW-UP <repo>` items for the user.
- Never rename a token without the user: every app maps from the names.

## Git
- Commits: pm   (the main agent commits, pushes, opens the PR and merges it itself once checks pass; subagents never commit)
- Format: Conventional Commits `<type>(<scope>): <summary>`; subagent trailer `Co-Authored-By: Claude <agent-name> <noreply@anthropic.com>`
- Branches: `<type>/<task-id>-<slug>`, created by the main agent only
- Scopes: `tokens`, `design`, `docs`, `apps-guide`, `auth`

## Behavior rules format
| ID | Rule | Edge cases | Status |
| --- | --- | --- | --- |
