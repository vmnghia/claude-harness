---
paths:
  - "**/*.{ts,tsx,js,jsx,mjs,cjs,vue,svelte,py,go,rs,java,kt,rb,php,cs,swift,css,scss,sass,less,html}"
---
# Code conventions

Source-level conventions the owner enforces in review. Check this file before writing a component
or a helper. Where things live (helper folders, module path aliases, reference files) is in
[`project.md`](../project.md) § Code layout; the project's own naming and component rules are in
its root `CLAUDE.md` or contributing guide. A language's or framework's own conventions (doc
comment syntax, imports, how a component is built) are in its pack's conventions rule, listed in
`rules/packs/<name>/index.md`.

## Exported helpers get a doc comment

An exported helper gets the language's doc comment, the kind that shows at call sites: 1–4 lines,
what it does, then why when that isn't obvious. Its syntax and tags are the language's pack's (or
the project's) concern (owner, 2026-12-03).

## Generic helpers go in a generic file

- Before writing a helper, search the project's helper folders for an existing one.
- A helper that isn't feature-specific (string, number, date…) goes in the matching generic file
  with a generic name, not in the feature's file under a feature-specific name. Re-export it from
  the helpers index if the project has one.
- A pure module that must stay runnable without the framework (a script, a bare test) imports a
  dependency-free file directly, not an index that pulls in framework modules.
