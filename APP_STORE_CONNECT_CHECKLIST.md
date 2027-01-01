# App Store Connect Checklist

Use this checklist for the `Judge Chronos MAS` listing and submission workflow.

## App Record

- App name: `Judge Chronos`
- Platform: macOS
- Bundle ID: `berkerceylan.Judge-Chronos-MAS`
- Price: Free
- Category: Productivity

## Metadata

- Description should describe the MAS build accurately:
  - sandboxed app
  - local-only activity storage
  - optional Accessibility, Calendar, and browser-extension workflows
  - optional tip purchases with no feature unlock
- Source copy from `app-store/metadata/en-US/`.
- Screenshots should only show MAS-supported flows.
- Screenshot planning lives in `app-store/SCREENSHOTS.md`.
- Privacy Policy URL should explain local-only storage and optional permissions.
- Source policy lives in `PRIVACY_POLICY.md`.
- Support URL should point to the project support surface.
- Source support page lives in `SUPPORT.md`.
- Promotional text, subtitle, and keywords should avoid promising unsupported team/cloud features.

## In-App Purchases

- `tip.small`
- `tip.medium`
- `tip.large`

For each product:
- display name is localized if needed
- description makes clear it is an optional tip
- screenshot/review asset is present
- no copy implies feature gating

## Review Notes

- Paste the current template from `APP_STORE_REVIEW_NOTES.md`.
- Explicitly mention:
  - Accessibility use for active window titles
  - Calendar use for meeting overlays
  - localhost browser-extension bridge
  - local-only data handling
  - the MAS-vs-direct capability split

## Before Submission

- Attach the correct build to the macOS version.
- Confirm the version metadata matches the archived build.
- Confirm the privacy manifest is present in the built app.
- Confirm the review contact information is filled in.
- Confirm optional tip IAPs are ready for review if they are part of the release.
