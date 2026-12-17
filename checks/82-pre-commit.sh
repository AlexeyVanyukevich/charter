#!/usr/bin/env bash
# The pre-commit hook refuses a commit whose staged files Prettier rejects, judging the staged
# content, and names every file it refuses and the commands that fix them.
set -euo pipefail

hook="$PWD/core/hooks/pre-commit"
[ -f "$hook" ] || { echo "  ✗ core/hooks/pre-commit does not exist"; exit 1; }
fixture="$PWD/tests/fixture"

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
fail() { echo "  ✗ $*"; exit 1; }
# link <directory> <link>. Git Bash's ln -s copies instead of linking; a junction needs no
# privilege on Windows, and elsewhere Node ignores the type and makes a symlink.
link() { node -e 'require("fs").symlinkSync(process.argv[1], process.argv[2], "junction")' "$1" "$2"; }

# This machine's own git config must not decide who commits or what git ignores.
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=check GIT_AUTHOR_EMAIL=check@example.com
export GIT_COMMITTER_NAME=check GIT_COMMITTER_EMAIL=check@example.com

# The hook uses the consumer's own Prettier, here the fixture's. Installed only when absent, and
# the fixture's tracked files are left as they are.
[ -d "$fixture/node_modules/prettier" ] || (cd "$fixture" && npm install --silent --no-audit --no-fund)
[ -d "$fixture/node_modules/prettier" ] || fail "tests/fixture has no Prettier"

# A scratch repository that consumes the typescript stack's Prettier config. Its node_modules is
# a link to the fixture's: nothing is ever written through it.
repo_count=0
new_repo() {
  repo_count=$((repo_count + 1))
  repo="$tmp/repo-$repo_count"
  git init -q "$repo"
  echo '{ "prettier": "charter/stacks/typescript/prettier" }' > "$repo/package.json"
  link "$fixture/node_modules" "$repo/node_modules"
}
# The same, with a node_modules of its own, for a case that must not touch the fixture's.
own_modules() {
  new_repo
  rm "$repo/node_modules"
  mkdir "$repo/node_modules"
}

# ── the staged cases ──────────────────────────────────────────────────────────

# One row per blob, as printf %b reads it. Each is formatted or not by the typescript stack's
# config (no semicolons, single quotes, printWidth 100), not by Prettier's defaults: `split`
# joins to 98 columns, which the default 80 would keep split.
IFS= read -r -d '' blobs <<'ROWS' || true
bad_ts|export const greeting = "hello";\n
good_ts|export const greeting = 'hello'\n
split|export const total = computeTotalAmount(\n  firstArgumentName,\n  secondArgumentName,\n  thirdArgumentName,\n)\n
tabs|export function f() {\n\treturn 1\n}\n
syntax|export const = ;\n
md_loose|- one\n\n  more\n- two\n
ROWS

# One row per staged file: the expected result, the staged path, the blob it holds, and what
# else is true of it. A refusal names the path. Read with `read`, not `$(cat <<…)`: bash 3.2
# misparses the quotes in a heredoc inside a command substitution.
#
#   workgood, workbad  the working-tree copy differs from what is staged
#   prettierignore     the project's .prettierignore lists the path
#   gitignore          .gitignore lists the path, which is added with -f
#   editorconfig       .editorconfig asks for tabs
#   delete             the file was committed and its deletion is what is staged
#   rename             <path>.orig, a path Prettier skips, was committed and is staged as a rename to <path>
#   symlink            the path is a symbolic link, staged as one
#   big                a megabyte of formatted comments
IFS= read -r -d '' cases <<'ROWS' || true
refuse|a.ts|bad_ts|
pass|a.ts|good_ts|
refuse|notes.md|md_loose|
refuse|total.ts|split|
refuse|broken.ts|syntax|
pass|ignored.ts|bad_ts|prettierignore
pass|generated.ts|bad_ts|gitignore
pass|data.unknownext|bad_ts|
pass|old.ts|bad_ts|delete
pass|link.ts|bad_ts|symlink
refuse|my file.ts|bad_ts|
refuse|web/src/a.ts|bad_ts|
refuse|a.ts|bad_ts|workgood
pass|a.ts|good_ts|workbad
pass|tabs.ts|tabs|editorconfig
pass|big.ts|good_ts|big
refuse|renamed.ts|bad_ts|rename
pass|-|-|
ROWS
cases="${cases%$'\n'}"

