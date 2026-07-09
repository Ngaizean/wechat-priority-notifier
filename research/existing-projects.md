# Existing Projects Research

## Most Relevant Projects

### anohaca/mac-notification-bark-bridge

URL: https://github.com/anohaca/mac-notification-bark-bridge

What it does:

- Swift macOS menu bar app.
- Uses Accessibility to read currently visible Notification Center UI nodes.
- Extracts source, title, and body.
- Filters by source/title/body text.
- Forwards selected notifications to Bark.

Why it matters:

- Proves a Swift menu bar app can process visible macOS notifications without private APIs.
- Good reference for menu bar UX, Accessibility permission checks, dedupe windows, and debug snapshots.

Limitations:

- It reads visible UI nodes, not the full notification stream.
- If the banner has already disappeared or Notification Center is collapsed, it may miss content.
- It is a fallback strategy for this project, not the primary path.

### x13a/ncdata

URL: https://github.com/x13a/ncdata

What it does:

- Reads saved macOS Notification Center records.
- Lists apps and notification records.
- Parses useful fields such as app id, title, subtitle, and body.
- Can remove records.

Why it matters:

- Best reference for the database parsing path.
- Confirms useful fields often appear as `app`, `titl`, `subt`, and `body`.

Limitations:

- Python CLI/library, not a Swift menu bar app.
- Public README may lag behind newer macOS DB changes.
- Removing records is not needed for this project.

### Hammerspoon `hs.axuielement.observer`

URL: https://www.hammerspoon.org/docs/hs.axuielement.observer.html

What it does:

- Observes Accessibility UI changes from a target app/process.
- Community examples observe `com.apple.notificationcenterui` for `AXNotificationCenterAlert` and `AXNotificationCenterBanner`.

Why it matters:

- Fastest way to prototype visible-notification parsing.
- Useful fallback if Notification Center DB fields are insufficient.

Limitations:

- Script/runtime dependency.
- UI tree parsing can break across macOS updates.
- Still observes notifications after the system has already surfaced them.

### terminal-notifier

URL: https://github.com/julienXX/terminal-notifier

What it does:

- Sends macOS user notifications from command line.
- Supports title, subtitle, message, sound, grouping, opening URLs/apps, and removing/listing own notifications.

Why it matters:

- Good reference for the output side: grouping, dedupe, click actions.

Limitations:

- Only sends notifications; does not read or filter existing ones.
- Some options rely on private methods.

### alerter

URL: https://github.com/vjeantet/alerter

What it does:

- Sends persistent alert-style macOS notifications.
- Supports actions, reply fields, timeout, JSON results, and optional DND bypass.

Why it matters:

- Useful reference if this project later wants action buttons such as "Open WeChat", "Mute this sender", or "Remind later".

Limitations:

- For first version, direct `UNUserNotificationCenter` from our app is simpler.

### NCutil and notificationcenter-settings-macos

URLs:

- https://github.com/jacobsalmela/NCutil
- https://github.com/sidneys/notificationcenter-settings-macos

What they do:

- Read and modify Notification Center settings by bundle id.
- Set alert styles such as none, banners, and alerts.

Why they matter:

- Useful references for the setup wizard if we later automate or inspect WeChat's notification style.

Limitations:

- Old macOS focus.
- Modifying notification preferences programmatically is fragile.
- For version 1, prefer guiding the user through System Settings instead of writing notification settings.

## Rejected Or Deferred Approaches

### Inject into WeChat or Notification Center

Rejected for v1.

Reasons:

- Requires fragile private APIs or code injection.
- May require disabling SIP.
- WeChat updates can break it.
- Risky for a personal productivity tool.

### Parse WeChat's internal message database

Rejected for v1.

Reasons:

- WeChat local databases are version-specific and may be encrypted.
- Handling real chat databases creates unnecessary privacy and maintenance risk.
- Notification Center already contains the near-real-time metadata needed for the product.

### Close non-important banners after they appear

Rejected as primary route.

Reasons:

- The distracting popup already happened.
- It cannot satisfy "only important contacts pop up".

## Recommended Path

Primary:

```text
Notification Center DB -> WeChat record parser -> rule engine -> own notification
```

Fallback:

```text
Accessibility visible notification parser -> rule engine -> own notification
```

