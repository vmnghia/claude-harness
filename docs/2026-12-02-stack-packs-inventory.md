# Stack packs: inventory of stack-specific content in core

Input to [2026-12-02-stack-packs-design.md](./2026-12-02-stack-packs-design.md). Taken at
`968e564` by a read-only sweep of `core/`; line numbers are at that commit and drift as the work
proceeds. Paths are relative to `core/`. **S** = separable (moves as a unit), **I** = interleaved
with neutral text (the core part needs rewording). Pack tags: `browser`, `node-ts`, `react`,
`nextjs`, or `other:<stack>`.

## Agents

**`agents/tester.md`** (206 lines, ~22% stack)
- 3–4 description and `tools:` (30 chrome MCP tools): browser, I. 10–11 role line: browser, I.
- 31–54 step 2: dev-server probe, port check and lock are neutral; 33–35 (`list_pages`, profile
  locked) and 44–45 (`thisisunsafe`) browser; 52 `nodemon` node-ts. I.
- 55–80 step 3, per scenario: navigate, cookies via `evaluate_script`, reload with
  `ignoreCache`, `emulate` + UA (64 `useAgents()`), snapshot, console, network, pristine-SSR
  fetch (71–76, nextjs-leaning), `.png` evidence. browser, S.
- 105–106 red check "Drive the UI the way a user would": browser, I.
- 168–172 no `router.push`, click by uid, `evaluate_script`: browser + nextjs, S.
- Neutral: input 20–25, step 1, step 4 Decide 81–90, team protocol 92–154.
- Output block: `failures[].evidence …png` (198), `console:` (199), `repro_results[].evidence
  …-red-<ts>.png` (203) are browser-shaped.

**`agents/repro-driver.md`** (112 lines, ~30%; browser by role)
- 3–4 description and tools; 19 "how this repo drives a browser" (I); 29–30 evidence via
  `filePath` (I); 33–34 no `router.push` (browser + nextjs, S); 37 tool parity with tester (S);
  44 brief fields `device`, `variant`, `build_mode` (I); 57–59 locked profile → AWAITING_HUMAN
  (S); 62–78 steps 3–7: `new_page`, emulate, cookies, cert bypass, reload, variant/hydration
  check (68–69 nextjs-leaning), uid clicks, `getBoundingClientRect`, console, network (S);
  82 close your tab.
- Neutral: role, prod read-only, step 1, local-env and lock preconditions 52–56, step 8, resume,
  statuses.
- Output: `steps_run[].viewport_position`, `console[]`, `network[]` (103–108) browser-shaped.

**`agents/designer.md`** (97 lines). Renders its own HTML canvases in Chrome (the harness's use
of the prerequisite, stays in core per the design). Only 17 "icons are components" is a project
convention (react, I).

**`agents/runner.md`** (173 lines, ~10%): 49–50 yarn/pnpm/npm normalisation (node-ts, S);
54–55 npm example (I); 127 eslint-summary example (I); 133–144 `## Lint` (node-ts, S); 165
output field `lint:` "copied from eslint-summary.cjs" (node-ts).

**`agents/reviewer.md`** (208 lines, ~10%): 52–70 checklist of re-renders, effects, LCP, global
CSS, hydration, script loading (react; 64–66 SSR nextjs), S as a sub-list; 86 "passing tsc"
(node-ts, I); 202 `.tsx` example.

**`agents/incident-investigator.md`** (167 lines, ~5%): 3 "browser repro"; 92–108 step 7
dispatches repro-driver (neutral orchestration that presumes a browser driver); 121–132 repro
brief: `device` viewport + UA (127), no `router.push` (128), DOM/console/network (129): browser,
I within the block.

**Single lines:** `agents/coder.md` 46 JSDoc (node-ts, I), 48 shared `.next/` (nextjs, I), 69–70
import aliases (node-ts, I), 187 `.tsx` example; `agents/planner.md` 85–86 chrome-devtools steps
and DOM/console/network; `agents/searcher.md` 41–43 `node_modules/`, `.next/` skip list (I), 52
import alias; `agents/research-lead.md` 52 `node_modules/next` example, 157–159 shared Chrome
profile (harness use); `commands/tester.md` 2 description "real browser via Chrome DevTools
MCP".

## Rules