blob_of() {
  local key content
  while IFS='|' read -r key content; do
    if [ "$key" = "$1" ]; then printf '%b' "$content"; return 0; fi
  done <<< "$blobs"
  fail "no blob named $1"
}

stage_case() {
  local path=$1 key=$2 extra=$3
  [ "$path" = - ] && return 0
  mkdir -p "$repo/$(dirname "$path")"
  case "$extra" in
    delete)
      blob_of "$key" > "$repo/$path"
      git -C "$repo" add -- "$path"
      git -C "$repo" commit -q -m 'fix: x'
      git -C "$repo" rm -q -- "$path" ;;
    rename)
      blob_of "$key" > "$repo/$path.orig"
      git -C "$repo" add -- "$path.orig"
      git -C "$repo" commit -q -m 'fix: x'
      git -C "$repo" mv -- "$path.orig" "$path"
      git -C "$repo" diff --cached --raw | grep -q '^:[0-9]* [0-9]* [0-9a-f]* [0-9a-f]* R' ||
        fail "the staged change of $path is not a rename" ;;
    symlink)
      echo target > "$repo/target.txt"
      ln -s target.txt "$repo/$path"
      git -C "$repo" add -- "$path" ;;
    big)
      node -e 'process.stdout.write(("// " + "x".repeat(77) + "\n").repeat(13000))' > "$repo/$path"
      git -C "$repo" add -- "$path" ;;
    gitignore)
      printf '%s\n' "$path" > "$repo/.gitignore"
      blob_of "$key" > "$repo/$path"
      git -C "$repo" add -f -- "$path" ;;
    *)
      case "$extra" in
        prettierignore) printf '%s\n' "$path" > "$repo/.prettierignore" ;;
        editorconfig) printf '[*.ts]\nindent_style = tab\n' > "$repo/.editorconfig" ;;
      esac
      blob_of "$key" > "$repo/$path"
      git -C "$repo" add -- "$path"
      case "$extra" in
        workgood) blob_of good_ts > "$repo/$path" ;;
        workbad) blob_of bad_ts > "$repo/$path" ;;
      esac ;;
  esac
}

checked=0
while IFS='|' read -r expect path key extra; do
  new_repo
  stage_case "$path" "$key" "$extra"
  if out="$(cd "$repo" && bash "$hook" 2>&1)"; then
    [ "$expect" = pass ] || fail "the hook accepted staged $path ($key $extra); it should refuse it"
    [ -z "$out" ] || fail "the hook passed staged $path ($key $extra) but printed: $out"
  else
    [ "$expect" = refuse ] || { echo "  ✗ the hook refused staged $path ($key $extra):"; echo "$out"; exit 1; }
    grep -qxF -- "  - $path" <<< "$out" ||
      { echo "  ✗ refusing $path, the hook did not name it:"; echo "$out"; exit 1; }
  fi
  checked=$((checked + 1))
done <<< "$cases"

# ── what a refusal prints, and what it leaves alone ──────────────────────────

new_repo
for name in one two; do blob_of bad_ts > "$repo/$name.ts"; done
blob_of good_ts > "$repo/fine.ts"
blob_of bad_ts > "$repo/with space.ts"
git -C "$repo" add one.ts two.ts fine.ts "with space.ts"
snapshot() { (cd "$repo" && cksum .git/index && git ls-files -s && cat -- *.ts) ; }
snapshot > "$tmp/before"
out="$(cd "$repo" && bash "$hook" 2>&1)" && fail "the hook accepted unformatted files"
snapshot > "$tmp/after"
cmp -s "$tmp/before" "$tmp/after" || fail "the hook changed the index or a file"
listed="$(sed -n 's/^  - //p' <<< "$out" | sort)"
[ "$listed" = "$(printf 'one.ts\ntwo.ts\nwith space.ts')" ] || fail "the hook named the wrong files: $listed"
grep -qF '✗' <<< "$out" || fail "a refusal has no ✗ line"
grep -qE '^    npx prettier --write .*one\.ts two\.ts with\\ space\.ts$' <<< "$out" ||
  fail "a refusal has no quoted prettier --write command: $out"
