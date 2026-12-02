---
paths:
  - "**/*.{tsx,jsx}"
---
# Verification: React

What verifying a React app adds to the rules it builds on: the stack-neutral standards in
[`verification.md`](../../verification.md), and, in a browser, the browser pack's verification
rule and testing guide (when the project has the browser pack; its index lists both).

## Read the console even when the page looks fine

A React duplicate-key error once named a bug's exact cause and had been firing all along.

## Fixtures that can break, in React

The worked example of [`verification.md`](../../verification.md) § Pick fixtures that can break
(2026-09-07), in React's terms: at length 2 the `[prev, active, next]` strip's two slots got
duplicate keys, and reconciliation was undefined. A key derived from a position or an index can
collide at a boundary count.

## Emulate the userAgent for UA-gated hooks

A hook that branches on the userAgent (e.g. a `useAgents()` hook) stays dark under a
viewport-only emulation: pass the userAgent too when behaviour is what you check (the browser
pack's verification rule, § Emulate the device).

## Hydration safety: the probe

Part of measuring layout shift on a server-rendered React app: a hydration mismatch can make React
discard the server DOM and re-create it.

- **Hydration-safety probe (React):** an inline script after the app root tags SSR nodes with an
  expando (`el.__ssr = 1`). If React discards and re-creates the server DOM, the tags vanish; this
  works in production builds, where React stays silent. Count commits with an `initScript` stub
  of `__REACT_DEVTOOLS_GLOBAL_HOOK__.onCommitFiberRoot`. Include a **positive control** (a
  deliberate pre-hydration text change → error #418 and 0 surviving tags), or a clean result
  means nothing. Measured on React 19.2: production hydration compares text children, never
  attributes.
