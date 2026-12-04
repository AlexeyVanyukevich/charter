# Scroll-region tabIndex — implementation plan

Spec: `docs/superpowers/specs/2026-12-04-scroll-region-tabindex-design.md`. Tests first: the
lint rows are written and seen failing before the config changes.

## Task 1 — lint rows

- `tests/fixture/lint/`: `tabpanel.tsx`, `article-tabindex.tsx`, `scroll-region.tsx`, each a
  one-line JSX export.
- `checks/90-lint.sh`: three `react` rows, in that order. Run `./check 90` against the base
  config and see the scroll-region row fail.
- Commit: `test(lint): expect a section scroll region to pass the react stack`

## Task 2 — config

- `stacks/react/oxlint.json`: `tags: ["section"]`, `roles: ["tabpanel"]`,
  `allowExpressionValues: true`.
- Commit: `feat(react): let a section take tabIndex as a scroll region`

## Task 3 — widgets rule

- `stacks/react/rules/widgets.md`: the scroll-region paragraph.
- Commit: `docs(react): state the scroll-region pattern`

## Task 4 — documents

- `README.md`: the exceptions row and the `widgets.md` Covers cell.
- The spec's status becomes **built**; this plan moves to `docs/superpowers/plans/archive/`.
- Commit: `docs: document the scroll-region exception and archive the plan`
