#!/usr/bin/env node
// Onboards a project and keeps its path-scoped rules current:
//
//   charter init [<module…>] [--workspace <dir>]   records the modules in charter.json, imports
//     [--backlog <file|github>]                    core, wires the sync hook, then syncs; records
//                                                  where the backlog lives
//   charter sync                                   mirrors the modules' rules into the project
//   charter scan <file or directory…>              runs axe-core over static HTML files
//   charter release                                shows the gates, the commits since the last
//                                                  tag and the version they propose
//   charter release notes [<version>]              prints a skeleton of the release's notes
//   charter release <X.Y.Z | patch | minor | major> bumps every copy of the version, commits and
//                                                  tags it; never pushes
//
// init adds what is missing and changes nothing that is set. Spec:
// docs/superpowers/specs/2026-10-13-foundation-design.md.
//
// .gitattributes keeps this file at LF: npm rewrites a linked bin's CRLF hashbang line, which
// left a Windows checkout's copy modified after every install.

import { spawnSync } from 'node:child_process'
import { existsSync, mkdirSync, readFileSync, statSync, writeFileSync } from 'node:fs'
import { createRequire } from 'node:module'
import { dirname, isAbsolute, join, relative, resolve, sep } from 'node:path'
import { fileURLToPath } from 'node:url'
import { parseArgs } from 'node:util'
import { KitError, findModules } from './modules.mjs'
import { cut, notes, repositoryRoot, show } from './release.mjs'
import { scan } from './scan.mjs'
import {
  backlogs,
  backlogOf,
  backlogPlace,
  backlogText,
  coreText,
  findRoot,
  manifestFile,
  normalizeWorkspace,
  plan,
  readManifest,
  sync,
} from './sync.mjs'

const kit = resolve(dirname(fileURLToPath(import.meta.url)), '..')
const usage =
  'Usage: charter init [<module…>] [--workspace <dir>] [--backlog <file|github>]  |  charter sync  |  charter scan <file or directory…>  |  charter release [notes] [<version>]'
const settingsFile = join('.claude', 'settings.json')
const coreImport = '@node_modules/charter/core/rules.md'
const ignored = '.claude/rules/charter/'
// The sync hook, in Claude Code's exec form: node runs a program that needs no shell, so the hook
// works the same under bash, PowerShell and cmd. Claude Code 2.1.139 added `args`. The program
// resolves the kit path it is given against CLAUDE_PROJECT_DIR. On a fresh clone the kit is not
// installed yet, and node alone would print its module-not-found stack where the person needs to
// read "run npm install".
const hookProgram = [
  "const { spawnSync } = require('node:child_process'), { existsSync } = require('node:fs'), { resolve } = require('node:path')",
  "const f = resolve(process.env.CLAUDE_PROJECT_DIR || process.cwd(), process.argv[1])",
  "if (!existsSync(f)) { console.error('charter: ' + f + ' is missing, so no path rule was synced. Run npm install.'); process.exit(1) }",
  "process.exit(spawnSync(process.execPath, [f, 'sync'], { stdio: 'inherit' }).status ?? 1)",
].join('\n')
// The kit's path from a settings file `up` below the root — '' at the root, '/..' in server.
const kitPath = (up = '') => `${up.replace(/^\//, '')}${up ? '/' : ''}node_modules/charter/bin/charter.mjs`
const hookArgs = (up = '') => ['-e', hookProgram, kitPath(up)]
// The shell line kits wrote before the exec form; init rewrites it where it stands.
const shellHook = (up = '') =>
  `f="$CLAUDE_PROJECT_DIR${up}/node_modules/charter/bin/charter.mjs"; if [ -f "$f" ]; then node "$f" sync; else echo "charter: $f is missing, so no path rule was synced. Run npm install." >&2; exit 1; fi`
// What still older kits wrote at the root.
const olderHookCommands = ['node "$CLAUDE_PROJECT_DIR/node_modules/charter/bin/charter.mjs" sync']
// Their TypeScript rules contradict each other on relative imports, so no workspace takes both.
const exclusive = ['node', 'react']

function fail(message, hint) {
  console.error(`✗ ${message}`)
  if (hint) console.error(`  ${hint}`)
  process.exit(1)
}

const isObject = (value) => value !== null && typeof value === 'object' && !Array.isArray(value)

function guard(action) {
  try {
    return action()
  } catch (error) {
    if (error instanceof KitError) fail(error.message, error.hint)
    throw error
  }
}

