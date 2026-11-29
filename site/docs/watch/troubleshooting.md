# Troubleshooting

| Problem | Try this |
|---|---|
| "Invalid username or password." | Check for typos. Usernames aren't case-sensitive; passwords are. |
| "Too many attempts." | Wait 15 minutes and try again. |
| "Can't reach the Watchy server" | Check the device's internet connection. |
| "No live games right now" | Games appear about when they start. |
| A stream says it's unavailable | Press OK or Enter to retry, or pick another stream for the same game. Streams sometimes end early or start late. |
| "This channel isn't available in MPEG-TS" | The channel has more than one audio track. Set **Settings → Playback → Stream format** to **Auto** or **fMP4**. |
| Video stutters | Try another stream for the same game, or use a wired connection. |
| Android TV: `INSTALL_FAILED_VERSION_DOWNGRADE` | The TV has a newer build. Run `adb uninstall me.watchy.tv` (this signs you out), then install again. |
| Android TV: `INSTALL_FAILED_UPDATE_INCOMPATIBLE` | The installed app was signed with another key. Uninstall it the same way, then install again. |
| Samsung TV: Watchy disappeared | Developer-mode apps can vanish after a TV firmware update. Install the `.wgt` again. |
| iPhone: Install does nothing | The iPhone isn't registered for the Ad Hoc build yet. Ask the person who gave you Watchy. |
| Linux AppImage won't start | Install FUSE 2 (see [Install the apps](install.md#linux)). |
