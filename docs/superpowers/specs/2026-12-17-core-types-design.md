# charter — type declarations for the Node core

Status: **approved**, 2026-12-17. Task: CHR-28 on the board.

> **This is a decision record, not a description of the system.**
>
> It states what was decided on 2026-12-17, before any of it was built. It is not revised as
> the code moves on.
>
> Read it to learn **why** the core's types are written in `core/lib.mjs` and its declaration
> file is generated from them, and why a check regenerates it. For **what** the kit provides
> today, read `README.md`.

---

## Goal

A TypeScript project that imports `charter/core/lib` gets the core's real types from the kit,
under the `node` stack's tsconfig, with nothing declared by the project. The types cannot drift
from the code without `./check` failing.

## Context

- Found 2026-12-03 in the consuming board project, while it planned its Node `./run` (its task
  AIDP-322), which takes the core from TypeScript. The export names only `core/lib.mjs`, and the
  kit ships no declaration for it.
- Reproduced 2026-12-17 on charter 3.8.0, TypeScript 7.0.2, Node 24.18.0: a `.ts` file under the
  `node` stack's tsconfig holding `import { step } from 'charter/core/lib'` fails `tsc --noEmit`
  with `error TS7016: Could not find a declaration file for module 'charter/core/lib'`.
- What the consuming project does today: its plain-JavaScript entry point imports the core and
  passes it to its TypeScript, which declares the core's shape itself in a 27-line `Core`
  interface. Nothing compares that interface with the core. It declares `findProgram`, which
  the README does not name.
- What `core/lib.mjs` exports: the colour strings `BOLD`, `DIM`, `RED`, `GREEN`, `YELLOW`, `OFF`;
  `step`, `ok`, `note`, `die`; `loadEnvFile`, `needEnv`, `needDocker`, `needNode`, `needDeps`,
  `needPlugins`, `needHooks`, `withGithubToken`; `startOf`, `run`, `ask`; and `colours`,
  `findProgram`, `npmScript`, `isPlainPluginId`. The README documents all but the last four.
  `checks/start-cases.mjs` imports `colours`, `npmScript` and `isPlainPluginId`, and
  `findProgram`, `npmScript` and `startOf` take a last parameter, `where`, that stands in for the
  machine in those cases.
- Measured 2026-12-17 with TypeScript 7.0.2: `core/lib.mjs` type-checked as JavaScript under
  the `node` stack's tsconfig gives 55 errors. 48 are parameters and variables with no type. The
  other 7: `die` is not known to end the process, so two results after it may still be null
  (3); a caught error is `unknown` (1); a signal that may be null indexes the signal table (1);
  `needHooks` reads the output of an `ask` that may be null (2). None of the 7 is a fault
  that shows today.
- Facts that rule options in or out, each tried on 2026-12-17:
  - TypeScript finds `core/lib.d.mts` beside `core/lib.mjs` through the existing export, under
    `NodeNext` and under `Bundler` resolution, with no `types` condition.
  - TypeScript 7.0.2 writes a declaration file from a JSDoc-typed `.mjs`
    (`allowJs`, `checkJs`, `declaration`, `emitDeclarationOnly`), with the JSDoc comments carried
    across, `never` for a function that ends the process, and each `@typedef` as an exported type.
  - TypeScript does not read types from a `.mjs` inside `node_modules` unless the consuming
    project sets `allowJs` and `maxNodeModuleJsDepth`.
  - Node 24.18.0 will not run a `.mts` file from inside `node_modules`:
    `ERR_UNSUPPORTED_NODE_MODULES_TYPE_STRIPPING`.
  - The fixture already pins `typescript` 7.0.2 and `@types/node` 26.6.11 as devDependencies.
    The kit itself declares no dependency and no install or prepare script, and
    `checks/10-package.sh` fails if it does.
  - The kit is installed from a git tag as well as from the registry. A git install receives the
    repository's tree, so a file the kit ships must be committed; it cannot be made at install
    time without a build.
  - `checks/60-readme.sh` reads each `exports` value as a string.
  - On a Windows checkout with `core.autocrlf=true`, the core is checked out with CRLF ends.
- Related tasks: CHR-15 changed one line inside `installHook` and is merged; it changes no
  export. CHR-30 (`needDeps`, not yet built) adds an exported function to `core/lib.mjs`, which
  the README does not offer to projects: whichever of the two lands second gives it JSDoc, a
  declaration and a place among the exports the README calls the kit's own.

