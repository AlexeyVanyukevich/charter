// How core/lib.mjs starts a program, as data: startOf, npmScript and colours, each a dataset
// over an injected machine, so every OS's rows run on any OS. On Windows one real `.cmd` is then
// started through cmd.exe, end to end. Run by checks/52-start.sh.

import { mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { ask, colours, isPlainPluginId, npmScript, startOf } from '../core/lib.mjs'

let failed = 0
const check = (name, actual, expected) => {
  const a = JSON.stringify(actual)
  const e = JSON.stringify(expected)
  if (a !== e) {
    console.log(`  ✗ ${name}: got ${a}, wanted ${e}`)
    failed += 1
  }
}

/** A machine: its files, its links (path → real path) and its environment. */
const machine = ({ platform, files, links = {}, env, execPath }) => ({
  platform,
  env,
  execPath,
  exists: (path) => files.includes(path),
  realpath: (path) => {
    if (path in links) return links[path]
    if (files.includes(path)) return path
    throw Object.assign(new Error(`ENOENT: ${path}`), { code: 'ENOENT' })
  },
})

const PATHEXT = '.COM;.EXE;.BAT;.CMD'
const WIN_NODE = 'C:\\Program Files\\nodejs'
const winInstaller = machine({
  platform: 'win32',
  files: [`${WIN_NODE}\\npm.cmd`, `${WIN_NODE}\\node_modules\\npm\\bin\\npm-cli.js`, `${WIN_NODE}\\node_modules\\npm\\bin\\npx-cli.js`],
  env: { Path: WIN_NODE, PATHEXT },
  execPath: `${WIN_NODE}\\node.exe`,
})

// ── npmScript ────────────────────────────────────────────────────────────────

const NVM = '/home/u/.nvm/versions/node/v24.18.0'
const BREW = '/opt/homebrew'
const VOLTA_NODE = '/home/u/.volta/tools/image/node/24.18.0'
const SCRIPT_ROWS = [
  { name: "Windows, Node's own installer", where: winInstaller, which: 'npm', is: `${WIN_NODE}\\node_modules\\npm\\bin\\npm-cli.js` },
  { name: "Windows, Node's own installer, npx", where: winInstaller, which: 'npx', is: `${WIN_NODE}\\node_modules\\npm\\bin\\npx-cli.js` },
  {
    name: 'Ubuntu, nvm: npm a symlink to its script',
    where: machine({
      platform: 'linux',
      files: [`${NVM}/bin/npm`, `${NVM}/lib/node_modules/npm/bin/npm-cli.js`, `${NVM}/lib/node_modules/npm/bin/npx-cli.js`],
      links: { [`${NVM}/bin/npm`]: `${NVM}/lib/node_modules/npm/bin/npm-cli.js` },
      env: { PATH: `/usr/bin:${NVM}/bin` },
      execPath: `${NVM}/bin/node`,
    }),
    which: 'npx',
    is: `${NVM}/lib/node_modules/npm/bin/npx-cli.js`,
  },
  {
    name: 'macOS, Homebrew: npm in a prefix whose lib holds npm',
    where: machine({
      platform: 'darwin',
      files: [`${BREW}/bin/npm`, `${BREW}/lib/node_modules/npm/bin/npm-cli.js`],
      env: { PATH: `${BREW}/bin:/usr/bin` },
      execPath: `${BREW}/bin/node`,
    }),
    which: 'npm',
    is: `${BREW}/lib/node_modules/npm/bin/npm-cli.js`,
  },
  {
    name: "a version manager's shim, with npm_execpath",
    where: machine({
      platform: 'linux',
      files: ['/home/u/.volta/bin/npm', '/home/u/.volta/bin/volta-shim', `${VOLTA_NODE}/lib/node_modules/npm/bin/npm-cli.js`],
      links: { '/home/u/.volta/bin/npm': '/home/u/.volta/bin/volta-shim' },
      env: { PATH: '/home/u/.volta/bin', npm_execpath: `${VOLTA_NODE}/lib/node_modules/npm/bin/npm-cli.js` },
      execPath: '/usr/bin/node',
    }),
    which: 'npm',
    is: `${VOLTA_NODE}/lib/node_modules/npm/bin/npm-cli.js`,
  },
  {
    name: "a version manager's shim, without npm_execpath: the npm beside the running Node",
    where: machine({
      platform: 'linux',
      files: ['/home/u/.volta/bin/npm', '/home/u/.volta/bin/volta-shim', `${VOLTA_NODE}/lib/node_modules/npm/bin/npm-cli.js`],
      links: { '/home/u/.volta/bin/npm': '/home/u/.volta/bin/volta-shim' },
      env: { PATH: '/home/u/.volta/bin' },
      execPath: `${VOLTA_NODE}/bin/node`,
    }),
    which: 'npm',
    is: `${VOLTA_NODE}/lib/node_modules/npm/bin/npm-cli.js`,
  },
  {
    name: 'Windows, no npm on PATH: only the npm bundled with the running Node',
    where: machine({
      platform: 'win32',
      files: ['C:\\nodejs\\node_modules\\npm\\bin\\npm-cli.js'],
      env: { Path: 'C:\\Windows', PATHEXT },
      execPath: 'C:\\nodejs\\node.exe',
    }),
    which: 'npm',
    is: 'C:\\nodejs\\node_modules\\npm\\bin\\npm-cli.js',
  },
]
for (const row of SCRIPT_ROWS) check(`npmScript: ${row.name}`, npmScript(row.which, row.where), row.is)

try {
  npmScript('npm', machine({ platform: 'linux', files: [], env: { PATH: '/usr/bin' }, execPath: '/usr/bin/node' }))
  check('npmScript: nothing found throws', 'returned', 'threw')
} catch (error) {
  check('npmScript: nothing found names what it searched', /looked at .*\/usr\/lib\/node_modules\/npm\/bin\/npm-cli\.js/.test(error.message), true)
}

// ── startOf ──────────────────────────────────────────────────────────────────

const winTools = machine({
  platform: 'win32',
  files: ['C:\\bin\\docker.exe', 'C:\\bin\\claude.cmd', 'C:\\bin\\old.bat', 'C:\\bin\\gh'],
  env: { PATH: 'C:\\bin', PATHEXT, ComSpec: 'C:\\Windows\\system32\\cmd.exe' },
  execPath: 'C:\\nodejs\\node.exe',
})
const CMD = 'C:\\Windows\\system32\\cmd.exe'
const START_ROWS = [
  { name: 'Windows, an .exe starts directly', where: winTools, program: 'docker', args: ['info'], is: { file: 'C:\\bin\\docker.exe', args: ['info'], viaCmd: false } },
  {
    name: 'Windows, a .cmd goes through cmd.exe, each argument quoted, its quotes escaped twice',
    where: winTools,
    program: 'claude',
    args: ['plugin', 'list', '--json'],
    is: { file: CMD, args: ['/d', '/s', '/c', '"C:\\bin\\claude.cmd ^^^"plugin^^^" ^^^"list^^^" ^^^"--json^^^""'], viaCmd: true },
  },
  {
    name: "Windows, cmd's own characters in an argument are escaped twice: %OS% is not expanded",
    where: winTools,
    program: 'claude',
    args: ['%OS%', 'a b&c'],
    is: { file: CMD, args: ['/d', '/s', '/c', '"C:\\bin\\claude.cmd ^^^"^^^%OS^^^%^^^" ^^^"a^^^ b^^^&c^^^""'], viaCmd: true },
  },
  {
    name: 'Windows, a quote in an argument, and backslashes before it and at the end, as a program reads them',
    where: winTools,
    program: 'claude',
    args: ['say "hi"', 'C:\\dir\\', 'a\\"b'],
    is: { file: CMD, args: ['/d', '/s', '/c', '"C:\\bin\\claude.cmd ^^^"say^^^ \\^^^"hi\\^^^"^^^" ^^^"C:\\dir\\\\^^^" ^^^"a\\\\\\^^^"b^^^""'], viaCmd: true },
  },
  {
    name: 'Windows, a .cmd in a folder with a space: the program escaped once',
    where: machine({ platform: 'win32', files: ['C:\\Program Files\\tool\\claude.cmd'], env: { Path: 'C:\\Program Files\\tool', PATHEXT }, execPath: 'C:\\nodejs\\node.exe' }),
    program: 'claude',
    args: ['-v'],
    is: { file: 'cmd.exe', args: ['/d', '/s', '/c', '"C:\\Program^ Files\\tool\\claude.cmd ^^^"-v^^^""'], viaCmd: true },
  },
  { name: 'Windows, a .bat goes through cmd.exe', where: winTools, program: 'old', args: [], is: { file: CMD, args: ['/d', '/s', '/c', '"C:\\bin\\old.bat"'], viaCmd: true } },
  { name: 'Windows, an extensionless file is no program', where: winTools, program: 'gh', args: [], is: null },
  { name: 'Windows, a program not on PATH', where: winTools, program: 'git', args: [], is: null },
  {
    name: 'Windows, npm is the running Node with its script, no shell',
    where: winInstaller,
    program: 'npm',
    args: ['install'],
    is: { file: `${WIN_NODE}\\node.exe`, args: [`${WIN_NODE}\\node_modules\\npm\\bin\\npm-cli.js`, 'install'], viaCmd: false },
  },
  {
    name: 'Windows, npx is the running Node with its script, no shell',
    where: winInstaller,
    program: 'npx',
    args: ['charter', 'init'],
    is: { file: `${WIN_NODE}\\node.exe`, args: [`${WIN_NODE}\\node_modules\\npm\\bin\\npx-cli.js`, 'charter', 'init'], viaCmd: false },
  },
  {
    name: 'Ubuntu, a program on PATH',
    where: machine({ platform: 'linux', files: ['/opt/bin/docker'], env: { PATH: '/usr/bin:/opt/bin' }, execPath: '/usr/bin/node' }),
    program: 'docker',
    args: ['info'],
    is: { file: '/opt/bin/docker', args: ['info'], viaCmd: false },
  },
  {
    name: 'Ubuntu, a program not on PATH',
    where: machine({ platform: 'linux', files: [], env: { PATH: '/usr/bin' }, execPath: '/usr/bin/node' }),
    program: 'docker',
    args: [],
    is: null,
  },
]
for (const row of START_ROWS) check(`startOf: ${row.name}`, startOf(row.program, row.args, row.where), row.is)

// ── plugin ids ───────────────────────────────────────────────────────────────

// needPlugins refuses an id outside this pattern before a claude.cmd sees it.
const PLUGIN_ROWS = [
  { id: 'superpowers@claude-plugins-official', plain: true },
  { id: 'a.b_c-9@my-market.2', plain: true },
  { id: 'noat', plain: false },
  { id: '@market', plain: false },
  { id: 'name@', plain: false },
  { id: 'a@b@c', plain: false },
  { id: 'a b@m', plain: false },
  { id: 'a&b@m', plain: false },
  { id: 'a%OS%@m', plain: false },
  { id: 'a^b@m', plain: false },
  { id: 'a|b@m', plain: false },
  { id: 'a"b@m', plain: false },
  { id: 'a/b@m', plain: false },
  { id: 'é@m', plain: false },
  { id: 'a@m\n', plain: false },
]
for (const row of PLUGIN_ROWS) check(`isPlainPluginId: ${JSON.stringify(row.id)}`, isPlainPluginId(row.id), row.plain)

// ── colours ──────────────────────────────────────────────────────────────────

check('colours on a terminal', colours(true), { BOLD: '\x1b[1m', DIM: '\x1b[2m', RED: '\x1b[31m', GREEN: '\x1b[32m', YELLOW: '\x1b[33m', OFF: '\x1b[0m' })
check('colours elsewhere', colours(false), { BOLD: '', DIM: '', RED: '', GREEN: '', YELLOW: '', OFF: '' })

// ── a real .cmd, through cmd.exe ─────────────────────────────────────────────

// Each argument a real .cmd must hand on as given, as npm's shim for Claude Code hands its own to
// Node: cmd's own characters, a variable's spelling, quotes and backslashes.
const REAL_ARGS = [
  'plugin',
  'two words',
  'a@b',
  '%OS%',
  '%',
  'a&b',
  'a|b',
  'x^y',
  '(paren)',
  '<in>out',
  'semi;colon,comma',
  '!bang!',
  'say "hi"',
  'trail\\',
  'C:\\dir\\x',
  '*?',
  '',
]

let real = 0
if (process.platform === 'win32') {
  // A folder with a space and parentheses, as a user's own folder may have.
  const dir = mkdtempSync(join(tmpdir(), 'charter start (x) '))
  writeFileSync(join(dir, 'argv.cjs'), "require('fs').writeFileSync(__dirname + '/argv.json', JSON.stringify(process.argv.slice(2)))\n")
  // Shaped as npm's shim: Node, a script beside the .cmd, then %*.
  writeFileSync(join(dir, 'shim.cmd'), `@"${process.execPath}" "%~dp0argv.cjs" %*\r\n`)
  const before = process.env.PATH
  process.env.PATH = `${dir};${before}`
  try {
    const answer = ask('shim', REAL_ARGS)
    check('a real .cmd exits 0', answer?.status, 0)
    let got = null
    try {
      got = JSON.parse(readFileSync(join(dir, 'argv.json'), 'utf8'))
    } catch {
      // Not written: the line never reached Node; got stays null.
    }
    check(`a real .cmd hands on its arguments as given (stderr: ${answer?.stderr.trim()})`, got, REAL_ARGS)
  } finally {
    process.env.PATH = before
    rmSync(dir, { recursive: true, force: true })
  }
  real = 1
}

if (failed > 0) process.exit(1)
console.log(
  `  ✓ ${SCRIPT_ROWS.length + 1} npm script rows, ${START_ROWS.length} start rows, ${PLUGIN_ROWS.length} plugin id rows and 2 colour rows hold${real ? `, and a real .cmd started through cmd.exe handed on ${REAL_ARGS.length} arguments as given` : ''}`,
)
