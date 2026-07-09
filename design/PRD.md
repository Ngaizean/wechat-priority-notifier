# PRD: WeChat Priority Notifier

Status: Draft for implementation
Owner: Ngaizean
Date: 2026-07-05

## 1. Product Summary

WeChat Priority Notifier is a personal macOS menu bar utility that reduces WeChat notification noise. It monitors local macOS Notification Center records for WeChat for Mac, filters them against an important-contact rule list, and only re-emits popup notifications for messages that matter.

The tool is intentionally local-first and self-use. It does not modify WeChat, does not inject into system processes, and does not upload notification content to any remote service by default.

## 2. Problem

WeChat for Mac produces a mix of important and low-priority notifications. macOS can filter by app, but not by WeChat contact. WeChat has per-chat mute settings, but managing this manually is tedious and does not give a programmable rule layer.

The user wants:

- WeChat can keep receiving messages.
- Non-important WeChat messages should not create distracting popups.
- Important contacts should still break through quickly.
- The solution can be self-use and permission-heavy if it is reliable.

## 3. Goals

1. Only show macOS popup notifications for configured important WeChat contacts or groups.
2. Keep all filtering local on the Mac.
3. Avoid code injection, SIP changes, WeChat binary modification, or WeChat message DB parsing.
4. Provide a clear setup flow for Full Disk Access and WeChat notification settings.
5. Provide a debuggable first version that can calibrate the exact shape of WeChat notification records on this machine.
6. Keep normal CPU and memory usage low enough for always-on menu bar operation.

## 4. Non-Goals

- Filter every macOS app's notifications.
- Sync rules across devices.
- Build an App Store distributable app.
- Replace WeChat's UI.
- Read encrypted WeChat chat history.
- Guarantee compatibility with every future macOS or WeChat release without parser updates.
- Use a remote LLM to classify private messages by default.

## 5. Target Environment

Initial local target:

- macOS: 26.5, build 25F71
- WeChat: 4.1.5
- WeChat path: `/Applications/WeChat.app`
- WeChat bundle id: `com.tencent.xinWeChat`
- Notification Center DB expected path: `~/Library/Group Containers/group.com.apple.usernoted/db2/db`
- Full Disk Access: required

## 6. Recommended Technical Route

### Primary Route

```mermaid
flowchart LR
    A[WeChat for Mac notification] --> B[macOS Notification Center DB]
    B --> C[Read-only DB poller]
    C --> D[Binary plist parser]
    D --> E[WeChat event extractor]
    E --> F[Important contact rule engine]
    F -->|Important| G[Re-emit notification from this app]
    F -->|Not important| H[Suppress / optionally log metadata]
```

The user configures WeChat's native macOS notification style so original WeChat notifications do not show banners or sounds, but still reach Notification Center records. The new app reads those local records and shows its own clean popup only when rules match.

### Why This Beats Accessibility-First

Accessibility can read visible notification banners, but by the time it reads them, the banner may already have appeared. That does not satisfy "only important contacts pop up."

Notification Center DB reading is better because the original notification can be made quiet while the app decides whether to re-emit a popup.

### Fallback Route

If DB records do not expose enough WeChat sender metadata, add an optional Accessibility fallback:

```mermaid
flowchart LR
    A[WeChat UI / Notification Center UI] --> B[Accessibility observer]
    B --> C[Visible title/body extraction]
    C --> D[Rule engine]
    D --> E[Re-emit important notification]
```

This fallback is less ideal and should only be used after a calibration probe proves DB parsing is insufficient.

## 7. User Experience

### First Run

1. App launches as a menu bar app.
2. It checks whether `/Applications/WeChat.app` exists and verifies bundle id.
3. It checks Notification Center DB path candidates.
4. If DB access fails, it shows a Full Disk Access setup screen:
   - Open System Settings.
   - Go to Privacy & Security -> Full Disk Access.
   - Add/enable WeChat Priority Notifier.
   - Restart or re-check permissions.
5. It asks the user to configure WeChat notifications:
   - Keep notifications enabled.
   - Disable WeChat banners/alerts/sounds if possible.
   - Keep Notification Center visibility and previews enabled.
6. It enters calibration mode:
   - User sends a test WeChat message from a known contact.
   - App reads the latest WeChat record.
   - App shows parsed fields: source/contact/title/body preview.
   - User confirms which field represents sender.
7. User creates important-contact rules.
8. App starts monitoring.

### Normal Operation

1. App polls Notification Center records every 1-2 seconds.
2. New WeChat records are parsed.
3. Rule engine decides `important`, `suppressed`, or `unknown`.
4. Important notifications are re-emitted using the app's own notification bundle.
5. Suppressed records are not shown.
6. Optional menu bar badge shows count of suppressed notifications since last review.