## Decisions

### 1. The types are written in `core/lib.mjs`, as JSDoc, and type-checked there

`core/lib.mjs` stays plain JavaScript that Node runs with no loader, and gains `// @ts-check`
and a JSDoc type on every function, parameter and return, internal ones included. `./check`
type-checks it as JavaScript under the `node` stack's tsconfig: the strictness the kit sells is
the strictness its own core is held to.

Putting the types in the code is what lets the code be checked against them. A type written
anywhere else is compared with nothing, which is the very fault this task is about.

Rejected:

- **A hand-written `core/lib.d.mts` and no types in the code.** Every check that could catch
  drift sees only one side: a consumer fixture proves the declaration is usable, not that it is
  true, and comparing export names at run time misses a parameter added or a return changed
  (`needEnv` returning a boolean, where `need_env` returns a status, is the kind of difference
  it would miss). A declaration that drifts with each release is the impact the task names.
- **Rewriting the core in TypeScript (`core/lib.mts`).** Node 24 refuses to strip types from a
  file under `node_modules`, where every consumer has the core, and compiling it is a build.
- **Types in JSDoc only, with no declaration file.** TypeScript ignores JavaScript under
  `node_modules` unless each consumer turns on `allowJs` and `maxNodeModuleJsDepth`. That moves
  the work to every project, which is what the kit exists to prevent.
- **Both a hand-written declaration and JSDoc in the code.** Two sources of one fact.

The cost: the core's diff touches nearly every function once, and the 7 errors above that are
not missing types each need a type that says what the code already relies on (that `die` ends
the process, for one), without changing what any function does.

### 2. `core/lib.d.mts` is generated from the code, committed and shipped

TypeScript writes `core/lib.d.mts` from `core/lib.mjs`'s JSDoc. The file is committed beside the
core and ships with it. The export keeps its one string target: TypeScript finds the sibling
declaration on its own, under both resolutions a consumer's stack uses.

Rejected:

- **Generated at install or at pack time** (`prepare`, `prepack`). A git install would have to
  install TypeScript and build, which the kit promises never to do and `checks/10-package.sh`
  forbids.
- **A `types` condition in `exports`.** It adds a second target to keep right for no gain, since
  the sibling is found without it, and `checks/60-readme.sh` reads each target as a string.

The cost: a contributor who changes the core regenerates the file in the same commit, with
the one command the check names when it fails. A change to the fixture's pinned TypeScript can
change the generated text, and its commit regenerates the file too.

### 3. A check of its own keeps the declaration, the code and a consumer in step

A new check, run after the tsconfig check because it relies on the `node` stack's tsconfig
resolving, proves three things with the fixture's pinned TypeScript:

1. `core/lib.mjs` type-checks under the `node` stack's tsconfig. The code agrees with its types.
2. The declaration TypeScript generates from it now is the committed `core/lib.d.mts`, line
   ends aside, since a Windows checkout may hold the committed file with CRLF. The shipped
   declaration agrees with the types.
3. A TypeScript file in the fixture imports every export by the specifier the README gives,
   `charter/core/lib`, through the package's `exports` as a consumer resolves it, uses each one
   by its type, and compiles under the `node` stack's tsconfig; and no declared export is `any`.
   A consumer gets the types, not TS7016 and not `any`.

Rejected:

- **Folding it into `checks/20-tsconfig.sh`.** That check proves the stacks' tsconfigs. A
  failure there should name a tsconfig, not a stale declaration.
- **Rewriting the declaration inside `./check`.** A check that edits the tree hides drift
  instead of failing on it, and `./check` changes nothing it checks.
- **A type-level comparison of a hand-written declaration with the code** (each export's type
  assignable both ways). Code with no types reads as `any`, so it passes anything; it only works
  once the code carries types, and then generating the file is simpler and cannot disagree.

### 4. Every export is declared; the README says which are supported

The declaration file covers the whole module, because a generated declaration covers what the
module exports, and leaving an export out turns a working import into a type error. That would
break the consuming project, which uses `findProgram`.

The supported surface is what the README names, as today. `findProgram` joins it: a consumer
relies on it, and it is the lookup `startOf`, `run` and `ask` are built on. `colours`,
`npmScript`, `isPlainPluginId` and the `where` parameter stay outside it: they exist so the
kit's checks can test without a real machine, and their JSDoc marks them `@internal`, so an
editor's hover says so. A minor release may change them.

