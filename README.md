# Meeting Timer
A native menu bar countdown for macOS 14 or later. Each menu entry shows its start time, calendar and EventKit source. Calendars must be available to macOS. All-day, cancelled, declined and already-started events are skipped.

Open this folder in Codex to customize the app. Edit Sources/main.swift. The draw method formats the countdown and shortens long titles. The refresh method selects the upcoming events and menuNeedsUpdate builds the menu.

## Build and run
With Apple's Xcode Command Line Tools installed, run these commands from this folder.

    ./build.sh
    open build/MeetingTimer.app

The script builds for your Mac’s architecture and signs the app locally. Quit any running copy before opening a rebuild. For regular use, copy the app to Applications and enable Launch at Login in its menu. Allow calendar access when prompted.
