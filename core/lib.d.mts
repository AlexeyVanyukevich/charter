import type { SpawnSyncOptions } from 'node:child_process';
export type Colours = {
    BOLD: string;
    DIM: string;
    RED: string;
    GREEN: string;
    YELLOW: string;
    OFF: string;
};
/** @import { SpawnSyncOptions, SpawnSyncReturns } from 'node:child_process' */
/**
 * The six colours: each an escape for a terminal, or empty.
 * @typedef {{ BOLD: string, DIM: string, RED: string, GREEN: string, YELLOW: string, OFF: string }} Colours
 */
/**
 * The colours for a stream that is, or is not, a terminal: lib.sh's escapes, or nothing.
 * @internal
 * @param {boolean} isTTY
 * @returns {Colours}
 */
export declare function colours(isTTY: boolean): Colours;
export declare const BOLD: string, DIM: string, RED: string, GREEN: string, YELLOW: string, OFF: string;
/** @param {string} text */
export declare function step(text: string): void;
/** @param {string} text */
export declare function ok(text: string): void;
/** @param {string} text */
export declare function note(text: string): void;
/**
 * Fail with an instruction, not just a symptom: the hint is what to do about it. Exits 1.
 * @param {string} message
 * @param {string} [hint]
 * @returns {never}
 */
export declare function die(message: string, hint?: string): never;
export type Where = {
    platform: NodeJS.Platform;
    env: NodeJS.ProcessEnv;
    execPath: string;
    exists: (file: string) => boolean;
    realpath: (file: string) => string;
};
/**
 * The file `name` names on `PATH`, or null. On Windows only a name with an extension from
 * `PATHEXT` is a program, as Node's own search has it: an extensionless file is passed over.
 * @param {string} name
 * @param {Where} [where] The kit's own, for its checks: the machine, this one when left out.
 * @returns {string | null}
 */
export declare function findProgram(name: string, where?: Where): string | null;
/**
 * npm's own `npm-cli.js` or `npx-cli.js`, which the running Node starts with no shell. Found
 * from the `npm` on `PATH`, by its real path (a symlink to the script, Node's installer folder
 * on Windows, or a prefix's `lib/` elsewhere); else from `npm_execpath`; else beside the running
 * Node. Throws, naming what it searched, when none is there.
 * @internal
 * @param {'npm' | 'npx'} which
 * @param {Where} [where] The kit's own, for its checks: the machine, this one when left out.
 * @returns {string}
 */
export declare function npmScript(which: 'npm' | 'npx', where?: Where): string;
export type Start = {
    file: string;
    args: string[];
    viaCmd: boolean;
};
/**
 * How to start a program: `file` with `args`, through cmd.exe when `viaCmd`.
 * @typedef {{ file: string, args: string[], viaCmd: boolean }} Start
 */
/**
 * How to start `name` with `args`, as data: `{ file, args, viaCmd }`, or null when `name` is not
 * on `PATH`. npm and npx are the running Node with npm's own script (and throw as npmScript does).
 * Anything else is the file PATH gives. On Windows a `.cmd` or `.bat` (Claude Code installed with
 * npm) cannot start without a shell, so it goes through cmd.exe, every argument escaped so it
 * arrives as given: start it with `windowsVerbatimArguments: viaCmd`, which hands cmd the line
 * exactly as built here.
 * @param {string} name
 * @param {string[]} [args]
 * @param {Where} [where] The kit's own, for its checks: the machine, this one when left out.
 * @returns {Start | null}
 */
export declare function startOf(name: string, args?: string[], where?: Where): Start | null;
export type Answer = {
    status: number | null;
    stdout: string;
    stderr: string;
};
/**
 * A program's answer: its status, and its output as text.
 * @typedef {{ status: number | null, stdout: string, stderr: string }} Answer
 */
/**
 * Asks a program a question: its status and output, or null when it is not on `PATH`. The
 * answer is the point, so neither a missing program nor a failure stops anything.
 * @param {string} name
 * @param {string[]} [args]
 * @param {SpawnSyncOptions} [options]
 * @returns {Answer | null}
 */