function parse(argv) {
  let parsed
  try {
    parsed = parseArgs({
      args: argv,
      allowPositionals: true,
      options: { workspace: { type: 'string' }, backlog: { type: 'string' } },
    })
  } catch (error) {
    fail(error.message, usage)
  }
  const [command, ...names] = parsed.positionals
  const flagged = parsed.values.workspace !== undefined || parsed.values.backlog !== undefined
  if (command === 'sync') {
    if (names.length > 0 || flagged) fail('sync takes no arguments.', usage)
    return { command }
  }
  if (command === 'scan') {
    if (names.length === 0 || flagged) fail('scan takes the files or directories to scan.', usage)
    return { command, paths: names }
  }
  if (command === 'release') {
    const notes = names[0] === 'notes'
    const [version, ...rest] = notes ? names.slice(1) : names
    if (flagged || rest.length > 0) fail('release takes notes, a version, or both.', usage)
    return { command, action: notes ? 'notes' : version === undefined ? 'show' : 'cut', version }
  }
  if (command !== 'init') fail(command ? `Unknown command: ${command}.` : 'No command given.', usage)
  const { workspace = '.', backlog } = parsed.values
  return { command, names: [...new Set(names)], workspace, backlog }
}

// Returns the workspace's key in charter.json. Refuses before anything is written.
function check(names, workspace, modules) {
  // Run anywhere else, the settings would land where no session reads them. The root is where
  // the kit is installed.
  if (!existsSync(join('node_modules', 'charter'))) {
    fail(
      'This is not the repository root: there is no node_modules/charter here.',
      'Run charter init at the repository root, where the kit is installed.',
    )
  }
  const unknown = names.filter((name) => !modules.has(name))
  if (unknown.length > 0) {
    fail(`Unknown module: ${unknown.join(', ')}.`, `The modules are ${[...modules.keys()].join(', ')}.`)
  }
  const dir = resolve(workspace)
  const fromRoot = relative(process.cwd(), dir)
  if (fromRoot === '..' || fromRoot.startsWith(`..${sep}`) || isAbsolute(fromRoot)) {
    fail(`${workspace} is outside this repository.`, 'Run charter init at the repository root.')
  }
  if (!existsSync(dir) || !statSync(dir).isDirectory()) {
    fail(`${workspace} is not a directory.`, 'Create the workspace first, then run this again.')
  }
  const key = normalizeWorkspace(fromRoot.split(sep).join('/'))
  if (key === '@root') fail('A workspace cannot be named @root.', 'charter uses that name for the root.')
  return key
}

function readSettings(file) {
  if (!existsSync(file)) return {}
  let settings
  try {
    settings = JSON.parse(readFileSync(file, 'utf8'))
  } catch {
    fail(`${file} is not valid JSON.`, 'Fix it, then run this again.')
  }
  if (!isObject(settings)) fail(`${file} does not hold a JSON object.`, 'Fix it, then run this again.')
  if (settings.enabledPlugins !== undefined && !isObject(settings.enabledPlugins)) {
    fail(`enabledPlugins in ${file} is not an object.`, 'Fix it, then run this again.')
  }
  if (settings.hooks !== undefined && !isObject(settings.hooks)) {
    fail(`hooks in ${file} is not an object.`, 'Fix it, then run this again.')
  }
  if (settings.hooks?.SessionStart !== undefined && !Array.isArray(settings.hooks.SessionStart)) {
    fail(`hooks.SessionStart in ${file} is not a list.`, 'Fix it, then run this again.')
  }
  if (settings.attribution !== undefined && !isObject(settings.attribution)) {
    fail(`attribution in ${file} is not an object.`, 'Fix it, then run this again.')
  }
  return settings
}

// Claude Code signs commits and pull request bodies unless attribution says otherwise. Sets only
// what is unset of the two, and returns those names. A file with includeCoAuthoredBy, the older
// setting, is left as it is, and `left` says that this leaves one of them unset.
function addAttribution(settings) {
  const missing = ['commit', 'pr'].filter((name) => !Object.hasOwn(settings.attribution ?? {}, name))
  if (Object.hasOwn(settings, 'includeCoAuthoredBy')) return { added: [], left: missing.length > 0 }
  if (missing.length > 0) {
    settings.attribution = { ...settings.attribution, ...Object.fromEntries(missing.map((name) => [name, ''])) }
  }
  return { added: missing, left: false }
}

