# Implementation Plan

This plan builds the project incrementally. Each step should end with a working, demoable increment and tests where practical.

## Checklist

- [x] Step 1: Create Swift package probe and environment diagnostics
- [x] Step 2: Add Notification Center DB schema inspection
- [x] Step 3: Parse notification payload fixtures
- [x] Step 4: Extract WeChat events and run calibration
- [x] Step 5: Implement rule engine and dedupe
- [x] Step 6: Re-emit important notifications
- [x] Step 7: Build menu bar app and settings UI
- [ ] Step 8: Add launch-at-login, hardening, and manual QA

Execution note:

- Steps 1-7 are implemented. The project is a SwiftPM package with: a CLI target, a self-test executable, and (Step 7) a SwiftUI menu bar app target.
- Standard `swift test` is not usable in the current Command Line Tools install because `XCTest`/`Testing` modules are unavailable, so the project uses `swift run wechat-priority-notifier-selftest` for now.
- Full Disk Access is granted to the host app that launches the CLI; the menu bar app additionally needs its own grant (new bundle id).
- Step 4 is complete as of 2026-07-07. Real WeChat 4.1.5 notification fields are successfully extracted from `record.data`: fields live under a nested `req` dict (`req.titl`, `req.body`, `req.iden`), so `PayloadParser` was updated to recursively flatten nested dicts with dotted-path keys, and the default calibration mapping was updated to `req.*` paths. `probe latest-wechat --redacted` now shows real chat/sender/body for WeChat events. See `research/live-calibration.md`.
- Step 5 is complete as of 2026-07-07. Rule engine (`RuleEngine.decide`), rule config (`RuleConfig`/`RuleConfigStore`), dedupe (`DedupeStore` keyed on `req.iden`), and `rules show/save/dry-run` CLI commands are implemented and verified against live WeChat events. 36 self-tests pass (13 new rule-engine tests). Dry-run against real records correctly returns notify/suppress with reasons.
- Step 6 is complete as of 2026-07-07. `NotificationFormatter` + `NotificationCoordinator` (dedupe -> decide -> emit) + `AppleScriptNotifier` (real macOS notifications via `osascript`, chosen over `UNUserNotificationCenter` because the CLI has no app bundle) + `send-test` / `monitor --once` CLI commands. Live `monitor --once` verified: 3 allowlisted events EMITTED real notifications, 34 suppressed; second run correctly deduped all 3 (0 re-emitted). 42 self-tests pass (6 new emitter/coordinator tests).
- Step 7 is complete as of 2026-07-07. SwiftUI menu bar app (`MenuBarExtra`, `LSUIElement=true`, no Dock icon) with `MonitorEngine` polling every 8s, a dropdown menu (status / start-stop / recent notifications / stats / settings), and a tabbed settings window (contacts / groups / keywords / permission) editing `rules.json` live. Built via `scripts/build-app.sh` (swiftc + hand-assembled `.app` bundle; no Xcode needed). App launches and shows the bell icon. Full DB read + notification in-app requires granting Full Disk Access to the app itself.
- A stable CLI install path and Full Disk Access setup helper are implemented. Run `./scripts/install-cli.sh`, grant permission to `~/Applications/WeChatPriorityNotifier/wechat-priority-notifier` or the host terminal/Codex app, then rerun the latest-WeChat probe. The menu bar app is built with `./scripts/build-app.sh` and needs its own Full Disk Access grant for the `.app` bundle.

## Step 1: Create Swift package probe and environment diagnostics

Objective:

Create the first runnable CLI target that detects the local environment and reports whether the project can proceed.

Implementation guidance:

- Initialize a Swift package or Xcode project in this directory.
- Add a CLI command such as `wechat-priority-notifier probe`.
- Detect:
  - macOS version
  - WeChat app path
  - WeChat bundle id
  - WeChat version
  - Notification Center DB candidate paths
  - readability of each candidate path
- Print a redacted diagnostic report.

Test requirements:

- Unit test DB candidate path generation.
- Unit test WeChat bundle id parsing from a fixture Info.plist.

Integration with previous work:

- Uses the local environment research as expected output.

Demo:

- Running the probe prints WeChat `com.tencent.xinWeChat`, WeChat version, macOS version, and either DB readable or Full Disk Access required.

## Step 2: Add Notification Center DB schema inspection

Objective:

Open the selected Notification Center DB read-only and inspect tables/columns without reading private message content.

Implementation guidance:

- Use SQLite C API first for read-only control.
- Open candidate DB in read-only mode.
- Query `sqlite_master` for table names.
- Query `PRAGMA table_info(table)` for known tables.
- Never delete or update records.

Test requirements:

