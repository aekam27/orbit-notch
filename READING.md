# Reading Orbit 4.0.4

### Where the new scenes live

[Season.swift](Sources/Season.swift) selects the scene. [Landscape.swift](Sources/Landscape.swift) draws the Today card. [SeasonArt.swift](Sources/SeasonArt.swift) draws each motif and shares its image across the screen and notch. [SeasonalDisplay.swift](Sources/SeasonalDisplay.swift) choreographs lid opening and login. [SeasonalCharge.swift](Sources/SeasonalCharge.swift) connects the port to the camera. [SeasonalBadge.swift](Sources/SeasonalBadge.swift) draws compact activities, alerts and the record. [SeasonStage.swift](Sources/SeasonStage.swift) turns sampled positions, sizes and rotations into Core Animation tracks.

Design references included [a compact music player on Dribbble](https://dribbble.com/shots/22265719-Dynamic-Island-Music-player-animation), [an autumn motion study](https://dribbble.com/shots/27724606-Cinematic-Autumn-Forest), [Atoll](https://github.com/Atoll-Labs/Atoll) and [Vortex](https://github.com/twostraws/Vortex). Orbit keeps playback in place while a smaller badge identifies a second activity. The landscape paths and motion are drawn locally with AppKit and Core Animation. No third-party animation library or downloaded artwork is required.

### Start with one thing you can see

Select **Appearance → Classic**, then right-click the notch and choose **Preview Animations → Login**. Watch the two lights meet below the camera. To understand how Orbit does that, follow one animation through five short stops. The file names below are relative to the repository root. Use your editor’s Find command to jump to each name.

| Step | Open and find | What to look for |
| --- | --- | --- |
| 1 | `Sources/main.swift` → `applicationDidFinishLaunching` | The app creates the notch and calls `observeActivities()`. If the screen is unavailable, it waits for an available screen. |
| 2 | `Sources/Orbit.swift` → `observeDisplays` | The app listens for lock and unlock. It records a pending login before checking whether the screen is locked. |
| 3 | `Sources/DisplayEvents.swift` → `DesktopArrival` | This is the smallest useful piece to read first. It remembers whether the Mac is asleep or locked and which effect is waiting. |
| 4 | `Sources/Orbit.swift` → `scheduleArrival`, then `Sources/Lightning.swift` → `ScreenOverlay` | Orbit waits for the desktop and any open notch controls. The overlay creates a transparent window that ignores clicks. The pending effect clears when the window appears. |
| 5 | `Sources/DisplayMotion.swift` → `case .login`, then `edgePath` | One path goes left and its mirror goes right. The coordinates start at the top left, so a large y value means the bottom of the display. Both paths end at `tip`, the point below the camera. |

**Why does the same Mac sometimes play a different animation?** Read `unlock()` and `wake()` side by side. When you unlock an awake Mac, Orbit queues `.login`. After sleep, it queues `.lidUp`. If unlock arrives first, the Mac is still asleep and the unlock waits for wake. If wake arrives first, unlock keeps the pending lid effect. The preview menu skips this decision and goes directly to the same drawing code.

### A few Swift words

| Code | Meaning in Orbit |
| --- | --- |
| `struct` | A value that groups related data and behavior, like the desktop state. |
| `mutating func` | A function that can change the value it belongs to. |
| `DisplayCue?` | A choice of effect that may also be empty, written `nil`. |
| `guard … else { return }` | Leave this function early unless the condition holds. |
| `precondition(…)` | A test here that stops the run if the expected behavior is missing. |

### Make your first change in a copy

1. Follow the [source build instructions](README.md#build-from-source) to get a working copy. In Terminal, open the `orbit-notch` folder and run `./build.sh --check` once before editing.
2. Open `Sources/DisplayMotion.swift`. Find `let blue = Ink(hex: 0x56caff)`. Try `0x9f89ff` for a violet left trail. Leave the mint color and timing alone.
3. Run `./build.sh --check` again. Find the mirrored-path check in `Checks/main.swift` and the wake-order tests in `Checks/DisplayChecks.swift`. The tests check behavior and geometry. You judge the color.
4. To preview your edit, run `./build.sh preview-1`. Quit the installed Orbit from its menu, open `preview-1/Orbit Notch.app` in Finder, and choose **Preview Animations → Login**. Leave **Open at Login** unchanged. When finished, quit the preview and reopen Orbit Notch from Applications. Use a fresh build folder for the next experiment.

The build script leaves the installed copy alone. A separately built copy can prompt for macOS permissions. You can decline optional music or Bluetooth access when looking at the screen effect.

### What to read next

- For menu labels and defaults, start in `Sources/State.swift` at `Option`. The `greetings` key preserves the existing login animation setting.
- For file drops, follow `Checks/FileDrop.swift` → `Surface.receiveFiles` → `Shelf.accepts`. The sender runs only in desktop tests.
- For Apple Music waves, start at `Sources/Spectrum.swift` and read `Checks/MeterChecks.swift` alongside it. The Core Audio callback, Metal shader and window compatibility code require more platform knowledge. Save them for later.

### Follow one waveform frame

1. In `Sources/Spectrum.swift`, find `MusicInput.consume`. Audio comes in and six energy totals are calculated. The UI reads the totals and the next measurement starts from zero.
2. In `Sources/MusicTap.swift`, find `MusicMeter.sample`. The expanded player calls it on the display link. A compact player uses a 60 Hz timer. A hidden player updates its history at 32 Hz. Pausing clears the active input for the UI.
3. In `Sources/Surface.swift`, find `displayFrame`. The clock reads the latest sample before the frame is drawn. `needsReadout` tells the view whether a displayed second has changed. If the text is current, only the moving layer needs another draw.
4. In `Sources/Instruments.swift`, find `Motion.timeline`. Watch how it groups the same 80 bars into three colors. The ring uses a similar idea. Three rays with the same energy share one drawing operation.
5. Run `./build.sh --player-benchmark` to see the time spent drawing synthetic frames. Read `PERFORMANCE.md` before comparing numbers from different runs.

See the [test results](REVIEW.md), [security notes](SECURITY.md), and [guide to everyday controls](GUIDE.md#using-orbit).
