# Project Summary

Created: 2026-07-05

Project: WeChat Priority Notifier

Path:

```text
/Users/ngaizean/Desktop/Agent/wechat-priority-notifier
```

## Artifacts

- `rough-idea.md` - Captures the original idea and local environment facts.
- `idea-honing.md` - Captures confirmed requirements, assumptions, and open questions.
- `research/local-environment.md` - Local machine and WeChat metadata probe.
- `research/notification-center-db.md` - macOS Notification Center DB research.
- `research/existing-projects.md` - Related projects and takeaways.
- `design/PRD.md` - Main product requirements document.
- `design/detailed-design.md` - Implementation-facing architecture and design.
- `implementation/plan.md` - Step-by-step demoable implementation plan.

## Core Recommendation

Use this route:

```text
WeChat quiet native notification
  -> macOS Notification Center DB
  -> local parser
  -> important-contact rule engine
  -> re-emitted macOS notification from our app
```

This is better than Accessibility-first because non-important WeChat banners can be made quiet before the app decides what deserves a popup.

## Next Step

Start with `implementation/plan.md` Step 1 and Step 2: a Swift CLI probe. The biggest unknown is whether WeChat 4.1.5 on this macOS exposes stable sender/title/body fields in Notification Center records after Full Disk Access is granted.

