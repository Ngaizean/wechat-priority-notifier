# Detailed Design: WeChat Priority Notifier

This document turns the PRD into an implementation-facing design. It is standalone, but the deeper source notes are in `../research/`.

## Overview

WeChat Priority Notifier is a local macOS utility that quietly monitors WeChat Notification Center records, applies user-defined important-contact rules, and emits a new popup only for important messages.

Core idea:

```text
Original WeChat notifications become quiet source events.
This app decides which source events deserve a visible popup.
```

## Detailed Requirements

- Target only WeChat for Mac.
- Use local-only filtering by default.
- Support important contact allowlist.
- Support important group rules.
- Support keyword override rules.
- Require no WeChat binary patching, SIP disabling, or system process injection.
- Require no parsing of WeChat's encrypted/local chat database.
- Provide clear Full Disk Access diagnostics.
- Provide calibration for local WeChat notification field shape.
- Re-emit important notifications through the app's own notification permission.
- Deduplicate events.
- Avoid storing full message bodies unless debug mode is explicitly enabled.

## Architecture Overview

```mermaid
flowchart TD
    subgraph Source
        W[WeChat for Mac]
        N[(Notification Center DB)]
        W --> N
    end

    subgraph App[WeChat Priority Notifier]
        P[Permission & Path Detector]
        R[Notification DB Reader]
        X[WeChat Payload Extractor]
        C[Calibration Mapper]
        E[Event Normalizer]
        F[Rule Engine]
        D[Dedupe Store]
        O[Notification Emitter]
        U[Menu Bar UI]
        S[(Config & Local State)]
    end

    P --> R
    R --> X
    X --> C
    C --> E
    E --> D
    D --> F
    F -->|important| O
    F -->|suppressed| S
    U --> S
    S --> F
```

## Components And Interfaces

### PermissionAndPathDetector

Responsibilities:

- Locate WeChat app.
- Verify bundle id.
- Detect Notification Center DB candidates.
- Test read access.
- Return actionable status for UI.

Pseudo-interface:

```swift
struct EnvironmentStatus {
    let macOSVersion: String
    let weChatPath: URL?
    let weChatBundleId: String?
    let notificationDBCandidates: [URL]
    let selectedDB: URL?
    let canReadSelectedDB: Bool
    let recommendedFix: PermissionFix?
}
```

### NotificationDBReader

Responsibilities:

- Open DB read-only.
- Introspect tables/columns.
- Query records newer than checkpoint.
- Return raw records without interpreting WeChat semantics.

Pseudo-interface:

```swift
protocol NotificationDBReading {
    func inspectSchema() throws -> DBSchema
    func fetchRecords(after checkpoint: RecordCheckpoint) throws -> [RawNotificationRecord]
}
```

### PayloadParser

Responsibilities:

- Parse `record.data` binary plist.
- Extract loosely typed fields.
- Preserve raw field map for calibration.

Pseudo-interface:

```swift
struct ParsedNotificationPayload {
    let app: String?
    let title: String?
    let subtitle: String?
    let body: String?
    let raw: [String: Any]
}
```

Implementation:

- Use `PropertyListSerialization.propertyList(from:options:format:)`.
- Map known keys: `app`, `titl`, `subt`, `body`.
- Keep parser tolerant of missing keys.

### WeChatEventExtractor

Responsibilities:

- Keep only WeChat records.
- Convert raw payload into a normalized event.
- Apply calibration mapping for direct chat vs group chat.

Pseudo-interface:

```swift
struct WeChatNotificationEvent {
    let id: String
    let deliveredAt: Date
    let chatTitle: String?
    let sender: String?
    let groupName: String?
    let bodyPreview: String?
    let rawFieldSummary: [String: String]
}
```

### RuleEngine

Responsibilities:

- Evaluate contact, group, keyword, and mention rules.
- Return a decision with a reason.

Pseudo-interface:

```swift
enum NotificationDecision {
    case important(reason: String)
    case suppressed(reason: String)
    case unknown(reason: String)
}
```

