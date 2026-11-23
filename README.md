# DockHighlight

A lightweight macOS menu bar app that highlights the dock icon of the currently focused application. Always know at a glance which app will receive your keyboard shortcuts.

## How it works

DockHighlight lights the active app's Dock icon from within and casts a golden glow around it. The menu bar color picker changes the glow color. The effect stays lit while the app has focus. When focus changes, the old icon dims and the new icon lights up in place.

The app runs entirely in the menu bar (no dock icon of its own) and uses the macOS Accessibility API to locate dock icon positions.

## Requirements

- macOS 13 (Ventura) or later
- Apple Silicon (arm64)
- **Accessibility permission** — the app needs access to read dock icon positions via the Accessibility API

## Building

No Xcode project required. Build from the terminal:

```bash
./build.sh
```

This compiles the Swift sources with `swiftc` and assembles a `.app` bundle at `.build/DockHighlight.app`.

Run `./test.sh` to check Dock tracking, window counts, and marker animations with the Command Line Tools.

## Running

```bash
open .build/DockHighlight.app
```

On first launch, macOS will prompt you to grant Accessibility permission. Go to **System Settings > Privacy & Security > Accessibility** and enable DockHighlight. You may need to restart the app after granting permission.

## Installing

```bash
cp -r .build/DockHighlight.app /Applications/
```

## Usage

Once running, a small icon (⊙) appears in the menu bar. Click it to:

- **Toggle** the highlight on/off
- **Change the highlight color** via the color picker
- **Quit** the app

The focused app gets the bright glow. A pale blue bar marks each running Dock item and takes the accent color in the foreground. An app with no document windows gets a short bar. One window gets a long bar. Two, three, and four windows divide the same length into two, three, and four equal segments. Four segments also represent higher counts. Minimized document windows count, and tabs in one window share a segment. When the count is unavailable, the app shows a plain long bar.

The custom markers and foreground glow work with the Dock’s “Show indicators for open applications” setting either on or off. DockHighlight uses each tile’s accessibility running state and its matching app process. Pinned apps that are closed have no marker.

Bars grow, shrink, and split as the window count changes. The markers follow moving Dock icons and ease into place when the Dock reports a new slot in a single step. The system’s Reduce Motion setting turns off these transitions.

When you drag an icon along the Dock, its marker follows the point where you grabbed it, even while the Dock temporarily removes that icon from its accessibility list. Releasing the icon returns the marker to the reported slot. On multiple displays, moving the pointer to another screen’s Dock edge briefly speeds up detection. The overlay moves once the Dock appears on that screen.

## Architecture

| File | Purpose |
|------|---------|
| `DockHighlightApp.swift` | `@main` entry point, `MenuBarExtra` |
| `AppDelegate.swift` | Wires observation → dock lookup → overlay |
| `ActiveAppObserver.swift` | Listens for `NSWorkspace.didActivateApplicationNotification` |
| `DockAccessibility.swift` | Uses `AXUIElement` to find dock icon positions |
| `HighlightOverlayController.swift` | Manages the transparent click-through overlay window |
| `HighlightView.swift` | Lights the icon artwork and draws the outer glow |
| `PermissionChecker.swift` | Checks/prompts for Accessibility permission |
| `AppState.swift` | Shared `ObservableObject` state |
| `MenuBarView.swift` | SwiftUI menu bar dropdown UI |

## Known limitations

- The app must **not** be sandboxed (Accessibility API requires it)
- If the focused app is not in the dock, the indicator hides
- Dock auto-hide: the indicator tracks positions but may not be visible when the dock is hidden
- During an interactive full-screen switch, DockHighlight places its panels in a transient, app-owned compositor space and follows the Dock icon’s depth. This uses private SkyLight APIs that may change with macOS updates. If the panel is moved with a desktop, the app hides the misplaced glow and restores it after the transition.
- Currently builds for arm64 only (Apple Silicon)

## License

MIT
