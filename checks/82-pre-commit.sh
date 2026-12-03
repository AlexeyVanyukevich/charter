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

echo "  ✓ the pre-commit hook judges $checked staged cases by their staged content, names what it"
echo "    refuses with the commands that fix it, passes with a note without Prettier, and starts"
echo "    node once"
