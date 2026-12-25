<h1 align="center">Orbit Notch</h1>

<p align="center">
  Apple Music controls, a focus timer, and a file shelf in your MacBook’s notch.
</p>

<p align="center">
  <a href="https://github.com/aekam27/orbit-notch/releases/download/v3.8/Orbit-Notch-3.8-arm64.dmg"><img src="docs/images/download.svg" width="276" height="62" alt="Download Orbit Notch 3.8 for Mac, Apple silicon DMG"></a>
</p>

<p align="center">
  <a href="#install">Installation</a> ·
  <a href="#screenshots">Screenshots</a> ·
  <a href="GUIDE.md">User guide</a> ·
  <a href="#permissions-and-privacy">Permissions</a> ·
  <a href="#build-from-source">Build from source</a> ·
  <a href="LICENSE">GPLv3</a>
</p>

<p align="center">
  <picture>
    <source media="(prefers-reduced-motion: no-preference)" srcset="docs/images/demo.webp">
    <img src="docs/images/player.png" width="100%" alt="Orbit expands from the MacBook camera cutout to show a record sleeve, playback controls, a seekable waveform, and the time remaining.">
  </picture>
</p>

Play a song in Apple Music and the [album cover and six audio bars](docs/images/compact.webp) appear on either side of the camera. Hover to open the player, drag the waveform to skip ahead, or click the sleeve to watch the [record spin with the music](docs/images/visualizer.webp). Move away and Orbit folds back into the notch.

In full screen, the player stays hidden until you hover. Brief alerts and screen effects still appear over the active app.

## Install

**Orbit 3.8 · Build 16** runs on Apple silicon Macs with macOS 14.2 or later. On a display without a notch, it uses the center of the top edge.

