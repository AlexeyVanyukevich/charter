#!/usr/bin/env bash
# The kit's preflight keeps one contract in both its forms: core/lib.sh, which a bash ./run
# sources, and core/lib.mjs, which a Node ./run imports. Each case below runs against both,
# through `call`, and the two must give the same result.
set -euo pipefail
# A caller's switch must not turn off the installs the cases below expect.
unset CHARTER_SKIP_PLUGINS

[ -f core/lib.sh ] || { echo "  ✗ core/lib.sh does not exist"; exit 1; }
[ -f core/lib.mjs ] || { echo "  ✗ core/lib.mjs does not exist"; exit 1; }
kit="$PWD"
fail() { echo "  ✗ $*"; exit 1; }
# shellcheck source=lib-call.bash
source checks/lib-call.bash

# ── each form on its own ──────────────────────────────────────────────────────

# Sourcing must be inert: no shell options changed, no directory changed, nothing executed.
# A library that runs on load cannot be sourced near the top of someone else's script.
before="$(set +o)"
# shellcheck disable=SC1090
source "$lib"
[ "$(set +o)" = "$before" ] || fail "sourcing lib.sh changed shell options"
for fn in step ok note die load_env_file need_docker need_node need_deps need_plugins need_hooks need_env with_github_token; do
  declare -F "$fn" >/dev/null || fail "lib.sh does not define $fn"
done
for var in BOLD DIM RED GREEN YELLOW OFF; do
  [ -n "${!var+set}" ] || fail "lib.sh does not define $var"
done

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# Importing must be inert too (AC1): by the specifier the README gives, from a project whose
# node_modules/charter is the kit, the import prints nothing and leaves the directory where it was.
# A junction needs no privilege on Windows; elsewhere Node ignores the type and makes a symlink.
mkdir -p "$tmp/importer/node_modules"
"$NODE" -e 'require("fs").symlinkSync(process.argv[1], process.argv[2], "junction")' "$kit" "$tmp/importer/node_modules/charter"
out="$(cd "$tmp/importer" && "$NODE" --input-type=module -e '
  const before = process.cwd()
  const lib = await import("charter/core/lib")
  if (process.cwd() !== before) process.exit(3)
  for (const fn of ["step", "ok", "note", "die", "loadEnvFile", "needDocker", "needNode", "needDeps",
    "depsVerdict", "needPlugins", "needHooks", "needEnv", "withGithubToken", "startOf", "findProgram", "npmScript",
    "run", "ask"])
    if (typeof lib[fn] !== "function") { console.error("no " + fn); process.exit(4) }
  for (const c of ["BOLD", "DIM", "RED", "GREEN", "YELLOW", "OFF"])
    if (typeof lib[c] !== "string") { console.error("no " + c); process.exit(4) }
' 2>&1)" || fail "importing charter/core/lib failed: $out"
[ -z "$out" ] || fail "importing charter/core/lib printed '$out'"

# ── comparing the forms ───────────────────────────────────────────────────────

# The same case's output from both forms, compared: one contract, not two that happen to pass.
same() {
  local what=$1
  cmp -s "$tmp/out.bash" "$tmp/out.node" ||
    { echo "  ✗ $what: the forms printed different stdout"; diff "$tmp/out.bash" "$tmp/out.node" | head -10; exit 1; }
  cmp -s "$tmp/err.bash" "$tmp/err.node" ||
    { echo "  ✗ $what: the forms printed different stderr"; diff "$tmp/err.bash" "$tmp/err.node" | head -10; exit 1; }
}

# runs <form> <args to call…>: the call's status in $status, its streams in out.<form>, err.<form>.
runs() {
  local form=$1
  shift
  status=0
  call "$form" "$@" >"$tmp/out.$form" 2>"$tmp/err.$form" || status=$?
}

# ── output ────────────────────────────────────────────────────────────────────

# Byte for byte, with no colours: these runs are piped, and both forms choose colours by stdout.
for form in $FORMS; do
  { call "$form" step 'a step'; call "$form" ok 'a success'; call "$form" note 'a note'; } >"$tmp/out.$form" 2>"$tmp/err.$form"
done
same "step, ok and note"
[ "$(cat "$tmp/out.node")" = "$(printf '→ a step\n✓ a success\n  a note')" ] ||
  fail "step, ok and note printed '$(cat "$tmp/out.node")'"

