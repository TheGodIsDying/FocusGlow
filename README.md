# FocusGlow

A macOS menu bar app that highlights the active app in the Dock and lights up a window’s close, minimize or zoom button when the pointer rests on it.

## How it works

FocusGlow lights the active app's Dock icon from within and casts a golden glow around it by default. The effect stays lit while the app has focus. When focus changes, the old icon dims and the new icon lights up in place.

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

This compiles the Swift sources with `swiftc` and assembles a `.app` bundle at `.build/FocusGlow.app`.

The build uses the Vista cursor archive in `Resources/VistaCursors.zip` for 1× artwork and renders the 2× and 5× representations from SVG. The archive includes the publisher's original attribution and license. To try a separate build with another copy of the archive, run `./build.sh --vista-test /path/to/windows-vista.zip`.

The SVG arrow follows the two 1:1 diagonal edges and the horizontal shelf visible in Microsoft's Normal Select illustration. [Microsoft mouse and pointer design guide](https://learn.microsoft.com/en-us/windows/win32/uxguide/inter-mouse#pointer-shapes)

Run `./test.sh` to check Dock tracking, window counts, and marker animations with the Command Line Tools.

## Running

```bash
open .build/FocusGlow.app
```

On first launch, macOS will prompt you to grant Accessibility permission. Go to **System Settings > Privacy & Security > Accessibility** and enable FocusGlow. You may need to restart the app after granting permission.

## Installing

```bash
cp -r .build/FocusGlow.app /Applications/
```

## Usage

Once running, a small icon (⊙) appears in the menu bar. Click it to:

- **Toggle** the highlight on/off
- **Traffic Light Hover** lights the close, minimize, or zoom button under the pointer, including standard controls exposed by other apps. Each button fades in and out in place.
- **Vista Pointer** changes the arrow, working-in-background cursor and app-selected busy cursor. A tapered highlight follows the ring, with moving reflected light on the loading arrow. The animation loops every 0.6 seconds using 24 frames. Reduce Motion displays a still frame.
- **Open at Login** starts FocusGlow when you sign in to your Mac. The checkmark follows your macOS Login Items setting. If macOS requires approval, choose **Allow in Login Items Settings…**.
- **Open Appearance…** to change the active glow, active indicator, other running apps’ indicators, and the indicator for apps with five or more windows. Changes take effect immediately and are saved for the next launch.
- **Restart** reopens FocusGlow after it restores the system cursors and closes its overlays.
- **Quit** closes the app.

By default the focused app has a gold indicator, and other running apps have pale blue indicators. An app with no document windows gets a short bar. One window gets a long bar. Two, three, and four windows divide the same length into two, three, and four equal segments. At five or more windows, the four segments turn pink in both the foreground and background. Closing back to four restores the usual foreground or background color. Minimized document windows count, and tabs in one window share a segment. When the count is unavailable, the app shows a plain long bar.

The custom markers and foreground glow work with the Dock’s “Show indicators for open applications” setting either on or off. FocusGlow uses each tile’s accessibility running state and its matching app process. Pinned apps that are closed have no marker.

Each marker counts the app’s document windows across displays and Spaces, including native full-screen windows. When an app omits a window from its accessibility list, FocusGlow checks window numbers across Spaces and uses WindowServer metadata to distinguish documents from attached toolbars. Accessibility notifications and WindowServer Space membership changes trigger a recount for the affected app. The result updates its existing marker directly. A periodic count catches missed notifications, with an additional check of ordered window numbers on systems that lack Space membership notifications.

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
- During an interactive full-screen switch, FocusGlow places its panels in a transient, app-owned compositor space and follows the Dock icon’s depth. This uses private SkyLight APIs that may change with macOS updates. If the panel is moved with a desktop, the app hides the misplaced glow and restores it after the transition.
- Identifying a previously unseen document on an inactive Space also uses private SkyLight window metadata. If the system cannot identify the window type, FocusGlow keeps its last reliable count or displays the unknown-count indicator on first launch.
- Traffic-light glows use a separate WindowServer connection through private SkyLight and QuartzCore interfaces. If macOS cannot create or position the surface, FocusGlow displays the same Core Animation layers in an AppKit panel.
- Vista Pointer uses the macOS cursor registry. On macOS 27.2.1, a test app launched with the theme active showed the Vista ring when its main thread stopped responding. A test app that had already shown the native wait cursor kept that image after enabling the theme. Relaunching the affected app with Vista Pointer enabled picks up the themed ring. Turning the option off or quitting FocusGlow restores the registered artwork. Wait cursors with more than 24 frames are restored with 24 samples at their original loop duration and hotspot.
- Currently builds for arm64 only (Apple Silicon)

## License

MIT
