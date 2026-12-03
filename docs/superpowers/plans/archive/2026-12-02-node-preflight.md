# A Node form of the kit's preflight — implementation plan

Spec: `docs/superpowers/specs/2026-12-02-node-preflight-design.md`. The branch is
`feat/node-preflight`, on `main`. The note the spec was approved with is in the spec's
review on the board (CHR-13); each of its points is named below where it is taken.

Plan for CHR-13 (spec v2, approved 2026-12-02 with a note of eight points for the planner, all taken below). Six commits in the `charter` repository, bottom-up: the design record, the bash form's CRLF fix, the Node form's way of starting programs, the rest of the Node form, `init` on it, then the documents. Each leaves `./check` passing.

**How the pieces fit**
- `core/lib.mjs`: plain JavaScript, an ES module like `bin/*.mjs`, importing only `node:` modules. Importing it computes the colours and nothing else.
  - **Colours:** `BOLD`, `DIM`, `RED`, `GREEN`, `YELLOW`, `OFF`, chosen once from `process.stdout.isTTY`, as `lib.sh` chooses from `[ -t 1 ]` (note point 6). A `colours(isTTY)` function gives the set for either answer, for the dataset.
  - **Lines:** `step`, `ok` and `note` write to stdout; `die(message, hint)` writes to stderr and calls `process.exit(1)`. Each line is `lib.sh`'s, byte for byte.
  - **Starting programs, as data (R4, note points 2–5):** `startOf(name, args, where)` → `{ file, args, viaCmd }` or `null`, a pure function. `where` holds `platform`, `env` (`PATH`, `PATHEXT`, `npm_execpath`), `execPath`, `exists` and `realpath`. `npm` and `npx` give `file: execPath` and `args: [script, …args]`. `npmScript(which, where)` searches:
    1. the `PATH` `npm`, by its real path: the script itself, `<dir>\node_modules\npm\bin\` (Windows), or `<dir>/../lib/node_modules/npm/bin/`;
    2. `npm_execpath`, which names `npm-cli.js`, with `npx-cli.js` beside it;
    3. the npm bundled with `execPath`: `<dirname(execPath)>\node_modules\npm\bin\` on Windows, `<dirname(execPath)>/../lib/node_modules/npm/bin/` elsewhere.

    When none is found it throws, listing what it searched; callers turn that into `die`. Any other program is looked up on `PATH`, with `PATHEXT` on Windows. An `.exe` or `.com` starts directly. A `.cmd` or `.bat` gives `file: <ComSpec or cmd.exe>`, `args: ['/d', '/s', '/c', <the line, each argument quoted for cmd>]` and `viaCmd: true`.
  - **Running:** `run(name, args, options)` is `spawnSync` of `startOf`'s answer, with `stdio: 'inherit'` unless told otherwise. It returns the status, and dies, naming the program, when it is not found. A project that starts long-running npm scripts uses `startOf` itself (AIDP-266's parts).
  - **The preflight:** `loadEnvFile`, `needEnv` (returns `true` when it created `.env`), `needNode` (the running Node's `process.versions` against `CHARTER_NODE_MIN`; `CHARTER_NODE_HINT` when no `node` is on `PATH`), `needDocker`, `needDeps`, `withGithubToken(name, args)` (the token from `GITHUB_TOKEN`, else `gh auth token`, set in the child's environment only), `needPlugins` and `needHooks`, each ported from `lib.sh`.
    - A program that fails dies naming the command and its status (R2).
    - Each plugin id is checked against `^[A-Za-z0-9._-]+@[A-Za-z0-9._-]+$` before a `viaCmd` start (R4, AC9).
    - `needHooks` writes `lib.sh`'s wrapper text with LF line ends and checks the executable bit as `lib.sh` does, so a hook either form wrote is in place for the other (R6).
- `core/lib.sh`: `load_env_file` drops a trailing `\r` (`line=${line%$'\r'}`). Nothing else changes (R3, R6).
- `package.json`: `exports` gains `"./core/lib": "./core/lib.mjs"`. `files` already carries `core`.
- `bin/charter.mjs` `init`: imports `needPlugins` and `needHooks` from `../core/lib.mjs` and calls them in place of `spawnSync('bash', …)`. Its exit is theirs: 0, or `die`'s 1 (R5).
- `./check`:
  - **The shared cases (`checks/50-lib.sh`, R6):** each case runs against both forms through one helper, `call <form> <function> [args]`. The bash form is `bash -c 'source core/lib.sh; <function> "$@"'`. The Node form is `node checks/lib-driver.mjs <function> [args]`, a small driver that maps each export to a status as `lib.sh` would: `needEnv`'s `true` is status 1, `die` is 1, and the rest are 0.
    - The cases are today's, with the rows AC2 adds: the output lines without a terminal; `need_node` below the floor and with the hint; `need_docker` (none, failing, running) through a stub `docker`; and a hook written by one form being in place for the other.
    - The failing-install row compares what both forms share, a non-zero stop with nothing after it run. The Node form's `✗` line naming the command is checked on its own (note point 1).
  - **The stubs (note point 1):** each stub (`claude`, `gh`, `docker`, `printenv` where used) gets a `.cmd` twin, `@bash "%~dp0<name>" %*`. The `npm` stub gets the layout `npmScript` finds: a fake `npm-cli.js`, at `<bin>\node_modules\npm\bin\` and at `<bin>/../lib/node_modules/npm/bin/`. Each case first checks that its stub answered: a log line, or an empty log fails it.
  - **`checks/52-start.sh`:** runs `node checks/start-cases.mjs`, the datasets of `startOf`, `npmScript` and `colours`.
    - `startOf`: `.exe`, `.cmd`, `.bat` and not-found rows, for Windows and POSIX.
    - `npmScript`: Node's installer on Windows; a symlinked `npm` on macOS and Ubuntu (nvm, Homebrew, tarball); a shim with and without `npm_execpath`; only the bundled npm; nothing found.
    - `colours`: each TTY answer.
    - Plugin ids that fail the pattern.
    - On Windows it also runs one real `.cmd` stub through `run`, which proves the `viaCmd` start end to end (AC5).
  - **`checks/70-init.sh`:** its `claude` stub gets a `.cmd` twin. A new case runs `init` with a `PATH` holding `node` and `git` and no `bash` (AC6): on Windows, Node's folder and Git for Windows' `cmd\`; elsewhere, a folder of links to `node` and `git`. `needPlugins` then notes there is no Claude Code, `needHooks` installs the hook, and `init` ends 0.
  - **`checks/60-readme.sh`:** its specifier pattern also takes `charter/core/lib`, proven in `exports` and resolving to `core/lib.mjs` (AC7).
  - **`checks/55-bootstrap.sh` (AC8):** takes the README's Node bootstrap block and runs it as a project's `run`. The project has a `package.json` depending on the kit by `file:` path, so the install works offline, and `npm_execpath` is unset.
    - It checks that the install ran, the core loaded, and the program started was `process.execPath` with `npm-cli.js`.
    - A second row has no `gh` on `PATH` and no `GITHUB_TOKEN`, with an `.npmrc` asking for none: the install runs without a token and the bootstrap neither throws nor stops (note point 8).
- `README.md`: a "Node `./run` skeleton" beside the bash one: the bootstrap, the imports, the call order, the two contract differences (`needEnv` returns, `withGithubToken` takes a program), and `startOf` for long-running npm scripts. The Windows paragraph says what no longer needs Git Bash and what still does (the session-start hook, CHR-8). The modules table's `core` row lists `lib.mjs`.
- `docs/superpowers/specs/2026-12-02-node-preflight-design.md`: the approved spec, with the status line and the decision-record banner charter's specs carry. `docs/superpowers/plans/2026-12-02-node-preflight.md`: this plan, archived in the last commit.

**Not in this plan:** the release (cut outside any task, as `charter-release` runs it), CHR-8's session-start hook, CHR-11, and AIDP-266.

**Where each step is proven:** `./check` from Git Bash on Windows, and in WSL Ubuntu from a clone of the branch (Node 24 at `~/.local/aidp-node`). macOS is not run.

Confidence: medium-high. The port is mechanical where `lib.sh` is plain. The risk is the shared-case harness, which must run every case against two forms through stubs that work in both, on Windows and Ubuntu.

**Changes after Review plan (2026-12-02), all taken:**
- The `need_hooks` cases are in `checks/80-commit-msg.sh`, which step 4 now changes too: its seven cases run through `call` against both forms (install, a silent second run, a wrapper without its executable bit, a project's own hook, `core.hooksPath`, a `dev-kit` wrapper, outside a repository). None is copied, and none stays bash-only. The consumer commit at its end stays as it is.
- `needHooks` tests the wrapper with `fs.accessSync(path, X_OK)`, not the mode, since Node reports no executable bit on Windows. It writes with `chmodSync(0o755)`. Its text is a template literal with LF ends.
- Probes are not failures. Where `lib.sh` asks a program a question, the Node form uses `startOf`'s `null` and the status, with `lib.sh`'s own messages, and never the generic "die naming the command": `needHooks`'s missing `git` and `rev-parse` (not a repository: return), `needDocker`'s two stops, `needPlugins`'s missing `claude` (the note) and marketplace list, and `withGithubToken`'s missing or signed-out `gh` (the `gh auth login` stop). A shared row covers `needHooks` with no `git` on `PATH`.
- `70-init.sh`'s case "without bash … an error naming bash" is replaced by AC6's case, not kept beside it.
- AC1 imports by the specifier `charter/core/lib` (`node --input-type=module -e …`) from a project whose `node_modules/charter` links to the kit (70-init's `link`), and checks that stdout and stderr are empty and the working directory is unchanged.
- `60-readme.sh`'s two patterns also stop at `'`.
- The `npm` stub gets an `npm.cmd` beside it, never run, so the Windows `PATH` search stops at the stub's folder and finds `<bin>\node_modules\npm\bin\npm-cli.js`.
- The shared-case helper runs the bash form under `set -e`, as a `./run` does, and lets both forms take a follow-up step (printing named variables after the function). The "stub answered" check applies only to rows that expect a call.
- AC9 is a Node-only row (on Windows, through a `claude.cmd` stub): the id check runs as soon as `claude` resolves to a `.cmd`, before `claude plugin list`.
- `startOf`'s `where` defaults to the running process (`process.platform`, `process.env`, `process.execPath`, `fs.existsSync`, `fs.realpathSync`). The README shows the two-argument call, and says that npm or npx not found throws, naming what was searched.
- AC8's test project has a `preinstall` script that prints `npm_node_execpath` and `npm_execpath`; the check compares them with the running Node and the expected `npm-cli.js`.

