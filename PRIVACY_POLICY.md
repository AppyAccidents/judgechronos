# Judge Chronos Privacy Policy

Last updated: April 20, 2026

Judge Chronos is designed to keep activity tracking local to your Mac.

## What Judge Chronos Stores
- tracked app sessions
- optional window titles when Accessibility access is granted
- optional browser page visits received from browser extensions
- optional calendar meeting overlays when Calendar access is granted
- optional post-call notes you choose to save
- local settings, rules, projects, categories, reports, and exports

## What Judge Chronos Does Not Do
- no account creation
- no cloud sync in this release
- no third-party analytics SDKs
- no advertising identifiers
- no sale of personal data

## Permissions
- Accessibility: optional, used to read active window titles for better session naming
- Calendars: optional, used to correlate tracked sessions with calendar events
- Browser bridge: optional, used only when you enable browser tracking; extensions send page metadata to `127.0.0.1:8765` on the same Mac

## Browser Data
When browser tracking is enabled, the extensions can send:
- URL
- domain
- page title
- timestamps
- tab focus and blur state

This traffic stays on the local device and requires the app's current bridge token.

## Your Controls
- Activity recording can be enabled or disabled from onboarding or Settings
- Private Mode pauses realtime capture
- Browser tracking and post-call prompts can be disabled independently
- Local data can be exported as JSON and report files

## Data Retention
Judge Chronos stores data locally until you delete it, replace the local store, or remove the app and its data files.

## Contact
Support and contact information live in [SUPPORT.md](SUPPORT.md).
