# MK Launcher

A native macOS menu bar launcher. Build locally with the Xcode Command Line Tools.

```sh
./build.sh
open ".build/MK Launcher.app"
```

Press **⌥Space** or use the lightning bolt menu. If macOS refuses the shortcut, the app tries **⌃⌥Space**. The menu shows the registered shortcut. Quit from that menu before rebuilding. No login item or changes to Spotlight are required.

- Type an app name or abbreviation. Use ↑ and ↓ to select. Return opens or switches to the app. ⌘Return reveals it in Finder. Escape closes the whole panel.
- Type `? coffee` to search with Firefox’s default engine. Normal queries also have a Firefox row at the bottom (↑ from the first result). Only executing a web result sends the query to Firefox.
- Type `> keyboard shortcuts` for System Settings. Settings only appear in this mode.
- Drag the move icon or the margins around the input. Guides snap the search bar to the center horizontally and 60 points below the upper third. Pull past a guide to release. Placement is saved separately per display.
- The second-to-last row for words opens Dictionary. Press ↑ twice from the first row to jump to it. Definitions come from the local macOS dictionary and load independently of app matching.
- Enter arithmetic like `(18+2)*1.15` or `250*15%`. Return copies the result. Supports +, -, *, /, ×, ÷, ^, parentheses, and postfix percent (divide by 100). Uses floating-point arithmetic and a decimal point.
- Previously chosen app abbreviations are saved in local preferences. Exact app names take priority.

The app scans /Applications, ~/Applications, /System/Applications, and the CoreServices Applications directory at startup and every two minutes. It also includes Finder and regular running apps. It does not query Spotlight. The menu bar app uses an ad hoc signature for local use.

## Tests

```sh
./build.sh test
./build.sh
".build/MK Launcher.app/Contents/MacOS/MKLauncher" --smoke-test
```

The benchmark measures synchronous matching and arithmetic dispatch over 10,000 queries. It excludes rendering, icon retrieval, dictionary lookup, and target application startup. The panel test requires a desktop session and intercepts external actions.

## Settings and Finder Favorites

Settings panes and search terms are read from local System Settings extensions at startup. Select a gear result to open System Settings. The URL scheme and individual anchors vary by macOS release. A result may open its containing pane instead of focusing a control. This integration does not change any setting.

Finder Favorites refresh in the background every two minutes. Reopen the panel to use the latest snapshot. Return opens a folder, and ⌘Return reveals it. Only available folders in the sidebar favorites list are included. Files, packages and folder contents are excluded. The legacy LSSharedFileList API is deprecated and might stop working in a future macOS release. No Full Disk Access is needed on the tested Mac.