1. [Download the DMG](https://github.com/aekam27/orbit-notch/releases/download/v3.8/Orbit-Notch-3.8-arm64.dmg) and open it. You don’t need Xcode or Terminal to install.
2. Drag **Orbit Notch** to **Applications** and eject the disk image.
3. Open **Orbit Notch** from Applications. Hover at the top center of your display and click **…** to see the menu. Orbit has no Dock icon.

> **First launch** · This release is ad hoc signed and lacks Apple notarization. macOS may block the first launch. If you trust the source and have verified the download, [Apple’s guide](https://support.apple.com/en-us/102445) explains when **System Settings → Privacy & Security → Open Anyway** is available. Never override a malware or damaged-app warning.

[Release notes and SHA-256 checksum](https://github.com/aekam27/orbit-notch/releases/tag/v3.8) · [Build from source](#build-from-source)

- **Try it immediately.** Choose **Preview Animations → Play All** to see the effects without starting a song or plugging in a charger.
- **Start at sign-in.** Choose **Open at Login**. If the menu says **Allow in Login Items…**, select it and approve Orbit in System Settings.

## Screenshots

The [six-second preview](docs/images/demo.webp) and screenshots use Orbit’s own interface, sample artwork, and simulated activity.

| Focus timer | File shelf |
| --- | --- |
| ![A running timer with 20 minutes and 7 seconds left, reset, pause, and volume controls](docs/images/timer.webp) | ![Five sample files ready to drag from the shelf into another app](docs/images/shelf.webp) |
| Click the time to pick a duration. Start the timer to see the countdown beside the camera. | Drop up to five files or folders on the notch. Drag one into another app to copy it, or click to reveal it in Finder. |

| Charging lightning | Lid opening |
| --- | --- |
| ![A blue bolt travels from the MagSafe side of the display to the notch](docs/images/charging.webp) | ![An aurora rises from the hinge across the display](docs/images/wake.webp) |
| Connect power and a bolt travels to the notch. Unplug and it [travels back to the port](docs/images/unplug.webp). | Open the lid to see the aurora. When you [unlock an awake Mac](docs/images/login.webp), blue and mint trails meet at the notch. |

Click the battery percentage for [time remaining and the next alert](docs/images/battery.webp). As the battery drains, Orbit alerts you at **40%, 30%, 20%, and 10%**. You can also see when [Bluetooth devices connect or local Codex tasks finish](GUIDE.md#other-activity).

## Permissions and privacy

The timer and shelf work without extra permissions. When macOS asks, allow the features you want. Review your choices in **System Settings → Privacy & Security**.

| Permission | What it enables |
| --- | --- |
| Automation → Music | Album covers, playback controls, and seeking in Apple Music. |
| System audio | Live frequency bars for Apple Music. Orbit processes samples in memory and discards them. |
| Bluetooth | Connection alerts for paired accessories. |
| Accessibility | Optional media-key controls for players without a direct integration. |

Orbit has no network client or analytics. It never uses the camera or microphone. **Codex activity** is on by default and reads portions of local session files in `~/.codex/sessions` to detect task events. Turn it off in the menu to stop monitoring. [Read the privacy and security notes](SECURITY.md).

## Troubleshooting

<details>
<summary>Music is playing but the bars are still</summary>

Check **Live Apple Music waves** in the menu. If you see **No Music signal**, choose **System Audio Settings…**, grant access, then choose **Retry Live Waves**. Some remote playback routes and protected tracks provide no local signal. **Reduce Motion** also disables live metering and screen effects.

The waveform shows recent sound levels along a timeline that spans the whole song. You can still seek with the meter off if Music reports a duration and you allow Automation.

</details>

<details>
<summary>Orbit is running but I can’t see it</summary>

With nothing active, Orbit leaves the normal cutout visible. Move your pointer all the way to the top edge over the camera. On the desktop, click the cutout and check **Open on hover** in the menu. In full screen, pause briefly at the top center.

</details>

<details>
<summary>How do I update or uninstall?</summary>

To update, choose **Quit Orbit**, open the DMG from the [latest release](https://github.com/aekam27/orbit-notch/releases/latest), and replace the copy in Applications. Eject the disk image and reopen Orbit. macOS may ask for permissions again.

To uninstall, turn off **Open at Login**, choose **Quit Orbit**, and move **Orbit Notch.app** from Applications to the Trash. Quitting clears the shelf and leaves the original files in place.

</details>

## Build from source

Want to change how the notch looks or moves? [Follow the login animation through the code](READING.md), then build your own copy with Apple’s current Command Line Tools. If needed, run `xcode-select --install` and finish the installer first. Orbit uses no third-party packages.

```sh
git clone https://github.com/aekam27/orbit-notch.git &&
cd orbit-notch &&
./build.sh &&
open -R "build/Orbit Notch.app"
```

The build runs checks and signs the app locally. Finder selects the finished app. Drag it to Applications and open it there. To rebuild, use a fresh output folder such as `./build.sh build-2`.

## Inside Orbit

Orbit uses Swift, AppKit, Core Audio, and Metal. Run `./build.sh --check` for the [noninteractive checks](GUIDE.md#building-and-reviewing). To stay pinned during desktop swipes, Orbit isolates private macOS window APIs in [WindowCompatibility.swift](Sources/WindowCompatibility.swift). System updates can affect them. The AppKit fallback may slide with the desktop.

- [User guide](GUIDE.md) covers controls, full-screen behavior, and charging port selection.
- [Read your first animation](READING.md) follows the login effect through the Swift code.
- [Code map and test results](REVIEW.md) explain how to review the implementation.
- [Performance measurements](PERFORMANCE.md) compare CPU time and wakeups across builds.

## License

Copyright © 2026 Aekam Dhillon. Orbit Notch, including version 3.8 build 16, is free software under the [GNU General Public License, version 3 only](LICENSE) (`GPL-3.0-only`).

You can use, study, modify, and share Orbit. If you distribute a modified version, keep the notices, mark your changes, license it under GPLv3, and provide the corresponding source as the license requires. Orbit comes without warranty. The [release page](https://github.com/aekam27/orbit-notch/releases/tag/v3.8) includes the source for the downloadable app.
