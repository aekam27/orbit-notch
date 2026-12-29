# Orbit Notch user guide

[Install Orbit](README.md#install) · [Apple Music](#live-apple-music-waves) · [Power](#charging-animation) · [Permissions](#controls-and-privacy) · [Build and test](#building-and-reviewing)

Orbit 4.0.4 uses the built-in camera cutout. On displays without a cutout, use the center of the top edge. The screenshots show sample data.

## Using Orbit

- **Hover over the camera** to open Orbit, or click the cutout. Move away or click the center of the top edge to collapse it. When nothing is active, the Mac shows its usual notch.
- The three buttons on the left switch between **Today**, **Sound and playback** and **File Shelf**. If a song takes you straight to playback, choose the first icon to see Today. The focus timer was removed in 4.0.
- Click the illustration to choose an appearance, the audio row to open playback or the battery percentage for power details. While music plays, a small badge on the cover shows a running Codex task or a file on the shelf.
- Changing sound devices briefly shows the new output. Click the alert for controls. The menu option **Audio output changes** turns this off. The alert respects battery warnings.
- Click the waveform **icon** in the header to see your output device or control a player. Apple Music and Spotify can provide song titles. Click the player icon to open that app. Use the volume slider or click the speaker to mute supported outputs.
- Drop up to five files or folders onto the notch. Drag an item out to copy it into another app or click its icon to show it in Finder. Hover over an item for the remove button. **Clear File Shelf** in the right-click menu removes all references. The originals remain in place. Quitting clears the shelf.
- Right-click the notch or use the ellipsis to see options and **Quit Orbit**. **Show battery when idle** adds battery status when the notch would otherwise be empty.

## Appearance

Hover over the notch and choose **… → Appearance**, or click the Today illustration.

- **Automatic** follows the local date on this Mac. Northern seasons begin in March, June, September and December. **Southern Hemisphere** shifts them by six months. Both the hemisphere and holiday switches return to Automatic.
- **Holiday scenes** includes New Year’s Day, Valentine’s Day, Holi, Diwali, Halloween and Christmas (December 24–26). Holi and Diwali use published Indian dates for [2026](https://www.timeanddate.com/holidays/india/2026), [2027](https://www.timeanddate.com/holidays/india/2027), [2028](https://www.timeanddate.com/holidays/india/2028), [2029](https://www.timeanddate.com/holidays/india/2029) and [2030](https://www.timeanddate.com/holidays/india/2030). Outside that range, those two festivals are available to pin. Local observances can differ.
- **Pin a scene** holds your selection until you change it. **Classic** keeps a plain calendar and the original screen effects. The Mac’s **Reduce Motion** preference skips the seasonal animation and screen effects.
- **Seasonal effects** follow the scene shown in Today, including [charging](#charging-animation), [lid opening and login](#screen-effects). Bluetooth connections draw small shapes toward the device icon. Disconnecting releases them. The same artwork appears around the battery gauge, on the record, and in Codex, output and file alerts.
- **Preview Animations → Audio Output** shows a sample device. The other previews include power, lid, login, Bluetooth, music and Codex activity. These controls use Mac activity. Apple manages nearby iPhone [Live Activities](https://developer.apple.com/documentation/widgetkit/liveactivities-collection) separately.

## Accessible controls

On the sound page, VoiceOver can adjust **Volume** on supported devices and **Playback position** on seekable tracks. If the device or track changes, select the current slider again. An old slider cannot change the new device or track.

## Starting automatically

**Open at Login** in the right-click menu uses the Mac’s standard login item setting. Enable it from the copy in Applications. Orbit starts after you sign in. Switching off **Open at Login** stops future automatic launches without quitting the running app. **Login and unlock animation** controls the sweep independently. The menu reads the system setting directly.

## Full-screen apps

In a full-screen app or Split View, music and ongoing activity hide until you hover at the camera. Move away to hide the controls again. Screen effects and brief alerts for charging, battery, Bluetooth and task events still play above the app. When an alert ends, the notch returns to its hidden state. The light effects pass clicks through and keep your app in focus.

While the controls are closed in a full-screen Space, Orbit uses AppKit pointer movement events to detect a hover over the camera. It checks the current position without saving event data. Opening the controls, leaving full screen, locking or sleeping stops that monitor. If the system cannot install it, Orbit uses the previous 24 Hz proximity check.

To try the effects in full screen, hover over the camera, right-click Orbit and choose **Preview Animations**. The previews run over the current app.

Orbit checks which Space is active on the display with the notch. For borderless apps it also compares the front app's window bounds with the display. It reads no screen contents. Native full-screen detection uses a private SkyLight interface, so future system updates can affect it.

## Screen effects

| Classic sign-in and unlock | Classic lid opening |
| --- | --- |
| ![A blue and mint sweep follows the edges of the screen toward the notch](docs/images/login.webp) | ![An aurora rises from the hinge as the display wakes](docs/images/wake.webp) |

Right-click Orbit and choose **Preview Animations → Charger In and Out**, **Lid Opening** or **Login**. Previews leave the screen settings and power state untouched.

| Appearance | Lid opening or wake | Login or unlock while awake |
| --- | --- | --- |
| Winter | Wind lifts snow from the hinge | Ice crystals assemble into a snowflake |
| Spring | Blossoms open on both sides and shed petals | A wreath blooms below the camera |
| Summer | A sun rises above shimmering reflections | Rings and glints surround a small sun |
| Autumn | Gusts carry maple leaves upward | A spiral of leaves curls into the notch |
| Classic | An aurora rises from the hinge | Blue and mint lights trace opposite edges |

Holiday scenes have their own artwork too. Try a sky of fireworks on New Year’s Day or floating lamps for Diwali. Pick a theme under **Appearance** to preview a different date’s artwork. Choose **Automatic** to restore the calendar.

If the screen wakes behind a lock, the lid animation waits for the desktop. A combined wake and unlock plays once. Login also plays on manual launch and sign-in. Opening controls, a preview or a charging effect can delay it.

Closing the lid stays silent. Reduce Motion disables the screen effects. Orbit leaves both brightness and volume indicators to macOS and never reads the brightness level. The lid sensor uses IOKit and may vary by hardware. It pauses while the screen is asleep or the desktop is locked.

Orbit uses Core Animation for seasonal effects. In Classic it draws lightning and the opening aurora on the GPU with a transparent Metal layer. It uses the display geometry, the selected port and animation timing. Only the short-lived overlay is rendered, up to the display refresh rate with a 120 Hz limit. Low Power Mode caps this at 60 Hz. If Metal is unavailable, Orbit uses its Core Animation effects. Reduce Motion disables these effects.

The visual references were [Genta’s MacBook notch concept](https://dribbble.com/shots/21512767-Dynamic-Island-on-MacBook), [Manojkumar Krishnarajan’s sun and moon motion study](https://dribbble.com/shots/24289007-Animated-Sun-Moon-ON-OFF-Toggle-Micro-Animation) and [Apple’s motion guidance](https://developer.apple.com/design/human-interface-guidelines/motion). Orbit uses AppKit, Core Animation and Metal for its original effects.

## Switching desktops

Orbit attaches its own panel to a temporary, display-aligned overlay so the desktop can slide underneath it. The only code that loads private macOS window functions is [WindowCompatibility.swift](Sources/WindowCompatibility.swift). The design follows the [application overlay approach used by SketchyBar](https://github.com/FelixKratz/SketchyBar/issues/594). It makes no changes to your desktops, other windows or Mission Control preferences. Orbit releases the overlay at exit. The APIs may change in future versions of macOS. If they are unavailable or the panel cannot be attached, Orbit falls back to a standard all-Spaces panel, which can slide with the desktop.

## Preview animations

Right-click the camera notch and choose **Preview Animations → Play All**. Each effect also has its own menu item. The previews use a sample sleeve, battery value and device name. They are silent and never start playback, change the power state or connect an accessory.

**Apple Music** shows the cover on the left. When live levels are available, six color-matched bars show the sound on the right, flanked by small seasonal shapes. Otherwise the seasonal animation is decorative. Pausing holds the record in place. Hover for the record sleeve, spinning vinyl and transport controls. Allow Music automation for cover art. If artwork is unavailable, Orbit uses the app icon.

## Jump to a time in Apple Music

Open the player by hovering over the notch. The waveform sits above the volume slider. The left time shows elapsed playback and the minus sign marks the time remaining. Click anywhere on the waveform to jump, or drag to preview the time and release to seek once. Move above or below the player before releasing to cancel. A track change also cancels the drag.

The waveform spans the entire duration from left to right. The bar heights show recent sound levels. Orbit doesn’t download or scan a song in advance. Seeking works without live audio access. Allow **Orbit Notch → Music** under **System Settings → Privacy & Security → Automation** to use it. Streams without a known duration have no seek control.

## Live Apple Music waves

| Compact player | Visualizer |
| --- | --- |
| ![Album art and six level bars flank the camera](docs/images/compact.webp) | ![A ring around the vinyl record moves with the music](docs/images/visualizer.webp) |

Play a song in the Mac Music app. When macOS asks, allow **Orbit Notch** access to system audio. The six bars measure frequency bands from bass on the left to treble on the right. They rise quickly on transients and fall away during quieter passages. Both the compact notch and expanded record view use the same measurements.

A pause freezes the recent waveform and the spinning record. A quick pause keeps the compact sleeve in place briefly. Resuming continues the history from the last reading. A musical note can appear while Orbit is waiting for its first reading. Orbit automatically retries a stalled input up to three times. Buffers of actual silence still bring the bars to rest.

**Click the six bars** beside the notch or beside the song title to open the visualizer. You can also click the sleeve in the expanded player. The spinning record has a ring that responds to the music. Drag its waveform to jump through the whole track. The bars hold still while you choose a time. Click the record or the inward arrows to return to the sleeve. Click the title to open Music.

- **Live Apple Music waves** is on by default in the right-click menu. Switch it off to stop the meter and restore the decorative animation. Previews, browsers and other players always use the decorative animation. The system Reduce Motion setting disables metering.
- While Music is playing, right-click to check for **Receiving Apple Music audio**. If the bars stay flat for a few seconds and the menu shows **No Music signal**, check **System Audio Settings…** and choose **Retry Live Waves** after allowing access. Music automation for artwork is a separate permission.
- Orbit shows resting bars during silence and when macOS supplies no sound to the meter. Some protected content or remote playback routes may be unavailable.

## Charging animation

| Plug in | Unplug |
| --- | --- |
| ![A blue bolt travels up from MagSafe](docs/images/charging.webp) | ![A violet pulse leaves the notch for the right USB-C port](docs/images/unplug.webp) |

The examples above show **Classic** at two different ports. Orbit remembers the port for each connection.

- **Winter** sends a swirling cloud of snowflakes and powder across the screen. Snow falls around the camera as the power card opens.
- **Spring** opens cherry blossoms and sends petals drifting away.
- **Summer** follows the rise and fall of the sun with ripples of light.
- **Autumn** sends maple leaves tumbling through eddies of wind.
- **Holiday scenes** include fireworks for New Year, hearts for Valentine’s Day, clouds of color for Holi, lamps for Diwali, bats under a crescent moon for Halloween, and ornaments and a star for Christmas.

When the Mac switches to external power, the animation travels from the charging port to the camera. On disconnect, it travels back. The battery card waits for the effect to reach or leave the camera. A quick unplug cancels any pending charging card. Power changes appear in full screen too.

With **Automatic** selected, removing MagSafe while a USB-C accessory stays connected sends the animation back to MagSafe. If the Mac switches to battery, the card shows **On battery**. If a USB-C charger continues supplying power, the card shows **MagSafe removed** and the current charging status. Connecting a USB data accessory by itself won’t trigger a charging effect.

Right-click Orbit and choose **Charging Animation → Preview Both**. Choose **Preview Charger In** or **Preview Charger Out** to see either direction by itself.

**Automatic** uses the power controller, local connector state and plug counts to identify MagSafe or one of the three USB-C ports. The start point on the screen approximates the port on the chassis. If macOS doesn’t identify one port, Orbit uses the last recognized port or starts at MagSafe. For a dock or several connected cables, you can select a fixed port here. **Off** keeps the small power indicators and skips the animation.

## Battery alerts

<img src="docs/images/battery.webp" width="504" alt="Battery details at 30% with about 41 minutes left and a 20% alert coming up">

Orbit pops open at **40%, 30%, 20% and 10%** as the battery discharges. A recharge above a threshold enables that alert again. A large drop while sleeping produces one alert with the current percentage. Alerts wait for you to close the controls or finish a preview. Connecting power clears pending alerts.

Click the percentage in the expanded header or click a power alert to open battery details. The gauge shows your actual charge. The gauge settles after opening. Orbit shows the estimated time left or time to full when the Mac supplies it. A battery can be plugged in while charging is paused. Use the switch here or the right-click menu to turn alerts off. To try one without draining the battery, right-click and choose **Preview Animations → Battery Alert**.

## Other activity

**Power** shows a connector and a sweep across the battery gauge in opposite directions when you plug or unplug. **Bluetooth** shows the name of a paired accessory and a ripple when macOS reports a connection or disconnection. Device support depends on the Bluetooth events macOS exposes. Allow Bluetooth if requested. Orbit never scans, pairs, or initiates a connection.

**Codex** shows a moving dot pattern while a local task runs, a check when it finishes and a separate stopped state for interruptions. Orbit observes updates in the local Codex sessions folder and matches event headers for start, progress, completion and interruption. Each read brings at most 512 KiB of raw session data into memory. Orbit matches fixed event headers without decoding message content, keeping a history or modifying hooks. Linked session files and symlinked session directories are skipped. This feature depends on local session files and their current format. It cannot see remote-only runs.

Switch any of these indicators off from the right-click menu. The system Reduce Motion setting pauses decorative movement.

## Controls and privacy

Orbit creates a private [Core Audio tap](https://developer.apple.com/documentation/coreaudio/capturing-system-audio-with-core-audio-taps) for the Music app while it plays. It measures the energy in six frequency bands in memory, discards the audio samples and passes only level totals to the display. The visualizer keeps the last 80 sets of levels in memory. Dragging temporarily freezes a copy until you release. On pause, Orbit stops input and keeps the private device ready for four seconds for a quick resume. Locking, sleeping or switching off live waves releases the meter. When the waveform is hidden, the meter keeps its 32 Hz history cadence. The visible meter targets 60 Hz. The expanded player takes its latest measurement on the display link, keeping the playhead, animation and waveform on one clock. The compact player uses a lightweight timer. It never stores, transmits or replays audio, captures the screen, accesses the microphone or camera, reads browser tabs or connects to the internet.

Orbit checks track position only while the Apple Music player is expanded. Playback commands are sent when you click a control or release a waveform drag. Music, Spotify and VLC may ask for macOS Automation permission. Other apps use the system media keys, which require Accessibility permission to send from Orbit. Orbit offers an optional request when needed. You can use the keyboard instead. The active system player determines which media keys work. System volume changes use the macOS indicator.

## Building and reviewing

Use an Apple silicon Mac with current Apple Command Line Tools. The deployment target is macOS 14.2. The project uses Swift 5 language mode, AppKit and a bundled Metal shader. There are no third-party dependencies or package downloads.

Run these commands in the repository root.

```sh
./build.sh
codesign --verify --strict --verbose=2 "build/Orbit Notch.app"
```

The build checks the models, media code, file handling, animations and both window configurations. It then signs the optimized application locally with Hardened Runtime. It leaves installation, login settings and existing app bundles alone. To rebuild, supply a fresh directory such as `./build.sh build-2`. The default compiler cache is `.build/SwiftCache`. Use a trusted, user-owned folder if setting `ORBIT_BUILD` to customize the cache and scratch location.

| Command | What it checks |
| --- | --- |
| `./build.sh --check` | Noninteractive suite and type checks, without packaging an app |
| `./build.sh --desktop` | Temporary transparent panel with the standard pinned-window adapter |
| `./build.sh --public-desktop` | Same desktop suite with the private window bindings compiled out |
| `./build.sh --benchmark` | Median time to classify a synthetic batch of local session headers |
| `./build.sh --idle-benchmark` | Wakeups, CPU and available process energy counters for the lid, full-screen hover, open Today panel and Spaces checks |
| `./build.sh --player-benchmark` | Rendering time and process energy for synthetic animated views on a logged-in desktop |
| `xcrun swift-format lint --strict -r -p Sources Checks` | Formatting and Swift style |

The desktop suites require a logged-in graphical session. They use synthetic pointer positions, sample artwork, a separate sender process and temporary pasteboard for file drops, and temporary session files. Leave the display awake. No test needs a real song, a power change or an accessory. Metal checks require a compatible GPU and report when unavailable.

The local app is signed ad hoc. A rebuild may cause macOS to ask again for previously granted permissions. For a distribution review, read [the limitations](SECURITY.md) before sharing a binary.
