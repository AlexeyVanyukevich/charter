// @ts-check
// The kit's preflight for a project whose ./run is a Node script: the Node form of core/lib.sh,
// the same on Windows, macOS and Ubuntu, with no shell and no bash.
//
//   import { step, ok, note, die, needNode, … } from 'charter/core/lib'
//
// It imports only Node's own modules, so a project loads it before its other dependencies are
// installed, and importing it does nothing but choose the colours. Every program it starts runs
// without a shell: npm and npx as the running Node with npm's own script, anything else by the
// path PATH gives for it. Spec: docs/superpowers/specs/2026-12-02-node-preflight-design.md.

import { spawnSync } from 'node:child_process'
import {
  accessSync,
  chmodSync,
  constants,
  copyFileSync,
  existsSync,
  lstatSync,
  mkdirSync,
  readFileSync,
  realpathSync,
  rmSync,
  writeFileSync,
  writeSync,
} from 'node:fs'
import { constants as osConstants } from 'node:os'
import { join, posix, win32 } from 'node:path'

/** @import { SpawnSyncOptions, SpawnSyncReturns } from 'node:child_process' */

// ── output ───────────────────────────────────────────────────────────────────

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
export function colours(isTTY) {
  return isTTY
    ? { BOLD: '\x1b[1m', DIM: '\x1b[2m', RED: '\x1b[31m', GREEN: '\x1b[32m', YELLOW: '\x1b[33m', OFF: '\x1b[0m' }
    : { BOLD: '', DIM: '', RED: '', GREEN: '', YELLOW: '', OFF: '' }
}

// Chosen once, by stdout, as lib.sh chooses by `[ -t 1 ]`, and used for stderr's lines too.
export const { BOLD, DIM, RED, GREEN, YELLOW, OFF } = colours(process.stdout.isTTY === true)

// Each line is out before a program the caller starts next, and before die's exit. A terminal
// gets Node's own stream, which hands a Windows console its own characters and writes a terminal
// at once on every OS; a pipe or a file gets writeSync, as Node's stream to a pipe may wait. Raw
// bytes in a Windows console are read in its code page, so → would print as mojibake.
/**
 * @param {NodeJS.WriteStream} stream
 * @param {number} fd
 * @returns {(text: string) => void}
 */
const writer = (stream, fd) => (text) => (stream.isTTY ? stream.write(text) : writeSync(fd, text))
const out = writer(process.stdout, 1)
const err = writer(process.stderr, 2)

/** @param {string} text */
export function step(text) {
  out(`${BOLD}→ ${text}${OFF}\n`)
}

/** @param {string} text */
export function ok(text) {
  out(`${GREEN}✓ ${text}${OFF}\n`)
}

/** @param {string} text */
export function note(text) {
  out(`${DIM}  ${text}${OFF}\n`)
}

/**
 * Fail with an instruction, not just a symptom: the hint is what to do about it. Exits 1.
 * @param {string} message
 * @param {string} [hint]
 * @returns {never}
 */
export function die(message, hint) {
  err(`${RED}✗ ${message}${OFF}\n`)
  if (hint !== undefined) err(`${YELLOW}  ${hint}${OFF}\n`)
  process.exit(1)
}

// ── starting programs ────────────────────────────────────────────────────────

/**
 * The machine findProgram, npmScript and startOf read, so the kit's checks can stand in for one.
 * @internal
 * @typedef {object} Where
 * @property {NodeJS.Platform} platform
 * @property {NodeJS.ProcessEnv} env
 * @property {string} execPath
 * @property {(file: string) => boolean} exists
 * @property {(file: string) => string} realpath
 */

/**
 * This machine, as startOf and npmScript read it.
 * @returns {Where}
 */
const here = () => ({
  platform: process.platform,
  env: process.env,
  execPath: process.execPath,
  exists: existsSync,
  realpath: realpathSync,
})

/** @param {NodeJS.Platform} platform */
const pathOf = (platform) => (platform === 'win32' ? win32 : posix)

