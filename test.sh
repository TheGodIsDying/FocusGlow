#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build/module-cache
xcrun swiftc -swift-version 5 -module-cache-path .build/module-cache \
    Sources/DockHighlight/DockRefreshSchedule.swift Sources/DockHighlight/DockDisplayHandoff.swift \
    Tests/DockRefreshScheduleTests.swift \
    -o .build/test-refresh-schedule
.build/test-refresh-schedule
xcrun swiftc -swift-version 5 -module-cache-path .build/module-cache \
    Sources/DockHighlight/DockIconSlot.swift Tests/DockIconSlotTests.swift \
    -o .build/test-icon-slot
.build/test-icon-slot
xcrun swiftc -swift-version 5 -module-cache-path .build/module-cache \
    Sources/DockHighlight/DockIconDrag.swift Sources/DockHighlight/DockIconSlot.swift \
    Sources/DockHighlight/DockDragGeometryReads.swift Sources/DockHighlight/DockDragPresentation.swift \
    Tests/DockIconDragTests.swift -o .build/test-icon-drag
.build/test-icon-drag
xcrun swiftc -swift-version 5 -module-cache-path .build/module-cache \
    Sources/DockHighlight/DockWindowState.swift Tests/DockWindowStateTests.swift \
    -o .build/test-window-state
.build/test-window-state
xcrun swiftc -swift-version 5 -module-cache-path .build/module-cache \
    Sources/DockHighlight/DockRunningIndicator.swift Sources/DockHighlight/DockWindowState.swift \
    Sources/DockHighlight/HighlightView.swift Tests/DockRunningIndicatorTests.swift \
    -o .build/test-running-indicator
.build/test-running-indicator
xcrun swiftc -swift-version 5 -module-cache-path .build/module-cache \
    Sources/DockHighlight/AppState.swift Sources/DockHighlight/DockHighlightPalette.swift \
    Sources/DockHighlight/DockWindowState.swift Sources/DockHighlight/HighlightView.swift \
    Tests/DockHighlightPaletteTests.swift -o .build/test-palette
.build/test-palette
xcrun swiftc -swift-version 5 -module-cache-path .build/module-cache \
    Sources/DockHighlight/DockOverlayPanel.swift Tests/DockOverlayPanelTests.swift \
    -o .build/test-overlay-panel
.build/test-overlay-panel
xcrun swiftc -swift-version 5 -module-cache-path .build/module-cache \
    Sources/DockHighlight/TrafficLightSurface.swift Sources/DockHighlight/TrafficLightGlow.swift \
    Sources/DockHighlight/AccessibilityWindowID.swift Sources/DockHighlight/TrafficLightHover.swift Tests/TrafficLightGlowTests.swift \
    -o .build/test-traffic-light-glow
.build/test-traffic-light-glow "$@"
vista_test_dir=.build/test-vista-assets
mkdir -p "$vista_test_dir"
/usr/bin/python3 -B Scripts/prepare-vista-pointers.py Resources/VistaCursors.zip "$vista_test_dir/VistaPointer.plist" "$vista_test_dir/svg"
xcrun swiftc -swift-version 5 -module-cache-path .build/module-cache \
    Sources/DockHighlight/GlassPointerArtwork.swift Sources/DockHighlight/VistaPointerAssets.swift \
    Sources/DockHighlight/GlassPointerTheme.swift Tests/GlassPointerArtworkTests.swift -o .build/test-glass-pointer
.build/test-glass-pointer "$vista_test_dir/VistaPointer.plist"