Rejected:

- **Declaring only the supported surface** (`@internal` with `stripInternal`). It breaks the
  consuming project's import of `findProgram` today, and makes the declaration and the module
  disagree on purpose.
- **Making every export supported.** It would hold the test seam `where` and the check helpers
  to the compatibility of a release, for nothing a consumer has asked for.
- **Moving the internals to a second module.** A reorganisation of the core, not a declaration,
  and outside this task.

### 5. Declarations may use `@types/node`'s types

Where a parameter is passed straight to Node, as `ask` and `run` pass their options to
`spawnSync`, its type is Node's own (`SpawnSyncOptions`), not a copy. A TypeScript consumer of
the core runs on Node and has `@types/node`: the `node` stack's tsconfig names it. The kit
gains no dependency for it.

Rejected: **structural copies of Node's types** in the core. A copy of a type is a second source
that drifts from Node's, the fault this task removes from the consumer.

## Requirements

1. R1 – The kit ships `core/lib.d.mts`, and a TypeScript file under the `node` stack's tsconfig
   that imports `charter/core/lib` gets each export's type, with no declaration of its own and no
   setting beyond the stack's.
2. R2 – `core/lib.mjs` carries its types as JSDoc and type-checks as JavaScript under the `node`
   stack's tsconfig. No `any` is written in its JSDoc, which a search in the check proves, and
   each `JSON.parse` result, which TypeScript types as `any` without complaint, is cast to the
   shape the code reads. It still runs on Node 24 with no loader, imports only Node's own
   modules, and does what it did: no function's behaviour changes.
3. R3 – `core/lib.d.mts` is the declaration TypeScript generates from `core/lib.mjs`, committed.
   The kit still declares no dependency and no install, prepare or pack script.
4. R4 – `./check` fails when the code does not type-check, when the committed declaration differs
   from a fresh one (line ends aside), or when the fixture's consumer does not compile or sees an
   `any`. Its failure for a stale declaration names the command that rewrites it.
5. R5 – The README says the core is typed, how a TypeScript `./run` imports it, and that the
   consumer needs `@types/node`. It names `findProgram` among the supported functions, and says
   the module's other exports and the `where` parameter are the kit's own and may change.
   For the owner's later release, not for the README: the release that carries this is a minor
   one.

## Acceptance criteria

- AC1 (R1): Given the fixture with the kit installed, When a TypeScript file imports every export
  of `charter/core/lib` and `tsc --noEmit` runs under the `node` stack's tsconfig, Then it
  compiles, where on 3.8.0 it fails with TS7016; and a probe that passes a number to `step` fails
  to compile, so the types are not `any`.
- AC2 (R2): Given `core/lib.mjs`, When it is type-checked as JavaScript under the `node` stack's
  tsconfig, Then there are no errors, where on 3.8.0 there are 55; and every case `./check` runs
  against the core gives the result it gave before.
- AC3 (R3, R4): Given a change to a JSDoc type in `core/lib.mjs` with the old `core/lib.d.mts`
  left in place, When `./check` runs, Then it fails naming the declaration as stale and the
  command that rewrites it; and with the file rewritten, it passes.
- AC4 (R3, R4): Given a Windows checkout where `core/lib.d.mts` has CRLF ends, When `./check`
  runs, Then the comparison passes.
- AC5 (R3): Given the package, When `checks/10-package.sh` runs, Then `core/lib.d.mts` is in it,
  and it still brings no dependencies and builds nothing.
- AC6 (R5): Given the branch, When the README is read, Then it states what R5 asks.

## Out of scope

- The consuming project's own `Core` interface, which it can replace with the kit's types once a
  release carries them. That is its task, not the kit's.
- Declarations for anything else the kit ships: `bin/`, the hooks, `core/lib.sh`.
- A change to any function's behaviour, or to which functions the core exports.
- Type declarations for a consumer on an older TypeScript than the fixture pins. The generated
  declaration is plain enough to read on older versions, but only the pinned one is checked.

## Constraints

- No dependency is added to the kit, and nothing builds at install: the declaration is generated
  by a contributor and committed, with the fixture's pinned TypeScript.
- Tests come before the code: the fixture's consumer, and the check that fails on the core as it
  is (TS7016, the 55 errors), are written first.
- CHR-30 edits `core/lib.mjs` at the same time. This branch rebases onto `main` whenever
  `core/lib.mjs` moves there, and the declaration is regenerated after each rebase.
