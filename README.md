# DockHighlight

A lightweight macOS menu bar app that highlights the dock icon of the currently focused application. Always know at a glance which app will receive your keyboard shortcuts.

## How it works

DockHighlight draws a colored pill indicator below the active app's dock icon — like the standard macOS running dot, but wider and in a customizable color. When you switch apps, the indicator smoothly animates to the new icon.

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

The colored pill indicator will appear below whichever app currently has focus. Apps not pinned to the dock (or only in the recent apps section) won't show an indicator.

## Architecture

| File | Purpose |
|------|---------|
| `DockHighlightApp.swift` | `@main` entry point, `MenuBarExtra` |
| `AppDelegate.swift` | Wires observation → dock lookup → overlay |
| `ActiveAppObserver.swift` | Listens for `NSWorkspace.didActivateApplicationNotification` |
| `DockAccessibility.swift` | Uses `AXUIElement` to find dock icon positions |
| `HighlightOverlayController.swift` | Manages the transparent click-through overlay window |
| `HighlightView.swift` | Draws the pill indicator with a soft glow |
| `PermissionChecker.swift` | Checks/prompts for Accessibility permission |
| `AppState.swift` | Shared `ObservableObject` state |
| `MenuBarView.swift` | SwiftUI menu bar dropdown UI |

## Known limitations

- The app must **not** be sandboxed (Accessibility API requires it)
- If the focused app is not in the dock, the indicator hides
- Dock auto-hide: the indicator tracks positions but may not be visible when the dock is hidden
- Currently builds for arm64 only (Apple Silicon)

## License

MIT
