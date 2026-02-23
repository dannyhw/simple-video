# SimpleVideo

A lightweight macOS video editor for quickly trimming, splitting, and exporting clips. Built with SwiftUI and AVFoundation — no external dependencies.

## Features

- **Split & trim** — Add split points on the timeline to divide a video into sections
- **Section actions** — Mark sections to keep, remove, mute, or speed up
- **Real-time preview** — Edits are reflected immediately in the player via live composition rebuilding
- **Export presets** — One-click export optimized for Twitter/X, YouTube, and LinkedIn
- **Undo/redo** — Full undo support for all editing operations
- **Keyboard-driven** — Space to play/pause, S to split, arrow keys to step, Delete to remove splits

## Requirements

- macOS 14+
- Xcode 15+

## Build & Run

```bash
# Build
xcodebuild build -project SimpleVideo.xcodeproj -scheme SimpleVideo -configuration Debug -destination 'platform=macOS'

# Run tests
xcodebuild test -project SimpleVideo.xcodeproj -scheme SimpleVideo -configuration Debug -destination 'platform=macOS'

# Open the built app
open ~/Library/Developer/Xcode/DerivedData/SimpleVideo-*/Build/Products/Debug/SimpleVideo.app
```

## Architecture

MVVM using Swift 5.9's `@Observable` macro.

- **Models** — `VideoProject` holds the source asset, timeline markers, and derived sections with actions
- **ViewModels** — `ProjectViewModel` manages playback, editing, and undo; `ExportViewModel` handles async export
- **Services** — `CompositionBuilder` creates `AVMutableComposition` from project state; `TimelineCoordinateConverter` maps between screen coordinates and video time; `VideoExporter` wraps `AVAssetExportSession`
