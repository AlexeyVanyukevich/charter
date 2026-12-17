# charter — installing when node_modules no longer matches the lockfile

Status: **approved**, 2026-12-17. Task: CHR-30 on the board.

> **This is a decision record, not a description of the system.**
>
> It states what was decided on 2026-12-17, before any of it was built. It is not revised as
> the code moves on.
>
> Read it to learn **why** `need_deps` and `needDeps` compare the lockfile with npm's record of
> the last install, and why they do not do more. For **what** the kit provides today, read
> `README.md`.

## Goal

After a pull that changes a consuming project's dependencies, its next `./run` installs them
before it starts anything, in both forms of the core, and says why it is installing.

## Context

- Found 2026-12-16 in the consuming board project, starting `./run dev` after a pull of 80
  commits. The pull added a workspace that the project's runner imports. The server and web app
  came up, then the runner died with `Error [ERR_MODULE_NOT_FOUND]: Cannot find package
  '@board/platform'`, and `./run` ended with "Fix the cause above, then: ./run dev". Nothing
  said that `npm install` was the fix. Running it by hand, then `./run dev`, started the board.
- Both forms ask only whether `node_modules` exists. And the README's bootstrap, above the
  `source` or `import` of the core, already installs whenever the kit's own file is missing, so
  in a `./run` built as the README says, `need_deps` never installs anything: by the time it
  runs, `node_modules` is there.
- What that pull changed in `package-lock.json`, read from the board project's history: two
  entries added, `node_modules/@board/platform` and `platform`; none removed, none changed.
- npm 7 and later keep a record of the tree they last installed, `node_modules/.package-lock.json`,
  and use it in place of reading the whole of `node_modules` (npm's documentation of
  `package-lock.json`, under "Hidden Lockfiles"). It has the lockfile's shape: the same
  `packages` object, keyed by path.
- Measured on this machine (Windows 11, Node 24.18.0, npm 11.16.0), on three projects installed
  with npm (the board project, 595 lockfile entries; two others, 533 and 10):
  - Every entry present in both files is identical. The lockfile alone holds its root entry,
    `""`, and the optional packages built for another platform, which npm skips: 94 of the
    board project's 595, all marked `"optional": true`. The record holds nothing the lockfile
    lacks.
  - The record's entries carry each workspace's own folder and the packages nested under a
    workspace's `node_modules`, so one record covers the whole tree.
  - Reading and parsing both of the board project's files (297 KB and 246 KB) takes 3.7–5.1 ms
    in a running Node. Starting `node` to do it, as the bash form must, takes about 70 ms.
  - A no-op `npm install` of the board project's tree takes 2.0–2.4 s; `npm ls --all`, 1.2 s. A
    full install from npm's cache takes 27 s.
  - In one install npm wrote `package-lock.json`, then the record 48 ms later. That order is
    nowhere documented.
  - A project with no dependencies gets a lockfile with only its root entry, and no
    `node_modules` at all.
- Each consuming project installs the kit over git, so its lockfile's entry for the kit names a
  commit in `resolved` beside `version`.
- Related tasks: CHR-28 declares types for `core/lib.mjs`'s exports and does not touch
  `needDeps`; a new export here needs a declaration from whichever of the two lands second.
- From the spec's review, 2026-12-17, approved with a note of three points, all taken below:
  the note's text for each kind of difference and what is counted (D5); which note an
  unreadable file prints, with or without `node_modules` (D6); and how the bash form reaches
  `lib.mjs` on Windows, and what it does when that fails (D7).

## Decisions

### D1. Stale means the lockfile and npm's record disagree

`node_modules` is current when `package-lock.json`'s `packages` and the record's name the same
paths, and each path has the same `version`, `resolved` and `link` in both. Two differences are
not disagreements: the lockfile's root entry, and a lockfile entry marked `optional` that the
record lacks. A missing record — no `node_modules`, or one npm 7 or later did not install —
reads as a record of nothing.

The three fields are what decides which package sits at a path: its version, where it came from
(a git commit for the kit), and whether it is a workspace's link. The other fields describe a
package — its engines, licence, bin, its own dependency ranges — and the lockfile a pull brings
was written by whichever npm its author ran, while the record was written by this machine's.
Comparing them would install, and let npm rewrite the lockfile, over a difference in
description alone. A changed dependency range shows anyway, as a changed or new path.

A record of nothing makes the first install and the stale install one rule. A project with no
dependencies, whose lockfile holds only its root, matches it and installs nothing.

Rejected:

- **Asking only whether `node_modules` exists** — today's rule, the cause of this task.
- **Installing on every run.** It is always right, and costs 2.0–2.4 s on every `./run` of the
  board project, measured, against about 70 ms; npm also rewrites the lockfile each time.
