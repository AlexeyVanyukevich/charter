#!/usr/bin/env bash
# charter init records a workspace's modules in charter.json, imports core into the root
# CLAUDE.md, wires the sync hook, the .gitignore line and the modules' plugins, then syncs —
# merging into what is there, refusing what it cannot do cleanly, and reaching a consumer as
# `charter`.
set -euo pipefail
# A caller's switch must not turn off the installs the cases below expect.
unset CHARTER_SKIP_PLUGINS

cli="$PWD/bin/charter.mjs"
[ -f "$cli" ] || { echo "  ✗ bin/charter.mjs does not exist"; exit 1; }

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# A stub claude records each call and reports nothing installed, so init's last step — running
# need_plugins — is observed without touching this machine's plugins.
mkdir -p "$tmp/bin"
cat > "$tmp/bin/claude" <<'FAKE'
#!/usr/bin/env bash
echo "$*" >> "$CLAUDE_LOG"
case "$*" in
  'plugin list --json') [ -n "${FAKE_LIST_EMPTY:-}" ] || echo '[]' ;;
  'plugin marketplace list --json') echo '[{"name":"claude-plugins-official"}]' ;;
esac
FAKE
chmod +x "$tmp/bin/claude"
# init runs need_plugins in Node, which on Windows starts only a program with an extension: a
# .cmd twin runs the stub with this bash, so the machine's real Claude Code is never reached.
if [ "$(node -p process.platform)" = win32 ]; then
  printf '@"%s" "%%~dp0claude" %%*\r\n' "$(cygpath -w "$BASH")" > "$tmp/bin/claude.cmd"
fi
export CLAUDE_LOG="$tmp/claude.log"
export PATH="$tmp/bin:$PATH"
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1

