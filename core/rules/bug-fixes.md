---
load: always
---
# Bug fixes

Bug tickets follow a stricter workflow than feature work because "the fix compiles" and "the fix actually addresses the user-visible symptom" are different things.

## Reproduce locally before fixing

**Do not propose or implement a fix until the bug has been reproduced locally.** A code-level hypothesis from reading the source is not a substitute for seeing the bug.

If you cannot reproduce, the next move is *not* "let's try a fix anyway" — it's to widen the repro net (different build mode, throttling, client state, env mirror, the user's device or client, etc.) until the bug is visible. The testing guide for the surface says what each one means there.

When the bug ticket has an attached video/screenshot you can't view, ask the reporter (or the assignee) to describe the exact visible symptom and the conditions: env (prod / preview / local), client and device, network, client state, build mode.

## Workflow

1. **Read the ticket and all attachments.** Note env, conditions, expected vs actual.
2. **Discuss repro strategy before touching code.** Brainstorm angles, propose them as a checklist, agree on one.
3. **Reproduce locally.** Reliably. Record the exact steps.
4. **Then** investigate root cause — see [working-style.md](./working-style.md) and the systematic-debugging skill.
5. **Implement the fix.** Smallest change that addresses the root cause.
6. **Verify against the repro.** The same steps that produced the bug must now produce the expected behavior.

`/fix-bug <ticket>` runs this workflow as a team: `/research` for steps 1 to 4, then a red run before the fix and a green run after it (`guides/ai-workflow.md` § Bug mode).

## What this means in practice

- Do not pre-create branches, scaffolding, or "preparation" edits before repro is confirmed. One exception: the failing test that is the repro, on a `Red run: test` surface.
- A bug that only appears in prod needs a prod-equivalent local setup (the project's production build served locally, throttling, the real client state) — not "I'll deploy and check."
- If repro genuinely can't be achieved locally, escalate (ask reporter for a reproducible env, request a screen-share, or get access to the failing env) rather than fixing blindly.

## Mimic the real user flow

When reproducing a bug or verifying a fix, drive the app the way a real user would: through the controls the user has, never a shortcut the user doesn't have. The testing guide for the scenario's surface says how on that surface.

- **Don't** switch routes programmatically (calling the app's router from a script).

A programmatic route change skips analytics events, intermediate component mounts, side-effect timing, and any UI-gated state transitions that the real user trips. The bug might depend on those, and even when it doesn't, the resulting "repro" doesn't prove what the user actually experiences.

Reserve shortcuts for *observing* state, not for *driving* the flow. The only acceptable shortcut that drives is setting the starting state the user would otherwise reach via login or previous-session flow.

A framework pack's rule names the framework's own shortcuts (its router call), listed in `rules/packs/<name>/index.md`.
