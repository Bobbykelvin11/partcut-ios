# PartCut

Free, unlimited, on-device video splitter for iPhone (iOS 16+). No paywalls, no limits, no watermark unless you add your own.

- Split by number of parts, by time interval (15s / 30s / 60s / 90s / 3m / custom), manually at the playhead, or by exact `HH:MM:SS.mmm` timecodes
- Per-clip mute, rename, enable/disable, reorder, delete; estimated file size on every clip
- Crop / framing: Original, 9:16, 1:1, 4:5, 16:9, custom; optional text or logo watermark (off by default)
- Clips with no crop and no watermark are cut with `AVAssetExportPresetPassthrough` (no re-encode: 4K / HDR / 60 fps untouched)
- Import from Photos or Files / iCloud; export to a PartCut album in Photos, Files, or the share sheet
- Projects are saved automatically (Application Support JSON)

Pure-Swift logic lives in `Shared/Core` (SwiftPM target `PartCutCore`) with unit tests: `swift test`.
The app is generated with XcodeGen (`project.yml`) and built unsigned by GitHub Actions (`.github/workflows/build-ipa.yml`).