- **Asking npm (`npm ls`).** 1.2 s, measured, for an answer two files already hold.
- **Comparing modification times.** The order npm writes the lockfile and the record in is its
  own, undocumented; a copy or an archive keeps old times; and a time cannot say what differs,
  which D5 prints.
- **A record of the kit's own**, a hash of the lockfile saved after each install. Every existing
  clone starts without one and installs needlessly on its first run; it records what the kit
  ran, so an `npm install <package>` the developer ran reads as stale; and it puts a kit file
  inside `node_modules`. npm already keeps the record, and documents it.
- **Comparing whole entries.** Identical in all three projects measured, but it ties a match to
  how two versions of npm describe a package, above.
- **Ignoring packages the record has and the lockfile lacks.** A pull that removes a dependency
  leaves `./run` working, but "the record matches the lockfile" is a simpler rule to state and to
  test than a one-sided one, and the install it costs is one, once.

### D2. The install is `npm install`, as today

Rejected: **`npm ci`.** It deletes `node_modules` and installs it all again — 27 s for the board
project from npm's cache, measured, where a stale tree usually lacks a few packages — and it
deletes a tree another `./run` scenario may be running from. The bootstrap and today's
`need_deps` both run `npm install`; the two stay one command.

### D3. Without a lockfile, today's rule

A project with no `package-lock.json` installs when `node_modules` is missing, and only then.
Without a lockfile there is nothing that says what should be installed: `package.json` gives
ranges, and judging installed versions against ranges is semver resolution, which the kit, with
no dependencies of its own, would have to carry. npm writes a lockfile on its first install, so
the case lasts past one run only where a project turned lockfiles off.