# die exits 1 and writes to stderr, so a failure is a failure even when stdout is piped.
for form in $FORMS; do
  runs "$form" die nope 'do this instead'
  [ "$status" = 1 ] || fail "[$form] die exited $status, not 1"
done
same "die"
[ "$(cat "$tmp/err.node")" = "$(printf '✗ nope\n  do this instead')" ] || fail "die printed '$(cat "$tmp/err.node")'"
[ ! -s "$tmp/out.node" ] || fail "die wrote to stdout"

# ── load_env_file ─────────────────────────────────────────────────────────────

# The precedence rule, which is the reason this is a line-by-line reader rather than `. ./.env`:
# command line beats the file. Sourcing the file would silently invert it.
mkdir -p "$tmp/env"
for form in $FORMS; do
  printf 'FROM_FILE=file\nOVERRIDDEN=file\n# a comment\n\nWITH_EQUALS=a=b\n' > "$tmp/env/.env"
  result="$(cd "$tmp/env" && OVERRIDDEN=shell CALL_PRINT='FROM_FILE OVERRIDDEN WITH_EQUALS' call "$form" load_env_file)"
  [ "$result" = 'file|shell|a=b|' ] || fail "[$form] load_env_file precedence is wrong: got '$result', wanted 'file|shell|a=b|'"

  # A .env with CRLF ends — copied from a .env.example checked out with core.autocrlf, or saved
  # by a Windows editor — gives the values the same file with LF ends gives.
  printf 'CR_PORT=4100\r\nCR_URL=http://x/board\r\nCR_EQ=a=b\r\n' > "$tmp/env/.env"
  result="$(cd "$tmp/env" && CALL_PRINT='CR_PORT CR_URL CR_EQ' call "$form" load_env_file)"
  [ "$result" = '4100|http://x/board|a=b|' ] ||
    fail "[$form] load_env_file kept a CRLF line's \\r: got '$(printf '%s' "$result" | od -c | head -2)'"

  # A missing .env is normal on a first run and must not be fatal.
  rm -f "$tmp/env/.env"
  ( cd "$tmp/env" && call "$form" load_env_file ) || fail "[$form] load_env_file failed when .env was absent"
done

# ── need_env ──────────────────────────────────────────────────────────────────

# need_env reports a created .env, by returning non-zero in bash and true in Node, which the
# driver gives as bash's status. The contract is both halves: non-zero when it copied, zero when
# it did not.
for form in $FORMS; do
  rm -f "$tmp/env/.env"
  echo 'A=1' > "$tmp/env/.env.example"
  ( cd "$tmp/env" && call "$form" need_env ) >/dev/null && fail "[$form] need_env returned zero after creating .env"
  [ -f "$tmp/env/.env" ] || fail "[$form] need_env did not create .env"
  ( cd "$tmp/env" && call "$form" need_env ) >/dev/null || fail "[$form] need_env returned non-zero when .env already existed"
done

# ── the stubs ─────────────────────────────────────────────────────────────────

# Stubs stand in for gh, npm, docker and claude, so nothing here reaches the network, a real
# credential or this machine's plugins. Node on Windows starts only a program with an extension,
# so each bash stub gets a .cmd twin there that runs it with this bash. npm is never started by
# name in the Node form: its stub's npm-cli.js sits where the Node form looks, beside an npm.cmd
# that only stops the search in this folder.
bin="$tmp/bin"
mkdir -p "$bin/node_modules/npm/bin"
cat > "$bin/gh" <<'FAKE'
#!/usr/bin/env bash
[ "${FAKE_GH:-}" = consulted ] && { echo "gh was consulted" >&2; exit 3; }
[ "${FAKE_GH:-}" = signed-in ] && [ "$*" = "auth token" ] && { echo gh-token; exit 0; }
exit 1
FAKE
cat > "$bin/npm" <<'FAKE'
#!/usr/bin/env bash
echo "npm $* token=${GITHUB_TOKEN:-none}"
exit "${FAKE_NPM_FAIL:-0}"
FAKE
cat > "$bin/node_modules/npm/bin/npm-cli.js" <<'FAKE'
console.log(`npm ${process.argv.slice(2).join(' ')} token=${process.env.GITHUB_TOKEN || 'none'}`)
process.exit(Number(process.env.FAKE_NPM_FAIL || 0))
FAKE
cat > "$bin/docker" <<'FAKE'
#!/usr/bin/env bash
echo "$*" >> "$DOCKER_LOG"
[ "$1" = info ] && [ "${FAKE_DOCKER:-}" = up ]
FAKE
cat > "$bin/claude" <<'FAKE'
#!/usr/bin/env bash
echo "$*" >> "$CLAUDE_LOG"
case "$*" in
  "${FAKE_FAILS:-}") echo "claude: $* broke" >&2; exit 4 ;;
  'plugin list --json') [ "${FAKE_LIST:-}" = empty ] && exit 0; [ "${FAKE_LIST:-}" = killed ] && kill -TERM $$; printf '%s' "${FAKE_INSTALLED:-[]}" ;;
  'plugin marketplace list --json') printf '%s' "${FAKE_MARKETPLACES:-[]}" ;;
  'plugin install '*) if [ -n "${FAKE_READS_STDIN:-}" ]; then cat >/dev/null; fi ;;
