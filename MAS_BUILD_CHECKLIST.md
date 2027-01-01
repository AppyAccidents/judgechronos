# Judge Chronos MAS Build Checklist

This checklist is the operational handoff for producing and validating the Mac App Store build.

## Build Targets

- `Judge Chronos`
  Direct distribution build with historical KnowledgeC import when the user grants the required access.
- `Judge Chronos MAS`
  Sandboxed Mac App Store build that relies on foreground app tracking, optional Accessibility window titles, optional Calendar overlays, and optional browser extensions.

## Preflight

- Confirm `Judge Chronos MAS` builds successfully with:
  `xcodebuild -project 'Judge Chronos/Judge Chronos.xcodeproj' -scheme 'Judge Chronos MAS' -destination 'platform=macOS' build`
- Confirm `Judge Chronos` tests pass with:
  `xcodebuild -project 'Judge Chronos/Judge Chronos.xcodeproj' -scheme 'Judge Chronos' -destination 'platform=macOS' test`
- Verify `Judge Chronos/Judge Chronos/PrivacyInfo.xcprivacy` is bundled into the app.
- Verify App Sandbox remains enabled for the MAS target.
- Verify the MAS entitlements only include what the sandboxed build actually uses.
- Verify the browser bridge binds to localhost only and works when browser tracking is enabled.
- Verify onboarding and Settings both expose:
  - activity recording consent
  - browser tracking enablement
  - post-call logging prompt enablement

## Functional Checks

- Launch the MAS app on a clean user account or simulator-like environment.
- Confirm the app does not start ingesting activity until recording consent is granted.
- Confirm foreground app activity appears in the timeline after consent.
- Confirm browser activity appears in the Browser view and persists into the timeline/reporting pipeline.
- Confirm disabling browser tracking stops the loopback bridge.
- Confirm accepted post-call prompts create normal sessions and appear in reports.
- Confirm report export labels say `CSV (Excel-compatible)` rather than `XLSX`.
- Confirm Private Mode pauses real-time capture surfaces.

## Submission Assets

- Screenshots reflect the MAS-safe feature set only.
- Marketing copy does not mention KnowledgeC, Full Disk Access, or unsupported historical import for the MAS build.
- Metadata emphasizes:
  - local-only storage
  - optional permissions
  - open-source and privacy-first positioning
  - optional tip IAPs with no feature unlock
- Review notes are copied from `APP_STORE_REVIEW_NOTES.md`.

## Release Validation

- Archive `Judge Chronos MAS` in Release configuration.
- Validate the signed app and exported archive from Xcode Organizer.
- Confirm StoreKit tip products load correctly in the sandbox.
- Confirm build number, version, and bundle identifier match App Store Connect.
- Submit the app and optional tip IAPs in the same review cycle when needed.
