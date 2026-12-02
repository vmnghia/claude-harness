---
load: always
---
# Pack: nextjs

Next.js applications: routing, rendering and server/client boundary conventions.

| Guide | Consumers | Surface | Main session reads it when… |
|---|---|---|---|

- **Pin the docs version** ([`research-discipline.md`](../../research-discipline.md) §2): Next.js
  docs: `https://nextjs.org/docs/15/pages/…`. Unversioned URLs serve 16.x and mix in App Router
  examples. Condensed, like that rule, from the owner's memory
  `nextjs-docs-use-versioned-pages-urls`.

Rules. They load on their own when a matching file is touched; read them before writing,
reviewing, verifying or reproducing anything in a Next.js app, even when no matching file is open:

- [nextjs.md](./nextjs.md) — (3, TS/JS files and `next.config.*`) the shared `.next/` build
  output, no `router.push` in a user flow, pristine SSR HTML, `window.next` as the "app is live"
  flag, SSR version precedence, the SSR review items.