esac
FAKE
chmod +x "$bin/gh" "$bin/npm" "$bin/docker" "$bin/claude"
windows=""
if [ "$("$NODE" -p process.platform)" = win32 ]; then
  windows=1
  bash_exe="$(cygpath -w "$BASH")"
  for stub in gh docker claude; do
    printf '@"%s" "%%~dp0%s" %%*\r\n' "$bash_exe" "$stub" > "$bin/$stub.cmd"
  done
  printf '@echo npm.cmd is never run by the Node form & exit /b 9\r\n' > "$bin/npm.cmd"
fi
real_path="$PATH"
export DOCKER_LOG="$tmp/docker.log" CLAUDE_LOG="$tmp/claude.log"
mkdir -p "$tmp/empty" "$tmp/nodeonly"
ln -sf "$NODE" "$tmp/nodeonly/node"

# ── with_github_token ─────────────────────────────────────────────────────────

# It hands a token to one command and to nothing after it: GITHUB_TOKEN when the environment has
# one, as CI does, otherwise the GitHub CLI's own login.
for form in $FORMS; do
  result="$(PATH="$bin:$real_path" FAKE_GH=consulted GITHUB_TOKEN=ci-token call "$form" with_github_token printenv GITHUB_TOKEN)"
  [ "$result" = ci-token ] || fail "[$form] with_github_token did not pass GITHUB_TOKEN through: got '$result'"

  result="$(PATH="$bin:$real_path" FAKE_GH=signed-in GITHUB_TOKEN= call "$form" with_github_token printenv GITHUB_TOKEN)"
  [ "$result" = gh-token ] || fail "[$form] with_github_token did not take the GitHub CLI's token: got '$result'"

  result="$(PATH="$bin:$real_path" FAKE_GH=signed-in GITHUB_TOKEN= CALL_PRINT=GITHUB_TOKEN call "$form" with_github_token true)"
  [ "$result" = '|' ] || fail "[$form] with_github_token left the token in the caller's environment: got '$result'"

  # No token anywhere is a stop with the command that fixes it, not a 401 from whatever ran next.
  for case in "no gh:$tmp/empty" "gh signed out:$bin"; do
    name="${case%%:*}"
    dir="${case#*:}"
    err="$(PATH="$dir" FAKE_GH='' GITHUB_TOKEN= call "$form" with_github_token true 2>&1 >/dev/null)" &&
      fail "[$form] with_github_token succeeded with $name"
    grep -q 'gh auth login' <<< "$err" || fail "[$form] with $name, the failure does not say to run gh auth login: got '$err'"
  done
done

# ── need_deps ─────────────────────────────────────────────────────────────────

# need_deps asks for a token only when the project's .npmrc does; a project without private
# packages never needs the GitHub CLI.
mkdir -p "$tmp/private" "$tmp/public"
printf '//npm.pkg.github.com/:_authToken=${GITHUB_TOKEN}\n' > "$tmp/private/.npmrc"
for form in $FORMS; do
  result="$(cd "$tmp/private" && PATH="$bin:$real_path" FAKE_GH=signed-in GITHUB_TOKEN= call "$form" need_deps)"
  grep -q 'npm install token=gh-token' <<< "$result" ||
    fail "[$form] need_deps did not install with the token its .npmrc asks for: got '$result'"
  result="$(cd "$tmp/public" && PATH="$bin:$real_path" FAKE_GH=consulted GITHUB_TOKEN= call "$form" need_deps)"
  grep -q 'npm install token=none' <<< "$result" ||
    fail "[$form] need_deps involved a token for a project that asks for none: got '$result'"

  # An install that fails stops the script: nothing after it runs.
  ( cd "$tmp/public" && PATH="$bin:$real_path" FAKE_NPM_FAIL=7 GITHUB_TOKEN= CALL_AFTER=1 call "$form" need_deps ) \
    >"$tmp/out.$form" 2>"$tmp/err.$form" && fail "[$form] need_deps went on after a failed install"
  grep -q after "$tmp/out.$form" && fail "[$form] the script went on after a failed install"
