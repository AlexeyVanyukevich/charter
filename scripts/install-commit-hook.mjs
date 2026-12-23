#!/usr/bin/env node
// Installs the commit-msg hook in the kit's own checkout, run by a SessionStart hook in
// .claude/settings.json. need_hooks cannot: its wrapper calls the kit installed in node_modules,
// which this checkout does not have. Git gives hooks to every clone anew, so each installs one.

import { execFileSync } from 'node:child_process'
import { accessSync, chmodSync, constants, lstatSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs'
import path from 'node:path'

// Not need_hooks' marker: neither installer may take the other's wrapper for its own.
const MARKER = '# charter-own commit-msg'

// Git runs a hook at the top of the working tree being committed in, so a linked worktree is
// judged by its own copy of the rule. A template literal has LF line ends even from a CRLF file.
const WRAPPER = `#!/bin/sh
${MARKER}
f=core/hooks/commit-msg
if [ ! -f "$f" ]; then
  echo "charter: $f is missing, so this message was not checked." >&2
  exit 0
fi
exec bash "$f" "$@"
`

const root = path.dirname(import.meta.dirname)

// Where git looks for the hooks of the repository that holds this file, as git names it, or
// undefined outside a repository and without git.
function hooksDirectory() {
  // Each of these would point git at another repository than the one at `root`.
  const { GIT_DIR, GIT_WORK_TREE, GIT_COMMON_DIR, ...env } = process.env
  try {
    return execFileSync('git', ['rev-parse', '--git-path', 'hooks'], {
      cwd: root,
      env,
      encoding: 'utf8',
      stdio: ['ignore', 'pipe', 'ignore'],
    }).replace(/\r?\n$/, '')
  } catch {
    return undefined
  }
}

// The hook's text: null when there is none, and empty for one that cannot be read, such as a
// dangling link, which is still not ours to replace.
function read(file) {
  try {
    lstatSync(file)
  } catch (error) {
    if (error.code === 'ENOENT') return null
    throw error
  }
  try {
    return readFileSync(file, 'utf8')
  } catch {
    return ''
  }
}

// git skips a hook that is not executable without a word. On Windows this always succeeds, as git
// runs a hook there by its #! line.
function executable(file) {
  try {
    accessSync(file, constants.X_OK)
    return true
  } catch {
    return false
  }
}

function install() {
  const hooks = hooksDirectory()
  if (hooks === undefined) return
  const directory = path.resolve(root, hooks)
  const file = path.join(directory, 'commit-msg')
  const shown = `${hooks}/commit-msg`

  const current = read(file)
  if (current !== null) {
    if (!current.split(/\r?\n/).includes(MARKER)) {
      console.log(`${shown} is not this checkout's own hook, so it is left as it is, and the checkout's`)
      console.log('own commit-msg hook was not installed. To enforce the commit rule, call')
      console.log('core/hooks/commit-msg "$1" from it.')
      return
    }
    if (current === WRAPPER && executable(file)) return
  }

  mkdirSync(directory, { recursive: true })
  writeFileSync(file, WRAPPER)
  chmodSync(file, 0o755)
  console.log(`Installed the commit-msg hook at ${shown}.`)
}

install()
