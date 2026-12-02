# Review guide: React

**Consumers:** reviewer. Read it before reviewing a diff that touches React components or hooks.

The reviewer's generic checklist is in [`reviewer.md`](../../../agents/reviewer.md) § Procedure,
step 4; these are the React and component-framework items it checks as well. The project's own
additions are in [`project.md`](../../../project.md) § Review checklist additions. Skip an item that
can't apply to the diff.

- **Re-render traps**: object/array/function literals created in render and passed as props;
  missing memoization where the spec calls for it.
- **Effects**: complete dependency arrays (stale-closure risk); cleanup for every interval,
  listener, subscription and observer.
- **State discipline**: no direct mutation of state; no network calls during render (only in
  effects, handlers or server-side data functions).
- **Global CSS collisions**: when the project loads global CSS (a CSS framework, resets), a new
  global class name must be prefixed/BEM; flag bare generic names (`.icon`, `.label`, `.card`).
- **Hydration safety** (server-rendered apps): no clock, random, cookie or `typeof window` reads
  in a render body or memo; one owner per cookie, value passed down. A server/client mismatch can
  make React discard the server DOM.
- **Third-party scripts**: every script tag carries an explicit loading strategy; trackers load
  after interactivity unless the project documents an exception.
- **Heavy imports**: rarely used modals and SDKs are code-split and loaded on intent, not
  imported statically at the top level.
