# Design Review: WeChat Priority Notifier

Status: Review of current design artifacts
Reviewer: ZCode
Date: 2026-07-05

Reviewed artifacts: `rough-idea.md`, `idea-honing.md`, `summary.md`, `design/PRD.md`, `design/detailed-design.md`, `research/notification-center-db.md`, `research/local-environment.md`, `research/existing-projects.md`, `implementation/plan.md`.

---

## 0. Bottom Line

**Design quality: high.** The documentation layering, requirement decomposition, risk identification, and milestone slicing are all at engineering grade and internally consistent.

**Feasibility: there is a decisive, currently-unverified premise that the PRD underweights.** The whole project rests on one assumption — that WeChat notification records on macOS 26.5 still expose parseable plaintext `titl/subt/body` fields inside `record.data`. Independent research indicates this assumption is **most likely false on macOS 15 (Sequoia) and later**, and the target machine is on macOS 26.5 (Tahoe), squarely in the affected range.

The good news: the PRD's own M1 milestone (CLI probe first) is exactly the right tool to validate this premise. **But until the probe runs, the Primary Route cannot be assumed viable.**

---

## 1. What The Design Gets Right

| Dimension | Assessment |
| --- | --- |
| Doc structure | rough-idea → idea-honing → research → PRD → detailed-design → plan. Clean layering, standard PDD methodology applied correctly. |
| Boundary constraints | Non-Goals are explicit (no injection, no WeChat patching, no encrypted chat DB parsing, no App Store). Avoids every fragile/violating path. |
| Privacy design | Local-by-default, redact body by default, dedupe hash excludes full body, config under Application Support. Responsible design. |
| Tech selection | Swift + SwiftUI + `UNUserNotificationCenter` + `PropertyListSerialization` + raw SQLite C API. All reasonable, minimal-effort choices. |
| Dedupe & checkpoint | Uses both record id and `sha256(bundleId+deliveredAt+title+sub+bodyPrefix)` fallback. Handles restart replay. |
| Milestones | "CLI probe first, not UI first" (PRD §16) is the single most important correct decision in the entire docset. |
| Risk matrix | Full Disk Access friction, schema drift, insufficient fields, duplicate notifications are all identified. |

---

## 2. Critical Feasibility Risk (Underweighted In PRD)

### Risk: `record.data` may no longer contain plaintext `titl/subt/body` on Sequoia+

**Fact chain:**

