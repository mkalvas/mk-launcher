<img src="AppIcon.png" width="112" height="112" alt="MK Launcher icon">

# MK Launcher

Native macOS launcher. Press **⌥Space** to open, **Esc** to dismiss. Change the shortcut from the `>_` menu.

- **`>_` → Favorites… → Add Application…** sets a global app shortcut. Click the shortcut to edit or ⊖ to remove. Global shortcuts can override app shortcuts.
- Launch or switch apps by name or abbreviation. Learns your picks.
- Open Finder Favorites. **⌘Return** reveals apps and folders in Finder.
- Preview definitions and open Dictionary.
- Calculate `250 * 15%`. **Return** copies the result.
- `> keyboard shortcuts` searches System Settings.
- `? coffee` searches Firefox’s default engine. Web search also appears last.

Drag to reposition. The panel snaps to guides and remembers its position per display.

## Install

Requires Xcode Command Line Tools.

```sh
./build.sh install
```

Builds, installs to `~/Applications/MK Launcher.app`, and launches it. Update with `git pull --ff-only && ./build.sh install`.

Use `./build.sh` to build only or `./build.sh test` to run tests.