function reportAttribution(file, { added, left }) {
  if (left) console.log(`  ${file}: left attribution out because includeCoAuthoredBy is set`)
  if (added.length > 0) console.log(`✓ ${file}: set ${added.map((name) => `attribution.${name}`).join(' and ')} to ""`)
}

// Puts the exec-form hook for `args` in the settings' SessionStart hooks, keeping every other hook,
// and rewrites a hook whose command is one of `older` where it stands rather than adding beside
// it. Says what it did: set, rewritten, added.
function addHook(settings, args, older = []) {
  const sessionStart = settings.hooks?.SessionStart ?? []
  const has = (test) =>
    sessionStart.some((entry) => Array.isArray(entry?.hooks) && entry.hooks.some((hook) => test(hook)))
  const isCurrent = (hook) =>
    hook?.command === 'node' && Array.isArray(hook.args) && JSON.stringify(hook.args) === JSON.stringify(args)
  const isOlder = (hook) => typeof hook?.command === 'string' && older.includes(hook.command)
  if (has(isCurrent)) return 'set'
  if (has(isOlder)) {
    const rewrite = (hook) => {
      if (!isOlder(hook)) return hook
      return { ...hook, command: 'node', args }
    }
    settings.hooks = {
      ...settings.hooks,
      SessionStart: sessionStart.map((entry) =>
        Array.isArray(entry?.hooks) ? { ...entry, hooks: entry.hooks.map(rewrite) } : entry,
      ),
    }
    return 'rewritten'
  }
  settings.hooks = { ...settings.hooks, SessionStart: [...sessionStart, { hooks: [{ type: 'command', command: 'node', args }] }] }
  return 'added'
}

function pluginsOf(name, modules) {
  const file = join(kit, modules.get(name), 'plugins.json')
  if (!existsSync(file)) return []
  let plugins
  try {
    plugins = JSON.parse(readFileSync(file, 'utf8'))
  } catch {
    plugins = undefined
  }
  if (!Array.isArray(plugins) || plugins.some((id) => typeof id !== 'string')) {
    throw new KitError(
      `${modules.get(name)}/plugins.json in the kit is not a list of plugin ids.`,
      'Reinstall the kit: npm install.',
    )
  }
  return plugins
}

// Appends `line` after one blank line, unless a line already reads one of `same`.
function appendLine(file, line, same = [line]) {
  const text = existsSync(file) ? readFileSync(file, 'utf8') : ''
  if (text.split(/\r?\n/).some((existing) => same.includes(existing.trim()))) return false
  const head = text.trim() === '' ? '' : `${text}${text.endsWith('\n') ? '' : '\n'}\n`
  writeFileSync(file, `${head}${line}\n`)
  return true
}

// JSON.stringify puts every array element on its own line, and Prettier joins an array that fits
// on one, so a project that checks its formatting would fail on what init writes. The project's
// own Prettier, when it has one, formats it instead, under the project's config. The config is
// read here, before anything is written.
async function jsonWriter(files) {
  let prettier
  try {
    prettier = createRequire(join(process.cwd(), 'package.json'))('prettier')
  } catch {
    return async (file, value) => writeFileSync(file, `${JSON.stringify(value, null, 2)}\n`)
  }
  const options = new Map()
  for (const file of files) {
    try {
      options.set(file, await prettier.resolveConfig(resolve(file)))
    } catch (error) {
      fail(`Prettier could not read this project's config: ${error.message}`, 'Fix it, then run this again.')
    }
  }
  return async (file, value) =>
    writeFileSync(file, await prettier.format(JSON.stringify(value, null, 2), { ...options.get(file), filepath: file }))
}

// The backlog is a real choice only where issues can work: a repository on GitHub. There init asks,
// until charter.json records an answer. It prints the question rather than prompting, since an
// agent often runs init with no terminal to answer in. Spec:
// docs/superpowers/specs/2026-10-30-backlog-switch-design.md.
function askBacklog(manifest, names, workspace) {
  if (manifest.backlog !== undefined) return
  const origin = spawnSync('git', ['remote', 'get-url', 'origin'], { encoding: 'utf8' })
  if (origin.status !== 0 || !/(^|[@/])github\.com[:/]/.test(origin.stdout.trim())) return
  const args = [...names, ...(workspace === '.' ? [] : ['--workspace', workspace]), '--backlog'].join(' ')
  console.log('? This repository is on GitHub, and its backlog is docs/backlog.md, the default. Choose:')
  console.log(`    GitHub issues:   npx --no charter init ${args} github`)
  console.log(`    keep the file:   npx --no charter init ${args} file`)
}

