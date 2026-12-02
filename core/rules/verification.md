---
paths:
  - "**/*.{ts,tsx,js,jsx,mjs,cjs,vue,svelte,py,go,rs,java,kt,rb,php,cs,swift,css,scss,sass,less,html}"
---
# Verification

How to verify a change works before claiming it's done. Build and type-check are not
verification: they are necessary, not sufficient. Exercise the running app on its surface (the
scenario's `surface:`; the testing guide for that surface says how to drive it). The dev server
URL, test command and fixtures are in [`project.md`](../project.md).

A pack adds the verification rule for its surface (the tool, its pitfalls, its measurements),
listed in the pack's index, `rules/packs/<name>/index.md`. Read the one for the surface you
verify on, even when no matching file is open.

## Pick fixtures that can break

A rich fixture proves the happy path and nothing else. Render bugs cluster at **degenerate data
shapes**, and a well-stocked fixture is immune to them by construction.

Worked example (2026-09-07): selecting a variant moved the thumbnails but left the main image
stale. It didn't reproduce on galleries of 14 or 19 images. It needed one with **exactly 2**: a
three-slot `[prev, active, next]` strip collapses to `[1, 0, 1]` at length 2, so two slots
derived the same identity and the update that followed was undefined (in React, an example:
duplicate keys and undefined reconciliation).

When a bug reproduces for QA but not for you, **suspect your fixture's shape before the report.**
Check boundary counts (0, 1, 2 items; single-option axes) and whether derived indices can collide.
Keep two fixtures, rich and minimal (`project.md` § QA fixtures).

## Tests

Whether a test runner exists is in `project.md` § Commands and in the session hook's
`tests=present|absent`. When absent, specs write `n/a — no test runner` in Unit Test Notes, Coder
reports `test_result: n/a`, and nobody proposes "add a test" without saying where the runner
would come from.

## Dev-server restart wait

Some edits make the dev server restart and reload data, so it answers wrongly for a while
(`project.md` § Dev server, "Readiness" and "Restart quirks"). Don't conclude failure inside that
window: poll every 15–20 s. Premature probing has produced false-negative verifications.

## Build and type-check

- The project's **full** build (`project.md` § Commands) is the prod-readiness check; a partial
  step (e.g. only the client bundle) misses server-side errors.
- A type-checker verifies structure, not behaviour. "It compiles" is not "it's fixed".

## Measuring

- **Prove the app is live before trusting any number.** A broken build can still serve its
  first response and look fine while everything that needs the app running is gone. The
  verification rule for your surface says how to check.
- Take ≥3 runs, use medians, check the spread before calling a delta real.
- **Kill servers by the PID listening on your port** (`ss -ltnp`), never `pgrep -f <pattern>`:
  a pattern also matches your own shell. Never build while a dev server writes the same output
  directory.

## React and Next.js specifics

Browser-surface specifics that stay here until the react and nextjs packs take them; they go
with the browser pack's verification rule.

- **Hydration-safety probe (React):** an inline script after the app root tags SSR nodes with an
  expando (`el.__ssr = 1`). If React discards and re-creates the server DOM, the tags vanish; this
  works in production builds, where React stays silent. Count commits with an `initScript` stub
  of `__REACT_DEVTOOLS_GLOBAL_HOOK__.onCommitFiberRoot`. Include a **positive control** (a
  deliberate pre-hydration text change → error #418 and 0 surviving tags), or a clean result
  means nothing. Measured on React 19.2: production hydration compares text children, never
  attributes.
- **Next.js:** the "app is live" flag in a local production build's hydration check is
  `typeof window.next !== 'undefined'`.

## Verify object shape after a shape-changing fix

In a loosely typed codebase (`any`, plain-object types) the type-checker won't catch an object
that gains, drops or renames keys. When a fix builds or merges an object whose shape matters
downstream (persisted, put into a store, sent in a request, read elsewhere):

- Capture it **before** (a known-good baseline) and **after**, and diff the key sets, not one
  eyeballed sample.
- Exercise the paths that inject extra keys (e.g. an autocomplete-filled form vs a typed one).
- Read the **authoritative** sink, not a look-alike cache with a similar name.

## Verify before claiming done

- Run the changed scenario on its surface, the way the testing guide for that surface says (or
  have the owner run it).
- For a bug fix, the same repro that showed the bug must now show the expected behaviour
  ([bug-fixes.md](./bug-fixes.md)).
- If you couldn't reproduce or run it, say so explicitly instead of claiming success.
