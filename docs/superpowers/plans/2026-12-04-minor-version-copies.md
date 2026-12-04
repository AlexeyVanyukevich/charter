# A major.minor copy of the version — implementation plan

Spec: `docs/superpowers/specs/2026-12-04-minor-version-copies-design.md`. Task CHR-12.

Four commits, each leaving `./check` passing.

1. **docs** — the design record and this plan.
2. **feat(release)** — `checks/85-release.sh` gets its cases first (a minor cut in a project of
   its own with a table of matching and non-matching lines, one file per row; a patch cut that
   reports nothing; a refusal row for a listed file holding only the major.minor), then
   `bin/release.mjs` makes them pass: the hint, and the post-tag `git grep -l -E` search that runs
   only when the major or minor changes.
3. **docs(release)** — step 5 of `core/skills/release/SKILL.md` names the new lines and what to do
   with a real copy. The file stays at 100 lines or fewer.
4. **docs** — `README.md` "Cutting a release" says a copy is the full `X.Y.Z` and describes the
   report; this plan moves to `docs/superpowers/plans/archive/`.
