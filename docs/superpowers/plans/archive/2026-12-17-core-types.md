# Type declarations for the Node core — implementation plan

Spec: `docs/superpowers/specs/2026-12-17-core-types-design.md`. The branch is `feat/core-types`,
on `main` at d764e49. The spec was approved on 2026-12-17 with a note of six points, recorded in
its review on the board (CHR-28). Each point is taken below where it applies, and the spec's text
was corrected for points 1, 3 and 6 before this plan.

Five commits in the `charter` repository, bottom-up: the design record, this plan, the core's
types and the check that holds the code to them, the shipped declaration and the checks that hold
it to the code and to a consumer, then the documents. Each leaves `./check` passing.

**How the pieces fit**
- `core/lib.mjs` (spec D1, R2): stays plain JavaScript. It gains `// @ts-check` on its first line
  and `/** @import { SpawnSyncOptions, SpawnSyncReturns } from 'node:child_process' */`, which
  TypeScript 7.0.2 reads and which the declaration carries as `import type` (tried 2026-12-17).
  Every function, exported or not, has `@param` and `@returns`, in TypeScript's type syntax
  (`{(file: string) => boolean}`, `{Record<string, unknown>}`), never Closure's.
  - **Named types** only where an exported signature needs one, since every `@typedef` is
    exported: `Colours`, `Start` (`{ file, args, viaCmd }`), `Answer` (`ask`'s
    `{ status, stdout, stderr }`) and `Where` (the machine, `@internal`). Shapes used inside one
    function stay inline.
  - **Supported and internal (D4):** `colours`, `npmScript`, `isPlainPluginId` and `Where` carry
    `@internal` in their JSDoc, and so does the `where` parameter's description on `findProgram`,
    `npmScript` and `startOf`. `findProgram` does not.
  - **`any` (note point 3):** none is written. Each `JSON.parse` result is cast with
    `/** @type {…} */ (…)` to the shape the code reads:
    - `listPlugins` (line 343): `unknown`, then, past the existing array-of-objects test, the list
      of `{ id: string, scope: string, projectPath: string }` it returns;
    - `needPlugins`' settings (line 361): `{ enabledPlugins?: Record<string, unknown> }`;
    - `needPlugins`' marketplaces (line 415): `{ name: string }[]`;
    - `namesTypescript`' manifest (line 515): `{ workspaces?: Record<string, unknown> } | null`.
  - **The 7 errors that are not missing types**, each settled by a type or a cast that states what
    the code already relies on, never by a change in what runs:
    - `die` is `@returns {never}`, which settles the three nulls after it (`needDocker`'s `info`,
      `withGithubToken`'s `login`);
    - `run`'s caught error is cast to `Error`: `startOf` throws only `npmScript`'s `Error`;
    - `listPlugins`' signal: `result.signal === null ? 0 : osConstants.signals[result.signal]`,
      which gives 0 where today's lookup of `null` gave `undefined ?? 0`;
    - `needHooks`' two `ask('git', …)` results (lines 532–533) are cast to `Answer`: `git` was
      found by the `ask` before them, and today's code would throw on a null as the cast would.
  - **Errors the new types raise** (`spawnStart` returning `SpawnSyncReturns<string | Buffer>`
    where `ask` asked for text, for one) are settled the same way, by a cast. Each cast beyond
    the ones above is named in the session's review.
- `tests/fixture/tsconfig.lib.json`: extends `charter/stacks/node/tsconfig`, with `allowJs`,
  `checkJs`, `declaration`, `emitDeclarationOnly`, `rootDir` and `outDir` both `../../core`, and
  `files: ["../../core/lib.mjs"]`. Run as `npx tsc -p tsconfig.lib.json` from `tests/fixture`, it
  type-checks the core and writes `core/lib.d.mts`, LF-ended; that is the regenerate command.
  An existing `core/lib.d.mts` beside the input does not stop it (tried 2026-12-17).
- `tests/fixture/tsconfig.core.json`: extends `charter/stacks/node/tsconfig`, `noEmit`,
  `skipLibCheck: false`, and includes `src/core-types.ts` alone.
- `tests/fixture/src/core-types.ts`, the consumer (spec D3.3, AC1, note point 2):
  - `import * as core from 'charter/core/lib'`, so every export is in it, CHR-30's included,
    with no list to keep;
  - a type-level probe: `IsAny<T> = 0 extends 1 & T ? true : false`, applied to each constant,
    and to each function's `ReturnType` and every element of its `Parameters`, optional ones
    included. The union of the names that fail must be `never`; else the compile error names them;
  - the README's calls by their types: `startOf` assigned to `Start | null` written out, `needEnv`
    to `boolean`, `ask`'s answer read as `status` and `stdout`, `run` to `number`;
  - `// @ts-expect-error` on `core.step(1)`, so a `step` that takes anything fails.
  - `skipLibCheck: false` is what catches a type the declaration names that does not resolve:
    under the stack's `skipLibCheck: true` such a parameter is neither `any` to the probe nor an
    error, and takes any argument (tried 2026-12-17 with `SpawnSyncOptionz`). With it false,
    `@types/node` 26.6.11 compiles clean under the stack's strictness.
- `checks/25-types.sh`, a new check, after `20-tsconfig` (spec D3). It installs the fixture as the
  others do, then:
  1. **The code agrees with its types:** `tsc -p tsconfig.lib.json --outDir "$tmp/decl"`; any
     error fails, naming `core/lib.mjs`.
  2. **No `any` is written in the core's JSDoc (R2, note point 3):** `grep -nE
     '\{[^}]*\bany\b|\{\*\}' core/lib.mjs` must find nothing; a find prints its lines. The word
     only counts inside braces, so prose such as "names typescript in any workspace" (line 510)
     is not a find.
  3. **The shipped declaration agrees with the code (AC3, AC4, note point 4):** one function,
     `same_declaration <committed> <fresh>`, compares the two with `\r` removed from both, and on a
     difference prints `✗ core/lib.d.mts is stale`, the first lines of the diff, and the
     regenerate command. It runs on the real pair, and on a dataset of rows, each a transform of
     the committed file and the verdict it must get, on any OS:
     - `equal|crlf`: the committed file with CRLF ends;
     - `stale|retyped`: the committed file with its first `: string` made `: number`; the output
       must also hold the regenerate command.
  4. **The declaration has no `any` anywhere:** a second emit with `removeComments`, into
     `$tmp/bare`, must not hold the word `any`. This reaches what the probe does not: an `any`
     inside a returned object or a type argument.
  5. **A consumer gets the types (AC1):** `npx tsc -p tsconfig.core.json`.

  Its last line: `✓ core/lib.mjs type-checks, its declaration is current, and a consumer gets
  its types`.
- `checks/50-lib.sh`: its import check's list of functions gains `findProgram`, now supported.
- `README.md`, "The Node `./run` skeleton" (R5):
  - the core ships its declaration, so a TypeScript `./run` under the `node` stack's tsconfig
    imports `charter/core/lib` and gets its types; it needs `@types/node`, which that tsconfig
    names;
  - the function list gains `findProgram(program)`: the path `PATH` gives, or `null`;
  - one sentence: the module's other exports (`colours`, `npmScript`, `isPlainPluginId`, the
    `Where` type, CHR-30's export if it has landed) and the `where` parameter are the kit's own,
    for its checks, and may change in a minor release;
  - in "Verification", beside the pins: a change to `core/lib.mjs`, or to the fixture's
    `typescript` pin, regenerates `core/lib.d.mts` in the same commit, with the command
    `./check 25` prints.

  The version, and the README's install range, stay as they are (note point 6):
  `checks/60-readme.sh` fails when the range and `package.json` differ.
- `docs/superpowers/plans/2026-12-17-core-types.md`: this plan, archived in the last commit, where
  the spec's status line becomes **built**.

**CHR-30, the other branch on `core/lib.mjs` (note point 1).** CHR-15 is merged (bd22210, one line
inside `installHook`), and this branch is on it. CHR-30 (`fix/stale-node-modules`) adds an
exported function, the lockfile judgement of its D7, not yet built.
- If CHR-30 lands first: this branch rebases onto `main`, its export gets JSDoc and `@internal`
  in step 3 (or in a fixup of step 3 before review), the declaration is regenerated, and the
  README's sentence names it in step 5.
- If this lands first: CHR-30's build owes the same, and `./check 25` fails until it does,
  naming the stale declaration and the command. I tell the coordinator so when this branch is
  ready, for CHR-30's plan.
- After every rebase that moves `core/lib.mjs`, the declaration is regenerated and `./check`
  runs again before review.

**Not in this plan:** the release, which the owner cuts later as a minor one; the consuming
project's own `Core` interface; CHR-30's function itself.

**Tests first.** Step 3's check is written before any JSDoc, and run to fail on the core as it is,
with the 55 errors the spec measured. Step 4's comparison and consumer are written before
`core/lib.d.mts` exists, and run to fail: no declaration to compare, and the consumer's TS7016.
Each failure's output is kept for the review.

**Where each step is proven (note point 5):** origin/main now passes `./check` on Windows, so
Verify runs the whole of it. First on the base, d764e49, in a temporary worktree of this
session's own under the scratch directory, then on the branch, both from Git Bash on Windows 11,
and compared check by check:
- `./check`: every check passes on both; the branch has one more, `25-types`.
- `./check 25`: on the branch it passes, and its two dataset rows print their verdicts.
- `./check 50`, `./check 52`, `./check 80`, `./check 82`: the cases that run the core, by number,
  the same results on the branch as on the base (AC2: no behaviour changed).
- AC3 by hand once as well: a JSDoc type changed in `core/lib.mjs`, then `./check 25` fails
  naming the stale declaration and the command, and passes after the command runs. The change is
  then undone.

WSL Ubuntu is run from a clone of the branch if a Node 24 is installed there; if not, the review
says Linux is unproven. macOS is not run. `CHARTER_SESSION_CHECK` is never set. A check that
installs the kit leaves `bin/charter.mjs` with line-end changes (CHR-27); that file is never
committed.

Confidence: medium-high. The types are mechanical. The risk is TypeScript 7's JSDoc reading: a
construct it no longer takes, or an overload of `spawnSync` that a JSDoc cast cannot reach, could
cost a cast more than planned. Each one is named in the review.

## Steps
1. **Approve the design** (`docs: approve the node core types design`) —
   `docs/superpowers/specs/2026-12-17-core-types-design.md`: status, and the text note points 1,
   3 and 6 change. Committed.
2. **Plan it** (`docs: plan type declarations for the node core`) — this file.
3. **Type the core in JSDoc and check it** (`feat(core): type the node core in jsdoc`; R2, AC2)
   — `checks/25-types.sh` (parts 1 and 2), `tests/fixture/tsconfig.lib.json`, then
   `core/lib.mjs`.
4. **Ship the core's declaration** (`feat(core): ship type declarations for the node core`; R1,
   R3, R4, AC1, AC3, AC4, AC5) — `checks/25-types.sh` (parts 3 to 5 and the dataset),
   `tests/fixture/tsconfig.core.json`, `tests/fixture/src/core-types.ts`, then `core/lib.d.mts`,
   generated.
5. **Document the typed core** (`docs: document the node core's types`; R5, AC6) — `README.md`,
   `checks/50-lib.sh` (`findProgram`), the spec's status set to **built**, and this plan moved to
   `docs/superpowers/plans/archive/`.

## Checks
| Criterion | How |
| --- | --- |
| AC1 | `25-types.sh` part 5: `core-types.ts` compiles under the `node` stack with `skipLibCheck: false`; the `IsAny` probe over every export's parameters, return and constant type; `step(1)` must fail. Before step 4 it fails with TS7016. |
| AC2 | `25-types.sh` part 1: no errors (55 before step 3). `./check 50`, `52`, `80`, `82` give the base's results. |
| AC3 | `25-types.sh` part 3, row `stale\|retyped`: fails and prints the regenerate command, on any OS. Once by hand in Verify. |
| AC4 | `25-types.sh` part 3, row `equal\|crlf`: passes, on any OS. |
| AC5 | `10-package.sh` as it is: every file under `core/` must ship, and no dependency or build script. |
| AC6 | The README read against R5; `60-readme.sh` still passes. |
| Note point 3 | `25-types.sh` part 2 (JSDoc search) and part 4 (the comment-free declaration). |
