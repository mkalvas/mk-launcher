# MK Launcher

Native macOS launcher. Press **⌥Space** to open, **Esc** to dismiss. Change the shortcut from the lightning bolt menu.

- **⚡ → Favorites… → Add Application…** sets a global app shortcut. Click the shortcut to edit or ⊖ to remove. Global shortcuts can override app shortcuts.
- Launch or switch apps by name or abbreviation. Learns your picks.
- Open Finder Favorites. **⌘Return** reveals apps and folders in Finder.
- Preview definitions and open Dictionary.
- Calculate `250 * 15%`. **Return** copies the result.
- `> keyboard shortcuts` searches System Settings.
- `? coffee` searches Firefox’s default engine. Web search also appears last.

Drag to reposition. The panel snaps to guides and remembers its position per display.

## Build and run

Requires Xcode Command Line Tools.

```sh
./build.sh
open ".build/MK Launcher.app"
```
