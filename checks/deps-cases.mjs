// Whether node_modules needs `npm install`, as data: each row a project's package-lock.json, npm's
// record of its last install (node_modules/.package-lock.json), whether node_modules exists, and
// the verdict with the note it prints. Run by checks/50-lib.sh:
//
//   node checks/deps-cases.mjs <dir>
//
// It checks depsVerdict against every row, then writes each row as a project, <dir>/<n>/, with
// <dir>/<n>.name and <dir>/<n>.expected: the exact stdout need_deps prints there, in either form,
// with the checks' npm stub. 50-lib.sh runs both forms in each.

import { mkdirSync, writeFileSync } from 'node:fs'
import { join } from 'node:path'
import { depsVerdict } from '../core/lib.mjs'

const P = 'node_modules does not match package-lock.json: '

/** A package from the registry, as npm writes its entry. */
const registry = (name, version, more = {}) => ({
  version,
  resolved: `https://registry.npmjs.org/${name}/-/${name.split('/').pop()}-${version}.tgz`,
  integrity: `sha512-${name}-${version}`,
  license: 'MIT',
  ...more,
})
const kit = (commit) => ({
  version: '3.8.0',
  resolved: `git+ssh://git@github.com/owner/charter.git#${commit}`,
  dev: true,
  license: 'UNLICENSED',
})
const a = registry('a', '1.0.0')
const b = registry('b', '2.0.0')
const base = { 'node_modules/a': a, 'node_modules/b': b }

const root = { name: 'project', version: '1.0.0', devDependencies: { a: '^1.0.0', b: '^2.0.0' } }
const lockOf = (packages) => ({ name: 'project', version: '1.0.0', lockfileVersion: 3, requires: true, packages: { '': root, ...packages } })
const recordOf = (packages) => ({ name: 'project', version: '1.0.0', lockfileVersion: 3, requires: true, packages })

const conflicted = `{
  "name": "project",
  "lockfileVersion": 3,
  "requires": true,
  "packages": {
<<<<<<< HEAD
    "node_modules/a": { "version": "1.0.0" },
=======
    "node_modules/a": { "version": "1.1.0" },
>>>>>>> feature
    "node_modules/b": { "version": "2.0.0" }
  }
}
`