- Create a temporary SQLite fixture with `app` and `record` tables.
- Verify schema inspector returns table and column metadata.
- Verify missing DB and permission errors produce structured diagnostics.

Integration with previous work:

- Uses Step 1 selected DB path and permission status.

Demo:

- After Full Disk Access, probe prints a schema summary. Without permission, it prints clear setup instructions.

## Step 3: Parse notification payload fixtures

Objective:

Build a parser for `record.data` binary plist payloads using safe fixtures before touching live contents.

Implementation guidance:

- Create synthetic binary plist fixtures with keys `app`, `titl`, `subt`, and `body`.
- Implement `PayloadParser` using `PropertyListSerialization`.
- Return a tolerant typed structure with optional fields and raw key summary.
- Redact body by default in logs.

Test requirements:

- Parse XML plist fixture.
- Parse binary plist fixture.
- Handle missing keys.
- Handle invalid plist data.

Integration with previous work:

- Step 2 provides raw `record.data` blob access; this step makes it interpretable.

Demo:

- CLI command parses bundled fixtures and prints expected title/subtitle/body metadata with body redaction.

## Step 4: Extract WeChat events and run calibration

Objective:

Prove the parser can extract useful sender/chat fields from real WeChat notification records on this Mac.

Implementation guidance:

- Add `probe latest-wechat --redacted`.
- Filter records to `com.tencent.xinWeChat`.
- Print recent parsed field names and redacted values.
- Add calibration mode:
  - User sends a known test message.
  - App shows which fields changed.
  - User marks the field mapping for direct sender and group sender.
- Save calibration mapping in Application Support.

Test requirements:

- Use fixture records for direct chat.
- Use fixture records for group chat.
- Verify configured mappings produce normalized `WeChatNotificationEvent`.

Integration with previous work:

- Uses Step 3 payload parser and Step 2 DB reader.

Demo:

- After sending a test WeChat message, CLI shows a redacted parsed event and the inferred sender/chat.

Current status:

- Fixture direct-chat and group-chat extraction are implemented and covered by self-tests.
- Real WeChat 4.1.5 notification extraction is verified live (2026-07-07). `probe latest-wechat --redacted` returns real `chat`/`sender`/`body` for parsed WeChat events. The default mapping points at nested `req.titl`/`req.body` paths.
- Calibration mapping can be saved/loaded from Application Support. The default mapping is already correct for WeChat 4.1.5, so no `calibrate save` is needed on this machine.
- `swift run wechat-priority-notifier probe latest-wechat --redacted` is available.
- `swift run wechat-priority-notifier setup full-disk-access` prints exact setup instructions.
- `./scripts/install-cli.sh` installs the CLI to a stable path for TCC/Full Disk Access grants.
- `swift run wechat-priority-notifier calibrate show/save` can inspect and persist field mappings after raw fields are observed. Use `WECHAT_PRIORITY_NOTIFIER_CONFIG_DIR` for isolated test mappings.
- Open follow-up before Step 5: capture a real group-chat WeChat notification to confirm whether `req.subt` carries the in-group sender. The current 27-record sample only contains direct chats. Step 5 may need to fall back to "group-name allowlist + keyword override" if WeChat 4.1.5 does not populate `req.subt` for group messages.

## Step 5: Implement rule engine and dedupe

Objective:

Given normalized WeChat events, decide whether to notify.

Implementation guidance:

- Define JSON config for contacts, groups, aliases, keywords, and body display mode.
- Implement exact matching first.
- Add regex as optional advanced matching.
- Implement dedupe by record id when available and by derived hash otherwise.
- Store checkpoint and recent hashes.

Test requirements:

- Contact allowlist match.
- Alias match.
- Group allowlist match.
- Group important member match.
- Mention rule match.
- Keyword critical override.
- Non-important suppression.
- Duplicate suppression.

Integration with previous work:

- Uses Step 4 normalized event format.

Demo:

- CLI command reads fixture events and prints `important` or `suppressed` with reasons.

Current status:

- `RuleEngine.decide` implements direct-contact allowlist, group name allowlist, group important-member match, group always-notify, and keyword override. Each decision carries a `RuleReason` for debugging.
- `RuleConfig` is a Codable model persisted by `RuleConfigStore` as `rules.json`, honoring `WECHAT_PRIORITY_NOTIFIER_CONFIG_DIR`.
- `DedupeStore` records seen notification ids (preferring `req.iden`, falling back to record id) and persists a checkpoint so decisions do not replay after restarts. Bounded to 512 entries.
- `rules show / save / dry-run` CLI commands are implemented. `save` parses repeatable flags (`--direct-contact`, `--group name:members:always`, `--keyword`, `--body-mode`).
- 13 rule-engine self-tests added; all 36 self-tests pass.
- Live `rules dry-run --redacted` verified against real WeChat records: correctly returns `notify` for allowlisted direct contacts and `suppress` with `not allowlisted` reason for the empty-config case.