project() { rm -rf "$tmp/$1"; mkdir -p "$tmp/$1/node_modules/charter"; echo "$tmp/$1"; }
fail() { echo "  ✗ $*"; exit 1; }
# link <directory> <link>. Git Bash's ln -s copies instead of linking; a junction needs no
# privilege on Windows, and elsewhere Node ignores the type and makes a symlink.
link() { node -e 'require("fs").symlinkSync(process.argv[1], process.argv[2], "junction")' "$1" "$2"; }
old_hook='node "$CLAUDE_PROJECT_DIR/node_modules/charter/bin/charter.mjs" sync'
# The one dataset of the hook's expected values. One row per settings file: its name, the shell
# line's path from the project directory to the kit, and the kit path the exec form passes. A
# workspace reaches the root's kit through one .. per level of its path.
HOOK_ROWS='root|$CLAUDE_PROJECT_DIR|node_modules/charter/bin/charter.mjs
server|$CLAUDE_PROJECT_DIR/..|../node_modules/charter/bin/charter.mjs
web|$CLAUDE_PROJECT_DIR/..|../node_modules/charter/bin/charter.mjs
apps/web|$CLAUDE_PROJECT_DIR/../..|../../node_modules/charter/bin/charter.mjs'
# row <name> <field>: field 2 is the shell line's base, field 3 the kit path.
row() { grep -m1 "^$1|" <<< "$HOOK_ROWS" | cut -d'|' -f"$2"; }
kit_path() { row "$1" 3; }
# The shell line a kit wrote before the exec form, for a settings file named in the dataset.
shell_hook() {
  printf 'f="%s/node_modules/charter/bin/charter.mjs"; if [ -f "$f" ]; then node "$f" sync; else echo "charter: $f is missing, so no path rule was synced. Run npm install." >&2; exit 1; fi' "$(row "$1" 2)"
}
# The settings value of a hook object: the exec form for a settings file in the dataset, with the
# program the file holds.
json_hook() {
  node -p 'JSON.stringify({ type: "command", command: "node", args: ["-e", process.argv[1], process.argv[2]] })' "$2" "$(kit_path "$1")"
}
# The program init wrote, read from the settings file given.
program_of() { node -p 'require(process.argv[1]).hooks.SessionStart[0].hooks[0].args[1]' "$1"; }
# run_hook <settings file> <directory>: starts the written command and args as Claude Code does,
# with no shell, the directory as cwd and CLAUDE_PROJECT_DIR; stdout and stderr pass through.
run_hook() {
  node -e '
    const { spawnSync } = require("child_process")
    const hooks = require(process.argv[1]).hooks.SessionStart.flatMap((e) => e.hooks)
    const hook = hooks.find((h) => h.command === "node")
    if (!hook) { console.error("no exec-form hook"); process.exit(99) }
    const r = spawnSync(hook.command, hook.args, {
      cwd: process.argv[2], env: { ...process.env, CLAUDE_PROJECT_DIR: process.argv[2] }, stdio: "inherit",
    })
    process.exit(r.status ?? 98)
  ' "$1" "$2"
}
# Every init expected to succeed goes through init_ok <message> <directory> <init's arguments>….
# It clears the stub's log first and, when init fails, prints to stderr the case's message, the
# claude that PATH gave and the stub's calls during this init, then stops the check. INIT_PATH
# names the PATH of an init that runs under another. Its stderr, not stdout, so that a call
# inside $(...) still shows it; such a call adds `|| exit 1`, as the subshell's own exit ends only itself.
init_ok() {
  local message=$1 dir=$2
  shift 2
  local path="${INIT_PATH:-$PATH}"
  : > "$CLAUDE_LOG"
  if ! ( cd "$dir" && PATH="$path" node "$cli" init "$@" ); then
    {
      echo "  ✗ $message"
      echo "    command -v claude: $( cd "$dir" && PATH="$path"; command -v claude || echo '(none)' )"
      echo "    the stub's calls during this init:"
      sed 's/^/      /' "$CLAUDE_LOG"
    } >&2
    exit 1
  fi
}
# The settings file holds the one SessionStart hook, in the exec form for the dataset row named
# (node, -e, a program, the row's kit path) and, as JSON, the plugins given — none when the third
# argument is left out.
only_hook() {
  node -e '
    const s = require(process.argv[1])
    const hooks = s.hooks.SessionStart.flatMap((e) => e.hooks)
    if (hooks.length !== 1 || s.hooks.SessionStart.length !== 1) throw new Error("not one hook")
    const [hook] = hooks
    if (hook.type !== "command" || hook.command !== "node") throw new Error("not the exec form")
    const [flag, program, kitPath, ...more] = hook.args
    if (flag !== "-e" || typeof program !== "string" || program === "" || more.length > 0) throw new Error("args")
    if (kitPath !== process.argv[2]) throw new Error("kit path " + kitPath)
    if (/\bsh -c\b|\[ -f/.test(program)) throw new Error("a shell line")
    if (String(JSON.stringify(s.enabledPlugins)) !== process.argv[3]) throw new Error("plugins")
  ' "$1" "$(kit_path "$2")" "${3:-undefined}" 2>/dev/null
}

# attribution_is <settings file> <JSON>: the file's attribution is that value, keys in any order.
attribution_is() {
  node -e '
    const got = require(process.argv[1]).attribution
    if (!require("node:util").isDeepStrictEqual(got, JSON.parse(process.argv[2]))) process.exit(1)
  ' "$1" "$2" 2>/dev/null
}
unsigned='{"commit":"","pr":""}'

# ── a first run ───────────────────────────────────────────────────────────────

p="$(project fresh)"
init_ok "init backend typescript node vitest failed" "$p" backend typescript node vitest >/dev/null
[ "$(node -p 'JSON.stringify(require(process.argv[1]))' "$p/charter.json")" = \
  '{"workspaces":{".":["backend","typescript","node","vitest"]}}' ] ||
  { echo "  ✗ charter.json is not the four modules:"; cat "$p/charter.json"; exit 1; }
[ "$(cat "$p/CLAUDE.md")" = '@node_modules/charter/core/rules.md' ] ||
  { echo "  ✗ CLAUDE.md is not the core import:"; cat "$p/CLAUDE.md"; exit 1; }
only_hook "$p/.claude/settings.json" root ||
  { echo "  ✗ settings.json does not hold exactly the sync hook:"; cat "$p/.claude/settings.json"; exit 1; }
attribution_is "$p/.claude/settings.json" "$unsigned" || fail "a first init did not turn attribution off"
[ "$(cat "$p/.gitignore")" = '.claude/rules/charter/' ] || fail ".gitignore does not ignore the synced rules"
grep -qx '  - "src/modules/\*\*"' "$p/.claude/rules/charter/@root/backend/http.md" ||
  fail "init did not sync the backend rules"

# ── a second run changes nothing ───────────────────────────────────────────────

for f in charter.json CLAUDE.md .gitignore .claude/settings.json; do cp "$p/$f" "$tmp/before.${f//\//_}"; done
init_ok "a second init failed" "$p" backend typescript node vitest >/dev/null
for f in charter.json CLAUDE.md .gitignore .claude/settings.json; do
  cmp -s "$p/$f" "$tmp/before.${f//\//_}" || fail "a second run changed $f"
done

# Nothing to add means a file is not rewritten, so a project's own formatting survives.
p="$(project formatted)"
mkdir -p "$p/.claude"
program="$(program_of "$tmp/fresh/.claude/settings.json")"
printf '{"attribution":%s,"hooks":{"SessionStart":[{"hooks":[%s]}]}}\n' \
  "$unsigned" "$(json_hook root "$program")" > "$p/.claude/settings.json"
cp "$p/.claude/settings.json" "$tmp/settings.before"
out="$(init_ok "init with its hook already set failed" "$p" typescript)" || exit 1
cmp -s "$p/.claude/settings.json" "$tmp/settings.before" || fail "init rewrote settings.json with nothing to add"
grep -qF 'the sync hook is already set' <<< "$out" || fail "init did not say the hook was already set: $out"

# ── the sync hook ─────────────────────────────────────────────────────────────

# Run as Claude Code runs it, through a shell with CLAUDE_PROJECT_DIR set: with the kit installed
# it syncs; on a fresh clone, before npm install, it says so instead of printing Node's stack.
p="$(project hook)"
init_ok "init backend failed" "$p" backend >/dev/null
rm -rf "$p/.claude/rules/charter"
rmdir "$p/node_modules/charter"
link "$PWD" "$p/node_modules/charter"
out="$(run_hook "$p/.claude/settings.json" "$p")" || fail "the hook failed with the kit installed"
[ -f "$p/.claude/rules/charter/@root/backend/http.md" ] || fail "the hook did not sync"
[ "$(head -n 1 <<< "$out")" = "charter: this project keeps its backlog in docs/backlog.md. core's backlog rule follows." ] ||
  fail "the root hook did not print the file form of the backlog rule: got '$(head -n 1 <<< "$out")'"
rm "$p/node_modules/charter"
err="$(run_hook "$p/.claude/settings.json" "$p" 2>&1 >/dev/null)" && fail "the hook succeeded without the kit"
grep -q 'Run npm install' <<< "$err" && ! grep -q 'Cannot find module' <<< "$err" ||
  fail "without the kit, the hook did not say to run npm install: got '$err'"

# The hook an older kit wrote is brought up to date where it stands, not kept beside a new one.
for older in "$(shell_hook root)" "$old_hook"; do
  p="$(project oldhook)"
  mkdir -p "$p/.claude"
  printf '{"hooks":{"SessionStart":[{"hooks":[{"type":"command","command":%s,"timeout":7}]},{"hooks":[{"type":"command","command":"echo own"}]}]}}\n' \
    "$(node -p 'JSON.stringify(process.argv[1])' "$older")" > "$p/.claude/settings.json"
  out="$(init_ok "init over an older kit's hook failed" "$p")" || exit 1
  node -e '
    const entries = require(process.argv[1]).hooks.SessionStart
    const [hook] = entries[0].hooks
    if (entries.length !== 2 || entries[0].hooks.length !== 1 || hook.command !== "node" || hook.args[0] !== "-e" ||
      hook.args[2] !== process.argv[2] || hook.timeout !== 7 || entries[1].hooks[0].command !== "echo own") throw new Error()
  ' "$p/.claude/settings.json" "$(kit_path root)" 2>/dev/null ||
    { echo "  ✗ an older kit's hook was not rewritten in place:"; cat "$p/.claude/settings.json"; exit 1; }
  grep -qF 'rewrote the sync hook an older kit wrote' <<< "$out" || fail "init did not say it rewrote the hook: $out"
  cp "$p/.claude/settings.json" "$tmp/settings.before"
  init_ok "a second init over a rewritten hook failed" "$p" >/dev/null
  cmp -s "$p/.claude/settings.json" "$tmp/settings.before" || fail "a second run changed the rewritten settings"
done

# ── no modules: core alone ────────────────────────────────────────────────────

p="$(project bare)"
init_ok "init with no modules failed" "$p" >/dev/null
[ "$(node -p 'JSON.stringify(require(process.argv[1]).workspaces)' "$p/charter.json")" = '{".":[]}' ] ||
  fail "init with no modules did not record an empty root workspace"
grep -qx '@node_modules/charter/core/rules.md' "$p/CLAUDE.md" || fail "init with no modules did not import core"

# ── merging into what is there ────────────────────────────────────────────────

p="$(project merge)"
mkdir -p "$p/.claude"
echo '{ "model": "opus", "enabledPlugins": { "playwright@claude-plugins-official": false },
  "hooks": { "SessionStart": [ { "hooks": [ { "type": "command", "command": "echo own" } ] } ],
    "PreToolUse": [ { "matcher": "Bash", "hooks": [ { "type": "command", "command": "echo pre" } ] } ] } }' \
  > "$p/.claude/settings.json"