### Rule Editing

The user can open a menu bar settings window and edit:

- Important contact names.
- Aliases for contacts.
- Important group names.
- Group-specific sender rules.
- Keyword override rules.
- Quiet hours.
- Whether notification body appears in emitted popup.

### Debug Mode

Debug mode is off by default. When enabled, the app can show recent parsed WeChat notification metadata for troubleshooting.

Privacy-safe default:

- Store sender/title metadata and decision reason.
- Do not store full message bodies unless explicitly enabled.

## 8. Functional Requirements

### FR1. Menu Bar App

- The app must run as a menu bar utility.
- It should not occupy the Dock by default.
- It should expose Start/Stop, Settings, Permission Check, Calibration, and Quit.

### FR2. Environment Detection

- Detect installed WeChat app path.
- Verify bundle id is `com.tencent.xinWeChat`.
- Detect macOS version.
- Detect Notification Center DB candidate paths.
- Report whether Full Disk Access appears granted.

### FR3. Notification Record Reader

- Open Notification Center DB read-only.
- Read only new records since last checkpoint.
- Handle Sequoia+ path and older `DARWIN_USER_DIR` path.
- Handle schema differences by introspecting tables and columns.
- Avoid writing to Notification Center DB.

### FR4. WeChat Event Extraction

- Filter records to WeChat bundle id.
- Parse binary plist payloads from `record.data`.
- Extract useful fields such as `app`, `titl`, `subt`, and `body`.
- Normalize sender names and group names.
- Support calibration because WeChat notification formatting can vary.

### FR5. Rule Engine

- Support exact contact name allowlist.
- Support aliases per contact.
- Support group allowlist.
- Support optional regex rules.
- Support keyword-based critical override.
- Support group mention rule, such as messages containing `@` or configured display name.
- Produce a decision reason for every record.

### FR6. Notification Emission

- Re-emit important notifications through `UNUserNotificationCenter`.
- Group duplicate notifications by sender/chat.
- Provide click action that opens WeChat.
- Avoid duplicate re-emission after app restart.
- Optionally hide body text in emitted notifications.

### FR7. Privacy Controls

- Local-only by default.
- No network calls by default.
- No remote LLM by default.
- Store minimal metadata.
- Provide "Clear local logs" action.
- Store config under Application Support, not in the project repo.

### FR8. Diagnostics

- Show DB path.
- Show permission status.
- Show last successful poll time.
- Show WeChat parser status.
- Show last N decisions with redacted body.
- Export a redacted debug report.

## 9. Data Model

### AppConfig

```json
{
  "pollIntervalSeconds": 1.5,
  "wechatBundleId": "com.tencent.xinWeChat",
  "notificationBodyMode": "senderAndPreview",
  "storeSuppressedMetadata": true,
  "debugStoreBodies": false,
  "quietHours": null,
  "rules": {
    "contacts": [],
    "groups": [],
    "keywords": []
  }
}
```

### ImportantContact

```json
{
  "id": "uuid",
  "displayName": "导师",
  "aliases": ["老师", "Prof. X"],
  "matchMode": "exact",
  "enabled": true,
  "priority": "critical"
}
```

### ImportantGroup

```json
{
  "id": "uuid",
  "groupName": "课题组",
  "aliases": [],
  "notifyAllMessages": false,
  "importantMembers": ["导师"],
  "notifyOnMention": true,
  "enabled": true
}
```

### NotificationEvent

```json
{
  "sourceRecordId": "db-record-id-or-derived-id",
  "deliveredAt": "2026-07-05T10:00:00+08:00",
  "bundleId": "com.tencent.xinWeChat",
  "chatTitle": "导师",
  "sender": "导师",
  "bodyPreview": "redacted-or-short-preview",
  "rawFields": {
    "titl": "...",
    "subt": "...",
    "body": "..."
  }
}
```

### DecisionLog

```json
{
  "eventId": "uuid",
  "decision": "important",
  "reason": "contact_allowlist:导师",
  "notifiedAt": "2026-07-05T10:00:02+08:00"
}
```

## 10. Technical Design Decisions

### Language And UI

Preferred: Swift + SwiftUI.

Reasons:

- Native macOS permissions and notifications.
- `MenuBarExtra` is good enough for modern macOS.
- `UNUserNotificationCenter` is straightforward for re-emitting notifications.
- `PropertyListSerialization` can parse binary plist data.
- No need to ship Chromium or a heavy runtime.

### Sandbox

Do not sandbox v1.

Reason:

- Reading Notification Center DB from a protected group container is not an App Store-style sandbox workflow.
- This is a self-use utility.

### Database Access

Options:

