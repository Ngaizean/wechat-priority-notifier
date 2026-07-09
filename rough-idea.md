# Rough Idea

Date: 2026-07-05

Build a personal macOS utility that filters WeChat for Mac notifications and only shows popup notifications for important contacts.

The tool is self-use only, so it can rely on local permissions such as Full Disk Access and does not need App Store compatibility. It should avoid modifying WeChat, avoid reading/decrypting WeChat chat databases, and avoid injecting code into macOS system processes.

Initial preferred direction:

1. Keep WeChat notifications enabled but configure them to avoid banners/sounds where possible.
2. Read macOS Notification Center records for WeChat.
3. Parse sender/title/body metadata.
4. Match against a local important-contact whitelist.
5. Re-emit a clean macOS notification only when the sender/rule is important.

Known local environment from initial probe:

- macOS: 26.5, build 25F71
- WeChat app path: `/Applications/WeChat.app`
- WeChat version: 4.1.5
- WeChat bundle identifier: `com.tencent.xinWeChat`
- Sequoia+ Notification Center DB path is expected under `~/Library/Group Containers/group.com.apple.usernoted/db2/db`
- Current shell could not list that DB path due to `Operation not permitted`, confirming the app/probe will need Full Disk Access.

