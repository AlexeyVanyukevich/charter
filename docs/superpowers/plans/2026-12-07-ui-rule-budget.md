# UI rule budget — implementation plan

Design: `docs/superpowers/specs/2026-12-07-ui-rule-budget-design.md`.

1. Write the design document.
2. Restore the two frontend paragraphs exactly as `git show 6fc9175:<path>` has them.
3. Move A: take the accessibility sentence out of `core/rules/documentation.md`, rewrap the
   paragraph to a 24-line body, and merge the sentence into the mockup skill's existing
   paragraph on what the spec's accessibility section holds.
4. Move B: drop the find-by-role sentence from `stacks/playwright/rules/journeys.md`.
   Run `./check 40`; expect 139, 218 and 224.
5. Update the README rows for `documentation.md` and the playwright `journeys.md`, and the
   `charter-mockup` paragraph. Archive this plan. Run `./check`.
