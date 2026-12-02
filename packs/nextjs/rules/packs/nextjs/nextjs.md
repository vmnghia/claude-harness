---
paths:
  - "**/*.{ts,tsx,js,jsx}"
  - "next.config.*"
---
# Next.js

What a Next.js app adds to the core rules and to the browser, node-ts and react packs it builds on.
Each section names the core rule it specialises.

## `.next/`: the shared build output

[`multi-session.md`](../../multi-session.md) §2, Build output directory: `.next/` is the one the
dev server and `next build` both write. One writer at a time; prefer per-arm exports with their own
output directory. A Coder checks it before building (`multi-session.md` §2–3), and searches skip it
as build output, like `dist/` and `build/`.

## The real user flow: no `router.push`

[`bug-fixes.md`](../../bug-fixes.md) § Mimic the real user flow, in a Next.js app. This holds for
the Tester's scenarios and red checks, repro-driver's steps and an incident-investigator's repro
brief alike:

- **Don't** call the router programmatically (e.g. `router.push('/checkout')`) to switch routes.

A programmatic `router.push` skips analytics events, intermediate component mounts, side-effect
timing, and any UI-gated state transitions that the real user trips. The bug might depend on
those, and even when it doesn't, the resulting "repro" doesn't prove what the user actually
experiences.

## Verifying a Next.js page

- **Pristine SSR HTML:** what a Next.js page's server emitted is what the browser pack's
  pristine-SSR fetch returns (re-fetched inside the page, with the live session's cookies), never
  `evaluate_script`'s post-hydration `document`. Compare the two to tell a server-render bug from
  a client one.
- **The "app is live" flag** in a local production build's hydration check (the browser pack's
  verification rule, § Measuring a local production build) is
  `typeof window.next !== 'undefined'`.
- **SSR version precedence:** a version, variant or cohort the server picks while rendering wins
  over the cookie a scenario sets in the browser. Confirm which one actually served from the
  page's own data, not from the cookie. A planner capsule lists it among the known gotchas that
  affect Test Scenarios (`guides/ai-workflow.md`).

## Review: the SSR items

Reviewer checks these with the react pack's review guide:

- **Data fetching placement**: data that must be in the first HTML (SEO, LCP) is fetched
  server-side, per the framework's mechanism in `project.md` § Stack.
