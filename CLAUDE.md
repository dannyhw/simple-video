# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Build & Test Commands

All commands run from the `SimpleVideo/` directory:

```bash
# Build
xcodebuild build -project SimpleVideo.xcodeproj -scheme SimpleVideo -configuration Debug -destination 'platform=macOS'

# Run all tests
xcodebuild test -project SimpleVideo.xcodeproj -scheme SimpleVideo -configuration Debug -destination 'platform=macOS'

# Run a single test
xcodebuild test -project SimpleVideo.xcodeproj -scheme SimpleVideo -configuration Debug -destination 'platform=macOS' \
  -only-testing:SimpleVideoTests/ProjectViewModelTests/testSetSectionAction_updatesAndRebuilds

# Open the built app
open ~/Library/Developer/Xcode/DerivedData/SimpleVideo-*/Build/Products/Debug/SimpleVideo.app
```

No external dependencies — uses only Apple frameworks (SwiftUI, AVFoundation, AVKit, CoreMedia).

## Architecture

macOS SwiftUI app for non-linear video editing. MVVM with Swift 5.9 `@Observable` macro (not `@ObservedObject`).

### Core Flow

`VideoProject` (model) holds the source `AVAsset`, a list of `TimelineMarker` split points, and derived `VideoSection` segments. Each section has a `SectionAction`: `.keep`, `.remove`, `.mute`, or `.speedUp(multiplier:)`.

`ProjectViewModel` owns the project, player, and undo state. When sections/markers change, it calls `rebuildCompositionIfNeeded()` which uses `CompositionBuilder` to create an `AVMutableComposition` reflecting the edits, then swaps it into the `AVPlayer` for real-time preview.

`ExportViewModel` handles async export via `VideoExporter`, which uses `AVAssetExportSession` with preset-specific bitrate/resolution settings.

### Key Services

- **CompositionBuilder** — Builds `AVMutableComposition` from project state. Iterates sections, inserting/scaling/skipping time ranges. Only creates `AVVideoComposition` when source video has non-identity transform (e.g. iPhone portrait).
- **TimelineCoordinateConverter** — Converts between screen X position, composition time, and source video fraction. Accounts for removed sections and speed changes. Used by `TimelineView` for all coordinate math.
- **ThumbnailGenerator** — Actor that generates ~30 thumbnails async via `AVAssetImageGenerator`.
- **VideoExporter** — Wraps `AVAssetExportSession` with progress polling and cancellation.

### Undo System

`ProjectViewModel` uses `UndoManager` with full state snapshots (markers + sections + selection). `snapshotState()` captures before mutation, `registerUndo()` records the restore closure. Merging adjacent removed sections happens inside `setSectionAction` before undo registration, so the merge is part of the same undo group.

### Testing

Tests in `SimpleVideoTests/`. Key helpers in `TestHelpers.swift`:
- `TestVideoGenerator.makeTestVideo(duration:)` — Creates minimal real video files (async)
- `makePopulatedProject(duration:markerTimes:actions:)` — Factory for unit tests that don't need real video
- `MockAsset` — AVAsset subclass with mock duration; cannot be used with `rebuildCompositionIfNeeded()` (crashes on `-tracks`)

Tests that call VM methods triggering rebuild (e.g. `setSectionAction`, `addSplit`) must use `makeVMWithRealVideo()` (async). Pure computation tests can use `makePopulatedProject()`.

## Workflow

Write tests for all changes, and write them before making the changes (TDD). Run the new tests first to confirm they fail, then implement the feature/fix, then run tests again to confirm they pass.

## Conventions

- CMTime uses 600 timescale throughout
- All editable entities use `UUID` for identity
- Marker times are clamped to `[0.01s, duration - 0.01s]`
- Markers within 0.05s of each other are considered duplicates