## Step 6: Re-emit important notifications

Objective:

Show a macOS popup from this app when an event is important.

Implementation guidance:

- Add notification permission request.
- Implement `NotificationEmitter`.
- Group notifications by chat/sender.
- Click opens WeChat via bundle id or `open -b com.tencent.xinWeChat`.
- Respect config for body visibility.

Test requirements:

- Unit test notification content formatting.
- Use a fake emitter in rule-engine integration tests.
- Manual test actual notification delivery.

Integration with previous work:

- Consumes Step 5 decisions.

Demo:

- CLI can run `send-test --sender "导师"` and display a native macOS notification.

Current status:

- `NotificationEmitting` protocol + `EmittedNotification` model abstract delivery so the coordinator is testable with a `CapturingNotifier` fake.
- `AppleScriptNotifier` fires real macOS notifications via `osascript display notification`, avoiding the app-bundle requirement of `UNUserNotificationCenter`. Strings are AppleScript-escaped.
- `NotificationFormatter.format` builds title (contact/group), subtitle (in-group sender), and body (visible vs redacted per config).
- `NotificationCoordinator.process` runs the full pipeline: extract -> dedupe -> decide -> emit, returning per-event outcomes + a summary (evaluated/notified/suppressed/deduped).
- `send-test` fires a single test notification without touching WeChat records. `monitor --once [--redacted]` runs one pass against live records.
- 6 emitter/coordinator self-tests added; all 42 self-tests pass.
- Live verification: `monitor --once` emitted 3 real notifications for allowlisted records and suppressed the rest; a second run deduped all 3 with zero re-emission.

## Step 7: Build menu bar app and settings UI

Objective:

Turn the CLI-proven pipeline into a usable always-on app.

Implementation guidance:

- Add SwiftUI menu bar app target.
- Use `MenuBarExtra` or AppKit status item.
- Main views:
  - Status
  - Permission setup
  - Calibration
  - Important contacts
  - Groups
  - Diagnostics
- Add Start/Stop monitoring.
- Reuse the same core modules from the CLI.

Test requirements:

- Keep core logic in testable modules.
- UI smoke test manually.
- Verify settings read/write JSON.

Integration with previous work:

- Wraps Steps 1-6 in a persistent UI.

Demo:

- App appears in menu bar, monitors WeChat records, and re-emits only allowlisted contact notifications.

Current status:

- `WeChatPriorityNotifierApp` is a SwiftUI `@main` App using `MenuBarExtra` (style `.menu`) + a `Settings` scene. `LSUIElement=true` keeps it out of the Dock.
- `MonitorEngine` (ObservableObject) polls every 8s: `EnvironmentProbe` -> `NotificationRecordReader` -> `NotificationCoordinator.process` (dedupe + rules + `AppleScriptNotifier` emit). Publishes status, recent notifications, and lifetime stats.
- `MenuContentView`: status header, start/stop + poll-now, stats (evaluated/notified/deduped), recent-notifications list (click opens WeChat), settings + quit.
- `SettingsWindow`: tabbed UI — contacts (add/remove direct allowlist), groups (add rules with important members + always-notify), keywords (add/remove + body display mode picker), permission (FDA status + open System Settings). All edits flow through `ConfigStore.update`, persisting `rules.json` immediately.
- `scripts/build-app.sh` builds release and assembles `~/Applications/WeChatPriorityNotifier.app` with a hand-written `Info.plist`. No Xcode required.
- Verified: app launches, bell icon appears in menu bar, process stable. Full DB read + in-app notification requires granting Full Disk Access to the `.app` bundle (pending user action).
- Core self-tests unchanged at 42 passing (no regression).

## Step 8: Add launch-at-login, hardening, and manual QA

Objective:

Make the app stable enough for daily personal use.

Implementation guidance:

- Add launch-at-login using `SMAppService` if compatible with packaging approach, or a user LaunchAgent if simpler for self-use.
- Add sleep/wake handling.
- Add exponential backoff after DB errors.
- Add redacted debug export.
- Add "Clear logs" action.
- Document how to keep the built app path stable so TCC permissions do not reset.

Test requirements:

- Restart app and ensure old notifications do not replay.
- Sleep/wake manual test.
- Missing permission recovery test.
- WeChat update smoke test.

Integration with previous work:

- Hardens the complete pipeline from Steps 1-7.

Demo:

- Reboot or log out/in, app starts, monitors WeChat, and continues filtering with no duplicate replay.
