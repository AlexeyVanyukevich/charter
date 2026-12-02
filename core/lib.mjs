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
import { existsSync, realpathSync, writeSync } from 'node:fs'
import { posix, win32 } from 'node:path'

// ── output ───────────────────────────────────────────────────────────────────

/** The colours for a stream that is, or is not, a terminal: lib.sh's escapes, or nothing. */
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
const writer = (stream, fd) => (text) => (stream.isTTY ? stream.write(text) : writeSync(fd, text))
const out = writer(process.stdout, 1)
const err = writer(process.stderr, 2)

export function step(text) {
  out(`${BOLD}→ ${text}${OFF}\n`)
}

export function ok(text) {
  out(`${GREEN}✓ ${text}${OFF}\n`)
}

export function note(text) {
  out(`${DIM}  ${text}${OFF}\n`)
}

/** Fail with an instruction, not just a symptom: the hint is what to do about it. Exits 1. */
export function die(message, hint) {
  err(`${RED}✗ ${message}${OFF}\n`)
  if (hint !== undefined) err(`${YELLOW}  ${hint}${OFF}\n`)
  process.exit(1)
}

// ── starting programs ────────────────────────────────────────────────────────

/** This machine, as startOf and npmScript read it. */
const here = () => ({
  platform: process.platform,
  env: process.env,
  execPath: process.execPath,
  exists: existsSync,
  realpath: realpathSync,
})

const pathOf = (platform) => (platform === 'win32' ? win32 : posix)

/** `PATH` as the environment holds it: Windows' own variable may be spelt `Path`. */
function searchPath(where) {
  const value = where.env.PATH ?? where.env.Path ?? ''
  return value.split(where.platform === 'win32' ? ';' : ':').filter((dir) => dir !== '')
}

/**
 * The file `name` names on `PATH`, or null. On Windows only a name with an extension from
 * `PATHEXT` is a program, as Node's own search has it: an extensionless file is passed over.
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
 */
export function npmScript(which, where = here()) {
  const p = pathOf(where.platform)
  const script = which === 'npx' ? 'npx-cli.js' : 'npm-cli.js'
  const bundled = (dir) => p.join(dir, 'node_modules', 'npm', 'bin', script)
  const prefixed = (dir) => p.join(dir, '..', 'lib', 'node_modules', 'npm', 'bin', script)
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

/** The program of a cmd.exe line: its metacharacters escaped once. */
const cmdProgram = (file) => file.replace(CMD_META, '^$1')

/**
 * One argument of a cmd.exe line that starts a `.cmd` or `.bat`: quoted as Windows programs read
 * a command line (backslashes before a quote doubled, the quote escaped), then its metacharacters
 * escaped twice, as cmd reads the line once and the batch file's `%*` again.
 */
function cmdArgument(arg) {
  const quoted = `"${String(arg)
    .replace(/(\\*)"/g, '$1$1\\"')
    .replace(/(\\*)$/, '$1$1')}"`
  return quoted.replace(CMD_META, '^$1').replace(CMD_META, '^$1')
}

/**
 * How to start `name` with `args`, as data: `{ file, args, viaCmd }`, or null when `name` is not
 * on `PATH`. npm and npx are the running Node with npm's own script (and throw as npmScript does).
 * Anything else is the file PATH gives. On Windows a `.cmd` or `.bat` (Claude Code installed with
 * npm) cannot start without a shell, so it goes through cmd.exe, every argument escaped so it
 * arrives as given: start it with `windowsVerbatimArguments: viaCmd`, which hands cmd the line
 * exactly as built here.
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

/** spawnSync of a start, with the options it needs on top of the caller's. */
function spawnStart(start, options) {
  return spawnSync(start.file, start.args, {
    windowsHide: true,
    ...options,
    windowsVerbatimArguments: start.viaCmd,
  })
}

/**
 * Asks a program a question: its status and output, or null when it is not on `PATH`. The
 * answer is the point, so neither a missing program nor a failure stops anything.
 */
export function ask(name, args = [], options = {}) {
  const start = startOf(name, args)
  if (start === null) return null
  const result = spawnStart(start, { encoding: 'utf8', ...options })
  return { status: result.status, stdout: result.stdout ?? '', stderr: result.stderr ?? '' }
}

/**
 * Runs a program on the caller's terminal and returns its status. A program that is not on
 * `PATH`, or that cannot start, stops the script naming it.
 */
export function run(name, args = [], options = {}) {
  let start
  try {
    start = startOf(name, args)
  } catch (error) {
    die(error.message, 'Install Node with its npm, or put npm on PATH.')
  }
  if (start === null) die(`${name} is not on PATH.`, `Install ${name}, then run this again.`)
  const result = spawnStart(start, { stdio: 'inherit', ...options })
  if (result.error) die(`${name} could not be started: ${result.error.message}`)
  return result.status ?? 1
}
