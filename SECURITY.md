# Orbit 4.0.1 security and privacy

**Build 21 uses an ad hoc signature.** It runs as the signed-in user, outside App Sandbox. The app is signed locally with Hardened Runtime. Ad hoc signing provides no verified publisher identity. The [release DMG](https://github.com/aekam27/orbit-notch/releases/tag/v3.8) contains this same app. Neither has a notarization ticket. The published SHA-256 lets you compare your download with the release asset. A successful signature check confirms integrity against that signature and cannot establish that the signer is trustworthy. [Apple code signing guidance](https://developer.apple.com/library/archive/technotes/tn2206/_index.html)

## What changed during the review

| Area | Risk found in build 12 | Control in build 16 |
| --- | --- | --- |
| Codex files | Validation and reading used separate path lookups. A file could change between them. | Open beneath a held directory descriptor. Refuse symlinks, multiple hard links, nonregular files and other owners. Validate with `fstat` and read with `pread` on the same descriptor. |
| Music input | A matching bundle identifier prefix could include audio helpers outside the intended process. | Check the running code against Apple's Music requirement. Require an exact Core Audio process owner, check again during setup and resume, and refuse empty routes. |
| Untrusted input | Device names, player notifications, cover dimensions and dropped URLs had inconsistent limits. | Limit display strings, remove direction overrides, validate decoded file paths and image dimensions, and reject invalid audio formats. |
| Lock and sleep | The meter could stay active behind a locked desktop. | Stop the meter, track clock and artwork polling on lock or sleep. Discard obsolete callbacks by generation. |
| Build and signing | Reusing an existing bundle could leave extra files in a newly signed release. | Build in a fresh private directory, refuse occupied destinations, verify the signature and enable Hardened Runtime. |
| Window bindings | Two files independently loaded private window functions. | One adapter loads a fixed system path with a single set of bindings. A second desktop test compiles those functions out. |

The file checks follow Apple's guidance on [race conditions and secure file operations](https://developer.apple.com/library/archive/documentation/Security/Conceptual/SecureCodingGuide/Articles/RaceConditions.html). They protect the descriptor used for a read. Another process running as the same user can still write a valid session file or change its contents. Session status is informational only.

## Permissions and data flow

**Apple Music.** [MusicIdentity.swift](Sources/MusicIdentity.swift) checks the running guest with [SecCodeCheckValidity](https://developer.apple.com/documentation/security/seccodecheckvalidity%28_%3A_%3A_%3A%29). The requirement is `identifier "com.apple.Music" and anchor apple`. The application registered for a launch is also checked before opening it. A notification cannot choose an arbitrary process. [Audio.swift](Sources/Audio.swift) checks local output status. [MusicTap.swift](Sources/MusicTap.swift) creates a nonexclusive, unmuted [Core Audio process tap](https://developer.apple.com/documentation/coreaudio/capturing-system-audio-with-core-audio-taps). No global or microphone fallback exists. Turn off **Live Apple Music waves** to stop the tap. Remote playback and some protected tracks may provide no local signal.

The callback reads system-owned buffers, filters two channels separately and publishes energy totals. The rolling UI history holds 80 measurements of six bands. A drag temporarily freezes a copy. No audio samples are written to disk. Pausing stops delivery immediately and retains the prepared device for up to four seconds. In-flight framework requests may complete after cancellation. A stale result cannot replace a newer generation's display.

**Metadata and controls.** Distributed notifications are untrusted. A local process could still spoof a label or apparent playback state. The app limits input to expected states and strings, and only uses fixed event targets and property codes. [Apple's notification guidance](https://developer.apple.com/documentation/foundation/distributednotificationcenter) explains the trust limitation. [Music.swift](Sources/Music.swift) asks for artwork only when enabled and polls position while the player is expanded. The cover decoder accepts up to 32 MB of encoded data, 16,384 pixels per edge and 64 million pixels overall. The rendered thumbnail is at most 180 pixels per edge. These limits apply after the Apple Event reply reaches the process.

[Transport.swift](Sources/Transport.swift) sends fixed commands to Music, Spotify or VLC only after a user action. Spotify and VLC are selected by bundle ID. They receive no Music tap. The generic media-key fallback uses a system-defined event after a permission preflight. It does not monitor keystrokes. Accessibility approval is optional and separately requested from the help menu. Orbit never runs a shell or AppleScript to interpret track metadata. System volume uses Core Audio properties.

**Codex.** [TaskSignals.swift](Sources/TaskSignals.swift) observes local files in `~/.codex/sessions` when **Codex activity** is enabled. Directory enumeration checks metadata for recent files. [SessionFiles.swift](Sources/SessionFiles.swift) limits each read to the last 512 KiB of new bytes in a matching rollout. Raw bytes can contain sensitive text. The classifier searches for a fixed byte marker and accepts events only within the first 148 bytes of a complete line without decoding messages, tool arguments or prompts. Paths, cursors and activity timestamps live in process memory. The monitor persists no session data and changes no settings or hooks. Disabling the option invalidates delivery immediately and queues watcher teardown. Symlinked directories, missed file-system events or changes in the log schema may prevent an alert.

**Bluetooth, lid and power.** [Accessories.swift](Sources/Accessories.swift) subscribes to paired device connections and displays bounded names. It performs no discovery or pairing. [DisplayEvents.swift](Sources/DisplayEvents.swift) reads a specific Apple hinge sensor. [ChargingPort.swift](Sources/ChargingPort.swift) reads connector metadata and the battery controller. These hardware conventions vary across Mac models. The hinge monitor stops on lock or sleep. No camera, microphone or brightness data is requested.

**Hover.** In full screen with the controls closed, [EdgeHover](Sources/FullScreen.swift) asks AppKit for [global mouse movement events](https://developer.apple.com/documentation/appkit/nsevent/addglobalmonitorforevents(matching:handler:)). Orbit ignores the event object. It tests the current pointer position against the camera region and stores only the pending reveal. This monitor requests no keys, clicks, scrolling or gestures. No pointer history is stored. Opening the controls or menu, leaving full screen, locking and sleeping remove the monitor. The timer fallback applies if registration returns no monitor. The existing window adapter is unchanged.

**Performance checks.** [ProcessSample.swift](Checks/ProcessSample.swift) is compiled into benchmarks only. It reads CPU, interrupt wakeups and available energy counters for its own process. The installed app contains no profiler and saves no measurement logs.

**Windows and files.** [FullScreen.swift](Sources/FullScreen.swift) compares front-application IDs, window bounds, levels and opacity. The system window list may include additional metadata. Orbit never requests screen pixels or uses window titles. The shelf keeps up to five local file URLs in memory. It uses Finder to reveal a selection and passes URLs to another app only through a user drag. A local path may refer to a mounted network volume or a symlink. Finder or the target app controls how it resolves that path.

**Pasteboard testing.** [FileDrop.swift](Checks/FileDrop.swift) only belongs to the two desktop test builds. The test passes a temporary local file URL from a separate process over a uniquely named [AppKit pasteboard](https://developer.apple.com/documentation/appkit/nspasteboard). The test releases that board afterward and leaves the general clipboard untouched. The installed app contains no test sender. Its drop handler still checks the supplied items and accepts local URLs through the shelf's existing validation. No new entitlements or changes to macOS permissions were needed.

**Appearance.** The scene reads the local date and time zone and uses an offline calendar. It requests no location access. A sound alert can show the local name of the selected output device. Disable **Audio output changes** if you prefer to keep that name off screen.

**Persistence.** App preferences hold feature toggles, the pinned scene, hemisphere, holiday and charging-port choices. [Login.swift](Sources/Login.swift) uses the system login item service. Launches respect the existing selection. The application has no network client, analytics, updater, downloaded code, privileged helper or runtime modification of other applications.

## Private API exception

[WindowCompatibility.swift](Sources/WindowCompatibility.swift) is the sole private framework binding. It loads SkyLight from its absolute system location to query the active Space and place Orbit's own panels in a temporary overlay. It validates the overlay type and checks membership after moving a panel. Failed symbol resolution or attachment leaves an ordinary AppKit all-Spaces panel available. If Space metadata is missing, the frontmost window's bounds provide a best-effort full-screen signal.

This fallback can slide during desktop swipes, misclassify a maximized window or miss Split View. If Apple changes the calling convention while retaining a symbol, a crash is still possible. A runtime lookup cannot prove binary compatibility. The pinned build conflicts with the public API requirement in [App Review Guideline 2.5.1](https://developer.apple.com/app-store/review/guidelines/#software-requirements). The fallback test covers the window bindings only. Other compatibility assumptions include notification names, lock-state dictionary keys, hardware properties and the media-key event format.

## Signing checks

[Orbit.entitlements](Orbit.entitlements) declares only the [Apple Events automation entitlement](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.security.automation.apple-events). macOS still controls Automation consent. The build enables [Hardened Runtime](https://developer.apple.com/documentation/security/hardened-runtime) with no exceptions for unsigned executable memory, library validation, debugger access or injected environment variables.

```sh
codesign --verify --strict --verbose=2 "build/Orbit Notch.app"
codesign -dvv --entitlements - "build/Orbit Notch.app"
"build/Orbit Notch.app/Contents/MacOS/OrbitNotch" --login-status
```

Expect the identifier `local.aekam.OrbitNotch`, flags including `adhoc,runtime`, and a single true automation entitlement. Run the login command against the installed bundle to see its actual registration.

The original review covers the source and tests for build 16 on the Mac described in [REVIEW.md](REVIEW.md). It cannot exclude all flaws, behavior changes in macOS, malicious code running under the same account, or defects in system frameworks.
