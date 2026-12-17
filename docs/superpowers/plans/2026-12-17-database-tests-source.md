# Database test source — implementation plan

Spec: `docs/superpowers/specs/2026-12-17-database-tests-source-design.md`. No check asserts a
rule's wording; `./check 40` measures the budget, and is run before and after the rule changes.

## Task 1 — the rule

- Run `./check 40`; expect the always tier 139, a backend workspace 218, a UI one 224.
- `domains/backend/rules/database-tests.md`: replace the body under the unchanged `paths:` block
  with the spec's "After" text, word for word: the principle sentence and its reason, then the
  test-run paragraph.
- Run `./check 40`; expect 139, 222 and 224.
- Commit: `docs(backend): let a test run's database come from a named server`

## Task 2 — documents

- `README.md`: the `database-tests.md` row's Covers cell becomes the spec's "After" cell.
- The spec's status becomes **built**; this plan moves to `docs/superpowers/plans/archive/`.
- Run the full `./check`; every check passes.
- Commit: `docs: document the database test source and archive the plan`

On Windows, `./check` leaves `bin/charter.mjs` showing as modified, its line endings only:
`git checkout -- bin/charter.mjs` before each commit.