printf '# Project' > "$p/CLAUDE.md"
printf 'dist/' > "$p/.gitignore"
echo '{ "workspaces": { ".": ["typescript"] }, "note": "kept" }' > "$p/charter.json"
: > "$CLAUDE_LOG"
init_ok "init into an existing project failed" "$p" frontend playwright vitest >/dev/null
node -e '
  const s = require(process.argv[1])
  if (s.model !== "opus") throw new Error("model was dropped")
  if (s.enabledPlugins["playwright@claude-plugins-official"] !== false) throw new Error("opt-out overwritten")
  if (s.enabledPlugins["frontend-design@claude-plugins-official"] !== true) throw new Error("plugin not enabled")
  const commands = s.hooks.SessionStart.flatMap((e) => e.hooks.map((h) => h.command))
  if (commands.length !== 2 || commands[0] !== "echo own") throw new Error("own hook not kept first")
  if (JSON.stringify(s.hooks.PreToolUse) !== JSON.stringify([{ matcher: "Bash", hooks: [{ type: "command", command: "echo pre" }] }])) {
    throw new Error("another hook event was changed or dropped")
  }
' "$p/.claude/settings.json" 2>/dev/null || fail "init changed or dropped something set in settings.json"
[ "$(cat "$p/CLAUDE.md")" = $'# Project\n\n@node_modules/charter/core/rules.md' ] ||
  { echo "  ✗ the core import was not appended after one blank line:"; cat "$p/CLAUDE.md"; exit 1; }
[ "$(cat "$p/.gitignore")" = $'dist/\n\n.claude/rules/charter/' ] ||
  { echo "  ✗ the .gitignore line was not appended after one blank line:"; cat "$p/.gitignore"; exit 1; }
node -e '
  const m = require(process.argv[1])
  if (m.note !== "kept" || m.workspaces["."].join() !== "typescript,frontend,playwright,vitest") throw new Error()
' "$p/charter.json" 2>/dev/null || fail "init did not append to the workspace's modules, keeping the rest"
grep -qx 'plugin install frontend-design@claude-plugins-official --scope project' "$CLAUDE_LOG" ||
  fail "init did not run need_plugins"

# With CHARTER_SKIP_PLUGINS=1 init still turns its modules' plugins on, and installs none.
p="$(project skipped)"
out="$(CHARTER_SKIP_PLUGINS=1 init_ok "init frontend with CHARTER_SKIP_PLUGINS=1 failed" "$p" frontend)" || exit 1
[ "$(node -p 'require(process.argv[1]).enabledPlugins["frontend-design@claude-plugins-official"]' "$p/.claude/settings.json")" = true ] ||
  fail "init with CHARTER_SKIP_PLUGINS=1 did not turn its plugin on"
grep -qxF "  CHARTER_SKIP_PLUGINS=1; skipping Claude Code's plugins" <<< "$out" ||
  fail "init with CHARTER_SKIP_PLUGINS=1 did not say it skipped the plugins: got '$out'"
[ ! -s "$CLAUDE_LOG" ] || fail "init with CHARTER_SKIP_PLUGINS=1 started claude: $(cat "$CLAUDE_LOG")"

# A .gitignore already ignoring the directory, without the slash, is left alone.
p="$(project ignored)"
printf '.claude/rules/charter\n' > "$p/.gitignore"
init_ok "init beside an existing ignore line failed" "$p" >/dev/null
[ "$(cat "$p/.gitignore")" = '.claude/rules/charter' ] || fail "init added a second ignore line"

