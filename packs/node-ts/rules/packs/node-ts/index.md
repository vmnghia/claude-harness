---
load: always
---
# Pack: node-ts

Node and TypeScript projects: the build, lint, test and type-check conventions that apply to any TS codebase.

| Guide | Consumers | Surface | Main session reads it when… |
|---|---|---|---|
| [lint.md](../../../guides/packs/node-ts/lint.md) | runner | | writing a lint brief for the runner, or the Lint row of `project.md` § Commands |

Rules. They load on their own when a matching file is touched; read them before writing or
reviewing Node or TypeScript code, even when no matching file is open:

- [conventions.md](./conventions.md) — (3, TS/JS files) import aliases, JSDoc on exported helpers,
  generic helpers in TypeScript, `as any` and `tsc`, `node_modules` and `nodemon` on a shared
  machine.
