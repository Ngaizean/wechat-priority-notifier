# Notification Center Database Research

## Summary

macOS does not provide a public API that lets one app intercept or suppress another app's notifications. `UNUserNotificationCenter` is scoped to the calling app's own notifications. For a self-use WeChat filter, the practical route is to read Notification Center's local records, classify WeChat records, and re-emit selected notifications from our own app.

## Database Locations

Known paths from public research:

```text
# Older macOS releases
$(getconf DARWIN_USER_DIR)/com.apple.notificationcenter/db2/db

# macOS Sequoia and later
~/Library/Group Containers/group.com.apple.usernoted/db2/db
```

Sources:

- 9to5Mac: Apple moved the Notification Center database to `~/Library/Group Containers/group.com.apple.usernoted/db2/db` in macOS Sequoia.
  https://9to5mac.com/2024/09/01/security-bite-apple-addresses-privacy-concerns-around-notification-center-database-in-macos-sequoia/
- Stack Overflow search result confirms the same Sequoia path and older `DARWIN_USER_DIR` path.
  https://stackoverflow.com/questions/26754189/new-location-of-the-notification-center-db-file-in-10-10
- SentinelLabs notes the database may have changed between `db` and `db2`, and schema should be inspected per OS version.
  https://www.sentinelone.com/labs/macos-incident-response-part-2-user-data-activity-and-behavior/

## Access Model

On current macOS, the Sequoia+ group container path is protected by TCC. The app will need Full Disk Access.

Important product implication:

- There is no clean public API for an app to directly trigger a Full Disk Access grant prompt.
- The app should detect the permission failure and open System Settings to the Privacy & Security pane with user instructions.
- The app should have a "Check Again" button after the user grants permission.

## Tables And Fields

Open-source tooling suggests the current database contains:

- `app`: app identifier records.
- `record`: notification records.
- Related state tables such as `delivered`, `displayed`, `requests`, and `snoozed` may exist depending on OS version.

The `record.data` column stores notification content as a binary property list. A common manual extraction pattern is:

```bash
sqlite3 db "SELECT hex(data) FROM record ORDER BY delivered_date DESC LIMIT 1;" \
  | xxd -r -p - \
  | plutil -p -
```

Source:

- theevilbit gist:
  https://gist.github.com/theevilbit/985d4f1f21737c68e4c123817c3aabe8

The `ncdata` project parses useful fields from records such as:

- `app`
- `titl`
- `subt`
- `body`

Source:

- x13a/ncdata:
  https://github.com/x13a/ncdata

## Read Strategy

Recommended first implementation:

1. Open the DB read-only.
2. Query records newer than the last processed delivered timestamp.
3. Join or resolve the app identifier and keep only `com.tencent.xinWeChat`.
4. Parse `record.data` with `PropertyListSerialization`.
5. Extract `titl`, `subt`, `body`, and `app`.
6. Do not persist message body unless debug mode is explicitly enabled.

Potential issue: SQLite WAL mode.

The database may have `db-wal` and `db-shm` files. The reader should avoid writing to the live DB. If a Swift SQLite library creates journal files or requires extra permissions, prefer direct `sqlite3_open_v2(..., SQLITE_OPEN_READONLY)` or a carefully configured read-only GRDB connection.

## Polling vs File Watching

Initial version should use polling, not FSEvents:

- Polling every 1-2 seconds is simple and robust enough for a personal tool.
- File watching protected TCC folders is more fragile.
- Notification latency target under 3 seconds is acceptable.

Once parsing is stable, file watching can be added as an optimization.

## Key Risks

- Database schema is private and may change across macOS updates.
- Full Disk Access is required and must be granted manually.
- WeChat may not write notifications when the conversation is active or the desktop app is focused.
- If WeChat notification previews are disabled, sender/body parsing may be incomplete.
- Notification records may be retained only for a limited time; this is fine because the app only needs near-real-time events.