## Steps
1. **Record the node preflight's design** — `docs/superpowers/specs/2026-12-02-node-preflight-design.md`, `docs/superpowers/plans/2026-12-02-node-preflight.md`
2. **Read a CRLF .env in bash as an LF one** (R3, CHR-14) — `core/lib.sh`, `checks/50-lib.sh`
3. **Start programs with no shell on every OS** (R4) — `core/lib.mjs` (colours, lines, `startOf`, `npmScript`, `run`), `checks/52-start.sh`, `checks/start-cases.mjs`
4. **Give a Node ./run the kit's preflight** (R1, R2, R3, R6) — `core/lib.mjs`, `package.json`, `checks/lib-driver.mjs`, `checks/50-lib.sh`, `checks/80-commit-msg.sh`
5. **Run init's preflight in Node** (R5) — `bin/charter.mjs`, `checks/70-init.sh`
6. **Document the Node preflight** (R7) — `README.md`, `checks/60-readme.sh`, `checks/55-bootstrap.sh`, the plan moved to `docs/superpowers/plans/archive/`; on the board, CHR-8's description narrowed to the session-start hook, and CHR-14 named as settled in the review

## Checks
| Criterion | How |
| --- | --- |
| AC1 | `50-lib.sh`: `node -e "await import('<kit>/core/lib.mjs')"` from a project with the kit alone: prints nothing, and the working directory is unchanged. |
| AC2 | `50-lib.sh`: every case through `call bash …` and `call node …`, same status and output; the failing-install row as above. |
| AC3 | `50-lib.sh`: a CRLF `.env` row, run against both forms. |
| AC4 | `start-cases.mjs`: `npmScript` rows, each checking the program is `execPath`. |
| AC5 | `start-cases.mjs`: `startOf` rows (`.exe` direct, `.cmd` through `cmd.exe`, npm with no shell), and the one real `.cmd` run on Windows. |
| AC6 | `70-init.sh`: the no-bash case. |
| AC7 | `60-readme.sh` widened; `./check` on Windows and WSL Ubuntu. |
| AC8 | `55-bootstrap.sh`: the README's block run in a project without the kit, with and without a token, on Windows and WSL Ubuntu. |
| AC9 | `start-cases.mjs` and `50-lib.sh`: an id with `&`, `%`, `^`, `|`, `"` or a space, through a `claude.cmd`, dies naming it and `.claude/settings.json`, and starts nothing. |