grep -qE '^    git add .*one\.ts two\.ts with\\ space\.ts$' <<< "$out" ||
  fail "a refusal has no quoted git add command: $out"

# ── without Prettier, or with one that cannot run ────────────────────────────

own_modules
blob_of bad_ts > "$repo/a.ts"
git -C "$repo" add a.ts
err="$(cd "$repo" && bash "$hook" 2>&1 >/dev/null)" || fail "without Prettier the hook refused the commit"
grep -qF 'npm install -D prettier' <<< "$err" || fail "without Prettier the hook did not say how to install it: '$err'"
grep -qF 'not checked' <<< "$err" || fail "without Prettier the hook did not say formatting was not checked: '$err'"

own_modules
mkdir -p "$repo/node_modules/prettier"
echo '{ "name": "prettier", "main": "index.cjs" }' > "$repo/node_modules/prettier/package.json"
echo 'throw new Error("broken")' > "$repo/node_modules/prettier/index.cjs"
blob_of good_ts > "$repo/a.ts"
git -C "$repo" add a.ts
err="$(cd "$repo" && bash "$hook" 2>&1)" && fail "a Prettier that cannot load passed the commit"
grep -qF 'could not check' <<< "$err" || fail "a Prettier that cannot load was not reported: '$err'"

new_repo
mkdir -p "$tmp/nonode"
for tool in git mktemp rm; do ln -sf "$(command -v "$tool")" "$tmp/nonode/$tool"; done
blob_of good_ts > "$repo/a.ts"
git -C "$repo" add a.ts
err="$(cd "$repo" && PATH="$tmp/nonode" "$BASH" "$hook" 2>&1)" && fail "with no node on PATH the hook passed the commit"
grep -qF 'node' <<< "$err" || fail "with no node on PATH the hook did not name node: '$err'"

# ── Prettier and node start a fixed number of times ──────────────────────────

# Whatever sits between the heredoc's markers is JavaScript, one node process for every staged
# file. What is left is shell, and no loop in it may start node, npx or prettier.
grep -q "<<'JS'" "$hook" || fail "the hook has no JavaScript heredoc; the loop check has nothing to strip"
looped="$(awk '
  /<<.JS. / { skip = 1; next }
  skip && /^JS$/ { skip = 0; next }
  skip { next }
  /^[[:space:]]*#/ { next }
  /^[[:space:]]*(for|while|until)[[:space:]]/ { depth++ }
  depth > 0 && /(node|npx|prettier)/ { print }
  /^[[:space:]]*done/ { depth-- }
' "$hook")"
[ -z "$looped" ] || fail "the hook starts node, npx or prettier inside a loop: $looped"

# ── need_hooks ────────────────────────────────────────────────────────────────

# Each case runs against both forms of the preflight, core/lib.sh and core/lib.mjs, through
# lib-call.bash's `call`: one contract, not two.
# shellcheck source=lib-call.bash
source checks/lib-call.bash

ts_json='{ "workspaces": { "web": ["typescript"] } }'
no_ts_json='{ "workspaces": { ".": ["node", "vitest"] } }'

