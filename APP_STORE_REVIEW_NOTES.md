# Judge Chronos Mac App Store Review Notes

Use this template when submitting `Judge Chronos MAS` to App Review.

## Reviewer Summary

Judge Chronos MAS is a sandboxed, local-first macOS time tracking app. It records productivity context on-device using:
- frontmost app changes
- optional window title capture through Accessibility permission
- optional Calendar overlays
- optional browser activity received from browser extensions through a localhost bridge
- optional post-call logging prompts

The Mac App Store build does not access KnowledgeC, does not require Full Disk Access, and does not upload activity data to any external service.

## Permissions Used

- Accessibility: optional, used to read active window titles for better activity naming
- Calendars: optional, used to overlay meetings/events alongside tracked work
- Network server entitlement: used only for a loopback localhost listener so the browser extensions can send page activity into the app

## Browser Extensions

The browser extensions send page metadata to `http://127.0.0.1:8765` while the app is running. The listener is intended for loopback-only traffic and requires the current app-generated bridge token. This communication stays entirely on-device and is used only when the user enables browser tracking.

Tracked browser fields:
- URL
- domain
- page title
- tab focus / blur state
- timestamps

## Privacy and Data Handling

- all activity data stays on the user's Mac
- no account is required
- no analytics SDKs or third-party tracking are used
- recording can be disabled from onboarding or Settings at any time
- optional tip purchases do not unlock features

## Distribution Split

`Judge Chronos`:
- direct download build
- may import historical activity from KnowledgeC
- may rely on Full Disk Access where supported by the user

`Judge Chronos MAS`:
- sandboxed Mac App Store build
- uses foreground app, optional window titles, optional calendar context, and optional browser extensions
- does not read protected system history databases

## Suggested Notes Block

```text
Judge Chronos MAS is a sandboxed, local-only macOS time tracking app.

The app records activity only after the user grants consent in onboarding or Settings. Optional permissions include Accessibility for active window titles and Calendar access for meeting overlays.

Browser tracking is optional and uses browser extensions that send page metadata to a localhost listener inside the app. This traffic never leaves the device and requires the current bridge token.

The Mac App Store build does not access KnowledgeC and does not require Full Disk Access.

In-App Purchases are optional consumable tips and do not unlock features.
```
