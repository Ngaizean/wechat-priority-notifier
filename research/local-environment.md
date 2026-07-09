# Local Environment Research

Date: 2026-07-05

## Commands Run

```bash
find /Applications /Users/ngaizean/Applications -maxdepth 2 -iname '*WeChat*.app' -print
defaults read /Applications/WeChat.app/Contents/Info CFBundleIdentifier
defaults read /Applications/WeChat.app/Contents/Info CFBundleShortVersionString
sw_vers
getconf DARWIN_USER_DIR
ls -la "$HOME/Library/Group Containers/group.com.apple.usernoted/db2"
ls -la "$(getconf DARWIN_USER_DIR)/com.apple.notificationcenter/db2"
```

## Results

| Item | Value |
| --- | --- |
| WeChat app path | `/Applications/WeChat.app` |
| WeChat bundle identifier | `com.tencent.xinWeChat` |
| WeChat version | `4.1.5` |
| macOS version | `26.5` |
| macOS build | `25F71` |
| `DARWIN_USER_DIR` | `/var/folders/dn/_3c63sb93y3_ljzttssbphzh0000gn/0/` |
| Legacy Notification Center DB path | Not present |
| Sequoia+ Notification Center DB path | Exists or is protected, but current shell got `Operation not permitted` |

## Interpretation

The local machine is on a post-Sequoia macOS where Notification Center data is expected in:

```text
~/Library/Group Containers/group.com.apple.usernoted/db2/db
```

The attempted `ls` returned `Operation not permitted`, which is a strong signal that a probe/app must be granted Full Disk Access before it can read the Notification Center database.

The first implementation task should therefore be a diagnostic probe, not a full UI:

1. Detect WeChat app and bundle id.
2. Detect Notification Center DB candidate paths.
3. Check whether the process can read the DB.
4. If not readable, show exact Full Disk Access setup instructions.
5. After permission is granted, inspect schema and only then finalize parser assumptions.

## Privacy Note

The local probe in this research did not read actual WeChat notification contents. It only inspected app metadata and file path accessibility.