# A module named twice is recorded once.
p="$(project twice)"
init_ok "init node node failed" "$p" node node >/dev/null
[ "$(node -p 'require(process.argv[1]).workspaces["."].join()' "$p/charter.json")" = node ] ||
  fail "a repeated module was recorded twice"

# Each plugin comes from the module it belongs to: frontend-design from the frontend domain,
# playwright from the playwright stack, figma from the figma stack. react brings none, so a Vue
# workspace taking frontend and playwright gets both.
while IFS='|' read -r modules want; do
  p="$(project "plugins-${modules// /-}")"
  # shellcheck disable=SC2086
  init_ok "init $modules failed" "$p" $modules >/dev/null
  got="$(node -p 'Object.keys(require(process.argv[1]).enabledPlugins ?? {}).sort().join(" ") || "-"' "$p/.claude/settings.json")"
  [ "$got" = "$want" ] || fail "init $modules enabled '$got'; expected '$want'"
done <<'ROWS'
react|-
frontend|frontend-design@claude-plugins-official
playwright|playwright@claude-plugins-official
figma|figma@claude-plugins-official
frontend typescript react vitest playwright|frontend-design@claude-plugins-official playwright@claude-plugins-official
ROWS

# ── workspaces ────────────────────────────────────────────────────────────────

p="$(project split)"
mkdir -p "$p/server" "$p/apps/web"
init_ok "init --workspace server failed" "$p" backend typescript node --workspace server >/dev/null
init_ok "init --workspace apps/web/ failed" "$p" typescript react playwright --workspace apps/web/ >/dev/null
node -e '
  const w = require(process.argv[1]).workspaces
  if (w.server.join() !== "backend,typescript,node" || w["apps/web"].join() !== "typescript,react,playwright") throw new Error()
' "$p/charter.json" 2>/dev/null || fail "workspaces are not recorded by their path from the root"
grep -qx '  - "server/src/modules/\*\*"' "$p/.claude/rules/charter/server/backend/http.md" ||
  fail "a workspace's rules were not synced with its prefix"
[ -f "$p/.claude/rules/charter/apps/web/react/typescript.md" ] || fail "a nested workspace's rules were not synced"
[ "$(cat "$p/CLAUDE.md")" = '@node_modules/charter/core/rules.md' ] || fail "core was not imported at the root, once"
grep -q 'playwright@claude-plugins-official' "$p/.claude/settings.json" ||
  fail "a workspace's plugins did not land in the root settings.json"

for dir in . server; do
  attribution_is "$p/$dir/.claude/settings.json" "$unsigned" ||
    fail "init --workspace did not turn attribution off in $dir/.claude/settings.json"
done

# ── a workspace's own hook ────────────────────────────────────────────────────

# A session started in a workspace reads the workspace's settings, never the root's, so each
# workspace gets the sync hook too, pointing at the root's kit. Nothing else is written there.
only_hook "$p/server/.claude/settings.json" server ||
  { echo "  ✗ server/.claude/settings.json does not hold exactly the workspace hook:"; cat "$p/server/.claude/settings.json"; exit 1; }
# A workspace session reads only the workspace's settings, so its modules' plugins are turned on
# there too; the root's install serves it.
only_hook "$p/apps/web/.claude/settings.json" apps/web '{"playwright@claude-plugins-official":true}' ||
  { echo "  ✗ apps/web/.claude/settings.json does not hold the hook with ../.. and its plugin:"; cat "$p/apps/web/.claude/settings.json"; exit 1; }
for ws in server apps/web; do
  [ "$(cd "$p/$ws" && find . -type f | sort)" = './.claude/settings.json' ] ||
    fail "init wrote into $ws more than its .claude/settings.json"
done
cp "$p/server/.claude/settings.json" "$tmp/ws-settings.before"
init_ok "a second init --workspace server failed" "$p" backend --workspace server >/dev/null
cmp -s "$p/server/.claude/settings.json" "$tmp/ws-settings.before" || fail "a second run changed the workspace's settings"

# A workspace's own settings and hooks are kept.
p="$(project ws-merge)"
mkdir -p "$p/server/.claude"
echo '{ "model": "opus", "hooks": { "SessionStart": [ { "hooks": [ { "type": "command", "command": "echo own" } ] } ],
  "PreToolUse": [ { "matcher": "Bash", "hooks": [ { "type": "command", "command": "echo pre" } ] } ] } }' \
  > "$p/server/.claude/settings.json"
init_ok "init into a workspace with its own settings failed" "$p" backend --workspace server >/dev/null
node -e '
  const s = require(process.argv[1])
  if (s.model !== "opus") throw new Error("model was dropped")
  const hooks = s.hooks.SessionStart.flatMap((e) => e.hooks)
  if (hooks.length !== 2 || hooks[0].command !== "echo own") throw new Error("own hook not kept first")
  if (hooks[1].command !== "node" || hooks[1].args[0] !== "-e" || hooks[1].args[2] !== process.argv[2]) throw new Error("hooks")
  if (s.hooks.PreToolUse?.[0]?.hooks?.[0]?.command !== "echo pre") throw new Error("another hook event was dropped")
' "$p/server/.claude/settings.json" "$(kit_path server)" 2>/dev/null ||
  { echo "  ✗ init changed or dropped something set in a workspace's settings:"; cat "$p/server/.claude/settings.json"; exit 1; }

