#!/usr/bin/env bash
# The commit-msg hook refuses exactly the messages core/rules/commits.md forbids, and says
# which part of the rule each one broke.
set -euo pipefail

hook="$PWD/core/hooks/commit-msg"
[ -f "$hook" ] || { echo "  ✗ core/hooks/commit-msg does not exist"; exit 1; }

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
fail() { echo "  ✗ $*"; exit 1; }

# One row per message: the expected result, the words a refusal must contain (empty for a pass),
# and the message, with \n for a newline and \r for a carriage return: a Windows editor may save
# the message with CRLF line ends, which git strips. A refusal that names no reason leaves its
# author guessing which part of the rule they broke.
#
# Read with `read`, not `$(cat <<…)`: bash 3.2, macOS's, misparses the quotes in a heredoc
# inside a command substitution and then exits 0 without running the rest of the script.
IFS= read -r -d '' cases <<'ROWS' || true
pass||fix: add x
pass||feat(lib): install the kit's commit-msg hook
pass||feat!: divide the rules into four sections
pass||fix(rules)!: rename a rule
pass||fix(plugins-2): say what a scope may hold
pass||revert: undo the release commit
pass||fix: `need_env` returns non-zero once
pass||fix(release): run verify through git's bash, fixes #45
pass||fix: add x\n# Please enter the commit message for your changes.\n#\n# On branch main
pass||fix: add x\n\n\n
pass||fix: add x\n# ------------------------ >8 ------------------------\ndiff --git a/x b/x\n+Body. Long.
pass||fixup! fix: Anything at all.
pass||squash! fix: add x\n\nA body, folded away later.
pass||amend! fix: add x\n\nfix: add y
refuse|one line|fix: add x\n\nWith a body.
refuse|one line|fix: add x\n\nCo-Authored-By: Someone <someone@example.com>
refuse|unknown type|feature: add x
refuse|unknown type|Fix: add x
refuse|type(scope): subject|add x
refuse|type(scope): subject|fix:add x
refuse|type(scope): subject|fix:
refuse|type(scope): subject|Merge branch 'main' into fix/x
refuse|type(scope): subject|Revert "fix: add x"
refuse|scope|fix(API): add x
refuse|scope|fix(): add x
refuse|capital|fix: Add x
refuse|period|fix: add x.
refuse|empty|# Only a comment\n
pass||fix: add x\r\n
pass||fix: add x\r\n\r\n
pass||fix: add x\r\n# Please enter the commit message for your changes.\r\n#\r\n
pass||fix: add x\r\n# ------------------------ >8 ------------------------\r\ndiff --git a/x b/x\r\n+Body. Long.\r\n
refuse|one line|fix: add x\r\n\r\nWith a body.\r\n
refuse|period|fix: add x.\r\n
refuse|empty|# Only a comment\r\n\r\n
ROWS
cases="${cases%$'\n'}"

# Lengths are counted in characters. An em dash is three bytes; a byte count would refuse a
# 72-character subject that holds one.
pad() { printf 'a%.0s' $(seq "$1"); }
cases+=$'\n'"pass||fix: $(pad 67)"
cases+=$'\n'"refuse|72|fix: $(pad 68)"
cases+=$'\n'"pass||fix: x — $(pad 63)"
cases+=$'\n'"pass||fix: $(pad 67)\\r\\n"
cases+=$'\n'"refuse|73 characters|fix: $(pad 68)\\r\\n"

checked=0
while IFS='|' read -r expect reason message; do
  printf '%b' "$message" > "$tmp/COMMIT_EDITMSG"
  shown="$(printf '%q' "$message")"
  if out="$(bash "$hook" "$tmp/COMMIT_EDITMSG" 2>&1)"; then
    [ "$expect" = pass ] || fail "the hook accepted $shown; it should refuse it ($reason)"
  else
    [ "$expect" = refuse ] || { echo "  ✗ the hook refused $shown:"; echo "$out"; exit 1; }
    grep -qF -- "$reason" <<< "$out" ||
      { echo "  ✗ refusing $shown, the hook did not say '$reason':"; echo "$out"; exit 1; }
  fi
  checked=$((checked + 1))