# A repository, with the charter.json given, or none when the second argument is left out.
hooked_repo() {
  repo="$tmp/$1"
  git init -q "$repo"
  if [ $# -gt 1 ]; then printf '%s\n' "$2" > "$repo/charter.json"; fi
}

for form in $FORMS; do
  # Named in a workspace only, the pre-commit wrapper is installed beside commit-msg's.
  hooked_repo "$form-install" "$ts_json"
  installed="$repo/.git/hooks/pre-commit"
  ( cd "$repo" && call "$form" need_hooks ) >/dev/null || fail "[$form] need_hooks failed with typescript named"
  [ -x "$installed" ] || fail "[$form] need_hooks did not write an executable .git/hooks/pre-commit"
  grep -qx '# charter pre-commit' "$installed" || fail "[$form] the installed pre-commit hook carries no charter marker"
  [ -x "$repo/.git/hooks/commit-msg" ] || fail "[$form] need_hooks did not write commit-msg beside it"
  head -n 1 "$installed" | grep -qx '#!/bin/sh' || fail "[$form] the pre-commit wrapper is not a POSIX sh script"

  # A second run is silent and changes nothing.
  cp "$installed" "$tmp/hook.before"
  out="$(cd "$repo" && call "$form" need_hooks)" || fail "[$form] a second need_hooks failed"
  [ -z "$out" ] || fail "[$form] a second need_hooks printed '$out'"
  cmp -s "$installed" "$tmp/hook.before" || fail "[$form] a second need_hooks rewrote the pre-commit hook"

  # git skips a hook that is not executable without a word, so the wrapper gets its bit back.
  chmod -x "$installed"
  ( cd "$repo" && call "$form" need_hooks ) >/dev/null || fail "[$form] need_hooks failed beside a non-executable wrapper"
  [ -x "$installed" ] || fail "[$form] need_hooks left the pre-commit wrapper without its executable bit"

  # A wrapper with the marker and outdated text is brought up to date.
  printf '#!/bin/sh\n# charter pre-commit\nexit 0\n' > "$installed"
  ( cd "$repo" && call "$form" need_hooks ) >/dev/null || fail "[$form] need_hooks failed beside an outdated wrapper"
  cmp -s "$installed" "$tmp/hook.before" || fail "[$form] need_hooks left an outdated pre-commit wrapper as it was"

  # core.hooksPath moves the hooks directory.
  hooked_repo "$form-hookspath" "$ts_json"
  git -C "$repo" config core.hooksPath .githooks
  ( cd "$repo" && call "$form" need_hooks ) >/dev/null || fail "[$form] need_hooks failed with core.hooksPath"
  [ -f "$repo/.githooks/pre-commit" ] || fail "[$form] need_hooks ignored core.hooksPath for pre-commit"

  # No typescript, or no charter.json: nothing is written.
  hooked_repo "$form-no-ts" "$no_ts_json"
  ( cd "$repo" && call "$form" need_hooks ) >/dev/null || fail "[$form] need_hooks failed with no typescript"
  [ -e "$repo/.git/hooks/pre-commit" ] && fail "[$form] need_hooks wrote pre-commit though no workspace names typescript"
  hooked_repo "$form-no-manifest"
  ( cd "$repo" && call "$form" need_hooks ) >/dev/null || fail "[$form] need_hooks failed with no charter.json"
  [ -e "$repo/.git/hooks/pre-commit" ] && fail "[$form] need_hooks wrote pre-commit with no charter.json"

  # The kit's wrapper is removed, in one line, once typescript leaves charter.json.
  hooked_repo "$form-removal" "$ts_json"
  ( cd "$repo" && call "$form" need_hooks ) >/dev/null
  printf '%s\n' "$no_ts_json" > "$repo/charter.json"
  out="$(cd "$repo" && call "$form" need_hooks)" || fail "[$form] need_hooks failed removing the wrapper"
  [ -e "$repo/.git/hooks/pre-commit" ] && fail "[$form] need_hooks left the wrapper once no workspace names typescript"
  [ "$(wc -l <<< "$out" | tr -d ' ')" = 1 ] || fail "[$form] removing the wrapper did not print one line: '$out'"
  [ "$out" = '  Removed .git/hooks/pre-commit: no workspace in charter.json names typescript.' ] ||
    fail "[$form] the removal line does not name the hook as .git/hooks/pre-commit: '$out'"
  [ -x "$repo/.git/hooks/commit-msg" ] || fail "[$form] removing pre-commit took commit-msg with it"

  # A project's own pre-commit hook is never touched; with typescript named it is told how to
  # call the kit's, without it nothing is said.
  hooked_repo "$form-foreign" "$ts_json"
  printf '#!/bin/sh\nexit 0\n' > "$repo/.git/hooks/pre-commit"
  cp "$repo/.git/hooks/pre-commit" "$tmp/hook.before"
  out="$(cd "$repo" && call "$form" need_hooks)" || fail "[$form] need_hooks failed beside a foreign pre-commit"
  cmp -s "$repo/.git/hooks/pre-commit" "$tmp/hook.before" || fail "[$form] need_hooks replaced a foreign pre-commit hook"
  grep -qxF "  .git/hooks/pre-commit is this project's own, so charter's is not installed." <<< "$out" ||
    fail "[$form] need_hooks did not name the foreign pre-commit as .git/hooks/pre-commit: '$out'"
  grep -qF 'node_modules/charter/core/hooks/pre-commit' <<< "$out" ||
    fail "[$form] need_hooks did not say how to call the kit's pre-commit: '$out'"
  printf '%s\n' "$no_ts_json" > "$repo/charter.json"
  out="$(cd "$repo" && call "$form" need_hooks)" || fail "[$form] need_hooks failed beside a foreign pre-commit and no typescript"
  cmp -s "$repo/.git/hooks/pre-commit" "$tmp/hook.before" || fail "[$form] need_hooks changed a foreign pre-commit hook"
  if grep -q 'pre-commit' <<< "$out"; then fail "[$form] need_hooks spoke of a foreign pre-commit with no typescript: '$out'"; fi

  # The two hooks are decided apart: a project's own commit-msg does not stop pre-commit.
  hooked_repo "$form-own-commit-msg" "$ts_json"
  printf '#!/bin/sh\nexit 0\n' > "$repo/.git/hooks/commit-msg"
  cp "$repo/.git/hooks/commit-msg" "$tmp/hook.before"
  ( cd "$repo" && call "$form" need_hooks ) >/dev/null || fail "[$form] need_hooks failed beside a foreign commit-msg"
  cmp -s "$repo/.git/hooks/commit-msg" "$tmp/hook.before" || fail "[$form] need_hooks replaced a foreign commit-msg hook"
  grep -qx '# charter pre-commit' "$repo/.git/hooks/pre-commit" ||
    fail "[$form] a foreign commit-msg stopped the pre-commit wrapper"
  # …and a project's own pre-commit does not stop commit-msg.
  hooked_repo "$form-own-pre-commit" "$ts_json"
  printf '#!/bin/sh\nexit 0\n' > "$repo/.git/hooks/pre-commit"
  ( cd "$repo" && call "$form" need_hooks ) >/dev/null || fail "[$form] need_hooks failed beside a foreign pre-commit"
  grep -qx '# charter commit-msg' "$repo/.git/hooks/commit-msg" ||
    fail "[$form] a foreign pre-commit stopped the commit-msg wrapper"

  # A charter.json that is not JSON stops the preflight and names the file.
  hooked_repo "$form-invalid" '{'
  err="$(cd "$repo" && call "$form" need_hooks 2>&1 >/dev/null)" && fail "[$form] need_hooks went on with an invalid charter.json"
  grep -qF 'charter.json' <<< "$err" || fail "[$form] need_hooks did not name charter.json: '$err'"

  # Outside a repository there is nothing to install into, and no failure.
  mkdir -p "$tmp/$form-plain"
  printf '%s\n' "$ts_json" > "$tmp/$form-plain/charter.json"
  out="$(cd "$tmp/$form-plain" && call "$form" need_hooks)" || fail "[$form] need_hooks failed outside a repository"
  [ -z "$out" ] || fail "[$form] need_hooks printed outside a repository: '$out'"
done

# A pair of hooks either form wrote is in place for the other, which prints nothing and changes
# no file.
for pair in "bash node" "node bash"; do
  read -r first second <<< "$pair"
  hooked_repo "$first-then-$second" "$ts_json"
  ( cd "$repo" && call "$first" need_hooks ) >/dev/null || fail "[$first] need_hooks failed"
  cp "$repo/.git/hooks/pre-commit" "$tmp/hook.before"
  out="$(cd "$repo" && call "$second" need_hooks)" || fail "[$second] need_hooks failed after [$first]'s"
  [ -z "$out" ] || fail "[$second] need_hooks rewrote [$first]'s hooks, printing '$out'"
  cmp -s "$repo/.git/hooks/pre-commit" "$tmp/hook.before" || fail "[$second] need_hooks changed [$first]'s pre-commit wrapper"
done

# ── init ──────────────────────────────────────────────────────────────────────

# init adds typescript and installs the hook in the same run. A stub claude keeps this machine's
# plugins out of it.
mkdir -p "$tmp/bin"
cat > "$tmp/bin/claude" <<'FAKE'
#!/usr/bin/env bash
case "$*" in
  'plugin list --json') echo '[]' ;;
  'plugin marketplace list --json') echo '[{"name":"claude-plugins-official"}]' ;;