export declare function ask(name: string, args?: string[], options?: SpawnSyncOptions): Answer | null;
/**
 * Runs a program on the caller's terminal and returns its status. A program that is not on
 * `PATH`, or that cannot start, stops the script naming it.
 * @param {string} name
 * @param {string[]} [args]
 * @param {SpawnSyncOptions} [options]
 * @returns {number}
 */
export declare function run(name: string, args?: string[], options?: SpawnSyncOptions): number;
/**
 * Loads `.env` into `process.env`, as lib.sh's load_env_file does: the environment wins over the
 * file, the grammar is plain `KEY=value` (no quoting, no expansion, `#` starts a comment, a value
 * may hold `=`), and a missing file is normal. A CRLF file reads as an LF one.
 */
export declare function loadEnvFile(): void;
/**
 * Copies `.env.example` to `.env` when there is none, and says so. Returns true when it created
 * the file, where lib.sh's need_env returns non-zero, so a caller notes what only it knows.
 * @returns {boolean}
 */
export declare function needEnv(): boolean;
export declare function needDocker(): void;
/**
 * The running Node against the floor, `CHARTER_NODE_MIN` (default 24): an older one warns and
 * the script goes on. With no `node` on `PATH` for the programs the kit starts, it stops with
 * `CHARTER_NODE_HINT`, or the default advice.
 */
export declare function needNode(): void;
/**
 * Runs `name` with `args`, a GitHub token in its environment only: `GITHUB_TOKEN` when the
 * environment has one, as CI does, else the GitHub CLI's login. Stops when there is none, or
 * when the program fails.
 * @param {string} name
 * @param {string[]} [args]
 */
export declare function withGithubToken(name: string, args?: string[]): void;
/**
 * Whether node_modules needs `npm install`, from what is on disk: the text of `package-lock.json`
 * and of npm's record of its last install, `node_modules/.package-lock.json`, each null when
 * absent, and whether `node_modules` exists. Null when it does not; else `{ note }`, the line
 * saying why, or null where a first install needs none. Without a lockfile, only a missing
 * `node_modules` installs. Spec: docs/superpowers/specs/2026-12-17-stale-dependencies-design.md.
 * @internal
 * @param {string | null} lock
 * @param {string | null} record
 * @param {boolean} modules
 * @returns {{ note: string | null } | null}
 */
export declare function depsVerdict(lock: string | null, record: string | null, modules: boolean): {
    note: string | null;
} | null;
/**
 * Installs the dependencies when `node_modules` does not match `package-lock.json`, as
 * depsVerdict judges, saying why. A project whose `.npmrc` reads `${GITHUB_TOKEN}` installs with
 * a token; one that does not never needs the GitHub CLI.
 */
export declare function needDeps(): void;
/**
 * Whether `id` is a plain plugin id: `<name>@<marketplace>`, nothing but letters, digits, `.`, `_`, `-`.
 * @internal
 * @param {string} id
 * @returns {boolean}
 */
export declare const isPlainPluginId: (id: string) => boolean;
/**
 * Installs, at project scope, each plugin `.claude/settings.json` turns on and this machine lacks
 * for this repository, registering the official marketplace first where Claude Code never ran.
 * Without Claude Code (CI) it notes the skip. With `CHARTER_SKIP_PLUGINS=1` it installs nothing
 * and starts no `claude`: where a plugin is turned on, it notes that.
 */
export declare function needPlugins(): void;
/**
 * Installs the commit-msg wrapper where git looks for hooks, and the pre-commit one when a
 * workspace of charter.json names typescript; with none that does, the kit's own pre-commit
 * wrapper is removed. A wrapper an older kit wrote, dev-kit's included, is rewritten; a project's
 * own hook is never replaced. Outside a repository, or with no git, there is nothing to install
 * into.
 */
export declare function needHooks(): void;