done <<< "$cases"

# ── need_hooks ────────────────────────────────────────────────────────────────

# This machine's own git config must not decide where hooks land or who commits.
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=check GIT_AUTHOR_EMAIL=check@example.com
export GIT_COMMITTER_NAME=check GIT_COMMITTER_EMAIL=check@example.com

# Each case runs against both forms of the preflight, core/lib.sh and core/lib.mjs, through
# lib-call.bash's `call`: one contract, not two.
# shellcheck source=lib-call.bash
source checks/lib-call.bash

for form in $FORMS; do
  repo="$tmp/$form/repo"
  git init -q "$repo"
  ( cd "$repo" && call "$form" need_hooks ) >/dev/null || fail "[$form] need_hooks failed in a fresh repository"
  installed="$repo/.git/hooks/commit-msg"
  [ -x "$installed" ] || fail "[$form] need_hooks did not write an executable .git/hooks/commit-msg"
  grep -qx '# charter commit-msg' "$installed" || fail "[$form] the installed hook carries no charter marker"

  # A second run is silent and changes nothing.
  cp "$installed" "$tmp/hook.before"
  out="$(cd "$repo" && call "$form" need_hooks)" || fail "[$form] a second need_hooks failed"
  [ -z "$out" ] || fail "[$form] a second need_hooks printed '$out'"
  cmp -s "$installed" "$tmp/hook.before" || fail "[$form] a second need_hooks rewrote the hook"

  # git skips a hook that is not executable without a word, so the current wrapper without its
  # bit gets it back. (On Windows git runs a hook by its #! line, which both forms see as the bit.)
  chmod -x "$installed"
  ( cd "$repo" && call "$form" need_hooks ) >/dev/null || fail "[$form] need_hooks failed beside a non-executable wrapper"
  [ -x "$installed" ] || fail "[$form] need_hooks left the current wrapper without its executable bit"

  # A project's own hook is never replaced; the developer is told the kit's is not installed, by
  # the path git gives, forward slashes and all, on every OS.
  repo="$tmp/$form/foreign"
  git init -q "$repo"
  printf '#!/bin/sh\nexit 0\n' > "$repo/.git/hooks/commit-msg"
  cp "$repo/.git/hooks/commit-msg" "$tmp/hook.before"
  out="$(cd "$repo" && call "$form" need_hooks)" || fail "[$form] need_hooks failed beside a foreign hook"
  cmp -s "$repo/.git/hooks/commit-msg" "$tmp/hook.before" || fail "[$form] need_hooks replaced a foreign hook"
  grep -qxF "  .git/hooks/commit-msg is this project's own, so charter's is not installed." <<< "$out" ||
    fail "[$form] need_hooks did not name the foreign hook as .git/hooks/commit-msg: got '$out'"

  # core.hooksPath moves the hooks directory, and the hook goes where git will look for it.
  repo="$tmp/$form/hookspath"
  git init -q "$repo"
  git -C "$repo" config core.hooksPath .githooks
  ( cd "$repo" && call "$form" need_hooks ) >/dev/null || fail "[$form] need_hooks failed with core.hooksPath"
  [ -f "$repo/.githooks/commit-msg" ] || fail "[$form] need_hooks ignored core.hooksPath"

  # A wrapper an older kit wrote — dev-kit's included — is brought up to date, not taken for the
  # project's own hook.
  repo="$tmp/$form/outdated"
  git init -q "$repo"
  printf '#!/bin/sh\n# dev-kit commit-msg\nf=node_modules/dev-kit/common/hooks/commit-msg\n[ -f "$f" ] || exit 0\nexec bash "$f" "$@"\n' \
    > "$repo/.git/hooks/commit-msg"
  ( cd "$repo" && call "$form" need_hooks ) >/dev/null || fail "[$form] need_hooks failed beside an outdated wrapper"
  grep -qx '# charter commit-msg' "$repo/.git/hooks/commit-msg" ||
    fail "[$form] need_hooks took a dev-kit wrapper for the project's own hook, or left it as it was"

  # Outside a repository there is nothing to install into, and ./run must not fail over that.
  mkdir -p "$tmp/$form/plain"
  ( cd "$tmp/$form/plain" && call "$form" need_hooks ) >/dev/null || fail "[$form] need_hooks failed outside a repository"
  [ -z "$(ls -A "$tmp/$form/plain")" ] || fail "[$form] need_hooks wrote files outside a repository"

  # No git at all is the same: nothing to install into, and no failure. Node stays on PATH.
  repo="$tmp/$form/nogit"
  git init -q "$repo"
  mkdir -p "$tmp/nodeonly"
  ln -sf "$NODE" "$tmp/nodeonly/node"
  ( cd "$repo" && PATH="$tmp/nodeonly" call "$form" need_hooks ) >/dev/null || fail "[$form] need_hooks failed with no git on PATH"
  [ -e "$repo/.git/hooks/commit-msg" ] && fail "[$form] need_hooks wrote a hook with no git on PATH"
