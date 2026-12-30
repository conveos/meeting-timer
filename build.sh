#!/bin/bash
set -eu
cd "$(dirname "$0")"
app="build/MeetingTimer.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Info.plist "$app/Contents/"
cp Resources/Knock.wav "$app/Contents/Resources/"
swiftc -g -Onone -module-cache-path "${SWIFT_MODULE_CACHE:-build/cache}" -target "$(uname -m)-apple-macos14.0" Sources/main.swift -o "$app/Contents/MacOS/MeetingTimer"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
