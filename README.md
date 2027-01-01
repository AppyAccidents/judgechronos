# Judge Chronos

Judge Chronos is an open-source, privacy-first macOS time tracker inspired by apps like Timing. It turns foreground app changes, optional window titles, optional browser visits, calendar overlays, and post-call prompts into a local timeline you can categorize, review, and export.

## What Ships Today
- Local-only activity recording with explicit consent and Private Mode pause
- Timeline sessions backed by persisted storage rather than transient UI state
- Hierarchical projects, categories, rules, and productivity ratings
- Browser tracking through local extensions and a loopback bridge
- Post-call logging prompts that save accepted calls into the same reporting pipeline
- Report Builder with PDF, HTML, and CSV (Excel-compatible) export
- Lossless JSON backup/export of local data
- Optional tip purchases with no feature unlocks

## Distribution Split

### `Judge Chronos`
- Direct build for users who want broader historical activity import
- Can ingest historical activity from `knowledgeC.db`
- May require Full Disk Access depending on the user's setup

### `Judge Chronos MAS`
- Sandboxed Mac App Store build
- Uses foreground app capture, optional Accessibility window titles, optional calendar overlays, optional browser extensions, and optional post-call prompts
- Does not access `KnowledgeC`
- Does not require Full Disk Access

## Browser Tracking
- Chrome: open-source developer install from [extensions/chrome](extensions/chrome)
- Safari: both app targets now bundle a Safari Web Extension, with the open-source runtime files still available in [extensions/safari](extensions/safari)
- Setup guide: [extensions/README.md](extensions/README.md)

## Privacy
- All tracked data stays on-device
- No account required
- No cloud sync in this release
- No third-party analytics SDKs
- Recording can be turned off at any time from onboarding or Settings
- Privacy policy source: [PRIVACY_POLICY.md](PRIVACY_POLICY.md)

## App Store Assets
- Metadata source: [app-store/metadata/en-US](app-store/metadata/en-US)
- Review notes: [APP_STORE_REVIEW_NOTES.md](APP_STORE_REVIEW_NOTES.md)
- Screenshot workflow: [app-store/SCREENSHOTS.md](app-store/SCREENSHOTS.md)
- Support page source: [SUPPORT.md](SUPPORT.md)

## Architecture
1. Extraction and live capture feed `RawEvent` and contextual records into local persistence.
2. `LocalDataStore` owns persisted sessions, browser history, rules, projects, exports, and preferences.
3. `SessionManager` derives timeline sessions from raw activity.
4. `ContextFusionService` enriches sessions with window titles and calendar context.
5. `RulesEngine` applies categorization and privacy rules.
6. Report generators produce PDF, HTML, and CSV exports from the same session source.

## Tech Stack
- Swift / SwiftUI
- SQLite
- PDFKit
- Charts
- Apple Intelligence integration for supported Macs

## License
MIT License