done

# A hook either form wrote is in place for the other, which then prints nothing and changes
# nothing: a project that moves from a bash ./run to a Node one keeps its hook as it is.
for pair in "bash node" "node bash"; do
  read -r first second <<< "$pair"
  repo="$tmp/$first-then-$second"
  git init -q "$repo"
  ( cd "$repo" && call "$first" need_hooks ) >/dev/null || fail "[$first] need_hooks failed"
  cp "$repo/.git/hooks/commit-msg" "$tmp/hook.before"
  out="$(cd "$repo" && call "$second" need_hooks)" || fail "[$second] need_hooks failed after [$first]'s"
  [ -z "$out" ] || fail "[$second] need_hooks rewrote [$first]'s hook, printing '$out'"
  cmp -s "$repo/.git/hooks/commit-msg" "$tmp/hook.before" || fail "[$second] need_hooks changed [$first]'s hook"
done

# ── end to end ────────────────────────────────────────────────────────────────

# A consumer holding the unpacked tarball, as a registry or git install gives it: proves the
# wrapper reaches the script and that git refuses, not just that the script exits 1.
consumer="$tmp/consumer"
mkdir -p "$consumer/node_modules/charter"
tarball="$(npm pack --silent --pack-destination "$tmp")"
tar -xzf "$tmp/$tarball" -C "$consumer/node_modules/charter" --strip-components 1
git init -q "$consumer"
echo 'node_modules/' > "$consumer/.gitignore"
git -C "$consumer" add .gitignore
( cd "$consumer" && source node_modules/charter/core/lib.sh && need_hooks ) >/dev/null ||
  fail "need_hooks failed in a consumer"
git -C "$consumer" commit -q -m 'Fix: x' 2>/dev/null && fail "git accepted 'Fix: x' with the hook installed"
git -C "$consumer" commit -q -m 'fix: x' 2>/dev/null || fail "git refused 'fix: x' with the hook installed"

# Before the kit is installed — a fresh clone — the wrapper lets every commit through, and says
# that nothing was checked rather than passing in silence.
rm -rf "$consumer/node_modules"
err="$(git -C "$consumer" commit -q --allow-empty -m 'Fix: y' 2>&1 >/dev/null)" ||
  fail "with the kit not installed, the wrapper still refused a commit"
grep -q 'was not checked' <<< "$err" ||
  fail "with the kit not installed, the wrapper let the commit through without saying so: got '$err'"

echo "  ✓ the commit-msg hook judges $checked messages as the commit rule does; need_hooks, in both"
echo "    forms, installs it once, beside nothing foreign, where core.hooksPath points, each taking"
echo "    the other's as its own, and git enforces it"