async function init({ names, workspace, backlog }) {
  const modules = guard(() => findModules(kit))
  const key = check(names, workspace, modules)
  if (backlog !== undefined && !backlogs.includes(backlog)) {
    fail(`--backlog ${backlog} is not a place for the backlog.`, 'It takes "file" or "github".')
  }
  const settings = readSettings(settingsFile)
  // A session started in a workspace reads the workspace's settings, never the root's, so the
  // workspace gets its own sync hook, reaching the root's kit one .. per level up. Spec:
  // docs/superpowers/specs/2026-10-15-workspace-sessions-design.md.
  const wsSettingsFile = key === '.' ? null : join(...key.split('/'), settingsFile)
  const wsSettings = wsSettingsFile ? readSettings(wsSettingsFile) : null
  const manifest = existsSync(manifestFile) ? guard(() => readManifest(process.cwd())) : { workspaces: {} }
  if (backlog !== undefined && manifest.backlog !== undefined && manifest.backlog !== backlog) {
    fail(
      `${manifestFile} already keeps the backlog in ${backlogPlace[manifest.backlog]}.`,
      `init changes nothing that is set: edit "backlog" in ${manifestFile} to move it.`,
    )
  }
  const newBacklog = backlog !== undefined && manifest.backlog === undefined
  const recorded = Object.keys(manifest.workspaces).find((k) => normalizeWorkspace(k) === key) ?? key
  const current = manifest.workspaces[recorded] ?? []
  const merged = [...current, ...names.filter((name) => !current.includes(name))]
  const clash = exclusive.filter((name) => merged.includes(name))
  if (clash.length > 1) {
    fail(
      `${clash.join(' and ')} cannot share a workspace.`,
      'Their TypeScript rules contradict each other. Give each its own: charter init <module…> --workspace <dir>.',
    )
  }
  // sync runs after the writes below, so what it would refuse — another recorded workspace that
  // is gone, a module the kit no longer has — is refused here, before them.
  const next = { ...manifest, workspaces: { ...manifest.workspaces, [recorded]: merged } }
  guard(() => plan(process.cwd(), kit, next))
  const plugins = guard(() => [...new Set(merged.flatMap((name) => pluginsOf(name, modules)))])
  const writeJson = await jsonWriter([manifestFile, settingsFile, ...(wsSettingsFile ? [wsSettingsFile] : [])])

  // Nothing has been written up to here.
  const newWorkspace = !(recorded in manifest.workspaces) || merged.length > current.length
  if (newWorkspace || newBacklog) {
    manifest.workspaces[recorded] = merged
    if (newBacklog) manifest.backlog = backlog
    await writeJson(manifestFile, manifest)
  }
  if (newWorkspace) console.log(`✓ ${manifestFile}: ${recorded} — ${merged.length > 0 ? merged.join(', ') : 'core only'}`)
  else console.log(`  ${manifestFile} already has ${recorded} with these modules`)
  if (newBacklog) console.log(`✓ ${manifestFile}: the backlog in ${backlogPlace[backlog]}`)
  else if (backlog !== undefined) console.log(`  ${manifestFile} already keeps the backlog in ${backlogPlace[backlog]}`)

  const enabled = settings.enabledPlugins ?? {}
  const newPlugins = plugins.filter((id) => !Object.hasOwn(enabled, id))
  if (newPlugins.length > 0) {
    settings.enabledPlugins = { ...enabled, ...Object.fromEntries(newPlugins.map((id) => [id, true])) }
  }
  const hook = addHook(settings, hookArgs(), [shellHook(), ...olderHookCommands])
  const attribution = addAttribution(settings)
  if (newPlugins.length > 0 || hook !== 'set' || attribution.added.length > 0) {
    mkdirSync('.claude', { recursive: true })
    await writeJson(settingsFile, settings)
  }
  for (const id of plugins) console.log(newPlugins.includes(id) ? `✓ enabled ${id}` : `  ${id} already set`)
  if (hook === 'set') console.log('  the sync hook is already set')
  else if (hook === 'rewritten') console.log(`✓ ${settingsFile}: rewrote the sync hook an older kit wrote`)
  else console.log(`✓ ${settingsFile}: SessionStart runs charter sync`)
  reportAttribution(settingsFile, attribution)

  if (wsSettingsFile) {
    const wsUp = '/..'.repeat(key.split('/').length)
    const wsHook = addHook(wsSettings, hookArgs(wsUp), [shellHook(wsUp)])
    // The workspace's plugins are turned on where its sessions read them, as at the root; the
    // install need_plugins makes for the root serves them.
    const wsEnabled = wsSettings.enabledPlugins ?? {}
    const wsNewPlugins = plugins.filter((id) => !Object.hasOwn(wsEnabled, id))
    if (wsNewPlugins.length > 0) {
      wsSettings.enabledPlugins = { ...wsEnabled, ...Object.fromEntries(wsNewPlugins.map((id) => [id, true])) }
    }
    const wsAttribution = addAttribution(wsSettings)
    if (wsHook !== 'set' || wsNewPlugins.length > 0 || wsAttribution.added.length > 0) {
      mkdirSync(dirname(wsSettingsFile), { recursive: true })
      await writeJson(wsSettingsFile, wsSettings)
    }
    for (const id of wsNewPlugins) console.log(`✓ ${wsSettingsFile}: enabled ${id}`)
    if (wsHook === 'set') console.log(`  ${wsSettingsFile} already has the sync hook`)
    else if (wsHook === 'rewritten') console.log(`✓ ${wsSettingsFile}: rewrote the sync hook an older kit wrote`)
    else console.log(`✓ ${wsSettingsFile}: SessionStart runs charter sync from the workspace`)
    reportAttribution(wsSettingsFile, wsAttribution)
  }

  console.log(appendLine('CLAUDE.md', coreImport) ? `✓ CLAUDE.md: ${coreImport}` : `  CLAUDE.md already has ${coreImport}`)
  const ignoredNow = appendLine('.gitignore', ignored, [ignored, ignored.slice(0, -1)])
  console.log(ignoredNow ? `✓ .gitignore: ${ignored}` : `  .gitignore already has ${ignored}`)

  guard(() => sync(process.cwd(), kit))
  console.log('✓ synced the path-scoped rules')

  // core carries the commit rule, and every project loads core, so every init installs the hook.
  // The Node form of the preflight needs no bash; a failure in either stops init with its own
  // message, as die does. Loaded here, not above: sync, the session-start hook, never needs it.
  const { needHooks, needPlugins } = await import('../core/lib.mjs')
  needPlugins()
  needHooks()
  askBacklog(manifest, names, workspace)
  process.exit(0)
}

