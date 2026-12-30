# Meeting Timer
A native menu bar countdown for macOS 14 or later. The countdown shows days and hours when applicable and always shows minutes. The menu shows the next three timed events with their start time, calendar and EventKit source. Click an event title to open it in Apple Calendar. All-day, cancelled, declined and already-started events are skipped in the countdown and menu.

Meeting Timer plays a knock at the time-based alerts for timed events synced to macOS, while the app is running and your Mac is awake.

Open this folder in Codex to customize the app. Edit Sources/main.swift. The draw method formats the countdown and shortens long titles. The refresh method selects the upcoming events and menuNeedsUpdate builds the menu.

## Build and run
With Apple's Xcode Command Line Tools installed, run these commands from this folder.

    ./build.sh
    open build/MeetingTimer.app

The script builds for your Mac’s architecture and signs the app locally. Quit any running copy before opening a rebuild. For regular use, copy the app to Applications and enable Launch at Login in its menu. Allow calendar access when prompted.
## Debug
To debug it, place the following definition in the `launch.json` file in the .vscode directory:
```
{
    "name": "Debug Meeting Timer",
    "type": "swift",
    "request": "launch",
    "stopOnEntry": false,
    "program": "${workspaceFolder}/build/MeetingTimer.app/Contents/MacOS/MeetingTimer",
    "cwd": "${workspaceFolder}",
    "preLaunchTask": "Build Meeting Timer"
}
```
You also need a file `tasks.json` in the .vscode directory, to build the app before debugging it, with the following content:
```
{
  "version": "2.0.0",
  "tasks": [{
    "label": "Build Meeting Timer",
    "type": "process",
    "command": "/bin/bash",
    "args": ["${workspaceFolder}/build.sh"],
    "problemMatcher": []
  }]
}
```