# A plugin a workspace turned off stays off there, as at the root.
mkdir -p "$p/web/.claude"
echo '{ "enabledPlugins": { "playwright@claude-plugins-official": false } }' > "$p/web/.claude/settings.json"
init_ok "init frontend playwright --workspace web failed" "$p" frontend playwright --workspace web >/dev/null
node -e '
  const p = require(process.argv[1]).enabledPlugins
  if (p["playwright@claude-plugins-official"] !== false || p["frontend-design@claude-plugins-official"] !== true) throw new Error()
' "$p/web/.claude/settings.json" 2>/dev/null ||
  { echo "  ✗ a workspace's plugins were not added beside its own opt-out:"; cat "$p/web/.claude/settings.json"; exit 1; }

# Run as Claude Code runs it from the workspace: it syncs the root's mirror and prints core, which
# the root CLAUDE.md's import does not reach there; before npm install it says to run it.
rm -rf "$p/.claude/rules/charter"
rmdir "$p/node_modules/charter"
link "$PWD" "$p/node_modules/charter"
printed="$(run_hook "$p/server/.claude/settings.json" "$p/server")" ||
  fail "the workspace hook failed with the kit installed"
[ -f "$p/.claude/rules/charter/server/backend/http.md" ] || fail "the workspace hook did not sync the root's mirror"
head -1 <<< "$printed" | grep -q '^charter: this session started in server/, below the repository root' &&
  grep -qx '# Commits' <<< "$printed" && grep -qx '# Testing' <<< "$printed" ||
  { echo "  ✗ the workspace hook did not print core:"; head -5 <<< "$printed"; exit 1; }
rm "$p/node_modules/charter"
err="$(run_hook "$p/server/.claude/settings.json" "$p/server" 2>&1 >/dev/null)" &&
  fail "the workspace hook succeeded without the kit"
grep -q 'Run npm install' <<< "$err" && ! grep -q 'Cannot find module' <<< "$err" ||
  fail "without the kit, the workspace hook did not say to run npm install: got '$err'"

# A workspace's shell line, from an older kit, is rewritten where it stands, its other settings
# kept, and a second run writes nothing.
p="$(project ws-old)"
mkdir -p "$p/server/.claude"
printf '{"model":"opus","hooks":{"SessionStart":[{"hooks":[{"type":"command","command":%s}]},{"hooks":[{"type":"command","command":"echo own"}]}]}}\n' \
  "$(node -p 'JSON.stringify(process.argv[1])' "$(shell_hook server)")" > "$p/server/.claude/settings.json"
out="$(init_ok "init --workspace server over its shell line failed" "$p" backend --workspace server)" || exit 1
node -e '
  const s = require(process.argv[1])
  const entries = s.hooks.SessionStart
  const hook = entries[0].hooks[0]
  if (s.model !== "opus" || entries.length !== 2 || hook.command !== "node" || hook.args[2] !== process.argv[2] ||
    entries[1].hooks[0].command !== "echo own") throw new Error()
' "$p/server/.claude/settings.json" "$(kit_path server)" 2>/dev/null ||
  { echo "  ✗ a workspace's shell line was not rewritten in place:"; cat "$p/server/.claude/settings.json"; exit 1; }
grep -qF 'server/.claude/settings.json: rewrote the sync hook an older kit wrote' <<< "${out//\\//}" ||
  fail "init did not say it rewrote the workspace's hook: $out"
cp "$p/server/.claude/settings.json" "$tmp/ws-settings.before"
init_ok "a second init --workspace server over its rewritten hook failed" "$p" backend --workspace server >/dev/null
cmp -s "$p/server/.claude/settings.json" "$tmp/ws-settings.before" || fail "a second run changed the rewritten workspace settings"

# A UI workspace: a domain and five stacks, two of which ship a rule named journeys.md. The mirror
# keeps them apart by module directory. figma's plugin is the workspace's; frontend's mockup
# skill is the repository's, at the root.
p="$(project ui)"
mkdir -p "$p/apps/web"
init_ok "init frontend typescript react vitest playwright figma --workspace apps/web failed" "$p" frontend typescript react vitest playwright figma --workspace apps/web >/dev/null
node -e 'if (require(process.argv[1]).enabledPlugins?.["figma@claude-plugins-official"] !== true) process.exit(1)' \
  "$p/apps/web/.claude/settings.json" || fail "init figma --workspace apps/web did not turn on figma's plugin there"
[ -f "$p/.claude/skills/charter-mockup/SKILL.md" ] && [ ! -e "$p/apps/web/.claude/skills" ] ||
  fail "init frontend --workspace apps/web did not mirror the mockup skill at the root alone"
ui="$p/.claude/rules/charter/apps/web"
grep -qx '  - "apps/web/src/\*\*"' "$ui/frontend/accessibility.md" &&
  grep -qx '  - "apps/web/\*\*/\*.css"' "$ui/frontend/accessibility.md" &&
  grep -qx '  - "apps/web/\*\*/\*.html"' "$ui/frontend/accessibility.md" ||
  fail "the frontend accessibility rule was not synced with the workspace's prefix"
for rule in frontend/journeys.md playwright/journeys.md react/widgets.md; do
  [ -f "$ui/$rule" ] || fail "init did not sync $rule into a UI workspace"
done

# ── attribution ───────────────────────────────────────────────────────────────

