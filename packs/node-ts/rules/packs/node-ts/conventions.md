---
paths:
  - "**/*.{ts,tsx,js,jsx,mjs,cjs}"
---
# Conventions: Node and TypeScript

The Node and TypeScript half of the code conventions. The stack-neutral ones (generic helpers in
generic files) are in [`code-conventions.md`](../../code-conventions.md); where things live (helper
folders, import aliases, reference files) is in [`project.md`](../../../project.md) § Code layout.

## Imports

- Use the project's import aliases (`project.md` § Code layout); no relative imports out of a
  source root when the project bans them.
- Searching for a name, also search its import-alias spelling, using the same aliases.
- A pure module that must stay runnable under plain `node` (a script, a test without the
  framework) imports a dependency-free file by relative path, not an index that pulls in framework
  modules.

## Helper docs: JSDoc, so the comment shows on hover

Set 2026-10-06. A `//` comment above an export is invisible at the call site; `/** … */` shows in
the editor's hover everywhere the helper is used.

- Every exported helper (function, hook, shared constant or type) gets a `/** … */` doc directly
  above it. Lead with what it returns or does, then the non-obvious *why* (spec reference, a
  measured fact, an invariant).
- Keep it short: 1–4 lines. Long derivations, worked examples and probe evidence go in the spec,
  or in a `//` comment inside the body.
- Module-private helpers may keep `//` comments.

## Generic helpers: the TypeScript shape

The rule is in `code-conventions.md`; in a TS codebase it reads: `capitalizeWords` in `string.ts`,
not `capitalizeVariantText` in the feature's file.

## Types are not runtime shapes

- **`as any` on a DOM collection is a smell**: `HTMLCollection` vs `NodeList` is exactly what it
  erases. Worked example (2026-09-18): `getElementsByClassName` returns an `HTMLCollection` (no
  `forEach`), and an `as any` cast hid it from `tsc`; an effect threw `forEach is not a function`
  on every iOS visit for two years.
- In an `any`-heavy codebase, passing `tsc` proves nothing about an object's runtime shape: capture
  it (the object-shape check in [`verification.md`](../../verification.md)).

## Processes and dependencies on a shared machine

- **`node_modules`** is the installed-dependencies folder of
  [`multi-session.md`](../../multi-session.md) §2: symlinked into every export, arm tree and
  worktree, so a `yarn`/`npm`/`pnpm` install or a package change changes every peer's arms at once.
  Searches skip it unless the brief names a package path (`node_modules/<pkg>/dist/`: search only
  that, for installed-version checks).
- **A `nodemon` parent outlives its node child.** On 2026-09-28 one survived after its node child
  was killed, then respawned the dev server hours later when a branch switch touched watched
  files. It held the dev ports unnoticed. Kill the whole chain (multi-session.md §2b).
