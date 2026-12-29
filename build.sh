#!/bin/bash
# Local Apple silicon build. Every generated executable runs from a fresh private directory.
set -euo pipefail
umask 022
cd "$(dirname "$0")"
mode=release
case "${1:-}" in
    --check|--desktop|--public-desktop|--benchmark|--idle-benchmark|--player-benchmark) mode="${1#--}"; shift ;;
    --*) echo "Use ./build.sh [output-directory | --check | --desktop | --public-desktop | --benchmark | --idle-benchmark | --player-benchmark]" >&2; exit 2 ;;
esac
if [[ $# -gt 1 || ( $mode != release && $# -gt 0 ) ]]; then
    echo "Unexpected build arguments" >&2
    exit 2
fi

# Never sign a previously populated directory, or write through an existing app symlink.
if [[ "$mode" == release ]]; then
    outdir="${1:-$PWD/build}"
    mkdir -p "$outdir"
    outdir="$(cd "$outdir" && pwd -P)"
    destination="$outdir/Orbit Notch.app"
    if [[ -e "$destination" || -L "$destination" ]]; then
        echo "An app already exists at $destination. Supply a fresh output directory." >&2
        exit 1
    fi
fi

cache="${ORBIT_BUILD:-$PWD/.build}"
mkdir -p "$cache/SwiftCache"
cache="$(cd "$cache" && pwd -P)"
scratch="$(mktemp -d "$cache/orbit.XXXXXXXX")"
trap 'rm -rf -- "$scratch"' EXIT
compiler=(xcrun swiftc -target arm64-apple-macosx14.2 -swift-version 5
          -module-cache-path "$cache/SwiftCache" -warnings-as-errors -whole-module-optimization)
optimized=(-O)
sessions=(Sources/{SessionFiles,TaskSignals}.swift)
audio=(Sources/{Spectrum,MusicIdentity,MusicTap}.swift)
artwork=(Sources/{State,MusicIdentity,Music,Canvas,Motion,Spectrum,Season,SeasonArt,SeasonStage,SeasonalBadge}.swift)

run_check() {
    local name="$1"
    shift
    "${compiler[@]}" "$@" -o "$scratch/$name"
    "$scratch/$name"
}

case "$mode" in
    desktop|public-desktop|idle-benchmark|player-benchmark)
        sources=()
        for source in Sources/*.swift; do
            if [[ "$source" != Sources/main.swift ]]; then sources+=("$source"); fi
        done
        if [[ "$mode" == player-benchmark ]]; then
            run_check player "${optimized[@]}" "${sources[@]}" Checks/{ProcessSample,PlayerBenchmark}.swift
            exit 0
        elif [[ "$mode" == idle-benchmark ]]; then
            run_check idle "${optimized[@]}" "${sources[@]}" Checks/{ProcessSample,IdleBenchmark}.swift
            exit 0
        fi
        if [[ "$mode" == public-desktop ]]; then compiler+=(-D ORBIT_PUBLIC_WINDOWS); fi
        "${compiler[@]}" "${sources[@]}" Checks/{Desktop,FileDrop,TemporaryDirectory}.swift -o "$scratch/desktop"
        "$scratch/desktop" --allow-occlusion
        exit 0 ;;
    benchmark)
        run_check benchmark "${optimized[@]}" "${sessions[@]}" Checks/SessionBenchmark.swift
        exit 0 ;;
esac

plutil -lint Info.plist Orbit.entitlements
"${compiler[@]}" -typecheck -D ORBIT_PUBLIC_WINDOWS Sources/*.swift
run_check sessions "${sessions[@]}" Checks/{TemporaryDirectory,SessionChecks}.swift
run_check artwork "${artwork[@]}" Checks/Artwork.swift
run_check meter "${optimized[@]}" "${audio[@]}" Checks/MeterChecks.swift
run_check power Sources/{State,ChargingPort}.swift Checks/PowerChecks.swift
run_check display Sources/{State,DisplayEvents}.swift Checks/DisplayChecks.swift
"${compiler[@]}" "${optimized[@]}" Sources/{State,ChargingPort,Prism}.swift Checks/PrismChecks.swift -o "$scratch/prism"
"$scratch/prism" Sources/Prism.metal
"${compiler[@]}" "${audio[@]}" Sources/{State,Audio,Music,Canvas,Interface,Motion,Instruments,DisplayMotion,DisplayEvents,ChargingPort,Bolt,Season,Landscape,SeasonArt,SeasonStage,SeasonalCharge,SeasonalDisplay,SeasonalBadge}.swift Checks/{SeasonChecks,main}.swift -o "$scratch/layout"
"$scratch/layout" "$scratch"
if [[ "$mode" == check ]]; then
    "${compiler[@]}" -typecheck Sources/*.swift
    exit 0
fi

bundle="$scratch/Orbit Notch.app"
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources"
"$scratch/layout" "$scratch" --icon
iconutil -c icns "$scratch/Orbit.iconset" -o "$bundle/Contents/Resources/Orbit.icns"
cp Sources/Prism.metal "$bundle/Contents/Resources/Prism.metal"
cp Info.plist "$bundle/Contents/Info.plist"
"${compiler[@]}" "${optimized[@]}" Sources/*.swift -o "$bundle/Contents/MacOS/OrbitNotch"
codesign --force --sign - --options runtime --entitlements Orbit.entitlements \
    --identifier local.aekam.OrbitNotch "$bundle"
codesign --verify --strict --verbose=2 "$bundle"
mv -n "$bundle" "$outdir/"
test ! -e "$bundle"
codesign --verify --strict "$destination"
echo "Built $destination"
