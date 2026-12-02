# Testing guide: browser surface

**Surface:** `browser`. **Consumers:** tester, repro-driver, incident-investigator (repro
briefs), planner (scenarios). Read it before you drive, reproduce or write a scenario whose
`surface:` is `browser` or absent.

The core roles say **what** each step must establish. This guide says **how**, in a real browser
through the chrome-devtools MCP tools. The verification standards it follows are in
[`verification.md`](../../../rules/verification.md) and, for this surface, the browser pack's
[`verification.md`](../../../rules/packs/browser/verification.md); the real-user-flow rule is
[`bug-fixes.md`](../../../rules/bug-fixes.md) § Mimic the real user flow.

## Before the first scenario

Both checks come before the page is touched (tester step 2, repro-driver step 2).

- **The profile.** Run `mcp__plugin_chrome-devtools-mcp_chrome-devtools__list_pages` first. If it
  fails, or the chrome-devtools profile is held by another session, don't kill that Chrome
  ([`multi-session.md`](../../../rules/multi-session.md) §2).
  - Tester: report it as a failure ("chrome-devtools profile locked").
  - repro-driver: `AWAITING_HUMAN`, `action: "free the chrome-devtools browser (close the other
    session's use of it), then resume"`.
- **The certificate.** A certificate interstitial (`ERR_CERT_AUTHORITY_INVALID`) is expected:
  clear it with `type_text("thisisunsafe")` ([`verification.md`](../../../rules/packs/browser/verification.md)).

## Driving a scenario (Tester)

For each scenario, execute in this order (per the browser [`verification.md`](../../../rules/packs/browser/verification.md)):

1. `navigate_page(url)` with the scenario's URL.
2. `evaluate_script` to set required cookies/localStorage/sessionStorage
   from the scenario's preconditions.
3. Reload with `navigate_page(type: 'reload', ignoreCache: true)`. A URL navigation with
   `ignoreCache` still serves chunks from cache ([`verification.md`](../../../rules/packs/browser/verification.md),
   measured 2026-09-25). Repeat any `initScript` on the reload.
- **Device:** when the scenario checks behaviour on mobile, `emulate` with an iPhone
  `userAgent` as well as the viewport (375 wide). A viewport alone leaves UA-gated
  branches dark ([`verification.md`](../../../rules/packs/browser/verification.md)).
4. `take_snapshot` and inspect the rendered DOM against the scenario's
   expected DOM checks.
5. `list_console_messages` to capture warnings/errors. Any console error
   that the scenario does not explicitly tolerate is a failure.
6. If the scenario specifies network expectations, use
   `list_network_requests` / `get_network_request` to verify.
7. To inspect pristine SSR HTML (vs post-hydration), run inside
   `evaluate_script`:
   ```js
   const html = await fetch(location.href, { credentials: 'include', cache: 'no-store' }).then(r => r.text())
   ```
   Do **not** `curl` from a shell — cookie state is usually different.
8. Capture evidence for every scenario, pass or fail: `take_screenshot` to
   `.claude/runs/<run-slug>-evidence/<scenario-slug>-<timestamp>.png`, and record the relevant
   console / network entries. A red check's screenshot is
   `.claude/runs/<run-slug>-evidence/<slug>-red-<ts>.png`. Report the screenshot as the
   scenario's `evidence` and the relevant console lines as its `console`.

## Reproducing from a repro brief (repro-driver)

### The brief's browser fields

What incident-investigator writes, and what each field means on this surface:

- `build_mode`: the dev server, or the local production build per
  [`verification.md`](../../../rules/packs/browser/verification.md).
- `variant`: the A/B cohort, feature flag or version to force, and how; the cookies to set.
- `device`: the viewport **and** the userAgent; an iPhone UA when behaviour may be
  UA-conditional.
- `reproduced_when`: the exact DOM / console / network observation that counts.

### Steps 3 to 7, and clean-up

3. **Set up.** Open your own tab (`new_page`). `emulate` the viewport **and** the userAgent from
   `device` (a viewport alone leaves UA-conditional code dark). Set the brief's cookies with
   `evaluate_script`. A cert interstitial (`ERR_CERT_AUTHORITY_INVALID`): `type_text
   "thisisunsafe"` on it.
4. **Fresh load.** Navigate, then `navigate_page` with `type: "reload", ignoreCache: true`.
   Confirm the brief's `variant` actually served (from the page's own data, not the cookie you
   set: a server-side setting can override it), and that the app hydrated when the bug can
   depend on it (`verification.md`).

Step 5, the positive control, is the agent's own; on this surface it is an element, a route or
a variant seen on the page.

6. **Steps.** Run the brief's steps by clicking element uids. After each step, save a
   screenshot or snapshot to `evidence_dir` and record the target element's
   `getBoundingClientRect()` against `innerHeight` (a scripted click can scroll it off screen).
   Screenshots and snapshots go to the brief's
   `evidence_dir` through the chrome-devtools tools' `filePath`. The position is the step's
   `viewport_position`.
7. **Observe** `reproduced_when`. Always read `list_console_messages` and failed requests from
   `list_network_requests`, even when the page looks fine. They fill `console[]` and
   `network[]`.

**Clean up (step 9).** Close your own tab (`close_page`). Leave every other tab as you found it.

## The real user flow

[`bug-fixes.md`](../../../rules/bug-fixes.md) § Mimic the real user flow, on this surface:

When reproducing a bug or verifying a fix via chrome-devtools MCP, drive the UI the way a real user would.

- **Do** click through the UI by element uids (choose options, press the real buttons).
- Fill fields; don't drive form submission programmatically (synthetic submits).

Reserve `evaluate_script` for *observing* state (counters, console capture, wrap-chain inspection), not for *driving* navigation or form submission. The only acceptable shortcut is setting cookies/storage to put the page in a starting state the user would otherwise reach via login or previous-session flow.

## Repro conditions on this surface

[`bug-fixes.md`](../../../rules/bug-fixes.md) § Reproduce locally before fixing, on this surface:

- **Widening the repro net:** a different build mode, network throttling, cookie state, an env
  mirror, device emulation (viewport and userAgent).
- **A ticket attachment you can't view:** ask for the env (prod / preview / local), browser,
  device, network, cookie state and build mode.
- **A bug only in prod:** the project's production build served locally, throttling, real
  cookies.

## Writing a browser scenario (Planner)

The spec template's fields, filled for this surface. **Test Scenarios** (`surface: browser`):

- preconditions (cookies, store/slug, version forcing, paygate state)
- steps (chrome-devtools MCP actions: navigate_page, evaluate_script, click…)
- expected DOM / console / network outcome
- evidence to capture (screenshot path, console lines)

**Repro Steps** (bug specs): the conditions that reproduce the defect on this surface are the
env (prod/staging/local), browser, device emulation, cookie state, build mode.
