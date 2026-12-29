# Orbit Notch 4.0.4 · Build 24

Seasonal scenes take separate paths for charging, wake and login. Only Classic uses the original lightning, aurora and edge lights. All three effects share one temporary, click-through overlay. The compact music and Codex loops stay on the compositor. The live meter still updates six independent bars. Alert artwork stops with its card animation, and Reduce Motion skips the added effects.

The scene checks cover startup, mid-animation and teardown, the camera destination, distinct artwork, compact activity bounds, accessible hit targets and Reduce Motion. The desktop checks exercise the player, paused states and alerts with simulated events.

## 4.0.3 · Build 23

[SeasonalCharge.swift](Sources/SeasonalCharge.swift) sends snow, petals, sun and leaves between the selected port and the notch. [SeasonArt.swift](Sources/SeasonArt.swift) paints the artwork once per gesture. Core Animation plays the same finite keyframes with or without Metal. Only Classic uses the electric bolt. The existing overlay, port detection, power cards and Reduce Motion setting apply to every appearance.

The scene checks cover both directions at all four ports, distinct seasonal paths, individual motifs, timing at the camera and an empty overlay at the end. The Metal checks cover Classic charging and every lid-opening appearance.

## 4.0.2 · Build 22

The power monitor listens for both changes in the power source and updates to the battery estimate. On external power with **Show power changes** enabled, a 400 ms timer reads the MagSafe contact while the desktop is awake and unlocked. A contact change prompts a fresh reading after 180 ms and one more after negotiation. The controller identifies the active supply independently of the connector that moved. Repeated readings are silent.

The desktop checks simulate a USB-C accessory staying connected during a switch to battery, as well as a powered dock keeping the Mac on AC. The graphics checks compare distinct frames for all eleven appearances and verify both ends of the charging path. Core Animation uses the same color and motion settings as Metal.

## 4.0.1 · Build 21

Build 21 combines the 4.0 appearance changes with the 3.8.4 improvements to audio, power estimates, accessibility, file drops and background activity. The focus timer and its completion alert remain removed. The Today card and the battery gauge now share a display link which stops after each animation. Classic needs no scene frames.

The desktop checks verify accessible sliders with simulated devices, reject actions after a track or output change, and clear stale drag state on simulated sleep. They check that Today, Classic and battery details stop requesting frames once settled. The older measurements below apply to the named builds.

The release checks cover the Today card, all eleven appearances including Classic, pin and reset, holiday boundaries, both hemispheres, daylight saving time and a time zone change. Each scene’s Reduce Motion screenshot must match its settled frame byte for byte. The desktop test opens the sound controls from a simulated output change and verifies that power alerts keep priority.

