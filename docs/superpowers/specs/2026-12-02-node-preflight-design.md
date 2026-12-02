# charter 3.7 — a Node form of the kit's preflight

Status: **approved**, 2026-12-02. Task: CHR-13 on the board.

> **This is a decision record, not a description of the system.**
>
> It states what was decided on 2026-12-02, before any of it was built. It is not revised as
> the code moves on.
>
> Read it to learn **why** the kit gained `core/lib.mjs` beside `core/lib.sh`, and why its
> programs start with no shell. For **what** the kit provides today, read `README.md`.

---

## Goal
A project whose `./run` is a Node script gets the kit's whole preflight from the kit, the same on Windows, macOS and Ubuntu, with no bash and no copy of the functions in the project.

## Context
- Found 2026-11-26 in the consuming board project, while it surveyed what stops it running on native Windows. That project decided to replace its bash `./run` with a Node script (its task AIDP-266). On 2026-12-02 its owner decided this task is built first, and that the board project keeps no copy of the kit's functions.
- What the kit has today: `core/lib.sh`, sourced by a project's bash `./run`. It defines `step`, `ok`, `note`, `die`, `load_env_file`, `need_docker`, `need_node`, `need_deps`, `need_plugins`, `need_hooks`, `need_env` and `with_github_token`, and the colour variables. `checks/50-lib.sh` proves its contract, and the README's "The `./run` skeleton" documents it.
  - `charter init` runs `need_plugins` and `need_hooks` by `spawnSync('bash', ['-c', 'source … && need_plugins && need_hooks'])` (`bin/charter.mjs`). Without bash it stops, saying so.
  - The kit's `package.json` `exports` allows only `package.json` and the stacks' config files, so a project cannot import anything from `core/`.