const rows = [
  { name: 'current, the root entry only in the lockfile', lock: lockOf(base), record: recordOf(base), modules: true, install: false },
  {
    name: "the board project's pull, a workspace added",
    lock: lockOf({
      ...base,
      'node_modules/@board/platform': { resolved: 'platform', link: true },
      platform: { name: '@board/platform', devDependencies: { a: '^1.0.0' } },
    }),
    record: recordOf(base),
    modules: true,
    install: true,
    note: `${P}node_modules/@board/platform is not installed (2 differences)`,
  },
  {
    name: 'a version changed',
    lock: lockOf({ ...base, 'node_modules/a': { ...a, version: '1.1.0' } }),
    record: recordOf(base),
    modules: true,
    install: true,
    note: `${P}node_modules/a is installed at a different version or source (1 difference)`,
  },
  {
    name: "resolved changed with the same version, the kit's git commit",
    lock: lockOf({ ...base, 'node_modules/charter': kit('bbbb') }),
    record: recordOf({ ...base, 'node_modules/charter': kit('aaaa') }),
    modules: true,
    install: true,
    note: `${P}node_modules/charter is installed at a different version or source (1 difference)`,
  },
  {
    name: 'version and resolved both changed, one difference',
    lock: lockOf({ ...base, 'node_modules/a': registry('a', '1.1.0') }),
    record: recordOf(base),
    modules: true,
    install: true,
    note: `${P}node_modules/a is installed at a different version or source (1 difference)`,
  },
  {
    name: 'a path only in the record',
    lock: lockOf(base),
    record: recordOf({ ...base, 'node_modules/c': registry('c', '3.0.0') }),
    modules: true,
    install: true,
    note: `${P}node_modules/c is installed and is not in package-lock.json (1 difference)`,
  },
  {
    name: 'one path added and another removed, the lockfile first',
    lock: lockOf({ ...base, 'node_modules/d': registry('d', '4.0.0') }),
    record: recordOf({ ...base, 'node_modules/c': registry('c', '3.0.0') }),
    modules: true,
    install: true,
    note: `${P}node_modules/d is not installed (2 differences)`,
  },
  {
    name: 'a changed path before a missing one, in lockfile order',
    lock: lockOf({ ...base, 'node_modules/a': registry('a', '1.1.0'), 'node_modules/e': registry('e', '5.0.0') }),
    record: recordOf(base),
    modules: true,
    install: true,
    note: `${P}node_modules/a is installed at a different version or source (2 differences)`,
  },
  {
    name: 'an optional package for another platform, skipped',
    lock: lockOf({
      ...base,
      'node_modules/@esbuild/linux-x64': registry('@esbuild/linux-x64', '0.28.2', { optional: true, os: ['linux'], cpu: ['x64'] }),
    }),
    record: recordOf(base),
    modules: true,
    install: false,
  },
  {
    name: 'only license and engines differ',
    lock: lockOf({ ...base, 'node_modules/a': { ...a, license: 'ISC', engines: { node: '>=18' } } }),
    record: recordOf(base),
    modules: true,
    install: false,
  },
  { name: 'no node_modules, a lockfile of packages', lock: lockOf(base), record: null, modules: false, install: true },
  { name: 'no node_modules, a lockfile of only its root', lock: lockOf({}), record: null, modules: false, install: false },
  {
    name: 'node_modules with no record, a lockfile of packages',
    lock: lockOf(base),
    record: null,
    modules: true,
    install: true,
    note: 'node_modules/.package-lock.json is missing',
  },
  { name: 'node_modules with no record, a lockfile of only its root', lock: lockOf({}), record: null, modules: true, install: false },
  {
    name: 'conflict markers, a record that otherwise matches',
    lock: conflicted,
    record: recordOf(base),
    modules: true,
    install: true,
    note: 'package-lock.json could not be read',
  },
  {
    name: 'conflict markers, no node_modules',
    lock: conflicted,
    record: null,
    modules: false,
    install: true,
    note: 'package-lock.json could not be read',
  },
  {
    name: 'a lockfile with no packages object',
    lock: { name: 'project', version: '1.0.0', lockfileVersion: 1, requires: true, dependencies: { a: { version: '1.0.0' } } },
    record: recordOf(base),
    modules: true,
    install: true,
    note: 'package-lock.json could not be read',
  },
  {
    name: 'a record that is not JSON',
    lock: lockOf(base),
    record: '{ "packages": {',
    modules: true,
    install: true,
    note: 'node_modules/.package-lock.json could not be read',
  },
  {
    name: 'both unreadable',
    lock: conflicted,
    record: '{ "packages": {',
    modules: true,
    install: true,
    note: 'package-lock.json could not be read',
  },
  { name: 'no lockfile, node_modules', lock: null, record: recordOf(base), modules: true, install: false },
  { name: 'no lockfile, no node_modules', lock: null, record: null, modules: false, install: true },
]

const text = (content) => (content === null || typeof content === 'string' ? content : `${JSON.stringify(content, null, 2)}\n`)

const dir = process.argv[2]
if (!dir) {
  console.error('deps-cases: name the directory to write the rows into')
  process.exit(2)
}

let failed = 0
rows.forEach((row, index) => {
  const expected = row.install ? { note: row.note ?? null } : null
  const actual = depsVerdict(text(row.lock), text(row.record), row.modules)
  if (JSON.stringify(actual) !== JSON.stringify(expected)) {
    console.log(`  ✗ depsVerdict, ${row.name}: got ${JSON.stringify(actual)}, wanted ${JSON.stringify(expected)}`)
    failed += 1
  }

  const n = String(index + 1).padStart(2, '0')
  const project = join(dir, n)
  mkdirSync(project, { recursive: true })
  if (row.lock !== null) writeFileSync(join(project, 'package-lock.json'), text(row.lock))
  if (row.modules) mkdirSync(join(project, 'node_modules'))
  if (row.record !== null) writeFileSync(join(project, 'node_modules', '.package-lock.json'), text(row.record))
  writeFileSync(join(dir, `${n}.name`), row.name)
  const lines = row.install ? ['→ Installing dependencies', ...(row.note ? [`  ${row.note}`] : []), 'npm install token=none'] : []
  writeFileSync(join(dir, `${n}.expected`), lines.map((line) => `${line}\n`).join(''))
})
process.exit(failed === 0 ? 0 : 1)