**`rules/verification.md`** (`paths:` code globs, 172 lines, ~65%)
- 7–8 intro "renders in a browser is verified in a real browser" (I; key neutral line: "Type-check
  and build are necessary, not sufficient").
- browser, S: 11–23 chrome-devtools as the tool (22 React duplicate-key example); 25–35 pristine
  SSR HTML (nextjs-leaning); 37–42 SDK intercept with `initScript`; 44–51 cert and HSTS; 67–81
  UA emulation, iPhone (80 `as any` is TS); 83–98 layout shift and hydration probe (React 19.2,
  `__REACT_DEVTOOLS_GLOBAL_HOOK__`; react); 100–106 iOS scroll smoothness; 127–154 local
  production build, LCP/TBT, hydration proof (138 `window.next`: nextjs; 152–154 neutral).
- 53–65 fixtures: neutral guidance, React-key worked example 58–61 (I).
- Neutral: 108–125 tests, restart wait, build/type-check; 156–165 object-shape check.
- 167–172 "Run the changed scenario in a real browser" (I).

**`rules/code-conventions.md`** (`paths:`, 51 lines, ~85%): 8 import aliases (node-ts, I); 12–29
icons as components, `FC<SVGProps>` (react, S); 31–41 JSDoc (node-ts, S); 43–51 generic helpers:
neutral rule, `string.ts` and plain `node` examples (node-ts, I).

**`rules/bug-fixes.md`** (`load: always`, 42 lines, ~31%): 12, 14, 30 cookie state, device
emulation, browser (I; key line "widen the repro net (different build mode, throttling, cookie
state, env mirror, device emulation…)"); 33–42 § Mimic the real user flow: chrome-devtools,
`router.push`, `evaluate_script` (browser + nextjs, S).

**`rules/delegation.md`** (`load: always`, 109 lines): 65–80 lint recipe with `eslint.json` and
eslint-summary output lines (node-ts, S).

**`rules/multi-session.md`** (`load: always`, 181 lines): table rows 33 `.next/` example
(nextjs), 35–36 Lighthouse and headless Chrome (browser), 37 `node_modules` (node-ts), 42 Chrome
profile (harness use); §2b 47–48 `nodemon` (node-ts, I), 50–58 releasing the Chrome profile
(harness use); 66, 148 lighthouse and LCP in examples (I).

**`rules/research-discipline.md`** (`load: always`, 119 lines): 15 memory name
`nextjs-docs-use-versioned-pages-urls` (I); 38–39 versioned nextjs.org URL (nextjs, S); §3
viewport-position and `console.error` bullets (browser, S).

**`rules/plugin-skills.md`** 22 "chrome-devtools MCP for UI, browser repro".

## Guides, templates, skills, CLAUDE.md

- `guides/ai-workflow.md`: 45, 48–49 capsule test cookies and "SSR version precedence" (I); 84
  Tester payload evidence and console; 109 "Tester stays browser-only"; 582–588 tool table
  `chrome-devtools` column; 593–600 § Verification rule (inherited): Chrome MCP, `ignoreCache`,
  SSR fetch (browser, S); 607 no `router.push` (I).
- `guides/research-workflow.md`: 85, 97 profile and tab as examples (I); 143, 146 status rows
  `console[]`/`network[]` and designer viewport/png; 196–199 shared Chrome profile (harness
  use); 497, 500 tool table; 554 `node_modules/next` history note.
- `guides/thoroughness.md` 43–44 knob reasons "one chrome-devtools profile" (harness use).
- `guides/agent-skills.md` 31 and `guides/adversarial-review.md` 160: examples.
- `templates/spec-template.md` (~11%): 30–31 Repro Steps: browser, device emulation, cookies
  (I); 50–54 Test Scenarios: chrome-devtools steps, DOM/console/network, screenshot (browser, S).
- `skills/find-skills/SKILL.md` 40, 49, 62, 86–93, 112: React/Next.js examples (I).
- `CLAUDE.md` 45 "real browser", 46 icons/JSDoc, 78 chrome-devtools-mcp prerequisite (harness).

## Scripts and hooks

- `scripts/eslint-summary.cjs` (111 lines): all node-ts.
- `hooks/lock-gate.sh` 24–26 default heavy commands: yarn/npm/pnpm, `next build|dev|start`,
  `lighthouse` (a non-goal of the design: defaults stay).
- `hooks/session-context.sh` 20 test-runner markers (non-goal, as above).
- Everything else in `scripts/` and `hooks/` is neutral or harness infrastructure.

## harness-check pins on content that moves

- 254–256 multi-session §2b names `close_page`, `SingletonLock`, `Chrome PID` (stays: harness use).
- 263–265 `dispatcher_session` in tester, repro-driver, incident-investigator, research-lead
  (in tester 36 and repro-driver 54 it sits inside browser precondition bullets).
- 682–683, 1297–1298 tester tokens `scenarios_run`, `BUGS_FOUND`, `is_decision`, `OBJECTION`.
- 700 stale tool name in any `tools:` line; 706 tester must not say "leave it running".
- 743–754 `rtok`: AWAITING_HUMAN (repro-driver, designer), REPRODUCED and positive_control
  (repro-driver), CANVAS_READY (designer); 763–768, 803–805 tool bans; 807–812 model pins.
- 1359–1364 knob-table reasons for repro-driver, designer, tester.
- 1820–1821 spec-template tokens `repro: yes`, `expected (unfixed)`, `expected (fixed)`.
- 1826–1835 tester: `btok` REPRODUCED / NOT_REPRODUCED / not_executable; `RED CHECK`,
  `repro: yes`, expected (unfixed/fixed), `positive_control`,
  `.claude/runs/<run-slug>-evidence/`; must not contain `/tmp/tester-` or "On failure, capture
  evidence".
- 1903, 1916–1920 tester: 'no `repro: yes` scenario', "source tree", `not_run`, 'never `pass`'.
- 1937–1938 designer and repro-driver reference research-discipline.md.
- 1027–1099 (§5e) every rule has a class; 1095 `paths:` globs must match files; 940 CLAUDE.md
  documents `paths:`.
- eslint-summary: 12, 285–301, 912 (project-template recipe), 942–979, 1766–1777.
- ~189–226, 315–320, 369–372 lock-gate matrix uses `yarn build`, `yarn`, `npm i`, `yarn add`.
- No check greps `rules/verification.md`'s content.