Run `./build.sh` to build with checks. Run `"build/Orbit Notch.app/Contents/MacOS/OrbitNotch" --replay` for a quick offline calendar check before opening the app. [The two desktop suites](GUIDE.md#building-and-reviewing) need a logged-in Mac. They use synthetic events and a transparent panel. Physical lid movement, sleep, real accessory changes, media permissions and a notarized installation are outside those tests.

## Archived 3.8 review · Build 16

**Maintenance review for Apple silicon**  
This maintenance build keeps the 3.8 app identifier, preference keys and login item. For a first tour, open [Reading Orbit](READING.md). See [Performance](PERFORMANCE.md) for measurements and limitations.

## Changes in build 16

- **Idle work.** The hidden full-screen notch now reacts to pointer movement. A brief pass through the target is ignored. The original 24 Hz proximity check is used only when AppKit cannot install the monitor. A visible panel schedules its close check for the existing grace period. Lock and sleep stop both checks.
- **Lid.** `HingeCadence` uses 250 ms between samples only for a still, wide-open screen. At angles below 95° it retains the 125 ms resting interval. Once movement is detected, samples are 35 ms apart. Sleep and wake follow the existing workspace notifications.
- **Playback.** The expanded player consumes the latest six energy readings directly on its display link. The compact meter still targets 60 Hz. Hidden history uses 32 Hz. Changing the clock leaves the tap, envelope and history intact. The display link stops when playback pauses.
- **Drawing.** The visualizer and record now share fixed and moving layers. Labels only need updating when displayed seconds or layout change. The 80 waveform columns are batched by color and the 84 radial strokes by repeating direction. The animation durations, seeking math, gesture targets and Core Audio filter bank are unchanged.
- **Verification.** Both window configurations passed. Desktop hover opened in 73 and 67 ms, and full-screen hover in 44 and 55 ms, respectively. The user also confirmed a real full-screen hover opened and hid smoothly. See `Checks/ProcessSample.swift`, `Checks/IdleBenchmark.swift` and `Checks/PlayerBenchmark.swift` for the measurement code. These files do not ship in the app.

## Changes in build 15

- **Missing animation.** Launch used to be forgotten when a lock was reported, and an open panel could consume the pending animation. `DesktopArrival` now remembers one pending effect. `Orbit.scheduleArrival` checks the desktop and presentation state. It marks the effect as shown once the panel is visible. A menu, power alert or preview can delay it. Preference and Reduce Motion checks still apply.
- **Timing.** Orbit starts the original blue and mint edge path at app launch, including Open at Login, and on an awake unlock. After sleep, the lid-opening scene takes priority. Tests cover both orders of wake and unlock, duplicate notifications, a locked launch, temporary unavailability, disabled preferences and three scaled display sizes.
- **File drops.** `Checks/FileDrop.swift` now delivers a generated file URL from a separate test process. The app's file-handling code and entitlements are unchanged. The section on the pasteboard below describes how the warning was isolated.

## Findings at a glance

The release addresses two concrete trust issues. The session reader previously checked a path before opening it again. The audio monitor previously admitted some processes based on bundle-name prefixes. The new code reads through a validated descriptor and limits the tap to the verified Apple Music process. No third-party package, injected code, system binary modification, update service or privileged helper is part of the release.

**One deliberate compatibility exception remains.** In the earlier swipe test on this Mac, an ordinary all-Spaces panel traveled 1,596 points while Orbit stayed pinned. The private window calls remain isolated in `Sources/WindowCompatibility.swift` by explicit choice. The adapter has a public AppKit fallback. That fallback can slide with the desktop. A macOS update could still change the private calling convention and cause a crash. This build is intended for personal use.

The review found no outstanding critical issue in the paths checked. The source review and targeted tests cannot rule out every vulnerability. [Security and privacy](SECURITY.md) covers permissions, trust assumptions and residual risks.

## Where to start in the source

| Review question | Start here | What to verify |
| --- | --- | --- |
| Who owns the windows? | `main.swift`, `Orbit.swift`, `PanelPresentation.swift` | The app delegate creates one coordinator. The coordinator selects the face. The presentation object keeps the top edge and center fixed. |
| Why did an alert appear? | `Orbit.desired`, `flash`, `presentPower`, `BatterySteps.sample` | Open controls take priority. Transient alerts may appear over full-screen apps. Charging cancels stale battery alerts. |
| Which inputs can start audio capture? | `Audio.swift`, `MusicIdentity.swift`, `MusicTap.swift` | The process must match the Apple requirement and the Core Audio owner. There is no default-mix capture branch. |
| Where do the wave and timeline come from? | `Spectrum.swift`, `Instruments.swift`, `Music.swift` | Six filter bands feed 80 history slots. A seek checks track identity and duration before one position write. |
| Where is the drawing cost? | `Surface.swift`, `Interface.swift`, `Canvas.swift`, `Motion.swift` | The compact player changes six layers. Both expanded views separate changing artwork and live levels from fixed controls and foreground text. |
| Why did the edges light up? | `Orbit.observeDisplays`, `DesktopArrival`, `Orbit.scheduleArrival`, `DisplayMotion.edgePath` | An awake unlock queues one edge sweep. Either wake order selects the lid effect. |
| What controls screen-wide effects? | `Lightning.swift`, `Prism.swift`, `Prism.metal`, `Bolt.swift`, `SeasonalCharge.swift`, `SeasonArt.swift`, `DisplayMotion.swift` | A temporary click-through panel runs one effect. It tears down after the effect. The vector renderer covers unavailable Metal. |
| Which system assumptions may change? | `WindowCompatibility.swift`, `FullScreen.swift`, `DisplayEvents.swift`, `ChargingPort.swift` | Window symbols, Space types, the hinge sensor and connector layout are all compatibility boundaries. |
| What can touch local data? | `SessionFiles.swift`, `TaskSignals.swift`, `Shelf in State.swift`, `Accessories.swift` | Bounded session reads, five shelf URLs, paired accessories and in-memory state only. |
| What can launch an app or change a setting? | `Transport.swift`, `Orbit.openPlayer`, `OrbitMenus.swift`, `Login.swift` | Commands and menu actions are fixed. Only the verified Music application can be launched from a closed state by the player control. |
| How is the release built? | `build.sh`, `Info.plist`, `Orbit.entitlements` | Clean staging, warnings as errors, whole-module optimization, local signing, a single automation entitlement and strict verification. |

### Thread and lifetime rules

- AppKit state, menu actions, panel geometry and display clocks belong to the main thread. The main coordinator calls `refresh` to reconcile the visible face, audio meter and track clock.
- The real-time audio callback owns the filter state. `MusicInput` is explicitly marked `@unchecked Sendable` because the compiler cannot prove this ownership. Only energy totals cross the lock. The callback skips publication on contention.
- Device setup, app artwork, playback position, display sensing, Space checks and session observation use separate work queues. Each cancellable subsystem checks a generation or the active observer before applying asynchronous results.
- The session observer owns the directory and file watches on one serial queue. It indexes the 32 most recent eligible files, keeps at most 48 active watches and limits cursors and active-task entries to 256 each. Discovery still walks directory metadata. Long lines, event loss and future schema changes can cause a missed alert.
- The only private window implementation is inside a compile-time conditional. `--public-desktop` exercises the ordinary AppKit branch without loading that adapter. It does not simulate an incompatible private function with the same symbol name.

## Validation

Testing used macOS 27.2.1, Apple Swift 6.4.2 in Swift 5 language mode, and an arm64 macOS 14.2 deployment target. This run did not exercise older operating systems or other hardware. A full Swift 6 concurrency migration was outside this maintenance pass.

| Check | Result |
| --- | --- |
| Compiler and formatter | Both window configurations type-checked with warnings as errors. Swift formatting passed strict lint. |
| Media | Simulated Apple Events tested artwork, seek bounds and a track change. Meter checks covered six bands at four sample rates, opposite-phase stereo, invalid input, silence, pause, recovery and output changes. |
| Session files | Synthetic tests covered symlinked parents and leaves, hard links, FIFOs, directories, path traversal, partial lines, truncation, replacement and bounded suffixes. |
| Memory diagnostics | In build 16, AddressSanitizer completed the session-file and audio-meter tests without reporting an error. This covered the test cases only. |
| Appearance | The layered and direct player renders match byte for byte, including hit rectangles. Compared with build 15, 26 of 30 reference images were unchanged. Four showed only waveform antialiasing differences of at most one channel unit out of 255. |
| Desktop behavior | Both the pinned and public-fallback desktop suites checked panel frames, hover, playback controls, drag-to-seek, full-screen alerts, battery thresholds, reverse charging and session events. |
| GPU | The opening effect and both charging directions at four ports passed offscreen endpoint and end-transparency checks. The hardware events were simulated. |

### What the pasteboard warning meant

The previous desktop test wrote a file URL to its own temporary [pasteboard](https://developer.apple.com/documentation/appkit/nspasteboard) and read it back from the same process. macOS logged `sandbox_extension_consume failed: 1 (Operation not permitted)`. [A sandbox extension can give a process temporary access to a file](https://developer.apple.com/forums/thread/678819). The message indicates that an access grant could not be applied. All 20 URL transfers in an isolated same-process AppKit check still returned the expected URL. The exact internal cause is unknown.

An isolated comparison varied signing and path spelling. All four same-process combinations produced the warning. All four separate-sender combinations delivered the URL without it. The desktop suites now use a test-only sender, a uniquely named temporary board and the production receiving method. They verify the exact local URL and shelf removal. Both suites passed with no such warning in their output. This models the transfer between processes. It does not drive a physical Finder drag. No diagnostic was hidden, permission reset or exception added.

## Measurements

### Restored animation in build 15

A 1,512 × 982 point Core Animation scene was constructed with the live `DisplayMotion.install` path. A recursive count of its descendant layers and their animation keys gave the following results.

| Scene | Layers | Animation keys |
| --- | ---: | ---: |
| Build 14 ribbons | 63 | 204 |
| Build 15 edge sweep | 35 | 120 |

The smaller scene has fewer objects to set up. These counts say nothing directly about GPU time or battery life. The rendered login preview decoded as 153 frames at 60 fps including the lead-in and end hold.

### Current energy profile

See `PERFORMANCE.md` for the build 15 to 16 comparison. The live observations use process counters and the controlled runs exercise individual components. None measures total Mac runtime. The following historical figures used a different benchmark duration.

### Historical results for builds 12 and 14

#### Expanded player

The benchmark uses an invisible layer-backed AppKit panel with a synthetic cover and level history. It targets 60 updates per second. Each run warms up for 30 frames and then records two 180-frame intervals per view. The numbers below summarize the four intervals per build in the order 12, 14, 14, 12. Both binaries used optimization and whole-module compilation. CPU time comes from the test process and includes its rendering work.

| View | Build 12 median | Build 14 median | Build 12 range | Build 14 range |
| --- | ---: | ---: | ---: | ---: |
| Expanded sleeve | 3.14 ms/frame | 2.23 ms/frame | 2.43–3.92 | 1.18–3.52 |
| Visualizer | 3.39 ms/frame | 2.91 ms/frame | 2.27–4.54 | 2.37–4.57 |

The sleeve used about 29% less CPU time per frame at the median. The visualizer intervals overlap substantially. Build 14 retained its original single-pass rendering strategy. These are short, noisy measurements on one machine. They do not measure battery life, GPU power or delivered display frame rate.

While the meter is hidden, the presentation timer follows the 32 Hz history rate. Visible waves still target 60 Hz. This reduces scheduled timer ticks while hidden without changing Core Audio's sample rate. The cadence test verifies that changing visibility neither restarts the input nor loses the last measurement.

#### Session classification

The same generated data and optimized compiler settings were used in both versions. Each table entry is the median across four runs of the benchmark. Each run takes five timed batches. A long batch has 4,000 unrelated lines and an optional lifecycle event. The timer excludes file I/O.

| Input | Build 12 | Build 14 |
| --- | ---: | ---: |
| Single event | 0.96 µs | 0.61 µs |
| Event last | 1,999.10 µs | 0.59 µs |
| Event first | 2,012.87 µs | 32.48 µs |
| No event | 2,002.91 µs | 32.65 µs |

The classifier searches backwards for the fixed byte marker. It checks that the marker and event kind belong to a bounded header in a complete line. This avoids a separate header search and allocation for every unrelated row. The extreme improvement in the event-last case applies to that particular ordering.

### Live checks

In build 16, the installed app reported Open at Login enabled. The launch overlay was observed for 1.58 seconds. The previous desktop-pinning adapter and its public fallback are unchanged.

Build 15 reported Open at Login enabled. At launch, the installed app showed one 1,512 × 982 point overlay at the display origin for approximately 1.54 seconds of sampled visibility, then removed it. The user also confirmed seeing the blue and mint edges meet at the notch after locking and unlocking an awake Mac. A fresh boot and sign-in were not performed.

In build 14, the signed application and exported copy were compared, and the active audio route was checked while the user played Music. That check observes whether the device is running. It cannot establish perceptual sync, signal amplitude or the accuracy of every waveform. The test left playback alone and collected no track metadata or audio samples.

## Reproduce

Run these commands from the repository root on a logged-in Apple silicon Mac with current Command Line Tools.

```sh
xcrun swift-format lint --strict -r -p Sources Checks
./build.sh --check
./build.sh --desktop
./build.sh --public-desktop
./build.sh --benchmark
./build.sh --player-benchmark
./build.sh --idle-benchmark
./build.sh build-review
codesign --verify --strict --verbose=2 "build-review/Orbit Notch.app"
codesign -dvv --entitlements - "build-review/Orbit Notch.app"
```

Use a new output directory on each release build. The repository contains the current source, test fixtures and benchmarks. The baseline measurements are historical. Recreating earlier measurements requires the corresponding historical source and the same benchmark driver.

For memory diagnostics, the following commands exercise only synthetic inputs.

```sh
mkdir -p .build
xcrun swiftc -swift-version 5 -target arm64-apple-macosx14.2 -sanitize=address -g \
  Sources/{SessionFiles,TaskSignals}.swift Checks/{SessionChecks,TemporaryDirectory}.swift \
  -o .build/session-asan
.build/session-asan
xcrun swiftc -swift-version 5 -target arm64-apple-macosx14.2 -sanitize=address -g \
  Sources/{MusicIdentity,Spectrum,MusicTap}.swift Checks/MeterChecks.swift \
  -o .build/meter-asan
.build/meter-asan
```

For a future macOS upgrade, manually confirm desktop swipes, Split View, unlocking, hinge motion, charger ports and permission prompts. The suites simulate state changes and cannot guarantee that Apple's new hardware or private window behavior will match this Mac.
