# Installing when node_modules no longer matches the lockfile — implementation plan

Spec: `docs/superpowers/specs/2026-12-17-stale-dependencies-design.md`, approved 2026-12-17 with
a note of three points, all taken into the spec's D5, D6 and D7 by its own commit before this
plan. The branch is `fix/stale-node-modules`, rebased on `main` at d764e49. Task: CHR-30.

Two more commits after this plan, bottom-up: the fix with its cases, then the documents. Each
leaves `./check` passing.

**How the pieces fit**

- `core/lib.mjs` gains one export, `depsVerdict(lock, record, modules)`, a pure function: `lock`
  and `record` are the texts of `package-lock.json` and `node_modules/.package-lock.json`, each
  `null` when absent; `modules` is whether `node_modules` exists. It returns `null` when nothing
  needs installing, else `{ note }`, `note` being the line D5 or D6 gives, or `null` for none.
  In order:
  1. No lockfile: `null` with `node_modules`, `{ note: null }` without (D3).
  2. A lockfile that does not parse, or whose `packages` is not an object:
     `package-lock.json could not be read`, with or without `node_modules` (D6).
  3. No `node_modules`: the record reads as empty; any difference is `{ note: null }`.
  4. `node_modules` with no record: the record reads as empty; any difference is
     `node_modules/.package-lock.json is missing`.
  5. A record that does not parse, or has no `packages` object:
     `node_modules/.package-lock.json could not be read`.
  6. The differences (D1, D5): the lockfile's paths in its order, `""` skipped — absent from
     the record and not `"optional": true`: `is not installed`; present with `version`,
     `resolved` or `link` differing: `is installed at a different version or source` — then the
     record's paths in its order that the lockfile lacks: `is installed and is not in
     package-lock.json`. One per path. None: `null`. Else the note is
     `node_modules does not match package-lock.json: <path> <kind> (<n> difference[s])`.

  `needDeps()` reads the three facts from the working directory (a file that cannot be read is
  `null`), asks `depsVerdict`, and on a verdict prints the step, the note when there is one, then
  installs exactly as today. Nothing runs at import.
- `core/lib.sh`'s `need_deps` asks the same function (D7):
  - `core=${BASH_SOURCE[0]%/*}`, `.` when the path has no `/`; no `dirname`.
  - `node --input-type=module -e '<script>' "$core/lib.mjs"`: the script imports
    `pathToFileURL(process.argv[1]).href`, reads the three facts as `needDeps` does, and prints
    nothing for `null`, else `install` and the note (empty for none) on two lines. The path is
    an argument, so Git Bash converts `/d/…`; it is never written into the script.
  - A non-zero status from that `node` is `die "Could not compare node_modules with
    package-lock.json: node exited with status <n>." "Run: npm install"`.
  - Empty output returns 0. Otherwise `step`, `note` when the second line is not empty, then
    today's install, token rule unchanged.
- Measured before planning: `node -e` with `process.argv[1]` gets the first argument after the
  script, Git Bash hands it `D:/…`, and `pathToFileURL` makes it a `file:///D:/…` URL that imports;
  a bare `D:\…` import fails with `ERR_UNSUPPORTED_ESM_URL_SCHEME`.

**The cases (tests first)**

- `checks/deps-cases.mjs`, new: the dataset, one row per AC1 case, each
  `{ name, lock, record, modules, note }` plus `install: true|false`. `lock` and `record` are an
  object (written as JSON), a string (written as is: conflict markers, a broken record) or `null`
  (no file). Run as `node checks/deps-cases.mjs <dir>`, it:
  1. checks `depsVerdict` against every row directly, the unit test of the pure function, and
     fails naming the row;
  2. writes each row as a project at `<dir>/<n>/`, with `<dir>/<n>.name` and `<dir>/<n>.expected`:
     the exact stdout `need_deps` must print with the stubbed npm — empty, or
     `→ Installing dependencies`, the note line when the row has one, and `npm install token=none`.
- The rows, with their notes (`P` = `node_modules does not match package-lock.json: `):

  | Row | node_modules | Install | Note |
  | --- | --- | --- | --- |
  | current, the root entry only in the lockfile | yes | no | — |
  | the board project's pull: `node_modules/@board/platform` and `platform` added | yes | yes | `P` `node_modules/@board/platform is not installed (2 differences)` |
  | a version changed | yes | yes | `P` `node_modules/a is installed at a different version or source (1 difference)` |
  | `resolved` changed, same version (the kit's git commit) | yes | yes | `P` `node_modules/charter is installed at a different version or source (1 difference)` |
  | version and `resolved` both changed | yes | yes | the same text, `(1 difference)` |
  | a path only in the record | yes | yes | `P` `node_modules/c is installed and is not in package-lock.json (1 difference)` |
  | one path added, another removed | yes | yes | `P` `node_modules/d is not installed (2 differences)` |
  | a skipped optional entry | yes | no | — |
  | only `license` and `engines` differ | yes | no | — |
  | a lockfile of packages | no | yes | — |
  | a lockfile of only its root | no | no | — |
  | no record, a lockfile of packages | yes, empty | yes | `node_modules/.package-lock.json is missing` |
  | no record, a lockfile of only its root | yes, empty | no | — |
  | conflict markers, a record that otherwise matches | yes | yes | `package-lock.json could not be read` |
  | conflict markers | no | yes | `package-lock.json could not be read` |
  | a lockfile with no `packages` object | yes | yes | `package-lock.json could not be read` |
  | a record that is not JSON | yes | yes | `node_modules/.package-lock.json could not be read` |
  | both unreadable | yes | yes | `package-lock.json could not be read` |
  | no lockfile | yes | no | — |
  | no lockfile | no | yes | — |

- `checks/50-lib.sh`, in its `need_deps` section, after today's three cases (which stay, and
  still install: their directories have neither lockfile nor `node_modules`):
  - runs `node checks/deps-cases.mjs "$tmp/deps"`;
  - for each row and each form, `runs <form> need_deps` in the row's directory with
    `PATH="$bin:$real_path" GITHUB_TOKEN=`; status 0, stdout equal to `<n>.expected`, then
    `same "need_deps: <name>"`;
  - one bash-only case (AC5): `PATH="$bin"`, no `node`, `CALL_AFTER=1`: status 1, stderr names
    `node exited with status`, and no `after`;
  - the inert-import case's list of exports gains `depsVerdict`.

## Steps

1. **Record the design and this plan** — the spec (done, two commits), this file.
   Commit: `docs: plan installing when node_modules no longer matches the lockfile`.
2. **Install when node_modules no longer matches the lockfile** (R1–R4, AC1–AC3, AC5) —
   `checks/deps-cases.mjs`, `checks/50-lib.sh`, `core/lib.mjs`, `core/lib.sh`.
   1. Write the dataset and the `50-lib.sh` loop first. Run `./check 50`: it must fail in the
      dataset's unit run, `depsVerdict` not being exported. Record the failing line.
   2. Write `depsVerdict` and `needDeps`. `./check 50`: the unit run and every `[node]` row pass;
      the `[bash]` rows still fail.
   3. Write `need_deps`. `./check 50` passes.

   Commit: `fix(core): install when node_modules no longer matches the lockfile`.
3. **Document it and archive the plan** (R5, AC4) — `README.md`: after the `need_node` /
   `need_env` paragraphs of "The `./run` skeleton", what `need_deps` compares (the lockfile and
   npm's `node_modules/.package-lock.json`: paths, and each path's version, source and link;
   skipped optional packages allowed), when it installs, the note it prints, and that without a
   lockfile it installs only when `node_modules` is missing; the Node skeleton's list of what the
   forms share needs no change. The spec's status becomes **built**; this plan moves to
   `docs/superpowers/plans/archive/`. Commit: `docs: document what need_deps compares and archive the plan`.

## Checks

| Criterion | How |
| --- | --- |
| AC1 | `deps-cases.mjs` rows: `depsVerdict` directly, then `need_deps` in both forms through `50-lib.sh`, stdout against `.expected`, then `same`. |
| AC2 | The note column above, held byte for byte in `.expected`. |
| AC3 | `50-lib.sh`'s existing three `need_deps` cases, unchanged. |
| AC4 | The README read against the spec at step 3. |
| AC5 | `50-lib.sh`'s bash-only case with no `node` on `PATH`. |

## Verify

- `./check` from Git Bash on Windows, the whole suite: on `main` at d764e49 it passes, CHR-31
  (the killed-status row) having merged. The earlier workaround — `./check 50` with that row
  removed, then 52…95 one by one — is no longer needed.
- `./check 50` in WSL Ubuntu, from a clone of the branch, for the POSIX path of `need_deps`'s
  `node` call. macOS is not run.
- A check that installs the kit leaves `bin/charter.mjs` changed in line ends only (CHR-27): it
  is restored after `git diff --ignore-space-at-eol bin/charter.mjs` shows nothing, never
  committed.
- `CHARTER_SESSION_CHECK` stays unset: the release verifies the live session, not this task.

## Coordination

- **CHR-28**, approved too, declares types for `core/lib.mjs`'s exports. `depsVerdict` needs a
  declaration from whichever of the two branches lands second. CHR-15, which also touched
  `core/lib.mjs`, is on `main` already.

## Not in this plan

- The release (a patch, cut outside the task as `charter-release` runs it).
- The README's bootstrap, unchanged.

## Unproven

- Whether npm leaves out a platform package marked `devOptional` and not `optional`: no project
  on this machine has one. D1 skips only `"optional": true`; a skipped `devOptional` package would
  read as not installed, and install on every run of that project.
- Whether npm keeps the lockfile's `resolved` in its record on a machine configured for another
  registry. If it does not, such a machine installs on every run.
- That npm clears conflict markers from a lockfile itself is npm's documented behaviour, not run
  here; the rows prove only that the kit hands such a lockfile to `npm install`.
