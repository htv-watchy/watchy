# Release and update paths

Every Watchy app is released from a GitHub Actions workflow in its own repo, run by hand. Nothing releases on merge. Installed apps check their repo's **latest** GitHub release and update themselves from it.

| App | Repo | Workflow | Release assets |
|---|---|---|---|
| Mac, Windows, Linux | [watchy-app][app-releases] | **Desktop apps** (`app.yml`) | `Watchy-<v>-macos.dmg`, `-windows-x64-setup.exe`, `-windows-x64-portable.zip`, `-linux-amd64.deb`, `-linux-x86_64.rpm`, `-linux-x86_64.pkg.tar.zst`, `-linux-x86_64.AppImage`, `.tar.gz` |
| iPhone, Android phone | [watchy-mobile][mobile-releases] | **Phone apps** (`mobile.yml`) | `Watchy-<v>-ios.ipa` + `manifest.plist`, `Watchy-<v>-android.apk`, `Watchy-<v>-install-page.zip`; served on the [phone install page][mobile-install] |
| Android TV, Samsung TV | [watchy-tv][tv-releases] | **TV apps** (`tv.yml`) | `Watchy-<v>-androidtv.apk`, `Watchy-<v>-samsung-tizen.wgt`, `watchy-tizen-ota.json` |
| htv server | [htv][htv-repo] | `docker.yml`, on every push to `main` and on `v*` tags | `ghcr.io/htv-watchy/htv` (`latest`, `<semver>`, `sha-…`), `ghcr.io/htv-watchy/htv-byparr` |

## Running a release

1. Merge the changes to `main`.
2. In the repo, open **Actions**, pick the workflow (**Desktop apps**, **Phone apps** or **TV apps**) and choose **Run workflow** with the new version, for example `2.3.1`.
3. The run builds and signs every app, then publishes release `v<version>` marked as latest. Installed apps pick it up on their next launch.

!!! danger "Never rename release assets"
    The self-updaters find their file by its name: the desktop updater by the suffixes above, the Android TV updater by the first `.apk`, the Samsung TV by `watchy-tizen-ota.json`. A renamed file means installed apps stop updating.

## How each app updates

- **Desktop:** checks the latest watchy-app release on launch and shows **Update to x.y.z**. The installer, `.dmg`, Linux packages and AppImage update in place; the portable `.zip` and `.tar.gz` don't.
- **Android TV:** checks the latest watchy-tv release and installs the APK after one confirmation. Android won't install a lower version over a higher one, so every release must be numbered above any build already on a TV. The release job checks this.
- **Samsung TV:** downloads `watchy-tizen-ota.json` (the app code and styles) in the background and runs it from the next launch. Images, the splash and the boot script only change with a `.wgt` reinstall, and so do new TV permissions.
- **Phones:** reinstall from the phone install page. iPhones must be registered on the Ad Hoc provisioning profile before the build is made.

## Signing

All signing keys and certificates are GitHub Actions secrets in the htv-watchy organization or the app repos, never in the code. Android phone and TV apps share one release keystore, so every APK must be signed with it or installed apps can't update. A release run stops early if a secret is missing, so it never ships a debug-signed APK or an unsigned `.wgt`.