1. **Apple deliberately moved the DB to `group.com.apple.usernoted/db2/db` in Sequoia (15) specifically to close a privacy hole** — the old `db/db` was world-readable, so any app could read all notification history. This was an **intentional privacy hardening**, not a casual relocation. ([9to5Mac](https://9to5mac.com/2024/09/01/security-bite-apple-addresses-privacy-concerns-around-notification-center-database-in-macos-sequoia/), [Michael Tsai](https://mjtsai.com/blog/2024/07/15/sequoia-finally-addresses-notification-center-privacy/))

2. **Multiple forensic/community sources report that on macOS 15+ the `record.data` blob no longer reliably contains plaintext title/subtitle/body.** Scripts that historically parsed `titl/subt/body` via `NSKeyedArchiver`/bplist frequently return empty on the new system. Rendered content appears to have moved elsewhere (`delivered`/`requests` tables, or the WAL), and behavior varies per-app.

3. **The PRD's entire data flow depends on this path.** `design/detailed-design.md`'s `PayloadParser`, `WeChatEventExtractor`, and the whole mermaid flow assume `titl/subt/body` are extractable from `record.data`. Yet `research/existing-projects.md` treats it as a verified fact ("ncdata proves the DB route can expose title/subtitle/body fields") — **ncdata's README likely lags newer macOS releases.** This is citing stale evidence as proof.

**Specific objections to the PRD:**

- **The risk matrix rates "WeChat fields insufficient" as Medium/High — should be High/High or Critical.** This is not a WeChat-specific quirk; it is a system-level macOS change affecting every app's records.
- **PRD §6's Primary Route contradicts §16's "biggest unknown" framing.** §16 correctly identifies the risk ("the biggest unknown is whether WeChat 4.1.5 on this macOS stores notification fields in a parseable shape"); but §6 hard-codes the DB route as Primary and concludes "Why This Beats Accessibility-First." That conclusion is premature pre-probe.
- **The Fallback (Accessibility) may actually be the primary.** If `record.data` is empty on Tahoe, Accessibility (observing banner/Notification Center UI nodes) may be the only way to get the sender. But Accessibility has the fundamental flaw PRD §6.1 calls out — the banner has already appeared. **Both routes have hard defects on Sequoia+; only the probe can tell which one is actually walkable.**

---

## 3. Secondary Issues / Gaps

1. **"Keep WeChat native banner quiet" premise is unverified.** PRD §6 assumes WeChat notifications can be "configured to avoid banners/sounds where possible." But if macOS notification alert style for WeChat is set to None, **Notification Center records may not be written at all, or may omit preview text.** PRD §13 (Edge Cases) lists this, but does not connect it back to the §6 premise. **The boundary between "quiet enough" and "still has fields" is unmeasured**, otherwise the project risks a dead zone: either noisy, or no data.

2. **WAL problem is acknowledged without a solution.** `research/notification-center-db.md` notes the DB may have `db-wal`/`db-shm` and warns "do not write to the live DB." But opening a database that another process is actively writing in WAL mode via `sqlite3_open_v2(READONLY)` may not see uncommitted transactions — meaning **notifications from the last 1-2 seconds may live in the WAL and be invisible to a read-only connection.** This directly breaks the "popup within 3 seconds" success metric. Strategy needs to be explicit: snapshot-copy then read, or accept WAL visibility latency. The probe should specifically measure "how long after sending a message can a read-only connection see it."

3. **"Full Disk Access detection" is described as if trivial, but macOS has no clean API for it.** `research/notification-center-db.md` itself states "There is no clean public API to trigger a Full Disk Access grant prompt." This means first-run detection may misreport (try-open failure ≠ necessarily missing FDA; could be wrong path or wrong schema). Recommend making probe output classify failure causes, not just a boolean.

4. **Whether WeChat 4.x still writes through standard `UNUserNotificationCenter` is unknown.** WeChat 4.0 was a major 2024 rewrite; whether its notifications still go through standard macOS notification channels (and thus land in the Notification Center DB) is not confirmed in the research. If it partially uses its own push channel, the DB may have no records at all. M1 probe must verify.

5. **Quiet hours / multi-account / workspace edge cases** appear in PRD §13 but no detailed-design component handles them. Fine to defer pre-M4, but should be marked "deferred" in the plan.

---

## 4. Recommendations (Priority Order)

1. **Treat M1 (CLI probe) as the sole blocking milestone, and broaden its acceptance criteria.** The probe must empirically answer four yes/no questions:
   - Can a read-only connection see a freshly-sent WeChat notification? (WAL visibility)
   - Can `record.data` on Tahoe yield `titl/subt/body`? (Core bet)
   - After setting WeChat banner to None, do records still contain sender/body? (Quiet boundary)
   - Can Accessibility on Tahoe read WeChat notification nodes? (Determines whether fallback is viable)

   **Do not write the Rule Engine or Menu Bar App before these four answers exist.**

2. **Fix the PRD's risk rating and framing:**
   - §6: rewrite "Why This Beats Accessibility-First" as "candidate primary, pending probe validation."
   - Risk matrix: bump "WeChat fields insufficient" to High/High and add "macOS Sequoia+ `record.data` no longer contains plaintext" as documented background.
   - `research/existing-projects.md`: append "this evidence may lag Sequoia/Tahoe" to the ncdata "proves the DB route" claim.

3. **Prepare a "what if the DB route is dead" contingency.** Most realistic downgrades:
   - Accessibility observation + accept "original banner briefly appears" as a known defect.
   - Or change the product shape entirely: ship "important-contact reminder" only, drop "suppress non-important." The latter can be built purely with Accessibility/scripting and fully sidesteps the DB.

4. **Minor but recommended:**
   - `plan.md` Step 2: add "verify read-only connection WAL visibility latency."
   - PRD §13's "app launched from a different path causes TCC reset" is on the list; make Step 8's "keep built app path stable" concrete (e.g., always install to `/Applications`).

---

## 5. One-Line Summary

A **well-written design resting on an unverified premise that there is good reason to doubt.** Keep the documents, but **spend one afternoon running the M1 probe to answer the four questions above before committing to DB-primary vs Accessibility-primary** — that one step could save weeks of dead-end work.