esac
FAKE
chmod +x "$tmp/bin/claude"
if [ "$(node -p process.platform)" = win32 ]; then
  printf '@"%s" "%%~dp0claude" %%*\r\n' "$(cygpath -w "$BASH")" > "$tmp/bin/claude.cmd"
fi
cli="$PWD/bin/charter.mjs"
repo="$tmp/init"
mkdir -p "$repo/node_modules/charter"
git init -q "$repo"
( cd "$repo" && PATH="$tmp/bin:$PATH" node "$cli" init typescript ) >/dev/null || fail "init typescript failed"
grep -qx '# charter pre-commit' "$repo/.git/hooks/pre-commit" || fail "init typescript did not install the pre-commit hook"

# ── end to end ────────────────────────────────────────────────────────────────

# A consumer holding the unpacked tarball, as a registry or git install gives it, and the
# fixture's Prettier: git itself refuses, through the wrapper.
consumer="$tmp/consumer"
mkdir -p "$consumer/node_modules/charter"
tarball="$(npm pack --silent --pack-destination "$tmp")"
tar -xzf "$tmp/$tarball" -C "$consumer/node_modules/charter" --strip-components 1
link "$fixture/node_modules/prettier" "$consumer/node_modules/prettier"
git init -q "$consumer"
printf '{\n  "prettier": "charter/stacks/typescript/prettier"\n}\n' > "$consumer/package.json"
printf '%s\n' "$ts_json" > "$consumer/charter.json"
mkdir -p "$consumer/web"
( cd "$consumer" && source node_modules/charter/core/lib.sh && need_hooks ) >/dev/null || fail "need_hooks failed in a consumer"
[ -x "$consumer/.git/hooks/pre-commit" ] && [ -x "$consumer/.git/hooks/commit-msg" ] ||
  fail "the consumer's hooks directory lacks pre-commit beside commit-msg"