/**
 * `PATH` as the environment holds it: Windows' own variable may be spelt `Path`.
 * @param {Where} where
 * @returns {string[]}
 */
function searchPath(where) {
  const value = where.env.PATH ?? where.env.Path ?? ''
  return value.split(where.platform === 'win32' ? ';' : ':').filter((dir) => dir !== '')
}

/**
 * The file `name` names on `PATH`, or null. On Windows only a name with an extension from
 * `PATHEXT` is a program, as Node's own search has it: an extensionless file is passed over.
 * @param {string} name
 * @param {Where} [where] The kit's own, for its checks: the machine, this one when left out.
 * @returns {string | null}
 */
export function findProgram(name, where = here()) {
  const p = pathOf(where.platform)
  const extensions =
    where.platform === 'win32'
      ? (where.env.PATHEXT ?? '.COM;.EXE;.BAT;.CMD').split(';').filter((e) => e !== '')
      : ['']
  for (const dir of searchPath(where)) {
    for (const extension of extensions) {
      const file = p.join(dir, `${name}${extension.toLowerCase()}`)
      if (where.exists(file)) return file
    }
  }
  return null
}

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
export function npmScript(which, where = here()) {
  const p = pathOf(where.platform)
  const script = which === 'npx' ? 'npx-cli.js' : 'npm-cli.js'
  const bundled = (/** @type {string} */ dir) => p.join(dir, 'node_modules', 'npm', 'bin', script)
  const prefixed = (/** @type {string} */ dir) => p.join(dir, '..', 'lib', 'node_modules', 'npm', 'bin', script)
  /** @type {string[]} */
  const candidates = []
  const npm = findProgram('npm', where)
  if (npm !== null) {
    let real = npm
    try {
      real = where.realpath(npm)
    } catch {
      // A link that cannot be followed is looked at as it stands.
    }
    const dir = p.dirname(real)
    if (/^np[mx]-cli\.js$/.test(p.basename(real))) candidates.push(p.join(dir, script))
    candidates.push(bundled(dir), prefixed(dir))
  }
  if (where.env.npm_execpath) candidates.push(p.join(p.dirname(where.env.npm_execpath), script))
  const node = p.dirname(where.execPath)
  candidates.push(where.platform === 'win32' ? bundled(node) : prefixed(node))
  for (const candidate of candidates) {
    const file = p.normalize(candidate)
    if (where.exists(file)) return file
  }
  throw new Error(`npm's ${script} was not found; looked at ${candidates.map((c) => p.normalize(c)).join(', ')}`)
}

