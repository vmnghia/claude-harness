---
paths:
  - "**/*.{ts,tsx,js,jsx,mjs,cjs,vue,svelte,html,css,scss,sass,less}"
  - "**/*.cshtml"
---
# Verification: browser

How to verify on the browser surface. Anything that renders in a browser is verified in a real
browser. The stack-neutral standards (build and type-check are not verification, fixtures that
can break, tests, restart waits, object shape, killing servers by PID) are in
[`verification.md`](../../verification.md); how to drive a scenario step by step is the browser
testing guide, [`testing.md`](../../../guides/packs/browser/testing.md).

## chrome-devtools MCP is the primary tool

For anything that renders (SSR HTML, hydration, console warnings, network, performance, layout),
drive the **chrome-devtools MCP**. Don't claim a UI fix verified from type-check or curl alone.

1. `list_pages` (the MCP can talk to Chrome)
2. `navigate_page(url)` to the affected page
3. Set required cookies/storage via `evaluate_script` (e.g. a returning-visitor scenario)
4. Reload with `navigate_page(type: 'reload', ignoreCache: true)`. A URL navigation with
   `ignoreCache` still serves chunks from cache (measured 2026-09-25). Repeat any `initScript` on
   the reload.
5. Inspect the DOM, then `list_console_messages`, **even when the page looks fine**: a React
   duplicate-key error once named a bug's exact cause and had been firing all along.

### Pristine SSR HTML

`evaluate_script`'s `document` already reflects post-hydration mutations. To see what the server
emitted, re-fetch from inside the page, with the live session's cookies:

```js
const html = await fetch(location.href, { credentials: 'include', cache: 'no-store' }).then(r => r.text())
```

Shell `curl` is fine for health endpoints, raw response headers, or reproducing a request without
a browser; not for SSR-vs-CSR comparisons (different cookies).

### Third-party SDK / analytics verification

Console warnings can outlive a reload and don't prove what an SDK was called with. Intercept the
SDK's call queue with an `initScript` and read that. Use valid-format fake IDs (an invalid ID
triggers the SDK's own warning and masks the real signal), and test on a page that actually loads
the SDK.

### When the MCP can't reach the dev server

- **Timeout, server running:** wait ≥60 s before concluding anything (Chrome is slow to give up
  on an unresolvable host), then check the hosts file.
- **Certificate interstitial** on a self-signed dev cert: type `thisisunsafe` on the error page
  (`type_text`); it navigates through. The bypass is lost when the MCP browser restarts.
- **`ERR_SSL_PROTOCOL_ERROR` on an `http://` URL:** the TLD is HSTS-preloaded (e.g. `.dev`), so
  Chrome forced HTTPS onto a plain-HTTP port. `thisisunsafe` won't help: put a TLS proxy in front.

## Emulate the device, not just the viewport

`emulate(viewport: '375x812x3,mobile')` sets metrics only; `navigator.userAgent` stays desktop, so
every UA-conditional branch stays dark. Pass `userAgent` too when **behaviour** is what you check.

Worked example (2026-09-18): an effect gated on an iOS UA threw `forEach is not a function` on
every iOS visit for two years. `getElementsByClassName` returns an `HTMLCollection` (no
`forEach`), and an `as any` cast hid it from `tsc`. A session of viewport-only runs missed it; one
iPhone-UA run found it.

- Do one behavioural pass with an iPhone UA (and Android when a branch exists). Keep it apart
  from layout-shift measurement: `touch` in the viewport string sets `hadRecentInput` and
  suppresses shifts.
- **`as any` on a DOM collection is a smell**: `HTMLCollection` vs `NodeList` is exactly what it
  erases.

## Measuring layout shift

- **A `layout-shift` entry's `sources` are the nodes that MOVED, not the one that resized.**
  Read the suspect element's `getBoundingClientRect()` before and after instead.
- **Take a baseline on the unchanged code with the identical procedure** (page, viewport, scroll
  steps, cohort). A 0.488 regression was invisible until the baseline read 0.028 on the same
  script.
- **Dev-server numbers ≠ deployed numbers.** Quote deployed numbers; use dev only for
  same-session A/B.

## Mobile scroll smoothness: in-page metrics can't see it

iOS scrolls off the page's main thread: the page's frames stayed at p99 18–21 ms through hitches
a person could plainly see. Ground truth is a **screen recording** on the device, measured frame by
frame (content displacement per frame; calibrate so the median speed equals the scripted speed),
with a **time-based scripted scroll** so a stall shows as a jump and runs are comparable. Keep the
recorder's own timing: padding to constant fps duplicates frames and fakes freezes.

## Measuring a local production build

Use one when a claim depends on production timing (hydration order, LCP, FCP, TBT), where a dev
server's unminified, compile-on-demand output gives meaningless numbers. The general rules (≥3
runs and medians, killing servers by PID) are in [`verification.md`](../../verification.md).

- **Prove the page hydrated before trusting any number.** A misconfigured asset prefix can make
  every chunk 404: SSR content still renders and LCP still fires, so the broken build *looks*
  fine while everything needing hydration silently vanishes. One such comparison made new code
  look correct and old code broken, entirely falsely. Check in-page:
  ```js
  () => ({
    hydrated: /* your framework's "app is live" flag */ true,
    chunk404s: performance.getEntriesByType('resource')
      .filter(r => /\.js(\?|$)/.test(r.name) && r.responseStatus >= 400).length
  })
  ```
- **Compare builds only within one session.** The identical build measured a TBT median of
  1398 ms in one session and 1031 ms in another; a "−304 ms win" across sessions didn't survive a
  same-session re-run.
- **Split LCP at `responseEnd`:** before it is network, `firstPaint − responseEnd` is page work.
- **The LCP element depends on network speed** (text on a fast link, the hero image throttled).
  Record the element with the number.
- **A local build can't show hydration-timing layout shift**: chunks served from localhost often
  hydrate before first paint. Use a deployed build for that.

## Heavy browser jobs on a shared machine

[`multi-session.md`](../../multi-session.md) §2, for this surface's tools:

- A heavy job skews a peer's measurements (e.g. Lighthouse `benchmarkIndex`, TBT): no builds,
  Lighthouse or headless Chrome during a peer's measurement session.
- Concurrent batches on the same few replicas of a deployed dev / staging instance skew server
  timing: one Lighthouse batch at a time per environment.

## Before you report a null in a page

[`research-discipline.md`](../../research-discipline.md) §3, in a browser:

- Scripted input changes what is on screen: record the element's viewport position
  (`getBoundingClientRect` vs `innerHeight`) when you read a lazy-loaded state.
- An SDK error surfaced via `console.error` is **not thrown**; a try/catch probe misses it.

## Verify before claiming done

- Run the changed scenario in a real browser (or have the owner run it), through the
  chrome-devtools MCP for UI; a bug fix is re-run on the same browser repro.
