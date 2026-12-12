# PartCut

Free, unlimited, on-device video splitter for iPhone (iOS 16+). No paywalls, no limits, no watermark unless you add your own.

- Split by number of parts, by time interval (15s / 30s / 60s / 90s / 3m / custom), manually at the playhead, or by exact `HH:MM:SS.mmm` timecodes
- Per-clip mute, rename, enable/disable, reorder, delete; estimated file size on every clip
- Crop / framing: Original, 9:16, 1:1, 4:5, 16:9, custom; optional text or logo watermark (off by default)
- Clips with no crop and no watermark are cut with `AVAssetExportPresetPassthrough` (no re-encode: 4K / HDR / 60 fps untouched)
- Import with two big buttons: **Pick from Gallery** (PHPicker, iCloud videos download on pick) and **Pick from Files** (iCloud Drive, On My iPhone); export to a PartCut album in Photos, Files, or the share sheet
- Projects are saved automatically (Application Support JSON)

Pure-Swift logic lives in `Shared/Core` (SwiftPM target `PartCutCore`) with unit tests: `swift test`.
The app is generated with XcodeGen (`project.yml`) and built unsigned by GitHub Actions (`.github/workflows/build-ipa.yml`).


## 1.1.0 (2): Viral AI Analyzer
- **Analyze Viral Picks** (Clips tab and the new **Viral** tab) scores every split 0-100 for blow-up potential:
  85-100 Likely to Blow Up (Top Pick), 70-84 Strong Performer, 50-69 Solid Clip, under 50 Low Viral Potential.
- Signals, all measured on the phone: opening 3 s hook punch, loudness, dead air, reaction peaks and pacing (AVAssetReader);
  faces, close-ups, scene cuts and brightness (AVAssetImageGenerator + Vision); spoken hooks via SFSpeechRecognizer (en-US / en-NG / en-GB).
- Platform fit for TikTok, Facebook Reels, Instagram Reels and YouTube Shorts with #1 / #2 best platform badges.
- "Why it can blow up" bullets, tips, and a ready-to-post hook title, caption and hashtags with one Copy button.
- AI cascade (free first): Apple Intelligence on iOS 26+ (weak-linked FoundationModels) -> your own free Groq key (Keychain) -> the offline Smart Viral Scorer (always works).
- Sort by Order or Highest Viral Score, "Viral Picks only" filter, and **Export Top Viral Picks**. Results are saved in the project.
