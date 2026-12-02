---
paths:
  - "**/*.{tsx,jsx}"
---
# Conventions: React

The React half of the code conventions. The stack-neutral ones (generic helpers in generic files)
are in [`code-conventions.md`](../../code-conventions.md); where things live (the icon folder and
its import alias, the reference icon) is in [`project.md`](../../../project.md) § Code layout.

## Icons: one component per icon, never inline

Caught twice in review (two chevron icons, 2026-10-06).

- **Never put an `<svg>` inline in a feature component, and never use a text glyph** (`‹`, `›`,
  `×`) as an icon: a glyph takes its shape and centring from the inherited font, which varies by
  platform.
- One file per icon in the project's icon folder, exporting `<Name>Icon`, re-exported from the
  folder's index (alphabetical). Import through the project's alias for that folder.
- Shape (copy the project's reference icon if it names one):
  - typed `FC<SVGProps<SVGSVGElement>>`;
  - `width="1em" height="1em"` with the exported `viewBox`: font size or the caller's CSS sets
    the size;
  - `fill="currentColor"` (or `stroke`), so colour, hover and `:disabled` come from CSS;
  - `aria-hidden="true" focusable="false"`: the accessible name belongs on the button;
  - `{...props}` spread last;
  - a short comment saying what the icon is for and, if it's mirrored or rotated for another
    direction, how.
