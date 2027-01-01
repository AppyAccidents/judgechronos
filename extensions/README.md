# Judge Chronos Browser Extensions

Browser extensions for Judge Chronos page tracking.

Supported browsers:
- Google Chrome
- Safari

## Architecture

Judge Chronos uses a loopback bridge instead of native messaging:

```text
Browser Extension -> http://127.0.0.1:8765 -> Judge Chronos app
```

The app listens only while browser tracking is enabled, recording consent is enabled, and Private Mode is off. Completed browser visits are persisted into the same session pipeline used for the timeline, reports, invoices, and rule-based categorization.

Each extension must send the current bridge token from the app in the `X-Judge-Chronos-Token` header. The token is shown in the Browser screen under `Bridge Setup`.

## Data Sent

The extensions send:
- URL
- domain
- page title
- timestamps
- tab identifier
- active / inactive / blur / closed events

All communication stays on the local machine.

## Chrome Extension

Development install:
1. Open `chrome://extensions/`
2. Enable Developer Mode
3. Click `Load unpacked`
4. Select `extensions/chrome`

The Chrome background service worker posts browser activity to the app over loopback HTTP.

## Safari Extension

There are now two Safari paths in the repo:
- Source runtime files for the open-source extension at `extensions/safari`
- Bundled Safari app-extension targets in the Xcode project for both the direct app and the Mac App Store app, sourced from `Judge Chronos/Judge Chronos Safari Extension`

Current status:
- both app targets embed a Safari extension inside the app
- the extension event model matches the Chrome extension payloads
- the open-source Safari files remain in the repo for inspection and development

## Message Types

- `CONNECTED`
- `URL_ACTIVE`
- `URL_INACTIVE`
- `BROWSER_BLUR`
- `TAB_CLOSED`

## Testing

1. Launch Judge Chronos.
2. Grant activity recording consent.
3. Enable browser tracking in onboarding or Settings.
4. Open Judge Chronos, go to `Browser`, and copy the current bridge token.
5. Install the extension in Chrome, or enable the bundled Safari extension from the Judge Chronos app in Safari Settings, and paste the token into the extension popup.
6. Visit a few pages and confirm they appear in the Browser view and the timeline.

## Troubleshooting

If pages do not appear:
- make sure the app is running
- make sure recording consent is enabled
- make sure browser tracking is enabled in the app
- make sure the extension token matches the current app token
- confirm nothing else is occupying port `8765`
- check the browser console for failed `fetch` requests to `127.0.0.1:8765`