// cmd.exe's own characters, each escaped with a caret so cmd reads it as itself: `%` among them,
// so `%NAME%` is never expanded, and the space, so a path with one stays one word.
const CMD_META = /([()\][%!^"`<>&|;, *?])/g

/**
 * The program of a cmd.exe line: its metacharacters escaped once.
 * @param {string} file
 */
const cmdProgram = (file) => file.replace(CMD_META, '^$1')

/**
 * One argument of a cmd.exe line that starts a `.cmd` or `.bat`: quoted as Windows programs read
 * a command line (backslashes before a quote doubled, the quote escaped), then its metacharacters
 * escaped twice, as cmd reads the line once and the batch file's `%*` again.
 * @param {string} arg
 */
function cmdArgument(arg) {
  const quoted = `"${String(arg)
    .replace(/(\\*)"/g, '$1$1\\"')
    .replace(/(\\*)$/, '$1$1')}"`
  return quoted.replace(CMD_META, '^$1').replace(CMD_META, '^$1')
}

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
export function startOf(name, args = [], where = here()) {
  if (name === 'npm' || name === 'npx')
    return { file: where.execPath, args: [npmScript(name, where), ...args], viaCmd: false }
  const file = findProgram(name, where)
  if (file === null) return null
  if (where.platform === 'win32' && /\.(cmd|bat)$/i.test(file)) {
    const line = [cmdProgram(file), ...args.map(cmdArgument)].join(' ')
    return {
      file: where.env.ComSpec ?? where.env.COMSPEC ?? 'cmd.exe',
      args: ['/d', '/s', '/c', `"${line}"`],
      viaCmd: true,
    }
  }
  return { file, args, viaCmd: false }
}

/**
 * spawnSync of a start, with the options it needs on top of the caller's.
 * @param {Start} start
 * @param {SpawnSyncOptions} options
 */
function spawnStart(start, options) {
  return spawnSync(start.file, start.args, {
    windowsHide: true,
    ...options,
    windowsVerbatimArguments: start.viaCmd,
  })
}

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
export function ask(name, args = [], options = {}) {
  const start = startOf(name, args)
  if (start === null) return null
  const result = /** @type {SpawnSyncReturns<string>} */ (spawnStart(start, { encoding: 'utf8', ...options }))
  return { status: result.status, stdout: result.stdout ?? '', stderr: result.stderr ?? '' }
}

/**
 * Runs a program on the caller's terminal and returns its status. A program that is not on
 * `PATH`, or that cannot start, stops the script naming it.
 * @param {string} name
 * @param {string[]} [args]
 * @param {SpawnSyncOptions} [options]
 * @returns {number}
 */
export function run(name, args = [], options = {}) {
  let start
  try {
    start = startOf(name, args)
  } catch (error) {
    // startOf throws only npmScript's Error.
    die(/** @type {Error} */ (error).message, 'Install Node with its npm, or put npm on PATH.')
  }
  if (start === null) die(`${name} is not on PATH.`, `Install ${name}, then run this again.`)
  const result = spawnStart(start, { stdio: 'inherit', ...options })
  if (result.error) die(`${name} could not be started: ${result.error.message}`)
  return result.status ?? 1
}

/**
 * A program that failed stops the script, naming it and its status, as `set -e` would.
 * @param {string} name
 * @param {string[]} args
 * @param {number} status
 */
function stopOnFailure(name, args, status) {
  if (status !== 0)
    die(`${[name, ...args].join(' ')} failed with status ${status}.`, 'Fix the cause above, then run this again.')
}

// ── environment ──────────────────────────────────────────────────────────────

/**
 * Loads `.env` into `process.env`, as lib.sh's load_env_file does: the environment wins over the
 * file, the grammar is plain `KEY=value` (no quoting, no expansion, `#` starts a comment, a value
 * may hold `=`), and a missing file is normal. A CRLF file reads as an LF one.
 */
export function loadEnvFile() {
  if (!existsSync('.env')) return
  for (const raw of readFileSync('.env', 'utf8').split('\n')) {
    const line = raw.replace(/\r$/, '')
    if (line === '' || line.startsWith('#')) continue
    const at = line.indexOf('=')
    const key = at === -1 ? line : line.slice(0, at)
    if (process.env[key]) continue
    process.env[key] = at === -1 ? line : line.slice(at + 1)
  }
}

/**
 * Copies `.env.example` to `.env` when there is none, and says so. Returns true when it created
 * the file, where lib.sh's need_env returns non-zero, so a caller notes what only it knows.
 * @returns {boolean}
 */
export function needEnv() {
  if (existsSync('.env')) return false
  step('Creating .env from .env.example')
  copyFileSync('.env.example', '.env')
  return true
}

// ── preflight ────────────────────────────────────────────────────────────────

export function needDocker() {
  const info = ask('docker', ['info'], { stdio: 'ignore' })
  if (info === null) die('Docker is not installed.', 'Install Docker Desktop, then run this again.')
  if (info.status !== 0)
    die('Docker is installed but not running.', 'Start Docker Desktop and wait for it to report ready.')
}

/**
 * The running Node against the floor, `CHARTER_NODE_MIN` (default 24): an older one warns and
 * the script goes on. With no `node` on `PATH` for the programs the kit starts, it stops with
 * `CHARTER_NODE_HINT`, or the default advice.
 */
export function needNode() {
  const min = process.env.CHARTER_NODE_MIN || '24'
  const hint = process.env.CHARTER_NODE_HINT || `Install Node ${min} or newer.`
  if (findProgram('node') === null) die('Node is not installed.', hint)
  const major = Number(process.versions.node.split('.')[0])
  if (major < Number(min)) {
    err(`${YELLOW}! Node ${process.version} is older than the required ${min}.${OFF}\n`)
    note(`nvm use   (or install Node ${min}) — continuing anyway`)
  }
}

/**
 * Runs `name` with `args`, a GitHub token in its environment only: `GITHUB_TOKEN` when the
 * environment has one, as CI does, else the GitHub CLI's login. Stops when there is none, or
 * when the program fails.
 * @param {string} name
 * @param {string[]} [args]
 */
export function withGithubToken(name, args = []) {
  let token = process.env.GITHUB_TOKEN || ''
  if (token === '') {
    const login = ask('gh', ['auth', 'token'])
    if (login === null)
      die(
        'Installing needs a GitHub token, and the GitHub CLI is not installed.',
        'Install it from https://cli.github.com, then: gh auth login && gh auth refresh -s read:packages',
      )
    token = login.status === 0 ? login.stdout.trim() : ''
    if (token === '')
      die(
        'Installing needs a GitHub token, and the GitHub CLI is not signed in.',
        'gh auth login && gh auth refresh -s read:packages',
      )
  }
  stopOnFailure(name, args, run(name, args, { env: { ...process.env, GITHUB_TOKEN: token } }))
}

/**
 * A lockfile's `packages`, by path, or null when the text is not JSON or holds no such object.
 * @param {string} text
 * @returns {Record<string, { version?: unknown, resolved?: unknown, link?: unknown, optional?: unknown }> | null}
 */
function packagesOf(text) {
  try {
    // A text that is JSON null throws here, as it did untyped, and is caught below.
    const packages = /** @type {{ packages?: unknown }} */ (JSON.parse(text)).packages
    return packages !== null && typeof packages === 'object' && !Array.isArray(packages)
      ? /** @type {Record<string, { version?: unknown, resolved?: unknown, link?: unknown, optional?: unknown }>} */ (packages)
      : null
  } catch {
    return null
  }
}

// What decides which package sits at a path. The rest of an entry describes the package, and
// differs with the npm that wrote it.
/** @type {readonly ('version' | 'resolved' | 'link')[]} */
const INSTALLED = ['version', 'resolved', 'link']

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
export function depsVerdict(lock, record, modules) {
  if (lock === null) return modules ? null : { note: null }
  const wanted = packagesOf(lock)
  if (wanted === null) return { note: 'package-lock.json could not be read' }
  /** @type {Record<string, { version?: unknown, resolved?: unknown, link?: unknown, optional?: unknown }> | null} */
  let have = {}
  if (modules && record !== null) {
    have = packagesOf(record)
    if (have === null) return { note: 'node_modules/.package-lock.json could not be read' }
  }
  // The lockfile's paths in its order, then the record's own; one difference per path. The root
  // is never installed, and npm skips an optional package built for another platform.
  /** @type {string[]} */
  const differences = []
  for (const [path, entry] of Object.entries(wanted)) {
    if (path === '') continue
    if (!Object.hasOwn(have, path)) {
      if (entry?.optional !== true) differences.push(`${path} is not installed`)
    } else if (INSTALLED.some((field) => entry?.[field] !== have[path]?.[field])) {
      differences.push(`${path} is installed at a different version or source`)
    }
  }
  for (const path of Object.keys(have))
    if (path !== '' && !Object.hasOwn(wanted, path)) differences.push(`${path} is installed and is not in package-lock.json`)
  if (differences.length === 0) return null
  if (!modules) return { note: null }
  if (record === null) return { note: 'node_modules/.package-lock.json is missing' }
  const count = differences.length === 1 ? '1 difference' : `${differences.length} differences`
  return { note: `node_modules does not match package-lock.json: ${differences[0]} (${count})` }
}

/**
 * A file's text, or null when it cannot be read.
 * @param {string} file
 * @returns {string | null}
 */
function textOf(file) {
  try {
    return readFileSync(file, 'utf8')
  } catch {
    return null
  }
}

/**
 * Installs the dependencies when `node_modules` does not match `package-lock.json`, as
 * depsVerdict judges, saying why. A project whose `.npmrc` reads `${GITHUB_TOKEN}` installs with
 * a token; one that does not never needs the GitHub CLI.
 */
export function needDeps() {
  const verdict = depsVerdict(textOf('package-lock.json'), textOf('node_modules/.package-lock.json'), existsSync('node_modules'))
  if (verdict === null) return
  step('Installing dependencies')
  if (verdict.note !== null) note(verdict.note)
  let npmrc = ''
  try {
    npmrc = readFileSync('.npmrc', 'utf8')
  } catch {
    // No .npmrc: nothing asks for a token.
  }
  if (npmrc.includes('GITHUB_TOKEN')) withGithubToken('npm', ['install'])
  else stopOnFailure('npm', ['install'], run('npm', ['install']))
}

/**
 * Whether `id` is a plain plugin id: `<name>@<marketplace>`, nothing but letters, digits, `.`, `_`, `-`.
 * @internal
 * @param {string} id
 * @returns {boolean}
 */
export const isPlainPluginId = (id) => /^[A-Za-z0-9._-]+@[A-Za-z0-9._-]+$/.test(id)

/**
 * Asks claude for its plugin list: ask(), but a program that could not start keeps spawnSync's
 * error, so the stop can say so. Returns the installed plugins, or dies naming the claude it ran
 * and the cause.
 * @param {SpawnSyncOptions} answer
 * @returns {{ id: string, scope: string, projectPath: string }[]}
 */
function listPlugins(answer) {
  // needPlugins found claude before it asks.
  const start = /** @type {Start} */ (startOf('claude', ['plugin', 'list', '--json']))
  const path = findProgram('claude')
  /** @type {(cause: string) => never} */
  const stop = (cause) => die(`Could not list Claude Code's installed plugins: ${path} ${cause}.`, 'Run: claude plugin list')
  const result = /** @type {SpawnSyncReturns<string>} */ (spawnStart(start, { encoding: 'utf8', ...answer }))
  if (result.error) stop(`could not be started: ${result.error.message}`)
  // A claude a signal killed has no status; the shell says 128 plus the signal's number.
  const status = result.status ?? 128 + (result.signal === null ? 0 : osConstants.signals[result.signal])
  if (status !== 0) stop(`exited with status ${status}`)
  const stdout = result.stdout ?? ''
  if (stdout.trim() === '') stop('printed nothing')
  /** @type {unknown} */
  let plugins
  try {
    plugins = /** @type {unknown} */ (JSON.parse(stdout))
  } catch {
    plugins = null
  }
  if (!Array.isArray(plugins) || plugins.some((p) => p === null || typeof p !== 'object'))
    stop('printed output that is not a JSON list')
  return /** @type {{ id: string, scope: string, projectPath: string }[]} */ (plugins)
}

/**
 * Installs, at project scope, each plugin `.claude/settings.json` turns on and this machine lacks
 * for this repository, registering the official marketplace first where Claude Code never ran.
 * Without Claude Code (CI) it notes the skip. With `CHARTER_SKIP_PLUGINS=1` it installs nothing
 * and starts no `claude`: where a plugin is turned on, it notes that.
 */
export function needPlugins() {
  if (!existsSync('.claude/settings.json')) return
  /** @type {string[]} */
  let wanted = []
  try {
    const settings = /** @type {{ enabledPlugins?: Record<string, unknown> }} */ (JSON.parse(readFileSync('.claude/settings.json', 'utf8')))
    wanted = Object.entries(settings.enabledPlugins ?? {})
      .filter(([, on]) => on === true)
      .map(([id]) => id)
  } catch {
    die('.claude/settings.json is not valid JSON.', 'Fix it, then run this again.')
  }
  if (wanted.length === 0) return

  if (process.env.CHARTER_SKIP_PLUGINS === '1') {
    note("CHARTER_SKIP_PLUGINS=1; skipping Claude Code's plugins")
    return
  }

  const claude = startOf('claude', [])
  if (claude === null) {
    note('Claude Code is not installed; skipping its plugins')
    return
  }
  // Through cmd.exe, an id is part of a command line, and a batch file reads its arguments again:
  // an odd one is refused before anything starts, though startOf escapes it.
  if (claude.viaCmd)
    for (const id of wanted)
      if (!isPlainPluginId(id))
        die(
          `The plugin id ${id} in .claude/settings.json is not a plain <name>@<marketplace>.`,
          'Fix it, then run this again.',
        )

  // Installed for this repository means a project-scope entry whose projectPath is this
  // directory. Both sides go through the native realpath: on Windows the other keeps an 8.3 short
  // name and the case it was given.
  const real = (/** @type {string} */ path) => {
    try {
      return realpathSync.native(path)
    } catch {
      return path
    }
  }
  // Claude Code's own error goes to the terminal, as in lib.sh, so a stop can be told apart from
  // another. No stdin: a claude that asked would wait for an answer nobody gives.
  /** @type {SpawnSyncOptions} */
  const answer = { stdio: ['ignore', 'pipe', 'inherit'] }
  /** @type {SpawnSyncOptions} */
  const quiet = { stdio: ['ignore', 'ignore', 'inherit'] }
  /** @type {string[]} */
  let missing = []
  const here = real('.')
  const have = new Set(
    listPlugins(answer)
      .filter((p) => p.scope === 'project' && real(p.projectPath) === here)
      .map((p) => p.id),
  )
  missing = wanted.filter((id) => !have.has(id))
  if (missing.length === 0) return

  step('Installing Claude Code plugins')
  if (missing.some((id) => id.endsWith('@claude-plugins-official'))) {
    let registered = false
    try {
      const markets = ask('claude', ['plugin', 'marketplace', 'list', '--json'], answer)
      registered =
        markets?.status === 0 &&
        /** @type {{ name: string }[]} */ (JSON.parse(markets.stdout)).some((m) => m.name === 'claude-plugins-official')
    } catch {
      // Not JSON: not registered.
    }
    if (!registered) {
      const added = ask('claude', ['plugin', 'marketplace', 'add', 'anthropics/claude-plugins-official'], quiet)
      if (added?.status !== 0)
        die(
          "Could not add Claude Code's official plugin marketplace.",
          'Run: claude plugin marketplace add anthropics/claude-plugins-official',
        )
    }
  }
  for (const id of missing) {
    const installed = ask('claude', ['plugin', 'install', id, '--scope', 'project'], quiet)
    if (installed?.status !== 0)
      die(`Could not install the Claude Code plugin ${id}.`, `Run: claude plugin install ${id} --scope project`)
    ok(id)
  }
}

// lib.sh's wrappers, byte for byte, with LF ends: a hook either form wrote is the other's.
const WRAPPER = `#!/bin/sh
# charter commit-msg
f=node_modules/charter/core/hooks/commit-msg
if [ ! -f "$f" ]; then
  echo "charter: $f is missing, so this message was not checked. Run npm install." >&2
  exit 0
fi
exec bash "$f" "$@"
`

const PRE_COMMIT_WRAPPER = `#!/bin/sh
# charter pre-commit
f=node_modules/charter/core/hooks/pre-commit
if [ ! -f "$f" ]; then
  echo "charter: $f is missing, so the staged files were not checked. Run npm install." >&2
  exit 0
fi
exec bash "$f" "$@"
`

/**
 * Installs one hook's wrapper in the hooks directory, or removes it, as lib.sh's _hook does. A
 * wrapper carries `# <marker> <name>` on a line of its own; one whose marker the kit has used is
 * ours to rewrite or remove, and a hook without it is the project's own and is never touched.
 * @param {string} dir
 * @param {string} name
 * @param {boolean} wanted
 * @param {string} wrapper
 * @param {RegExp} marker
 * @param {string} how
 */
function installHook(dir, name, wanted, wrapper, marker, how) {
  // Joined as lib.sh joins it, not with join, which turns git's forward slashes into backslashes
  // on Windows and so changes the path the notes print. Node takes either.
  const hook = `${dir}/${name}`
  let present = false
  try {
    lstatSync(hook)
    present = true
  } catch {
    // No hook yet.
  }
  if (present) {
    let text = ''
    try {
      text = readFileSync(hook, 'utf8')
    } catch {
      // A link to nothing is no wrapper of ours.
    }
    if (!text.split('\n').some((line) => marker.test(line))) {
      if (wanted) {
        note(`${hook} is this project's own, so charter's is not installed.`)
        note(how)
      }
      return
    }
    if (!wanted) {
      rmSync(hook, { force: true })
      note(`Removed ${hook}: no workspace in charter.json names typescript.`)
      return
    }
    // git skips a hook without its executable bit, silently. On Windows, where Node sees no bit,
    // git runs a hook by its #! line, and access says so.
    let executable = true
    try {
      accessSync(hook, constants.X_OK)
    } catch {
      executable = false
    }
    if (text.replace(/\n+$/, '') === wrapper.replace(/\n$/, '') && executable) return
  } else if (!wanted) {
    return
  }
  mkdirSync(dir, { recursive: true })
  writeFileSync(hook, wrapper)
  chmodSync(hook, 0o755)
  ok(`${name} hook`)
}

/**
 * Whether charter.json, at the repository root, names typescript in any workspace.
 * @param {string} root
 * @returns {boolean}
 */
function namesTypescript(root) {
  const file = join(root, 'charter.json')
  if (!existsSync(file)) return false
  try {
    const manifest = /** @type {{ workspaces?: Record<string, unknown> } | null} */ (JSON.parse(readFileSync(file, 'utf8'))) ?? {}
    return Object.values(manifest.workspaces ?? {}).some((modules) => Array.isArray(modules) && modules.includes('typescript'))
  } catch {
    return die('charter.json is not valid JSON.', 'Fix it, then run this again.')
  }
}

/**
 * Installs the commit-msg wrapper where git looks for hooks, and the pre-commit one when a
 * workspace of charter.json names typescript; with none that does, the kit's own pre-commit
 * wrapper is removed. A wrapper an older kit wrote, dev-kit's included, is rewritten; a project's
 * own hook is never replaced. Outside a repository, or with no git, there is nothing to install
 * into.
 */
export function needHooks() {
  const inside = ask('git', ['rev-parse', '--is-inside-work-tree'])
  if (inside === null || inside.status !== 0) return
  // git answered the ask above, so it is on PATH.
  const hooks = /** @type {Answer} */ (ask('git', ['rev-parse', '--git-path', 'hooks'])).stdout.trim()
  const root = /** @type {Answer} */ (ask('git', ['rev-parse', '--show-toplevel'])).stdout.trim()
  const typescript = namesTypescript(root)
  installHook(
    hooks,
    'commit-msg',
    true,
    WRAPPER,
    /^# (charter|dev-kit) commit-msg$/,
    'To enforce the commit rule, call node_modules/charter/core/hooks/commit-msg "$1" from it.',
  )
  installHook(
    hooks,
    'pre-commit',
    typescript,
    PRE_COMMIT_WRAPPER,
    /^# charter pre-commit$/,
    'To check formatting before a commit, call node_modules/charter/core/hooks/pre-commit from it.',
  )
}