blob_of bad_ts > "$consumer/web/a.ts"
git -C "$consumer" add web/a.ts
git -C "$consumer" commit -q -m 'feat: add a' 2>/dev/null && fail "git accepted an unformatted file with the hook installed"
blob_of good_ts > "$consumer/web/a.ts"
git -C "$consumer" add web/a.ts
git -C "$consumer" commit -q -m 'feat: add a' 2>/dev/null || fail "git refused a formatted file with the hook installed"

# Without Prettier the commit goes through and says formatting was not checked.
blob_of bad_ts > "$consumer/web/b.ts"
git -C "$consumer" add web/b.ts
rm "$consumer/node_modules/prettier"
err="$(git -C "$consumer" commit -q -m 'feat: add b' 2>&1 >/dev/null)" || fail "without Prettier git refused the commit"
grep -qF 'not checked' <<< "$err" && grep -qF 'npm install -D prettier' <<< "$err" ||
  fail "without Prettier the commit did not say so: '$err'"

# Before the kit is installed — a fresh clone — the wrapper lets every commit through, and says
# the staged files were not checked.
rm -rf "$consumer/node_modules/charter"
err="$(git -C "$consumer" commit -q --allow-empty -m 'fix: y' 2>&1 >/dev/null)" ||
  fail "with the kit not installed, the pre-commit wrapper still refused a commit"
grep -qF 'were not checked' <<< "$err" && grep -qF 'npm install' <<< "$err" ||
  fail "with the kit not installed, the pre-commit wrapper did not say so: '$err'"

echo "  ✓ the pre-commit hook judges $checked staged cases by their staged content, names what it"
echo "    refuses with the commands that fix it, passes with a note without Prettier, and starts"
echo "    node once; need_hooks, in both forms, installs, refreshes and removes its wrapper, leaves"
echo "    a project's own alone, and git enforces it"
