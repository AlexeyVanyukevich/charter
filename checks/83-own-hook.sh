#!/usr/bin/env bash
# This checkout has no installed copy of the kit for need_hooks' wrapper to call, so it installs
# its own commit-msg hook with scripts/install-commit-hook.mjs, when a Claude Code session starts.
# Every install here goes into a temporary repository, never into this checkout.
set -euo pipefail

root="$PWD"
installer="$root/scripts/install-commit-hook.mjs"

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
fail() { echo "  ✗ $*"; exit 1; }

# An inherited GIT_DIR overrides `git init` and `git -C`, so the commits and installs below could
# land in a real repository. This machine's own git config must not decide where hooks land or who
# commits either.
# shellcheck disable=SC2046
unset $(git rev-parse --local-env-vars)
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=check GIT_AUTHOR_EMAIL=check@example.com
export GIT_COMMITTER_NAME=check GIT_COMMITTER_EMAIL=check@example.com

# The files of the checkout the installer and its wrapper need. The installer is copied with CRLF
# line ends, as a Windows checkout may hold it: the hook it writes must still have LF ones.
copy() {
  mkdir -p "$1/scripts" "$1/core/hooks"
  sed $'s/\r$//; s/$/\r/' "$installer" > "$1/scripts/install-commit-hook.mjs"
  cp "$root/core/hooks/commit-msg" "$1/core/hooks/commit-msg"
}
kit() {
  git init -q "$1"
  copy "$1"
}
install() { node "$1/scripts/install-commit-hook.mjs" 2>&1; }
snapshot() { (cd "$1" && find . -type f -exec cksum {} + | sort); }
pad() { printf 'a%.0s' $(seq "$1"); }

cd "$tmp"

# ── installs, and git enforces it ─────────────────────────────────────────────

repo="$tmp/kit"
kit "$repo"
git -C "$repo" add scripts core
git -C "$repo" commit -q -m 'chore: start'
install "$repo" >/dev/null || fail "the installer failed in a fresh repository"
hook="$repo/.git/hooks/commit-msg"
[ -x "$hook" ] || fail "the installer did not write an executable .git/hooks/commit-msg"
grep -qx '# charter-own commit-msg' "$hook" || fail "the hook does not carry its own marker"
grep -qx '# charter commit-msg' "$hook" && fail "the hook carries need_hooks' marker"
[ "$(tr -cd '\r' < "$hook" | wc -c | tr -d ' ')" = 0 ] || fail "the hook has carriage returns"

out="$(git -C "$repo" commit -q --allow-empty -m "fix: $(pad 68)" 2>&1)" &&
  fail "git accepted a 73-character subject with the hook installed"
grep -qF 'the line is 73 characters; the limit is 72' <<< "$out" ||
  fail "the 73-character subject was not refused for its length: $out"
git -C "$repo" commit -q --allow-empty -m "fix: $(pad 67)" || fail "git refused a 72-character subject"

# ── a linked worktree runs its own core/hooks/commit-msg ──────────────────────

git -C "$repo" worktree add -q "$tmp/linked" -b other
out="$(git -C "$tmp/linked" commit -q --allow-empty -m 'Fix: x' 2>&1)" &&
  fail "git accepted 'Fix: x' in a linked worktree"
grep -qF 'unknown type' <<< "$out" || fail "'Fix: x' was not refused by the commit rule: $out"
rm "$tmp/linked/core/hooks/commit-msg"
out="$(git -C "$tmp/linked" commit -q --allow-empty -m 'Fix: x' 2>&1)" ||
  fail "without core/hooks/commit-msg the hook refused the commit: $out"
grep -qF 'was not checked' <<< "$out" || fail "the hook let a message through without saying so: $out"

# ── installed once, and repaired ──────────────────────────────────────────────

cp "$hook" "$tmp/hook.current"
out="$(install "$repo")" || fail "a second run failed"
[ -z "$out" ] || fail "a second run printed '$out'"
cmp -s "$hook" "$tmp/hook.current" || fail "a second run changed the hook"

printf '#!/bin/sh\n# charter-own commit-msg\nexit 0\n' > "$hook"
install "$repo" >/dev/null || fail "the installer failed beside an outdated wrapper"
cmp -s "$hook" "$tmp/hook.current" || fail "an outdated wrapper was not rewritten"
[ -x "$hook" ] || fail "the rewritten wrapper is not executable"