Rejected: **installing on every run** (D1's cost, for every run of such a project), and
**checking only the names `package.json` declares** (a half-answer: it misses every version
change).

### D4. npm only

A project with `pnpm-lock.yaml`, `yarn.lock` or `bun.lock` and no `package-lock.json` falls under
D3, exactly as it behaves today. The kit starts no package manager but npm, and every consuming
project uses npm.

Rejected: **running the other package manager** (a new program for the kit to find and start, in
two forms, for no consumer), and **refusing to run** (breaks a project that works today).

### D5. One line says why

An install of a `node_modules` that exists prints today's step line, then one note naming the
first difference and how many there are in all. A first install, with no `node_modules`, prints
only the step, as today. A current tree prints nothing, as today.

- **Order:** the lockfile's paths in the lockfile's order, then the paths only the record holds,
  in the record's order.
- **Counting:** one difference per path. A path whose version and source both changed is one.
- **The text,** by the kind of the first difference, `<path>` as `package-lock.json` keys it and
  `<n> differences` reading `1 difference` for one:
  - not in the record: `node_modules does not match package-lock.json: <path> is not installed (<n> differences)`
  - in both, `version`, `resolved` or `link` differing: `node_modules does not match package-lock.json: <path> is installed at a different version or source (<n> differences)`
  - only in the record: `node_modules does not match package-lock.json: <path> is installed and is not in package-lock.json (<n> differences)`
- **`node_modules` with no record:** `node_modules/.package-lock.json is missing`. Every path
  would otherwise read as not installed, which says nothing true about the tree.

For the board project's pull the note reads `node_modules does not match package-lock.json:
node_modules/@board/platform is not installed (2 differences)`.

A `./run` that used to start at once and now spends seconds in npm owes the reader its reason,
and the path is what they would search for in the lockfile.

Rejected: **listing every difference** (an upgrade of one tool can change hundreds of entries,
all printed before npm's own output), and **no reason** (an install nobody asked for, unexplained).

### D6. An unreadable file is a difference

A `package-lock.json` that is not valid JSON — git's conflict markers after a pull that did not
merge cleanly — or a record that is not, reads as a difference, and npm installs. npm resolves
conflict markers in a lockfile itself. A file that parses but holds no `packages` object (a
lockfile npm 6 wrote) is unreadable too.

Its note replaces D5's and names the file: `package-lock.json could not be read`, or
`node_modules/.package-lock.json could not be read`. When both are unreadable, the lockfile's
is the one printed. The lockfile's note prints with or without `node_modules`: a first install
over a broken lockfile is worth a line, since npm rewrites a file the developer may be in the
middle of merging.

Rejected: **stopping with `die`**, which would have the developer do by hand what the install
does.

### D7. One judgement, in `core/lib.mjs`; the bash form asks it

The comparison is written once, as a function of the two files' contents, in `core/lib.mjs`.
`needDeps` calls it. `need_deps` runs `node` on the `lib.mjs` beside its own `lib.sh` to get the
same answer and the same note, then installs its own way, as today: `npm` from `PATH`, the token
from `with_github_token`. The function is exported, as `isPlainPluginId` is, so the checks can
reach it; the README does not offer it to projects.

How the bash form reaches it, on every OS:

- `need_deps` takes the directory of `lib.sh` from `${BASH_SOURCE[0]}` when it runs, with bash's
  own string operations, not `dirname`, so a `PATH` without coreutils still reaches `node`.
- It passes the path of `lib.mjs` to `node` as an argument, never written into the script. Git
  Bash converts a `/d/…` path in a program's arguments, and nowhere else.
- The script imports it through `pathToFileURL`. Node's ES module loader refuses a bare
  `D:\…` path, reading `D:` as a URL scheme (`ERR_UNSUPPORTED_ESM_URL_SCHEME`, measured).
- Importing `lib.mjs` stays inert: the judgement is a function, and nothing new runs at load.
- When that `node` itself fails — not found, or the import or the comparison throws — `need_deps`
  stops with `die`, naming node and its status, with the hint `Run: npm install`. It does not
  install on a guess: an install on every run, from a comparison that cannot run, would hide the
  fault behind seconds of npm on every `./run`. Nor does it leave the stop to the caller's
  `set -e`, which would end the script with no line saying why.

D1 has three exceptions and three fields, D5 a sentence and D6 two more: a second copy, in
`lib.sh`'s inline `node -e` as `need_plugins` keeps its own, would be two rules to keep in step
and to prove apart. With one, the forms decide the same by construction, and the shared cases
prove the lines. The bash form already needs Node for npm, and `need_node` comes before
`need_deps` in the README's frame.

Rejected: **a copy in each form**, above; **delegating all of `need_deps` to the Node form**,
which would change how the bash form starts npm and finds its token, beyond this task; and
**parsing JSON in the shell** (`jq` is not on every machine, and is no part of the kit's needs).

## Requirements

1. R1 – Both forms install when D1 finds a difference, and only then; with no lockfile, by D3.
2. R2 – The install is `npm install`, with a token when `.npmrc` asks for one, as today.
3. R3 – The lines printed follow D5 and D6, and are the same, byte for byte, from both forms.
4. R4 – The judgement is one function in `core/lib.mjs`, which the bash form runs (D7).
5. R5 – The README's description of `need_deps` says what it now compares, and what it does
   with no lockfile.

## Acceptance criteria

- AC1 (R1, R3): Given one dataset of rows, each a lockfile and a record (or their absence) and the
  expected outcome, When each row runs against `lib.sh` and against `lib.mjs` with npm stubbed,
  Then both forms install or not as the row expects, and print the same lines, the note's text
  included as the row states it. The rows, each with `node_modules` present unless it says
  otherwise: the board project's pull (two paths added: not installed, 2 differences); a version
  changed; a `resolved` changed with the same version; a path whose version and `resolved` both
  changed (one difference); a path only in the record; a path added and another removed (the
  added one named, 2 differences); the root entry only in the lockfile; a skipped optional entry;
  a field outside the three differing; no `node_modules` with a lockfile of packages; no
  `node_modules` with a lockfile of only its root; `node_modules` with no record; a lockfile with
  conflict markers, with `node_modules` and a record that otherwise matches; the same lockfile
  with no `node_modules`; a lockfile with no `packages` object; a record that is not valid JSON;
  no lockfile with `node_modules`; no lockfile and no `node_modules`.
- AC2 (R3): Given a row that installs over an existing `node_modules`, When it runs, Then the
  note is D5's text for the first difference, or D6's for an unreadable file, and a first install
  over a readable lockfile prints only the step line.
- AC5 (R4): Given the bash form with no `node` on `PATH`, When `need_deps` runs over a lockfile,
  Then it stops with status 1 naming node, and runs nothing after it.
- AC3 (R2): Given today's `need_deps` cases — a token when `.npmrc` asks for one, none when it
  does not, and a failed install that stops the script — When `./check` runs, Then they pass as
  before.
- AC4 (R5): Given the branch, When the README is read, Then it says what `need_deps` and
  `needDeps` compare and what they do without a lockfile.

## Out of scope

- A `./run` still on a kit of 3.8.0 or older: its stale tree is installed by hand once, and the
  kit that pull brings does the rest. The bootstrap stays as it is.
- A `package.json` its lockfile does not follow: the lockfile is the reference, and the project's
  CI, running `npm ci`, refuses such a pair.
- A machine whose npm is set to omit a kind of package the lockfile lists (`omit=dev`): it would
  install on every run. `./run` is a development entry point and needs its dev dependencies.
- A `node_modules` changed by hand behind npm's back: the record is trusted, as npm trusts it.
- A new optional dependency for this platform: D1 skips it, and an optional package is by
  definition one the code runs without.

## Constraints

- No dependency is added to the kit.
- Tests come before the code, their cases in one dataset run against both forms.
- The release that carries this is a patch: a fixed function, with no path a consumer writes
  changed.