# onboarded <settings file> <hook> <more keys as JSON>: the sync hook and the playwright plugin
# are already set, so only what the case is about can make init write the file.
onboarded() {
  mkdir -p "$(dirname "$1")"
  node -e '
    const [file, hook, more] = process.argv.slice(1)
    const settings = {
      enabledPlugins: { "playwright@claude-plugins-official": true },
      hooks: { SessionStart: [{ hooks: [JSON.parse(hook)] }] },
      ...JSON.parse(more),
    }
    require("node:fs").writeFileSync(file, JSON.stringify(settings) + "\n")
  ' "$1" "$2" "$3"
}
# How init's lines name each settings file, matched from the start of the name: the root's name
# also ends a workspace's. Either separator, as Windows prints backslashes.
root_name='\.claude[/\]settings\.json'
ws_name='web[/\]\.claude[/\]settings\.json'
# both <directory> <root's keys> <workspace's keys>: an onboarded root and web workspace, with a
# copy of each settings file as it stood.
both() {
  onboarded "$1/.claude/settings.json" "$(json_hook root "$program")" "$2"
  onboarded "$1/web/.claude/settings.json" "$(json_hook web "$program")" "$3"
  cp "$1/.claude/settings.json" "$tmp/root.before"
  cp "$1/web/.claude/settings.json" "$tmp/web.before"
}

# An already onboarded project gets attribution by running init again, and only once.
p="$(project onboarded)"
both "$p" '{}' '{}'
out="$(init_ok "init over an onboarded project failed" "$p" playwright --workspace web)" || exit 1
for file in .claude/settings.json web/.claude/settings.json; do
  attribution_is "$p/$file" "$unsigned" || fail "init did not add attribution to an onboarded $file"
  cp "$p/$file" "$tmp/${file//\//_}"
done
for name in "$root_name" "$ws_name"; do
  grep -q "^✓ $name: .*attribution" <<< "$out" || fail "init did not say it added attribution to $name: $out"
done
init_ok "a further init over an onboarded project failed" "$p" playwright --workspace web >/dev/null
for file in .claude/settings.json web/.claude/settings.json; do
  cmp -s "$p/$file" "$tmp/${file//\//_}" || fail "a further run changed $file"
done

# One row per attribution already set, at the root and in a workspace: what it holds afterwards,
# and whether init had anything to add.
n=0
while IFS='|' read -r given want adds; do
  n=$((n + 1))
  p="$(project "set-$n")"
  both "$p" "{\"attribution\":$given}" "{\"attribution\":$given}"
  out="$(init_ok "init over attribution $given failed" "$p" playwright --workspace web)" || exit 1
  for file in .claude/settings.json web/.claude/settings.json; do
    attribution_is "$p/$file" "$want" || fail "init over attribution $given did not leave $want in $file"
  done
  if [ "$adds" = adds ]; then
    for name in "$root_name" "$ws_name"; do
      grep -q "^✓ $name: .*attribution" <<< "$out" || fail "init over attribution $given did not name $name: $out"
    done
  else
    cmp -s "$p/.claude/settings.json" "$tmp/root.before" && cmp -s "$p/web/.claude/settings.json" "$tmp/web.before" ||
      fail "init rewrote a file with attribution $given"
    grep -q '^✓ .*attribution' <<< "$out" && fail "init said it added to attribution $given: $out"
  fi
done <<'ROWS'
{"commit":"by hand"}|{"commit":"by hand","pr":""}|adds
{"pr":"by hand"}|{"commit":"","pr":"by hand"}|adds
{"commit":null}|{"commit":null,"pr":""}|adds
{"commit":"c","pr":"p","other":false}|{"commit":"c","pr":"p","other":false}|nothing
ROWS

# A file with includeCoAuthoredBy is left as it is, and init says so in one line when that leaves
# commit or pr unset. One row per case: the file that has the key, its value, its attribution
# (- for none) and the number of lines.
n=0
while IFS='|' read -r keyed value given lines; do
  n=$((n + 1))
  p="$(project "co-authored-$n")"
  more="{\"includeCoAuthoredBy\":$value}"
  [ "$given" = - ] || more="{\"includeCoAuthoredBy\":$value,\"attribution\":$given}"
  case "$keyed" in
    root) both "$p" "$more" '{}'; name="$root_name"; other=web/.claude/settings.json ;;
    web) both "$p" '{}' "$more"; name="$ws_name"; other=.claude/settings.json ;;
  esac
  row="includeCoAuthoredBy $value at $keyed beside attribution $given"
  out="$(init_ok "init with $row failed" "$p" playwright --workspace web)" || exit 1
  kept="$p/.claude/settings.json"
  [ "$keyed" = root ] || kept="$p/web/.claude/settings.json"
  cmp -s "$kept" "$tmp/$keyed.before" || fail "init with $row changed that file"
  attribution_is "$p/$other" "$unsigned" || fail "init with $row did not add attribution to $other"
  [ "$(grep -c includeCoAuthoredBy <<< "$out" || true)" = "$lines" ] ||
    fail "init with $row did not print $lines line(s) about it: $out"
  [ "$lines" = 0 ] || grep -q "^ *$name: .*attribution.*includeCoAuthoredBy" <<< "$out" ||
    fail "init with $row did not name the file: $out"
done <<'ROWS'
root|true|-|1
web|true|-|1
root|false|-|1
web|false|-|1
root|true|{"commit":"by hand"}|1
web|false|{"pr":"by hand"}|1
root|true|{"commit":"","pr":""}|0
web|false|{"commit":"c","pr":"p"}|0
ROWS

# ── the commit-msg hook ───────────────────────────────────────────────────────

# core carries the commit rule and every project loads core, so every init installs the hook.
p="$(project hooked)"
git -C "$p" init -q
init_ok "init in a repository failed" "$p" >/dev/null
[ -f "$p/.git/hooks/commit-msg" ] || fail "init did not install the commit-msg hook"

# ── the backlog: --backlog, and the question a project on GitHub is asked ─────

p="$(project backlog)"
init_ok "init --backlog github failed" "$p" --backlog github >/dev/null
[ "$(node -p 'require(process.argv[1]).backlog' "$p/charter.json")" = github ] ||
  { echo "  ✗ init --backlog github did not write the key:"; cat "$p/charter.json"; exit 1; }
