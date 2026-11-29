# Watchy on your TV

The TV apps aren't in any app store. You install them once from a computer (sideloading), and after that they update themselves. Download the file for your TV from the [latest TV release][tv-releases].

| TV | File |
|---|---|
| Android TV, Google TV, Chromecast with Google TV, Nvidia Shield, Fire TV | `Watchy-<version>-androidtv.apk` |
| Samsung smart TV (2016 or newer, Tizen) | `Watchy-<version>-samsung-tizen.wgt` |

## Android TV and Google TV (adb)

1. On the TV, turn on **Developer options** (Settings → About, or System → About on Google TV: select **Android TV OS build** seven times), then turn on **Network debugging** (or **USB debugging**).
2. On a computer on the same network, with [Android platform tools](https://developer.android.com/tools/releases/platform-tools) installed:

```bash
adb connect <tv-ip-address>:5555
adb install -r Watchy-<version>-androidtv.apk
```

If `adb devices` lists more than one device, add `-s <tv-ip-address>:5555` to the install command. No computer? The free **Downloader** app on the TV works too: see [Install the apps](../watch/install.md#android-tv-google-tv).

## Samsung TV (sdb / Tizen CLI)

The TV must be in **Developer mode** (Apps, then press `1 2 3 4 5` on the remote) and registered on the Samsung certificate the app is signed with. Then, from a computer with [Tizen Studio](https://developer.samsung.com/smarttv/develop/getting-started/setting-up-sdk/installing-tv-sdk.html):

```bash
sdb connect <tv-ip-address>
tizen install -n Watchy-<version>-samsung-tizen.wgt -t <tv-name>
```

`sdb devices` shows the `<tv-name>` to use. The full walkthrough is in the [Tizen README][tizen-readme].

## Updates

- **Android TV:** Watchy shows **Update available** on launch. From 2.2.1 it installs with one press.
- **Samsung TV:** new versions download in the background and apply the next time you open Watchy. A release that needs new TV permissions asks for a fresh `.wgt` install; its release notes say so.
