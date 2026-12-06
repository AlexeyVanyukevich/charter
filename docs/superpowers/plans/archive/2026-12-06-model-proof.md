# Model proof — implementation plan

Spec: `docs/superpowers/specs/2026-12-06-model-proof-design.md`. Tests first: the rows are
written before the module they test.

Files: `checks/transcript.mjs`, `checks/transcript-driver.mjs`, `checks/transcript-cases.mjs`,
`checks/40-rules.sh`, `README.md`.

## Task 1 — rows, module, driver

- `checks/transcript-cases.mjs`: parse rows and verdict rows, written first.
- `checks/transcript.mjs`: pure parse and verdict. `checks/transcript-driver.mjs`: thin driver.
- Commit: `feat(check): parse a transcript's models and judge them`

## Task 2 — wiring

- `checks/40-rules.sh`: run the rows outside the live block; `session()` and the skills session
  go through the driver; models in the `✗` and closing `✓` lines.
- Commit: `feat(check): name the model that answered each live session`

## Task 3 — documents

- `README.md`: Verification says how to run `./check 40` against another model.
- This plan moves to `docs/superpowers/plans/archive/`.
- Commit: `docs: document running the session check on another model and archive the plan`