before="$(cat "$p/charter.json")"
out="$(init_ok "a second init --backlog github failed" "$p" --backlog github)" || exit 1
[ "$(cat "$p/charter.json")" = "$before" ] || fail "a second init --backlog github changed charter.json"
grep -qF 'already keeps the backlog in GitHub issues' <<< "$out" ||
  fail "a second init --backlog github did not say the key was set: $out"

# One row per repository: its origin (empty for none), the backlog charter.json already holds
# (empty for none), init's arguments, and whether init asks where the backlog lives. Only a
# repository on GitHub has a choice to make, and only until charter.json records it.
IFS= read -r -d '' rows <<'ROWS' || true
https://github.com/acme/app.git||typescript|asks
git@github.com:acme/app.git||typescript|asks
https://github.com/acme/app.git||typescript --workspace server|asks
https://gitlab.com/acme/app.git||typescript|silent
https://example.com/notgithub.com/app.git||typescript|silent
||typescript|silent
https://github.com/acme/app.git|file|typescript|silent
https://github.com/acme/app.git|github|typescript|silent
ROWS
n=0
while IFS='|' read -r origin backlog args asks; do
  n=$((n + 1))
  p="$(project "ask-$n")"
  mkdir -p "$p/server"
  git -C "$p" init -q
  [ -z "$origin" ] || git -C "$p" remote add origin "$origin"
  [ -z "$backlog" ] || printf '{ "workspaces": {}, "backlog": "%s" }\n' "$backlog" > "$p/charter.json"
  # shellcheck disable=SC2086 # the row's arguments are words
  # shellcheck disable=SC2086
  out="$(init_ok "init $args failed with origin '$origin'" "$p" $args)" || exit 1
  asked="$(grep -c '^? This repository is on GitHub' <<< "$out" || true)"
  if [ "$asks" = asks ]; then
    [ "$asked" = 1 ] && grep -qF "npx --no charter init $args --backlog github" <<< "$out" &&
      grep -qF "npx --no charter init $args --backlog file" <<< "$out" ||
      { echo "  ✗ init $args with origin $origin did not ask, naming its own arguments:"; echo "$out"; exit 1; }
  else
    [ "$asked" = 0 ] ||
      { echo "  ✗ init $args asked where the backlog lives, with origin '$origin' and backlog '$backlog':"; echo "$out"; exit 1; }
  fi
done <<< "${rows%$'\n'}"

# ── refusals: non-zero, and nothing written ───────────────────────────────────

# Every path under a directory, and each file's checksum, so that a rewritten file shows too.
snapshot() { (cd "$1" && find . | sort && find . -type f -exec cksum {} + | sort); }
refuses() {
  local name="$1" expect="$2"
  shift 2
  local p
  p="$(project "refuse-$name")"
  [ -n "${SETUP:-}" ] && (cd "$p" && eval "$SETUP")
  local before err
  before="$(snapshot "$p")"
  err="$( (cd "$p" && node "$cli" "$@") 2>&1 >/dev/null )" && fail "init accepted $name"
  grep -q -- "$expect" <<< "$err" || fail "refusing $name, init did not say '$expect': got '$err'"
  [ "$(snapshot "$p")" = "$before" ] || fail "init wrote files while refusing $name"
}

refuses 'no command' 'Usage: charter init'
refuses 'another command' 'Usage: charter init' build typescript
refuses 'sync with arguments' 'no arguments' sync backend
refuses 'an unknown module' 'backend, frontend, figma, html, node, playwright, react, typescript, vitest' init mobile
refuses 'node with react' 'cannot share a workspace' init node react
SETUP='echo "{ \"workspaces\": { \".\": [\"node\"] } }" > charter.json' \
  refuses 'react beside a recorded node' 'cannot share a workspace' init react
refuses 'a missing workspace' 'not a directory' init react --workspace nope
refuses 'a workspace outside' 'outside this repository' init react --workspace ..
SETUP='mkdir @root' refuses 'a workspace named @root' '@root' init react --workspace @root
SETUP='mkdir .claude && echo "{" > .claude/settings.json' \
  refuses 'broken settings JSON' 'settings.json' init typescript
SETUP='mkdir .claude && echo "{ \"enabledPlugins\": [] }" > .claude/settings.json' \
  refuses 'enabledPlugins as an array' 'enabledPlugins' init typescript
SETUP='mkdir .claude && echo "{ \"hooks\": [] }" > .claude/settings.json' \
  refuses 'hooks as an array' 'hooks' init typescript
SETUP='echo "{" > charter.json' refuses 'broken charter.json' 'charter.json' init typescript
refuses 'an unknown --backlog' 'takes "file" or "github"' init --backlog gitlab
refuses 'sync with --backlog' 'no arguments' sync --backlog github
SETUP='echo "{ \"workspaces\": {}, \"backlog\": \"file\" }" > charter.json' \
  refuses 'a --backlog charter.json contradicts' 'already keeps the backlog in docs/backlog.md' init --backlog github
SETUP='echo "{ \"workspaces\": {}, \"backlog\": \"gitlab\" }" > charter.json' \
  refuses 'an unknown backlog in charter.json' 'takes "file" or "github"' init typescript
# init names the file with the platform's separator, as server\.claude\settings.json on Windows.
SETUP='mkdir -p server/.claude && echo "{" > server/.claude/settings.json' \
  refuses "a workspace's broken settings JSON" 'server[/\]\.claude[/\]settings\.json' init typescript --workspace server
SETUP='mkdir .claude && echo "{ \"attribution\": \"off\" }" > .claude/settings.json' \
  refuses 'attribution as a string' '^✗ attribution in \.claude[/\]settings\.json is not an object' init typescript