done
# Node has no `set -e`: its stop names the command and its status, and is no stack trace.
grep -q 'npm install failed with status 7' "$tmp/err.node" ||
  fail "the Node form's failed install did not name the command and its status: got '$(cat "$tmp/err.node")'"
grep -q ' at ' "$tmp/err.node" && fail "the Node form's failed install printed a stack trace"

# Whether to install is judged by package-lock.json against npm's record of its last install,
# node_modules/.package-lock.json. The rows are in deps-cases.mjs, which checks depsVerdict on
# each, then writes each as a project with the exact stdout need_deps must print there. `runs`
# keeps its status in this shell, so the directory changes here, not in a subshell.
deps="$tmp/deps"
"$NODE" checks/deps-cases.mjs "$deps" || fail "depsVerdict did not give every row's verdict"
for row in "$deps"/*/; do
  row="${row%/}"
  name="$(cat "$row.name")"
  cd "$row"
  for form in $FORMS; do
    PATH="$bin:$real_path" GITHUB_TOKEN= runs "$form" need_deps
    [ "$status" = 0 ] || fail "[$form] need_deps, $name: exited $status: $(cat "$tmp/err.$form")"
    cmp -s "$tmp/out.$form" "$row.expected" ||
      fail "[$form] need_deps, $name: printed '$(cat "$tmp/out.$form")', wanted '$(cat "$row.expected")'"
  done
  cd "$kit"
  same "need_deps, $name"
done

# The bash form asks node for the verdict. A node that cannot run is a stop that says so, not a
# silent end under set -e, nor an install on a guess.
cd "$deps/01"
PATH="$bin" CALL_AFTER=1 runs bash need_deps
cd "$kit"
[ "$status" = 1 ] || fail "[bash] need_deps with no node exited $status, not 1"
grep -q 'node exited with status' "$tmp/err.bash" ||
  fail "[bash] need_deps with no node did not name node: got '$(cat "$tmp/err.bash")'"
grep -q after "$tmp/out.bash" && fail "[bash] the script went on after need_deps could not run node"

# ── need_node ─────────────────────────────────────────────────────────────────

# Below the floor, a warning on stderr and a note, and the script goes on.
for form in $FORMS; do
  runs "$form" need_node </dev/null
  CHARTER_NODE_MIN=999 runs "$form" need_node
  [ "$status" = 0 ] || fail "[$form] need_node stopped below the floor"
done
same "need_node below the floor"
grep -q "! Node $("$NODE" -v) is older than the required 999." "$tmp/err.node" ||
  fail "need_node did not warn below the floor: got '$(cat "$tmp/err.node")'"

# With no node on PATH, a stop with the project's own advice.
for form in $FORMS; do
  PATH="$tmp/empty" CHARTER_NODE_HINT='Use the pinned Node.' runs "$form" need_node
  [ "$status" = 1 ] || fail "[$form] need_node did not stop with no node on PATH"
done
same "need_node with no node"
[ "$(cat "$tmp/err.node")" = "$(printf '✗ Node is not installed.\n  Use the pinned Node.')" ] ||
  fail "need_node with no node printed '$(cat "$tmp/err.node")'"

# ── need_docker ───────────────────────────────────────────────────────────────

for row in "none|$tmp/nodeonly||1|Docker is not installed." "down|$bin:$real_path|down|1|Docker is installed but not running." "up|$bin:$real_path|up|0|"; do
  IFS='|' read -r name dir state code says <<< "$row"
  for form in $FORMS; do
    : > "$DOCKER_LOG"
    PATH="$dir" FAKE_DOCKER="$state" runs "$form" need_docker
    [ "$status" = "$code" ] || fail "[$form] need_docker with docker $name exited $status, not $code"
    [ -n "$says" ] && { grep -qF "$says" "$tmp/err.$form" || fail "[$form] need_docker with docker $name did not say '$says'"; }
    [ "$name" = none ] || grep -qx info "$DOCKER_LOG" || fail "[$form] need_docker with docker $name never asked the stub"
  done
  same "need_docker with docker $name"
done

# ── need_plugins ──────────────────────────────────────────────────────────────

# need_plugins installs, at project scope, the enabled plugins this machine lacks for this
# repository. The stub claude answers from FAKE_INSTALLED and FAKE_MARKETPLACES and records every
# call. A case that expects a call first checks that the stub answered at all.
project="$tmp/plugins"
mkdir -p "$project/.claude"
printf '%s\n' '{ "enabledPlugins": {
  "a@claude-plugins-official": true,
  "b@claude-plugins-official": true,
  "off@claude-plugins-official": false
} }' > "$project/.claude/settings.json"
# The directory as Node resolves it, already a JSON string. On Windows that is C:\…; pwd would
# give Git Bash's /tmp/…, which Node cannot resolve, so need_plugins would see nothing installed.
here="$(cd "$project" && "$NODE" -p 'JSON.stringify(require("fs").realpathSync("."))')"
answered() { [ -s "$CLAUDE_LOG" ] || fail "[$1] the stub claude was never reached"; }

for form in $FORMS; do
  # a is installed here, b only in another repository, so b alone is missing; the official
  # marketplace is not registered, so it is added first.
  : > "$CLAUDE_LOG"
  ( cd "$project" && PATH="$bin:$real_path" \
    FAKE_INSTALLED="[{\"id\":\"a@claude-plugins-official\",\"scope\":\"project\",\"projectPath\":$here},
                     {\"id\":\"b@claude-plugins-official\",\"scope\":\"project\",\"projectPath\":\"/elsewhere\"}]" \
    call "$form" need_plugins ) >/dev/null || fail "[$form] need_plugins failed installing a missing plugin"
  answered "$form"
  grep -qx 'plugin install b@claude-plugins-official --scope project' "$CLAUDE_LOG" ||
    { echo "  ✗ [$form] need_plugins did not install the missing plugin"; cat "$CLAUDE_LOG"; exit 1; }
  grep -qE 'install (a|off)@' "$CLAUDE_LOG" && fail "[$form] need_plugins installed a plugin that was present or turned off"
  grep -qx 'plugin marketplace add anthropics/claude-plugins-official' "$CLAUDE_LOG" ||
    fail "[$form] need_plugins did not register the missing official marketplace"

  # A registered marketplace is not added again.
  : > "$CLAUDE_LOG"
  ( cd "$project" && PATH="$bin:$real_path" FAKE_MARKETPLACES='[{"name":"claude-plugins-official"}]' \
    call "$form" need_plugins ) >/dev/null || fail "[$form] need_plugins failed with the marketplace registered"
  answered "$form"
  grep -q 'marketplace add' "$CLAUDE_LOG" && fail "[$form] need_plugins added a marketplace that was already registered"

  # Nothing missing: nothing installed, nothing printed.
  : > "$CLAUDE_LOG"
  result="$(cd "$project" && PATH="$bin:$real_path" \
    FAKE_INSTALLED="[{\"id\":\"a@claude-plugins-official\",\"scope\":\"project\",\"projectPath\":$here},
                     {\"id\":\"b@claude-plugins-official\",\"scope\":\"project\",\"projectPath\":$here}]" \
    call "$form" need_plugins)"
  answered "$form"
  [ -z "$result" ] || fail "[$form] need_plugins printed '$result' with nothing to install"
  grep -q 'install' "$CLAUDE_LOG" && fail "[$form] need_plugins installed with nothing missing"

  # Another spelling of this directory is still this directory. Windows has two that a plain
  # realpath keeps as given — other letter case, and an 8.3 short name such as C:\PROGRA~1 — so
  # each is derived from the directory here, never typed. Elsewhere a path has one spelling.
  spellings=""
  if [ -n "$windows" ]; then
    spellings="upper case|$(cd "$project" && "$NODE" -p 'require("fs").realpathSync.native(".").toUpperCase()')
8.3 short name|$(cd "$project" && cmd //c 'for %I in (.) do @echo %~sI' | tr -d '\r')"
  fi
  while IFS='|' read -r name spelling; do
    [ -n "$name" ] || continue
    json="$("$NODE" -p 'JSON.stringify(process.argv[1])' "$spelling")"
    : > "$CLAUDE_LOG"
    ( cd "$project" && PATH="$bin:$real_path" FAKE_MARKETPLACES='[{"name":"claude-plugins-official"}]' \
      FAKE_INSTALLED="[{\"id\":\"a@claude-plugins-official\",\"scope\":\"project\",\"projectPath\":$json},
                       {\"id\":\"b@claude-plugins-official\",\"scope\":\"project\",\"projectPath\":$json}]" \
      call "$form" need_plugins ) >/dev/null || fail "[$form] need_plugins failed with its plugins recorded under its $name"
    answered "$form"
    grep -q '^plugin install' "$CLAUDE_LOG" &&
      { echo "  ✗ [$form] need_plugins reinstalled plugins recorded under this directory's $name"; cat "$CLAUDE_LOG"; exit 1; }
  done <<< "$spellings"

  # Each install runs with no stdin: a claude that reads it — a confirmation prompt — would
  # otherwise consume the ids still waiting, and those plugins would silently not install.
  : > "$CLAUDE_LOG"
  ( cd "$project" && PATH="$bin:$real_path" FAKE_READS_STDIN=1 FAKE_MARKETPLACES='[{"name":"claude-plugins-official"}]' \
    call "$form" need_plugins ) >/dev/null || fail "[$form] need_plugins failed with a claude that reads stdin"
  [ "$(grep -c '^plugin install' "$CLAUDE_LOG")" = 2 ] ||
    { echo "  ✗ [$form] an install that read stdin swallowed the remaining plugins"; cat "$CLAUDE_LOG"; exit 1; }

  # No Claude Code — CI — is a note and a zero, never a failure. Node stays on PATH; claude does not.
  result="$(cd "$project" && PATH="$tmp/nodeonly" call "$form" need_plugins)" ||
    fail "[$form] need_plugins failed without Claude Code installed"
  grep -q 'Claude Code' <<< "$result" || fail "[$form] need_plugins said nothing when skipping without Claude Code: got '$result'"

  # No settings file: nothing to do, and claude is never asked.
  : > "$CLAUDE_LOG"
  ( cd "$tmp/public" && PATH="$bin:$real_path" call "$form" need_plugins ) ||
    fail "[$form] need_plugins failed in a project with no settings file"
  [ -s "$CLAUDE_LOG" ] && fail "[$form] need_plugins called claude with no settings file"

  # Broken JSON is a stop that names the file, not a Node stack trace.
  mkdir -p "$tmp/broken/.claude"
  echo '{' > "$tmp/broken/.claude/settings.json"
  err="$(cd "$tmp/broken" && PATH="$bin:$real_path" call "$form" need_plugins 2>&1 >/dev/null)" &&
    fail "[$form] need_plugins accepted a settings file that is not JSON"
  grep -q 'settings.json' <<< "$err" || fail "[$form] need_plugins failed on broken JSON without naming the file: got '$err'"

  # Claude Code's own error reaches the terminal: a failed list or marketplace add stops beside
  # it, and a failed marketplace list, read as none registered, goes on past it.
  for fails in 'plugin list --json' 'plugin marketplace add anthropics/claude-plugins-official'; do
    err="$(cd "$project" && PATH="$bin:$real_path" FAKE_FAILS="$fails" call "$form" need_plugins 2>&1 >/dev/null)" &&
      fail "[$form] need_plugins went on after 'claude $fails' failed"
    grep -qF "claude: $fails broke" <<< "$err" || fail "[$form] need_plugins hid the error of 'claude $fails': got '$err'"
  done
  err="$(cd "$project" && PATH="$bin:$real_path" FAKE_FAILS='plugin marketplace list --json' \
    call "$form" need_plugins 2>&1 >/dev/null)" || fail "[$form] need_plugins stopped when the marketplace list failed: got '$err'"
  grep -qF 'claude: plugin marketplace list --json broke' <<< "$err" ||
    fail "[$form] need_plugins hid the error of 'claude plugin marketplace list --json': got '$err'"
done

# A failed listing stops naming the claude it ran and the cause. One table, one runner: each row
# is the stub's switch, its value and the cause the line gives. The path is the stub as the form
# finds it: its own file in bash, and in the Node form on Windows the .cmd twin, as Windows spells it.
stub_path() {
  if [ "$1" = node ] && [ -n "$windows" ]; then cygpath -w "$bin/claude.cmd"; else echo "$bin/claude"; fi
}
# The status of the stub killed by SIGTERM, as the form gets it. A shell says 128 plus the signal's
# number. On Windows no signal reaches Node: the stub's bash ends with the exit code its runtime
# gives that death, and Node reports it as it is, as it does a real claude's. So that code is
# asked of this bash, not typed.
killed_status() {
  if [ "$1" = node ] && [ -n "$windows" ]; then
    "$NODE" -p 'require("child_process").spawnSync(process.argv[1], ["-c", "kill -TERM $$"]).status' "$bash_exe"
  else
    echo 143
  fi
}
for form in $FORMS; do
  want="$(stub_path "$form")"
  # switch|value|cause
  listing_rows=(
    'FAKE_FAILS|plugin list --json|exited with status 4'
    "FAKE_LIST|killed|exited with status $(killed_status "$form")"
    'FAKE_LIST|empty|printed nothing'
    'FAKE_INSTALLED| |printed nothing'
    'FAKE_INSTALLED|not json|printed output that is not a JSON list'
    'FAKE_INSTALLED|{}|printed output that is not a JSON list'
    'FAKE_INSTALLED|[null]|printed output that is not a JSON list'
  )
  for row in "${listing_rows[@]}"; do
    IFS='|' read -r switch value cause <<< "$row"
    status=0
    err="$(cd "$project" && export "$switch=$value" && PATH="$bin:$real_path" call "$form" need_plugins 2>&1 >/dev/null)" || status=$?
    [ "$status" = 1 ] || fail "[$form] need_plugins exited $status, not 1, with $switch='$value': got '$err'"
    grep -qF "✗ Could not list Claude Code's installed plugins: $want $cause." <<< "$err" ||
      fail "[$form] need_plugins did not name '$want' and '$cause' with $switch='$value': got '$err'"
    grep -qxF '  Run: claude plugin list' <<< "$err" || fail "[$form] need_plugins lost its hint with $switch='$value': got '$err'"
    [ "$switch" != FAKE_FAILS ] || grep -qF "claude: $value broke" <<< "$err" ||
      fail "[$form] need_plugins hid the stub's own error: got '$err'"
  done
done

# The Node form says when claude could not start at all: a file named claude that is not executable.
if [ -z "$windows" ]; then
  mkdir -p "$tmp/noexec"
  printf '#!/bin/sh\n' > "$tmp/noexec/claude"
  chmod -x "$tmp/noexec/claude"
  cause="$("$NODE" -e 'console.log(require("child_process").spawnSync(process.argv[1]).error.message)' "$tmp/noexec/claude")"
  err="$(cd "$project" && PATH="$tmp/noexec:$bin:$real_path" call node need_plugins 2>&1 >/dev/null)" &&
    fail "the Node form went on with a claude that could not be started"
  grep -qF "✗ Could not list Claude Code's installed plugins: $tmp/noexec/claude could not be started: $cause." <<< "$err" ||
    fail "the Node form did not say its claude could not be started: got '$err'"
fi

# Through cmd.exe, a plugin id is part of a command line (AC9). The Node form starts a claude.cmd
# that way on Windows, so an id cmd would read is refused, naming it, before anything starts.
# lib.sh never starts claude through cmd.exe and checks no id.
if [ -n "$windows" ]; then
  mkdir -p "$tmp/odd/.claude"
  for id in 'a&b@m' 'a%PATH%@m' 'a^b@m' 'a|b@m' 'a"b@m' 'a b@m'; do
    "$NODE" -e 'require("fs").writeFileSync(process.argv[1], JSON.stringify({ enabledPlugins: { [process.argv[2]]: true } }))' \
      "$tmp/odd/.claude/settings.json" "$id"
    : > "$CLAUDE_LOG"
    err="$(cd "$tmp/odd" && PATH="$bin:$real_path" call node need_plugins 2>&1 >/dev/null)" &&
      fail "the Node form started claude.cmd for the plugin id '$id'"
    grep -qF "$id" <<< "$err" && grep -q 'settings.json' <<< "$err" ||
      fail "the Node form's refusal of '$id' did not name it and the file: got '$err'"
    [ -s "$CLAUDE_LOG" ] && fail "the Node form started claude for the plugin id '$id'"
  done
fi

# CHARTER_SKIP_PLUGINS=1 skips the installs, once the settings are read and a plugin is found
# turned on. One table, one runner: each row is its name, directory, PATH, status, exact stdout and
# what stderr names (empty: stderr is empty). No row may start claude.
mkdir -p "$tmp/alloff/.claude"
echo '{ "enabledPlugins": { "a@claude-plugins-official": false } }' > "$tmp/alloff/.claude/settings.json"
skipped="  CHARTER_SKIP_PLUGINS=1; skipping Claude Code's plugins"
skip_rows=(
  "claude on PATH|$project|$bin:$real_path|0|$skipped|"
  "no claude on PATH|$project|$tmp/nodeonly|0|$skipped|"
  "no settings file|$tmp/public|$bin:$real_path|0||"
  "every plugin false|$tmp/alloff|$bin:$real_path|0||"
  "a settings file that is not JSON|$tmp/broken|$bin:$real_path|1||settings.json"
)
for row in "${skip_rows[@]}"; do
  IFS='|' read -r name dir path code says needle <<< "$row"
  cd "$dir"
  for form in $FORMS; do
    : > "$CLAUDE_LOG"
    PATH="$path" CHARTER_SKIP_PLUGINS=1 runs "$form" need_plugins
    [ "$status" = "$code" ] || fail "[$form] need_plugins skipping, $name: exited $status, not $code: $(cat "$tmp/err.$form")"
    [ "$(cat "$tmp/out.$form")" = "$says" ] ||
      fail "[$form] need_plugins skipping, $name: printed '$(cat "$tmp/out.$form")', wanted '$says'"
    if [ -n "$needle" ]; then
      grep -qF "$needle" "$tmp/err.$form" || fail "[$form] need_plugins skipping, $name: stderr does not name $needle"
    else
      [ ! -s "$tmp/err.$form" ] || fail "[$form] need_plugins skipping, $name: wrote to stderr: $(cat "$tmp/err.$form")"
    fi
    [ ! -s "$CLAUDE_LOG" ] || fail "[$form] need_plugins skipping, $name: started claude"
  done
  cd "$kit"
  same "need_plugins skipping, $name"
done

# Only 1 skips. Each row is a name and the variable's value; `unset` leaves it out.
for row in 'unset|' 'empty|' 'zero|0' 'true|true'; do
  IFS='|' read -r name value <<< "$row"
  for form in $FORMS; do
    : > "$CLAUDE_LOG"
    result="$(cd "$project" && { [ "$name" = unset ] || export CHARTER_SKIP_PLUGINS="$value"; } &&
      PATH="$bin:$real_path" FAKE_MARKETPLACES='[{"name":"claude-plugins-official"}]' call "$form" need_plugins)" ||
      fail "[$form] need_plugins failed with CHARTER_SKIP_PLUGINS $name"
    for id in a b; do
      grep -qx "plugin install $id@claude-plugins-official --scope project" "$CLAUDE_LOG" ||
        fail "[$form] need_plugins did not install $id with CHARTER_SKIP_PLUGINS $name"
    done
    grep -q CHARTER_SKIP_PLUGINS <<< "$result" &&
      fail "[$form] need_plugins named the switch with CHARTER_SKIP_PLUGINS $name: got '$result'"
  done
done

# `call` runs lib.sh under set -e only; a ./run under -u must not stop on the unset variable.
: > "$CLAUDE_LOG"
( cd "$project" && PATH="$bin:$real_path" FAKE_MARKETPLACES='[{"name":"claude-plugins-official"}]' \
  "$BASH" -c 'set -euo pipefail; source "$0"; need_plugins' "$lib" ) >/dev/null ||
  fail "[bash] need_plugins failed under set -euo pipefail with CHARTER_SKIP_PLUGINS unset"
for id in a b; do
  grep -qx "plugin install $id@claude-plugins-official --scope project" "$CLAUDE_LOG" ||
    fail "[bash] need_plugins did not install $id under set -euo pipefail"
done

echo "  ✓ both forms load inertly, print the same lines, keep env precedence on LF and CRLF files,"
echo "    report a new .env, hand a token only where one is asked for, stop on a failed install,"
echo "    install when node_modules does not match package-lock.json, saying why, in one text,"
echo "    check node and docker, install only missing plugins, showing Claude Code's errors,"
echo "    and none under CHARTER_SKIP_PLUGINS=1;"
echo "    the Node form refuses an odd plugin id before cmd.exe sees it"
