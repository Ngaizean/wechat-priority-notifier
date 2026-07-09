# Idea Honing

This project was created after the user explicitly decided to build the tool and asked for research plus a PRD. The usual interactive PDD Q&A is compressed here into working assumptions and open questions for the next implementation session.

## Confirmed Requirements

- The target is WeChat for Mac only, not all macOS notifications.
- The tool is for personal use on the user's own Mac.
- The goal is to show popup notifications only for important contacts.
- The user wants a real project directory and a comprehensive PRD for the next execution step.
- The implementation may use macOS local permissions if that makes the solution practical.

## Working Assumptions

- "Important" means a configurable allowlist of contact names, group names, and optional group-member rules.
- Local-only privacy is preferred: do not upload WeChat notification content to a remote LLM or server by default.
- The first version should optimize for reliability and debuggability over polish.
- The tool should not modify WeChat binaries, inject into WeChat, disable SIP, or parse encrypted WeChat message databases.
- The user is comfortable running a locally built unsigned/notarized development app if macOS permissions are documented.

## Open Questions For Implementation

1. Should important contacts be matched by display name only, or should the app support aliases/regex from the first version?
2. For group chats, should the first version notify when the group itself is important, when a specific sender inside the group is important, or only when the message mentions the user?
3. Should the app keep a local inbox of suppressed WeChat notifications, or only emit important notifications and discard the rest?
4. Should notification bodies be included in the re-emitted popup, or should the popup only say who messaged and require opening WeChat for content?
5. Should a later version support a local LLM classifier, or keep the initial product strictly rule-based?