SETUP='mkdir -p server/.claude && echo "{ \"attribution\": null }" > server/.claude/settings.json' \
  refuses "a workspace's attribution as null" '^✗ attribution in server[/\]\.claude[/\]settings\.json is not an object' init typescript --workspace server
# What sync would refuse — another workspace already recorded — init refuses before writing.
SETUP='echo "{ \"workspaces\": { \"gone\": [\"node\"] } }" > charter.json' \
  refuses 'a recorded workspace that is gone' 'not a directory' init typescript
SETUP='mkdir other && echo "{ \"workspaces\": { \"other\": [\"mobile\"] } }" > charter.json' \
  refuses 'an unknown module already recorded' 'mobile' init typescript
broken="$tmp/broken-kit"
mkdir -p "$broken"
cp -R bin core domains stacks "$broken/"
echo '[' > "$broken/stacks/react/plugins.json"
cli="$broken/bin/charter.mjs" refuses 'a malformed plugins.json' 'plugins.json' init react

# Run from a workspace instead of the root, init would write where no session reads. Without the
# kit in node_modules here, it is not the root.
p="$(project subdir)"
mkdir -p "$p/server"
before="$(cd "$p" && find . | sort)"
err="$( (cd "$p/server" && node "$cli" init node) 2>&1 >/dev/null )" && fail "init accepted a run from a subdirectory"
grep -q 'repository root' <<< "$err" || fail "refusing a subdirectory, init did not point to the root: got '$err'"
[ "$(cd "$p" && find . | sort)" = "$before" ] || fail "init wrote files while refusing a subdirectory"

# A claude whose list comes back empty stops init, naming the claude it ran. The stub's path is
# the one the Node form finds: on Windows its .cmd twin, spelt as Windows spells it.
p="$(project emptylist)"
if [ "$(node -p process.platform)" = win32 ]; then stub="$(cygpath -w "$tmp/bin/claude.cmd")"; else stub="$tmp/bin/claude"; fi
status=0
err="$( (cd "$p" && FAKE_LIST_EMPTY=1 node "$cli" init frontend) 2>&1 >/dev/null )" || status=$?
[ "$status" != 0 ] || fail "init went on with a claude that printed nothing for its plugin list"
grep -qF "Could not list Claude Code's installed plugins: $stub printed nothing." <<< "$err" ||
  fail "init did not name the claude that printed nothing: got '$err'"

# Without bash, init still runs need_plugins and need_hooks, from the kit's Node form, and ends 0
# with the hook installed. PATH holds node and git and no bash: on Windows Node's own folder and
# Git for Windows' mingw64/bin, which has git and no bash; elsewhere a folder of links to them.
p="$(project nobash)"
git init -q "$p"
nobash="$tmp/nobash"
mkdir -p "$nobash"
ln -sf "$(command -v node)" "$nobash/node"
if [ "$(node -p process.platform)" = win32 ]; then
  nobash_path="$nobash:$(dirname "$(command -v git)")"
else
  ln -sf "$(command -v git)" "$nobash/git"
  nobash_path="$nobash"
fi
for dir in ${nobash_path//:/ }; do
  { [ -e "$dir/bash" ] || [ -e "$dir/bash.exe" ]; } && fail "the no-bash PATH holds bash, in $dir"
done
INIT_PATH="$nobash_path" init_ok "init without bash failed" "$p" typescript >/dev/null
grep -qx '# charter commit-msg' "$p/.git/hooks/commit-msg" || fail "init without bash did not install the commit-msg hook"

# ── reachable from a consumer ─────────────────────────────────────────────────

( cd tests/fixture && npm install --silent --no-audit --no-fund )
[ -x tests/fixture/node_modules/.bin/charter ] || fail "a consumer gets no charter executable"
err="$(tests/fixture/node_modules/.bin/charter 2>&1 >/dev/null)" && fail "charter with no arguments succeeded"
grep -q 'Usage: charter init' <<< "$err" || fail "a consumer's charter does not print its usage"

# ── formatted by the project's Prettier ───────────────────────────────────────

# JSON.stringify puts every array element on its own line, and Prettier joins an array that fits
# on one. A project with Prettier and the kit's config gets JSON its own format check accepts,
# after a first init and after one that adds a module. The fixture installed Prettier above.
p="$(project prettier)"
rmdir "$p/node_modules/charter"
link "$PWD" "$p/node_modules/charter"
link "$PWD/tests/fixture/node_modules/prettier" "$p/node_modules/prettier"
echo '{ "prettier": "charter/stacks/typescript/prettier" }' > "$p/package.json"
prettier_check() { (cd "$p" && node node_modules/prettier/bin/prettier.cjs --check charter.json .claude/settings.json); }
init_ok "init with Prettier installed failed" "$p" frontend typescript playwright >/dev/null
prettier_check >/dev/null 2>&1 || { echo "  ✗ a first init wrote JSON the project's Prettier rejects:"; prettier_check; exit 1; }
init_ok "init adding modules with Prettier installed failed" "$p" html react >/dev/null
prettier_check >/dev/null 2>&1 || { echo "  ✗ an init adding modules wrote JSON the project's Prettier rejects:"; prettier_check; exit 1; }
grep -qF '".": ["frontend", "typescript", "playwright", "html", "react"]' "$p/charter.json" ||
  { echo "  ✗ the modules were not joined on one line:"; cat "$p/charter.json"; exit 1; }

echo "  ✓ init records modules, imports core, wires the sync hook and the ignore line, turns"
echo "    attribution off, merges without overwriting, syncs each workspace, records the backlog and asks for it only on"
echo "    GitHub, refuses cleanly, reaches a consumer, and writes JSON the project's Prettier accepts"
