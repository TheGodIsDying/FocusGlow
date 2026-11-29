# FocusGlow

FocusGlow is a macOS menu bar app with three visual effects: a glow inside the active app’s Dock icon, a hover glow on window controls, and optional Vista-style system pointers. Open the ⊙ menu bar item to configure the effects.

## Dock glow and window counts

Turn on **Enable Highlight** to light the active app’s Dock icon. When focus changes, the previous icon fades out and the next icon lights up in place. Markers below running apps work even when the Dock’s **Show indicators for open applications** setting is off.

| Document windows | Marker below the icon |
| --- | --- |
| 0 | Short bar |
| 1 | Long bar |
| 2–4 | One segment per window |
| 5 or more | Four segments in a separate color (pink by default) |
| Count unavailable | Plain long bar |

Counts include minimized and native full-screen document windows across displays and Spaces. Tabs in one window count together. Closed pinned apps have no marker. Markers animate as windows open or close, follow icons during a drag, and move to the display where the Dock appears. Reduce Motion disables marker transitions.

In **Appearance…**, choose separate colors for the active icon glow, the active app’s marker, other running apps’ markers, and the five-or-more-window marker. Changes apply immediately and persist across launches.

## Window controls and pointers

- With **Enable Highlight** on, **Traffic Light Hover** lights the close, minimize, or zoom button under the pointer. Each button fades in and out at its own position. Detection depends on the controls exposed by the target app.
- **Vista Pointer** replaces the default arrow, the working-in-background arrow with a trailing ring, and the busy ring. The animated pointers use 24 frames per 0.6-second loop. Reduce Motion selects a still frame.
- An unresponsive app can show the themed busy ring. On macOS 27.2.1, an app that had already displayed the system wait cursor retained its cached artwork until relaunched with the theme enabled. Turning off Vista Pointer or quitting FocusGlow restores the registered artwork. For original wait cursors longer than 24 frames, restoration samples 24 frames and preserves the loop duration and hotspot.

## Build and run

Use an Apple Silicon Mac running macOS 13 or later with the Xcode Command Line Tools installed. From the project directory, run:

```sh
./build.sh
open .build/FocusGlow.app
```

The script compiles the Swift sources, prepares the cursor assets, and signs the application locally. To install it in Applications, copy the built bundle there and launch that copy. In **System Settings → Privacy & Security**, grant Accessibility access to the copy you run. A rebuild that changes the local signature may require renewing that grant.

Choose **Open at Login** to start FocusGlow when you sign in. **Restart** closes the overlays, restores the cursors, then reopens the same app bundle. **Quit** exits and restores the cursors.

Run `./test.sh` for regression tests covering Dock tracking, icon dragging, window counts, marker rendering, colors, overlay panels, traffic-light hover, and pointer artwork. With a single copy running, `zsh Scripts/focusglow-ab.sh 20` measures CPU time and context switches during three phases of about 20 seconds each. It pauses FocusGlow for the middle phase and resumes it afterward.

After two seconds of stable layout, FocusGlow checks Dock geometry about every 0.65 seconds and reconciles all icon positions about every five seconds. App switches, Dock interactions and display changes wake it immediately. Magnification and drag animations retain 60 Hz tracking. Window notifications refresh the affected app. A check of WindowServer’s window numbers catches silent closures, and a ten-second sweep reconciles all running apps.

## macOS compatibility

Dock tracking uses Accessibility. Interactive Space transitions, cross-Space window identification, hover rendering, and cursor registration also use private macOS interfaces that may change between releases. If a Dock overlay would move with the wrong Space, FocusGlow hides it until the transition ends. If a window on another Space cannot be classified, FocusGlow keeps the last reliable count when available. If the dedicated hover surface is unavailable, the glow uses an AppKit panel.

## Origins and artwork

FocusGlow originally took inspiration from DockHighlight by Kageetai. It retains the bundle identifier `com.kageetai.DockHighlight` for continuity with existing installations, preferences, and login items. [Original DockHighlight project](https://github.com/Kageetai/mac-dock-highlight)

The 1× Vista artwork comes from `Resources/VistaCursors.zip`, which includes the publisher’s attribution and license. The 2× and 5× arrows use an outline and gradient fitted to the original arrow. The high-resolution glass rings combine the colours of the original frames with per-pixel shading and a highlight that advances 15° per frame. To reproduce the arrow fit, run `python3 -B Scripts/focusglow-arrow-fit.py` with NumPy installed. The normal build uses Python’s standard library. [Microsoft mouse and pointer design guide](https://learn.microsoft.com/en-us/windows/win32/uxguide/inter-mouse#pointer-shapes)

## License

MIT. See the bundled cursor archive for its artwork license.

### Publishing menu updates

Increment both version fields in `Resources/Info.plist` for each release.
Since 1.1.4, the publisher builds with the same self-signed code signing
identity. On the signing Mac, set `git config --local focusglow.localSigningIdentity <certificate-SHA1>`
once and run `bash build.sh`. The corresponding private key must be available
in Keychain. This build is not Apple-notarized. Switching from the ad hoc
1.1.3 release may require granting Accessibility access again.

For a Developer ID build, set `FOCUSGLOW_SIGN_IDENTITY` to the Developer ID
Application identity when running `bash build.sh`, then notarize and staple it.
Then run
`bash Scripts/package-update.sh` on the Mac holding the matching Sparkle signing
key in the Keychain account `FocusGlow-updates`. Upload both the generated ZIP and
`appcast.xml` from the version directory under `.build/releases` to the latest
GitHub release tagged `v<version>`. The menu checks GitHub Releases on demand.
