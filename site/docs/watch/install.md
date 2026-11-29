# Install the apps

**You need a Watchy account** to sign in. Ask the person who gave you Watchy for one.

Downloads are on GitHub. The quickest way is the [Downloads](../downloads/index.md) page, which picks the right file for your computer. Or pick the file yourself:

| Device | Where | File |
|---|---|---|
| iPhone | [Phone install page][mobile-install] | Tap **Install** in Safari |
| Android phone | [Phone install page][mobile-install] | `…-android.apk` |
| Mac | [Computer apps][app-releases] | `…-macos.dmg` |
| Windows 10 / 11 | [Computer apps][app-releases] | `…-windows-x64-setup.exe` |
| Ubuntu / Debian | [Computer apps][app-releases] | `…-linux-amd64.deb` |
| Fedora | [Computer apps][app-releases] | `…-linux-x86_64.rpm` |
| Arch | [Computer apps][app-releases] | `…-linux-x86_64.pkg.tar.zst` |
| Any Linux | [Computer apps][app-releases] | `…-linux-x86_64.AppImage` |
| Android TV, Google TV, Chromecast with Google TV, Nvidia Shield, Fire TV | [TV apps][tv-releases] | `…-androidtv.apk` |
| Samsung smart TV (2016 or newer) | [TV apps][tv-releases] | `…-samsung-tizen.wgt` |

## Phones

See [Phones](../downloads/mobile.md). iPhones need to be registered for the Ad Hoc build before **Install** works.

## Mac

Open the `.dmg` and drag **Watchy** onto **Applications**, then open it from Applications. The app is signed and notarized by Apple, so macOS opens it without a warning. It runs on Apple Silicon and Intel Macs.

## Windows

1. Run `Watchy-<version>-windows-x64-setup.exe`.
2. If Windows shows **"Windows protected your PC"**, click **More info → Run anyway**.
3. Watchy installs for your user only (no administrator password) and adds a Start menu entry and an uninstaller.

Prefer not to install? Download the `…-portable.zip`, unzip it anywhere and run `Watchy.exe`. The portable version doesn't update itself.

## Linux

=== "Ubuntu / Debian"

    ```bash
    sudo apt install ./Watchy-<version>-linux-amd64.deb
    ```

=== "Fedora"

    ```bash
    sudo dnf install ./Watchy-<version>-linux-x86_64.rpm
    ```

=== "Arch"

    ```bash
    sudo pacman -U Watchy-<version>-linux-x86_64.pkg.tar.zst
    ```

=== "AppImage (any distro)"

    ```bash
    chmod +x Watchy-*-linux-x86_64.AppImage
    ./Watchy-*-linux-x86_64.AppImage
    ```

    If it doesn't start, install FUSE 2: `sudo apt install libfuse2t64` (Ubuntu 24.04+), `sudo apt install libfuse2` (Ubuntu 22.04, Debian), `sudo pacman -S fuse2` (Arch) or `sudo dnf install fuse-libs` (Fedora).

    Keep the AppImage somewhere permanent, such as `~/Applications`, because updates replace that file. A `.tar.gz` is also on the release if you'd rather unpack it yourself; that version doesn't update itself.

## Android TV / Google TV

Android TVs only install apps from outside the Play Store once you allow it.

**With the free Downloader app**

1. On the TV, install **Downloader** (by AFTVnews) from the Play Store.
2. Allow it to install apps: **Settings → Device Preferences → Security & restrictions → Unknown sources**, and turn it on for **Downloader**. On Google TV it's under **Settings → System → Developer options**; first turn on Developer options by selecting **About → Android TV OS build** seven times.
3. Open Downloader, type the address of the `.apk` from the [TV release][tv-releases], and choose **Install** when it finishes downloading.

**From a computer:** see [TVs](../downloads/tv.md#android-tv-and-google-tv-adb).

## Samsung smart TV

Samsung TVs only install apps from outside their store in **Developer mode**, from a computer with Samsung's Tizen Studio. If someone set this up for you, ask them to install it. Doing it yourself: [TVs](../downloads/tv.md#samsung-tv-sdb-tizen-cli) and the [Tizen README][tizen-readme].

## Signing in

- **Phone and computer:** sign in with your passkey or your username and password. You only do this once on each device.
- **TV:** the TV shows a QR code and a short code. Scan the code with your phone, or open [watchy.zuxi.me][sign-in] and type the code. You can also type your username and password on the TV.
