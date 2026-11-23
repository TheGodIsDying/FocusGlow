# CLAUDE.md

## Project overview

DockHighlight is a macOS menu bar app (Swift/SwiftUI) that highlights the dock icon of the currently focused application with a colored pill indicator.

## Build & run

```bash
./build.sh                              # Compiles and creates .build/DockHighlight.app
open .build/DockHighlight.app           # Launch the app
```

The build script uses `swiftc` directly (not SPM or Xcode) — the Command Line Tools SPM has a broken PackageDescription linker on this machine.

## Key technical details

- **No sandbox**: The app requires Accessibility API access (`AXUIElement`), which does not work from sandboxed apps.
- **LSUIElement**: The app is an agent (no dock icon) — configured via `Resources/Info.plist`.
- **Coordinate systems**: The Accessibility API returns coordinates with a top-left origin; AppKit's `NSWindow` uses bottom-left origin. Conversion happens in `HighlightOverlayController.convertAXFrameToScreen()`.
- **Dock AX hierarchy**: `AXApplication` (Dock) → `AXList` → `AXDockItem` children. Each item has `kAXTitleAttribute`, `kAXPositionAttribute`, `kAXSizeAttribute`. The AX frame is the full cell (e.g. 48x60) — the icon is the top square portion, and the bottom ~12px is the running indicator dot area.
- **Window level**: The overlay uses `kCGMainMenuWindowLevel + 1` to render above the Dock.
- **Target**: arm64-apple-macosx13.0, Swift 5 language mode.

## File structure

- `Sources/DockHighlight/` — All Swift source files
- `Resources/Info.plist` — App bundle metadata
- `build.sh` — Build script (swiftc + app bundle assembly)
- `Package.swift` — SPM manifest (present but not used for building due to CLT issue)

## Testing

Run `./test.sh` for the refresh scheduling regression tests. Manual testing:
1. Build and launch
2. Grant Accessibility permission when prompted
3. Switch between apps — the colored pill should appear below the active app's dock icon
4. Toggle on/off and change color via the menu bar dropdown

## Debug logging

To enable debug logging, add calls to the `debugLog()` helper in `AppDelegate.swift`. Logs write to `/tmp/dockhighlight.log`.