### NotificationEmitter

Responsibilities:

- Request notification permission for this app.
- Re-emit important events.
- Group by sender/chat.
- Open WeChat on click.

Implementation:

- Use `UNUserNotificationCenter`.
- Use notification categories later if actions are added.

### LocalStateStore

Responsibilities:

- Store config JSON.
- Store checkpoint and dedupe cache.
- Store redacted decision logs.

Path:

```text
~/Library/Application Support/WeChatPriorityNotifier/
```

## Data Flow

```mermaid
sequenceDiagram
    participant Poller
    participant DB as Notification DB
    participant Parser
    participant Rules
    participant Emitter
    participant State

    loop every 1-2 seconds
        Poller->>DB: fetch records after checkpoint
        DB-->>Poller: raw records
        Poller->>Parser: parse plist payloads
        Parser-->>Poller: WeChat events
        Poller->>State: check dedupe cache
        Poller->>Rules: evaluate event
        Rules-->>Poller: decision + reason
        alt important
            Poller->>Emitter: send notification
            Emitter-->>Poller: notification id
        else suppressed
            Poller->>State: store redacted decision
        end
        Poller->>State: update checkpoint
    end
```

## Error Handling

| Error | User-facing behavior |
| --- | --- |
| DB path missing | Show "Notification Center DB not found" diagnostics with detected macOS version |
| Operation not permitted | Show Full Disk Access setup instructions |
| SQLite open failure | Show DB path, code, and retry |
| Unknown schema | Save schema summary and ask to run calibration |
| Plist parse failure | Skip record, log redacted parse error |
| Missing sender field | Mark event unknown, show calibration prompt |
| Notification permission denied | App can monitor but cannot popup; show fix instructions |
| Duplicate event | Suppress silently, increment diagnostic counter |

## Testing Strategy

### Unit Tests

- DB path selection for old/new macOS paths.
- Plist parser using synthetic binary plist fixtures.
- WeChat extractor using captured redacted fixture maps.
- Rule engine contact/group/keyword matching.
- Dedupe hash stability.
- Privacy redaction.

### Integration Tests

- Temporary SQLite fixture with `app` and `record` tables.
- Read-only open path.
- End-to-end: DB fixture -> parser -> rules -> fake emitter.

### Manual Tests

- Fresh launch without Full Disk Access.
- Grant Full Disk Access and re-check.
- Send test WeChat message from non-important contact.
- Send test WeChat message from important contact.
- Group chat direct mention.
- Sleep/wake then receive notification.
- Restart app and ensure old records are not replayed.

## Technology Choices

| Choice | Decision | Rationale |
| --- | --- | --- |
| App type | SwiftUI menu bar app | Native, light, good permission integration |
| Notification output | `UNUserNotificationCenter` | Public API for own notifications |
| DB access | Start with SQLite C API | Maximum control over protected read-only DB |
| Plist parsing | `PropertyListSerialization` | Native binary plist support |
| Rule storage | JSON in Application Support | Simple and transparent |
| External AI | No for v1 | Privacy and reliability |
| Accessibility | Fallback only | It sees visible UI after system presentation |

## Alternative Approaches Considered

### WeChat Built-in Mute Only

Reliable and simple, but not programmable enough for a custom personal workflow.

### Accessibility-Only Filter

Useful fallback, but cannot prevent original non-important banners if those banners are enabled.

### WeChat Database Parser

Too fragile and privacy-invasive for v1.

### Hook/Injection

Rejected because it is brittle, risky, and unnecessary for the user goal.

## Appendix: Research Findings

- Public APIs do not allow one app to manage another app's notifications.
- Sequoia+ Notification Center DB path is under `~/Library/Group Containers/group.com.apple.usernoted/db2/db`.
- Local machine cannot access the DB without Full Disk Access.
- WeChat bundle id on this machine is `com.tencent.xinWeChat`.
- `ncdata` proves the DB route can expose title/subtitle/body fields.
- `mac-notification-bark-bridge` proves the Accessibility fallback route is viable for visible notifications.

