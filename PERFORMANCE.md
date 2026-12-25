# Orbit 3.8 · Build 16 energy and responsiveness

Orbit now does less work between interactions. In two rounds of the player benchmark, median CPU time per frame fell by about **37% in the album view** and **16% in the visualizer**. The benchmark maintained approximately 60 updates per second in both views. The Core Audio filters, six frequency bands, 80 waveform positions, drag mapping and screen animation timings are unchanged.

## What happened on battery power

These are real installed-process samples from the same Mac, unplugged at both measurements. The baseline minute was taken just before replacing build 15. The new minute started after the build 16 launch animation. The test left playback and other apps alone. Foreground activity was uncontrolled.

| One-minute observation | Build 15 | Build 16 |
| --- | ---: | ---: |
| CPU time as a share of one core | 1.066% | 0.335% |
| Interrupt wakeups per second | 24.00 | 4.25 |
| Average power attributed to Orbit by macOS | 0.657 mW | 0.346 mW |

The power counter estimates energy attributed to one process. Screen brightness, other apps, WindowServer and the rest of the Mac also affect battery life. A process measurement cannot predict extra hours on a charge. Short samples are sensitive to other activity and processor scheduling.

## What changed while idle

The following tests isolate subsystems. Each result is the median of three 12-second intervals after settling. The tests use a stationary pointer and an open lid where applicable. Wakeups are interrupts attributed to the test process. Do not add the rows together, since macOS can combine wakeups.

| Test | Build 15 wakeups/s | Build 16 wakeups/s | Build 15 CPU | Build 16 CPU |
| --- | ---: | ---: | ---: | ---: |
| Hidden full-screen hover target | 23.92 | 0.17 | 0.354% | 0.003% |
| Open timer panel, countdown stopped | 16.83 | 4.08 | 0.140% | 0.111% |
| Lid sensor while still and wide open | 8.00 | 4.08 | 0.560% | 0.268% |
| Space detection | 0.92 | 0.92 | 0.070% | 0.115% |

- **Full screen.** A movement event arms a 40 ms dwell at the camera. Leaving cancels it. The AppKit monitor runs only when the full-screen hover target is active. The handler ignores the event object and checks the current location. No click or key monitoring was added. Moving continuously can cost more than holding the pointer still. If AppKit refuses registration, Orbit retains the earlier 24 Hz check.
- **Open panel.** Exit events schedule a close check. The existing 170 ms full-screen and 240 ms desktop grace periods also cover missed exits at the exact screen edge. A menu, drag or held button keeps the panel open.
- **Lid.** Orbit samples a motionless lid at or above 95° every 250 ms. The first movement from that position can be detected up to 125 ms later than before. Below 95° it keeps the original 125 ms idle interval. Motion brings back 35 ms checks. The 64° and 81° thresholds and the independent sleep/wake notifications remain intact. The live probe did not capture an angle change. Simulated angles covered folding, opening and missing data.
- **Spaces.** The 1.15-second borderless-window check remains in place to catch changes without an app switch. Its measured CPU time rose by 0.045 percentage points in these short trials. The detection code and cadence are unchanged. The isolated private window adapter and public fallback are unchanged as well.

## What changed while music is playing

The expanded player reads the latest audio totals on its display link, avoiding a second 60 Hz timer. The compact player retains its 60 Hz target. Hidden history continues at 32 Hz, so the waveform has real history when the notch reappears. Pausing suspends input. Neither switching views nor changing cadence restarts the tap.

Most of the interface stays fixed between frames. The rotating record, reactive ring, playhead and waveform draw separately from the controls and time labels. The readout refreshes when its displayed second changes or another UI update requires it. The drawing code groups the 80 bars into three color paths and the 84 rays into 28 sets of three.

| Synthetic player test | Build 15 | Build 16 |
| --- | ---: | ---: |
| Album view CPU time/frame | 4.403 ms | 2.783 ms |
| Visualizer CPU time/frame | 5.226 ms | 4.383 ms |
| Album view draw and commit time, median of interval 95th percentiles | 5.127 ms | 3.161 ms |
| Visualizer draw and commit time, median of interval 95th percentiles | 6.069 ms | 4.926 ms |
| Album view updates per second | 60.02 | 59.91 |
| Visualizer updates per second | 59.99 | 60.00 |

The two rounds used the same optimized benchmark driver with each version's application sources. Round A ran builds 15, 16, 16, 15. The second round ran 16, 15, 15, 16 with battery power confirmed at each run boundary. Each run used a transparent AppKit panel, synthetic artwork and six changing levels. After 30 warm-up frames, each view ran two 300-frame intervals. The table pools eight timed intervals per build per view. CPU time comes from the process. The 95th percentile is elapsed time inside the drawing and commit step. The update count measures the benchmark loop. It cannot detect every missed compositor frame or measure live audio latency.

In the battery-only round, the median CPU time per frame fell from 4.403 to 2.413 ms for the album and from 5.110 to 4.204 ms for the visualizer. The corresponding median process power readings were 44.1 to 27.7 mW and 186.5 to 34.9 mW. The raw counters varied widely across intervals. CPU time and wakeups provide the more repeatable comparison here.

## Responsiveness and correctness

- Both the pinned and public-window configurations passed playback controls, single-commit seeking, quick pass-through, full-screen temporary alerts, three pause/resume cycles, file transfer, power, battery and activity tests. Full-screen hover opened in 44 and 55 ms. The user also confirmed smooth opening and hiding in an actual full-screen app.
- All four layered render pairs matched their direct drawings and hit regions exactly. Of the 30 images compared with build 15, 26 were identical. In four player images, the only changes were at the antialiased waveform edges. The largest difference was one channel value on a 0–255 scale.
- Meter tests covered 44.1, 48, 96 and 192 kHz, opposite-phase stereo, silence, missing buffers, track changes, display-linked reads and quick resumes. The tests use generated data and leave the user's playback alone. AddressSanitizer reported no errors in the session and meter suites.

## Repeating the tests

Run these commands from the repository root on a logged-in Apple silicon Mac. Keep the power source and the foreground app consistent. Avoid moving the pointer during the idle benchmark. Run several times and alternate build order.

```sh
./build.sh --idle-benchmark
./build.sh --player-benchmark
./build.sh --desktop
./build.sh --public-desktop
```

The idle benchmark takes about 2½ minutes after compilation when the hinge is enabled and available. The player benchmark takes about 21 seconds after compilation. The test process reads its own counters. Unsupported energy counters are omitted. No profiler ships in the installed app. This repository contains the source for build 16. Reproducing the earlier result requires the build 15 application sources.

The public [AppKit event monitoring documentation](https://developer.apple.com/library/archive/documentation/Cocoa/Conceptual/EventOverview/MonitoringEvents/MonitoringEvents.html) describes event delivery. [Apple’s XNU resource accounting](https://github.com/apple-oss-distributions/xnu/blob/main/osfmk/kern/bsd_kern.c) identifies the per-process interrupt and energy counters. All numerical results above come from tests on this Mac.
