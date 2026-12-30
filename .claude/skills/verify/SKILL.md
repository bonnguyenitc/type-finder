---
name: verify
description: Build, launch and drive TypeFinder to check a change in the real app.
---
- Build: `./build.sh`. Launch `dist/TypeFinder.app/Contents/MacOS/TypeFinder` from the terminal so it inherits the terminal's file access and shows no permission prompts. Add `-NSRequiresAquaSystemAppearance YES` for light mode.
- Accessibility sees no windows while the app is on another Space: set the process frontmost with System Events first.
- Capture with `screencapture -l<window id>`, never a screen region (other apps' windows end up in it).
- Flows worth driving: pick a type, switch type after the scan (must be instant), stop mid-scan, sort Ảnh by name (100k+ rows), custom `.app`, invalid `a/b`, Toàn máy, Space for Quick Look, double-click, right-click.
- Row updates must stay cheap: SwiftUI `Table` hung here with a few thousand rows, which is why `FileTable` wraps NSTableView.
- If the user has the app open, do not kill it: copy the bundle, rename the executable, give it another CFBundleIdentifier and re-sign. That also keeps saved types out of their preferences.