const options = parse(process.argv.slice(2))
if (options.command === 'sync') {
  // A hook runs with CLAUDE_PROJECT_DIR set to the directory the session started in: the root, or
  // a workspace whose own hook this is. By hand, sync starts from the working directory. Either
  // way the root is the nearest directory upwards that holds charter.json.
  const start = resolve(process.env.CLAUDE_PROJECT_DIR || process.cwd())
  const root = guard(() => findRoot(start))
  const { wroteSkill } = guard(() => sync(root, kit))
  const backlog = backlogOf(guard(() => readManifest(root)))
  // Below the root, the root CLAUDE.md's import of core does not reach the session, and the hook's
  // stdout does. Spec: docs/superpowers/specs/2026-10-15-workspace-sessions-design.md. At the root
  // the import carries core but for the backlog form, which charter.json chooses.
  const hooked = Boolean(process.env.CLAUDE_PROJECT_DIR)
  const where = relative(root, start).split(sep).join('/')
  const context = !hooked
    ? undefined
    : start !== root
      ? `charter: this session started in ${where}/, below the repository root, where CLAUDE.md's import of core does not reach. core's rules follow.\n\n${coreText(kit, backlog)}`
      : `charter: this project keeps its backlog in ${backlogPlace[backlog]}. core's backlog rule follows.\n\n${backlogText(kit, backlog)}`
  // A skills directory this hook created is not scanned by its session unless the hook asks.
  if (hooked && wroteSkill) {
    const output = { hookEventName: 'SessionStart', reloadSkills: true, ...(context && { additionalContext: context }) }
    console.log(JSON.stringify({ hookSpecificOutput: output }))
  } else if (context) {
    console.log(context)
  }
  process.exit(0)
}
if (options.command === 'scan') {
  let failed
  try {
    failed = await scan(process.cwd(), options.paths)
  } catch (error) {
    if (error instanceof KitError) fail(error.message, error.hint)
    throw error
  }
  process.exit(failed > 0 ? 1 : 0)
}
if (options.command === 'release') {
  const root = guard(() => repositoryRoot(process.cwd()))
  if (options.action === 'show') process.exit(guard(() => show(root)) ? 0 : 1)
  guard(() => (options.action === 'notes' ? notes(root, options.version) : cut(root, options.version)))
  process.exit(0)
}
await init(options)