# On Windows git runs a hook by its #! line, so there the bit cannot be lost.
chmod -x "$hook"
install "$repo" >/dev/null || fail "the installer failed beside a non-executable wrapper"
[ -x "$hook" ] || fail "the wrapper was left without its executable bit"
cmp -s "$hook" "$tmp/hook.current" || fail "restoring the bit changed the wrapper"

# ── core.hooksPath, and a caller elsewhere ────────────────────────────────────

repo="$tmp/hookspath"
kit "$repo"
git -C "$repo" config core.hooksPath .githooks
git init -q "$tmp/elsewhere"
before="$(snapshot "$tmp/elsewhere/.git/hooks")"
(cd "$tmp/elsewhere" && GIT_DIR="$tmp/elsewhere/.git" install "$repo") >/dev/null ||
  fail "the installer failed with core.hooksPath"
grep -qsx '# charter-own commit-msg' "$repo/.githooks/commit-msg" ||
  fail "the installer ignored core.hooksPath, or the repository that holds it"
[ "$(snapshot "$tmp/elsewhere/.git/hooks")" = "$before" ] ||
  fail "the installer wrote into the caller's repository"

# ── another hook is left alone ────────────────────────────────────────────────

for kind in project need_hooks; do
  repo="$tmp/$kind"
  kit "$repo"
  if [ "$kind" = project ]; then
    printf '#!/bin/sh\nexit 0\n' > "$repo/.git/hooks/commit-msg"
  else
    (cd "$repo" && source "$root/core/lib.sh" && need_hooks) >/dev/null || fail "need_hooks failed"
  fi
  cp "$repo/.git/hooks/commit-msg" "$tmp/hook.before"
  out="$(install "$repo")" || fail "the installer failed beside the $kind hook"
  cmp -s "$repo/.git/hooks/commit-msg" "$tmp/hook.before" || fail "the installer changed the $kind hook"
  grep -qF '.git/hooks/commit-msg' <<< "$out" || fail "the $kind hook's path was not named: '$out'"
  grep -qF 'was not installed' <<< "$out" || fail "the installer did not say it installed nothing: '$out'"
done

# ── nothing to install into ───────────────────────────────────────────────────

mkdir "$tmp/plain" "$tmp/empty"
copy "$tmp/plain"
before="$(snapshot "$tmp/plain")"
out="$(install "$tmp/plain")" || fail "the installer failed outside a repository"
[ -z "$out" ] || fail "outside a repository the installer printed '$out'"
[ "$(snapshot "$tmp/plain")" = "$before" ] || fail "the installer wrote files outside a repository"

repo="$tmp/nogit"
kit "$repo"
before="$(snapshot "$repo")"
node="$(command -v node)"
out="$(PATH="$tmp/empty" "$node" "$repo/scripts/install-commit-hook.mjs" 2>&1)" ||
  fail "the installer failed with no git on PATH: $out"
[ -z "$out" ] || fail "with no git on PATH the installer printed '$out'"
[ "$(snapshot "$repo")" = "$before" ] || fail "the installer wrote files with no git on PATH"

# ── the session hook ──────────────────────────────────────────────────────────

commands="$(node -e '
  const settings = JSON.parse(require("fs").readFileSync(process.argv[1], "utf8"))
  for (const group of settings.hooks.SessionStart) for (const hook of group.hooks) console.log(hook.command)
' "$root/.claude/settings.json")"
grep -qxF 'node "$CLAUDE_PROJECT_DIR/bin/charter.mjs" sync' <<< "$commands" ||
  fail ".claude/settings.json no longer runs charter sync at session start"
command="$(grep -F 'install-commit-hook.mjs' <<< "$commands")" ||
  fail ".claude/settings.json does not run the installer at session start"
repo="$tmp/session"
kit "$repo"
CLAUDE_PROJECT_DIR="$repo" bash -c "$command" >/dev/null || fail "the session-start command failed"
grep -qsx '# charter-own commit-msg' "$repo/.git/hooks/commit-msg" ||
  fail "the session-start command did not install the hook in CLAUDE_PROJECT_DIR"

echo "  ✓ the session-start installer writes this checkout's commit-msg hook where git looks,"
echo "    beside nothing foreign, repairs its own, and git enforces it, linked worktrees included"