- Other consuming projects keep a bash `./run` that sources `core/lib.sh`. Removing it would break them.
- Facts about Node on Windows, found in the board project (AIDP-265, AIDP-266), Node 24.18.0 on Windows 11:
  - Node refuses to start a `.cmd` or `.bat` file without a shell (`EINVAL`, its fix for CVE-2024-27980), and a bare `npm` is not found (`ENOENT`). `npm.cmd` runs `node` with npm's own `node_modules\npm\bin\npm-cli.js` beside it; `npx-cli.js` is there too.
  - A version manager can put a shim on `PATH` in place of npm (Volta's `npm.exe`, asdf's and mise's scripts). When `./run` is started by an npm script, `npm_execpath` names npm's own script.
  - Claude Code's native installer gives `claude.exe`; an npm install of it gives `claude.cmd`. Docker Desktop and Git for Windows give `docker.exe` and `git.exe`. The GitHub CLI's installer gives `gh.exe`.
  - bash's `read` keeps a CRLF line's `\r` (CHR-14). A `.env` gets CRLF when it is copied from a `.env.example` checked out with `core.autocrlf=true`, or saved by a Windows editor.
- What the board project asked of this task on 2026-12-02, recorded in its description: every function above, `need_docker` among them; a `load_env_file` that drops a trailing `\r`; a package export for the core; and a core that imports only Node's own modules, so a project loads it before its other dependencies are installed.
- Related tasks:
  - CHR-14: the same `\r` in bash's `load_env_file`. Taken in: the two forms read a `.env` the same way.
  - CHR-8: the kit needs Git Bash on Windows. This task removes two of its three parts (the preflight, and `init`'s run of `need_plugins` and `need_hooks`). The session-start hook `init` writes is left to it.
  - CHR-11: `./check 70` sometimes fails listing Claude Code's plugins. Untouched.
- From version 1's review, 2026-12-02, taken with its recommended answer: a Node `./run`'s bootstrap starts npm the one way it can before the kit is installed, `node` with npm's own `npm-cli.js`, and that, with the token, is what it restates. Also taken, as they change what the slice must do: what the Node functions do when a program they start fails; which Node `needNode` checks; a hook either form writes counts for the other; plugin ids are checked before `cmd.exe` sees them; the shared cases cover `need_node`, `need_docker` and the output lines; the README's import is checked against `exports`; and CHR-14 and CHR-8 are closed and narrowed.
- From version 1's review: the kit's checks stand stubs for `claude`, `gh` and `npm` on `PATH` as extensionless bash scripts. Node on Windows skips such a file and would reach the machine's real Claude Code.

## Requirements
1. R1 – The kit has a Node form of its preflight, `core/lib.mjs`, exported as `charter/core/lib`. It imports only Node's own modules, runs on Node 24 with no loader, and importing it does nothing: no output, no change of directory, no program started.
2. R2 – It exports, in Node's naming, what `lib.sh` defines, with the same contract unless a requirement here says otherwise: `step`, `ok`, `note`, `die`, `loadEnvFile`, `needDocker`, `needNode`, `needDeps`, `needPlugins`, `needHooks`, `needEnv` and `withGithubToken`, and the colours.
   - `die` writes its two lines to stderr and ends the process with status 1, as `lib.sh`'s does.
   - `needEnv` returns whether it created `.env`, where `lib.sh`'s returns non-zero for that.
   - `withGithubToken` takes a program and its arguments, starts it by R4's rules (npm as `node` with npm's script), and runs it with the token in its environment only.
   - A program a function starts that fails stops the script, as the caller's `set -e` does in bash: `needDeps`, `needPlugins`, `needHooks` and `withGithubToken` `die` naming the command that failed and its status, never with a stack trace.
   - `needNode` checks the Node the script runs in (`process.versions`), against `CHARTER_NODE_MIN`, and prints today's `!` line and note when it is older; `CHARTER_NODE_HINT` is the advice when no `node` is on `PATH` for the programs the kit starts.
   - The lines `step`, `ok`, `note` and `die` print are byte for byte `lib.sh`'s, colours included when the stream is a terminal.
3. R3 – Both forms of `load_env_file` drop a trailing `\r` from each line, so a CRLF `.env` gives the values an LF one gives. The rest of the grammar and the precedence (the environment, then the file) are today's (CHR-14).
4. R4 – The Node form starts every program without a shell on every OS, and exports how it does so for npm and npx, so a project's `./run` starts them the same way:
   - npm and npx run as `node` with npm's own `npm-cli.js` or `npx-cli.js`. The script is found from the `npm` on `PATH`, its real path followed; else from `npm_execpath`; else beside the running Node. When none is found, the caller is told what was searched.
   - Any other program (`docker`, `git`, `gh`, `claude`) is started by the path `PATH` gives for it. On Windows a `.cmd` found that way (Claude Code installed with npm) is started through `cmd.exe`: its arguments are the kit's own words and the ids of plugins the project names. Before any id reaches `cmd.exe`, it is checked against a plain pattern (`<name>@<marketplace>`, letters, digits, `.`, `_` and `-`), and one that does not match stops with `die`, naming the id and `.claude/settings.json`.
5. R5 – `charter init` runs `needPlugins` and `needHooks` from the Node form, so it no longer needs bash.
6. R6 – `core/lib.sh` stays, unchanged but for R3, for the projects that source it. `./check` proves the two forms the same: one set of cases, each run against both. The commit-msg wrapper either form writes is the other's to the byte, so a project that moves from a bash `./run` to a Node one finds its hook in place.
7. R7 – The README describes the Node form beside the bash one, with the bootstrap a Node `./run` keeps above its import of the core:
   - it tests for `node_modules/charter/core/lib.mjs`, the core's own file, as the bash bootstrap tests for `lib.sh`;
   - when the file is missing, it runs `npm install` as `node` with npm's own `npm-cli.js`, from `npm_execpath` when that is set and else beside the running Node, with the token from `GITHUB_TOKEN` or else `gh auth token`;
   - then it loads the core with `import()`.

   That npm start and that token are the only things the bootstrap restates, as today's bash bootstrap restates the token. The README says what no longer needs Git Bash, and what still does (the session-start hook, CHR-8). The release that carries this is a minor one. The task's last step names CHR-14 as settled and narrows CHR-8 to the session-start hook.

## Acceptance criteria
- AC1 (R1): Given a project with the kit installed and no other dependency, When it imports `charter/core/lib` from plain Node 24, Then the import succeeds and prints nothing, starts nothing and leaves the working directory as it was.
- AC2 (R2, R6): Given one set of cases, each run against `lib.sh` and against `lib.mjs`, When `./check` runs, Then every case gives the same result from both, covering today's `50-lib.sh` contract: each function present; `die`'s status and stream; `load_env_file`'s precedence, a value holding `=`, a comment and a blank line, and a missing `.env`; `need_env`'s two answers; `with_github_token` from the environment, from the GitHub CLI, kept out of the caller's environment, and its stop with `gh auth login` when there is none; `need_deps` with and without a token in `.npmrc`; `need_plugins`'s installs, skips and marketplace; and `need_hooks`'s install, rewrite and refusal beside a project's own hook. And the cases today's check lacks: the lines `step`, `ok`, `note` and `die` print, byte for byte; `need_node` below `CHARTER_NODE_MIN` and with `CHARTER_NODE_HINT`; `need_docker` with no `docker`, with `docker info` failing, and running; an install that fails, which stops naming the command; and a hook written by one form, in place for the other, which then prints nothing.
- AC8 (R7): Given a project without the kit installed, on Windows and on Ubuntu, When the README's bootstrap runs, Then it installs the dependencies with npm started as `node` with `npm-cli.js` (no shell), handing the token to that install alone, and then loads the core.
- AC9 (R4): Given a plugin id in `.claude/settings.json` holding a character outside the plain pattern (`&`, `%`, `^`, `|`, `"` or a space), When `needPlugins` would start a `claude.cmd`, Then it stops with `die` naming the id and the file, and starts nothing.
- AC3 (R3): Given a `.env` with CRLF line ends, When each form loads it, Then each exports the values the same file with LF ends gives.
- AC4 (R4): Given a dataset of where npm is installed (Node's own installer on Windows, a symlinked `npm` on macOS and Ubuntu, a version manager's shim with `npm_execpath` set, a shim without it, nothing found), When the Node form finds npm's script, Then each row gives the expected `node` and script, or, for the last, a message naming what was searched.
- AC5 (R4): Given Windows, When `needDeps` installs and `needPlugins` lists and installs plugins, Then no shell is started for npm, and a `claude.cmd` is started through `cmd.exe` while a `claude.exe` is started directly.
- AC6 (R5): Given a machine with no bash on `PATH`, When `charter init` runs in a project, Then it runs `needPlugins` and `needHooks` and ends 0, where today it stops saying bash could not be run.
- AC7 (R6, R7): Given the branch, When the README is read, Then it states what R7 asks, and `./check` proves that the `charter/core/lib` it names is in `exports` and resolves to `core/lib.mjs`; and When `./check` runs on Windows (Git Bash) and on macOS or Ubuntu, Then it passes.

## Out of scope
- The session-start hook `init` writes, and its shell (CHR-8).
- A Node form of `./check`, or of the kit's other bash parts.
- Changing what any function does beyond R2's naming, R3 and R4.
- The board project's own `./run` (its AIDP-266).

## Constraints
- No dependency is added to the kit: it brings none today, and a project imports the core before its own are installed.
- Tests come before the code they test, with their cases in datasets: the two forms are proven by the same cases.
- The bash form keeps working for every project that sources it today.