- Direct `SQLite3` C API for maximum control.
- GRDB if it can be configured read-only without unwanted WAL behavior.

Recommendation:

- Start with direct SQLite in the CLI probe.
- Move to a small `NotificationStore` abstraction.
- Only adopt GRDB after proving it does not complicate protected DB access.

### State Checkpoint

Track:

- Last processed delivered timestamp.
- Last processed record primary key if available.
- A dedupe cache of recent derived event hashes.

Derived event hash:

```text
sha256(bundleId + deliveredAt + title + subtitle + bodyPrefix)
```

Do not include full body in persistent state by default.

### Notification Settings

Do not programmatically rewrite WeChat notification settings in v1.

Instead, guide the user:

- WeChat notifications must remain enabled.
- Original WeChat banners/sounds should be disabled if macOS allows.
- Previews should remain enabled if needed for sender extraction.

Later version can inspect settings, but automatic writes are fragile across macOS versions.

## 11. Matching Logic

Decision order:

1. Ignore non-WeChat records.
2. Drop duplicates.
3. Extract chat/sender/body.
4. If sender matches enabled contact allowlist, notify.
5. If group matches enabled group and `notifyAllMessages`, notify.
6. If group matches and sender matches important group member, notify.
7. If group matches and body/title indicates mention, notify.
8. If keyword critical override matches, notify.
9. Otherwise suppress.

Name normalization:

- Trim whitespace.
- Normalize full-width/half-width punctuation where useful.
- Case-insensitive matching for Latin text.
- Preserve Chinese names as exact strings.

## 12. Success Metrics

For personal use, success is practical:

- 95%+ of messages from allowlisted direct contacts produce a popup within 3 seconds.
- Non-allowlisted contacts do not produce popup notifications.
- No duplicate popup for the same WeChat message under normal operation.
- App idle CPU remains low, target under 1-2% average.
- App can recover after restart without replaying old notifications.
- User can diagnose parser failures without exposing private message content.

## 13. Edge Cases

- WeChat is frontmost and does not generate a Notification Center record.
- WeChat suppresses Mac notifications when phone-side settings change.
- Notification preview is disabled and body/sender fields are missing.
- Group chat notification format differs from direct chat format.
- Contact display name changes.
- Multiple WeChat accounts or workspaces.
- macOS DB schema changes.
- DB path is inaccessible due to missing Full Disk Access.
- App is launched from a different path after permission grant, causing TCC mismatch.
- Sleep/wake creates burst records.
- Re-emitted notification causes confusion because both original and filtered notifications appear.

## 14. Risk Matrix

| Risk | Probability | Impact | Mitigation |
| --- | --- | --- | --- |
| Full Disk Access friction | High | Medium | Build clear diagnostic/setup screen |
| DB schema changes | Medium | High | Introspect schema, isolate parser, add fixture tests |
| WeChat fields insufficient | Medium | High | Calibration mode, fallback Accessibility reader |
| Duplicate notifications | Medium | Medium | Dedupe by DB id/hash and sender grouping |
| Original WeChat banner still appears | Medium | High | Setup wizard instructs user to silence WeChat banner/sound |
| Privacy leak via logs | Medium | High | Redaction by default, explicit debug toggle |
| High CPU from polling | Low | Medium | Poll interval config, incremental queries |

## 15. Milestones

### M0. Research And PRD

Completed in this project directory.

### M1. CLI Probe

Goal: prove the local machine can read and parse WeChat Notification Center records after Full Disk Access.

Deliverables:

- Swift package or minimal command-line target.
- DB path detector.
- Permission diagnostic.
- Schema dump.
- Latest WeChat notification parser with redacted output.

### M2. Rule Engine Prototype

Goal: given parsed fixture events, correctly decide important vs suppressed.

Deliverables:

- Config JSON.
- Contact/group/keyword rule tests.
- Dedupe logic tests.

### M3. Notification Re-Emitter

Goal: re-emit an important WeChat event as a macOS notification from this app.

Deliverables:

- Notification permission flow.
- Click opens WeChat.
- Grouped/deduped notifications.

### M4. Menu Bar App

Goal: usable always-on local app.

Deliverables:

- SwiftUI menu bar UI.
- Start/Stop.
- Settings editor.
- Diagnostics panel.
- Calibration mode.

### M5. Hardening

Goal: stable personal daily use.

Deliverables:

- Launch at login.
- Sleep/wake handling.
- Redacted debug export.
- Optional Accessibility fallback decision.

## 16. Next Execution Recommendation

Start with M1, not UI. The riskiest unknown is not SwiftUI; it is whether WeChat 4.1.5 on this macOS stores notification fields in a parseable shape. A CLI probe will answer that quickly.

