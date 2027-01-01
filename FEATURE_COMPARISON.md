# Judge Chronos v1 Timing-Style Parity Checklist

Audited on April 20, 2026 against Timing's current public product pages and the shipped Judge Chronos codebase.

Status labels:
- `implemented`: available in the app today
- `partial`: present, but with clear scope or UX gaps
- `missing`: planned for v1 parity but not yet delivered
- `deferred`: intentionally out of scope for the solo-Mac v1

## Scope

Judge Chronos v1 targets Timing's core single-user macOS workflow:
- automatic activity capture
- browser tracking via extensions
- projects and categorization
- reports and exports
- privacy controls
- Mac App Store-safe distribution

The following Timing capabilities are explicitly deferred from v1:
- team collaboration
- web dashboards
- cloud sync
- iPhone phone-log import
- Screen Time import
- third-party automation ecosystem features

## Core Tracking

| Capability | Timing | Judge Chronos | Status | Notes |
|---|---|---|---|---|
| Automatic foreground app tracking | Yes | Yes | `implemented` | Frontmost app changes flow into persisted timeline sessions. |
| Window title capture | Yes | Yes | `implemented` | Uses Accessibility when available and supported by the active distribution channel. |
| Idle detection | Yes | Yes | `implemented` | Idle periods are filtered out of derived sessions. |
| Manual focus sessions | Yes | Yes | `implemented` | Built-in focus presets feed the same session model used by reporting. |
| Historical KnowledgeC import | Yes | Direct app only | `partial` | Available in `Judge Chronos`, intentionally unavailable in `Judge Chronos MAS`. |
| Automatic browser page tracking | Yes | Yes, via extensions | `implemented` | Chrome and Safari extension events now persist into the main activity pipeline. |
| Browser tracking without extensions | Yes | No | `deferred` | v1 standardizes on extension-based page tracking. |
| Timeline / day view | Yes | Yes | `implemented` | Browser and call sessions now appear alongside normal app sessions. |

## Projects, Activities, and Rules

| Capability | Timing | Judge Chronos | Status | Notes |
|---|---|---|---|---|
| Hierarchical projects | Yes | Yes | `implemented` | Repo already supports nested projects and project metadata. |
| Categories / activities | Yes | Yes | `implemented` | Sessions can be categorized manually or by rules. |
| Billable flags and budgets | Yes | Yes | `implemented` | Report and invoice flows consume shared session data. |
| Productivity ratings | Yes | Yes | `implemented` | Existing productivity metadata remains available. |
| Automatic rule-based categorization | Yes | Yes | `implemented` | Rules engine and context fusion continue to drive categorization. |
| Exclusions / private mode | Yes | Yes | `implemented` | User can pause collection and exclude unwanted activity. |
| Tags | Yes | Partial | `partial` | Data model support exists, but tag-driven workflows remain lighter than Timing. |

## Calls and Meetings

| Capability | Timing | Judge Chronos | Status | Notes |
|---|---|---|---|---|
| Post-call logging prompt | Yes | Yes | `implemented` | Call prompts are now wired into app lifecycle and user preferences. |
| Persist accepted calls into reports | Yes | Yes | `implemented` | Accepted calls create normal sessions with `call` as their source. |
| Calendar overlay / context | Yes | Yes | `implemented` | Calendar remains optional and additive. |

## Reports and Export

| Capability | Timing | Judge Chronos | Status | Notes |
|---|---|---|---|---|
| Report builder | Yes | Yes | `implemented` | Report builder is the primary export surface. |
| PDF export | Yes | Yes | `implemented` | Already present in the shipped app. |
| HTML export | Yes | Yes | `implemented` | Retained for v1. |
| CSV export | Yes | Yes | `implemented` | Labeled as CSV / Excel-compatible export. |
| XLSX export | Yes | No | `deferred` | Current exporter is intentionally positioned as CSV, not native XLSX. |
| JSON backup/export | No | Yes | `implemented` | Extra portability feature. |
| Invoicing workflow | Yes | Yes | `implemented` | Invoice/report builder remains available. |

## Privacy, Consent, and Distribution

| Capability | Timing | Judge Chronos | Status | Notes |
|---|---|---|---|---|
| Explicit activity recording consent | Yes | Yes | `implemented` | Consent is now required before ingestion begins. |
| Local-only storage | Partial | Yes | `implemented` | Judge Chronos stores activity locally and does not require accounts. |
| MAS-safe sandboxed build | Yes | Yes | `implemented` | `Judge Chronos MAS` stays within App Sandbox limits. |
| Dual distribution channels | No | Yes | `implemented` | Direct build and MAS build expose different capability envelopes. |
| Privacy manifest | Yes | Yes | `implemented` | `PrivacyInfo.xcprivacy` is bundled with the app. |
| Multi-language UI | Yes | English only | `deferred` | Localization is postponed until after the first v1 release. |

## v1 Summary

Judge Chronos now covers the core Timing-style solo-Mac workflow with these deliberate differences:
- browser tracking uses browser extensions plus a loopback bridge instead of deep browser inspection
- the direct build supports historical KnowledgeC import, while the MAS build does not
- CSV remains the Excel-compatible spreadsheet export for v1; native XLSX is not advertised
- cloud sync, teams, and phone-log style cross-device features remain out of scope

This file is the source-of-truth parity checklist for the open-source project and App Store preparation work.
