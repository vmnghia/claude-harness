---
load: always
---
# Pack: browser

Driving and testing a UI in a real browser: how the Tester and repro-driver reach, drive and read a page.

| Guide | Consumers | Surface | Main session reads it when… |
|---|---|---|---|
| [testing.md](../../../guides/packs/browser/testing.md) | tester, repro-driver, incident-investigator, planner | browser | driving, reproducing or writing a scenario whose `surface:` is `browser` or absent |

Rules. They load on their own when a matching file is touched; read them before verifying
anything in a browser, even when no matching file is open:

- [verification.md](./verification.md) — (3, web files) verifying in a real browser: the
  chrome-devtools MCP as the tool, pristine SSR HTML, SDK intercepts, certificates and HSTS,
  device emulation, layout shift, scroll smoothness, local production builds, heavy browser jobs
  on a shared machine.
