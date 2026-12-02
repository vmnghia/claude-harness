---
load: always
---
# Pack: react

React components and hooks: conventions that apply to any React codebase.

| Guide | Consumers | Surface | Main session reads it when… |
|---|---|---|---|
| [review.md](../../../guides/packs/react/review.md) | reviewer | | reviewing a diff that touches React components or hooks |

Rules. They load on their own when a matching file is touched; read them before writing,
reviewing or verifying React code, even when no matching file is open:

- [conventions.md](./conventions.md) — (3, TSX/JSX files) icons as components, never inline and
  never a text glyph.
- [verification.md](./verification.md) — (3, TSX/JSX files) verifying a React app: the console's
  duplicate-key errors, fixtures that collide keys, UA-gated hooks, the hydration-safety probe.
