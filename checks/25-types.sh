#!/usr/bin/env bash
# core/lib.mjs carries its types as JSDoc, and is held to the strictness the node stack sells. The
# declaration it ships, core/lib.d.mts, is what TypeScript makes of that JSDoc, and a TypeScript
# consumer gets those types by the specifier the README gives.
set -euo pipefail

[ -f core/lib.mjs ] || { echo "  ✗ core/lib.mjs does not exist"; exit 1; }
fail() { echo "  ✗ $*"; exit 1; }

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

( cd tests/fixture && npm install --silent --no-audit --no-fund )

# ── 1. the code agrees with its types ─────────────────────────────────────────

# The emit goes to a scratch directory: this part type-checks, and never writes core/.
out="$( cd tests/fixture && npx tsc -p tsconfig.lib.json --outDir "$tmp/decl" 2>&1 )" || {
  echo "  ✗ core/lib.mjs does not type-check under stacks/node/tsconfig:"
  echo "$out" | head -60
  exit 1
}

# ── 2. no any is written in the core's JSDoc ──────────────────────────────────

# TypeScript reads each of these as `any` without an error: the word itself, `*` (alone or as a
# type argument) and `Function`. Each counts only inside braces, a JSDoc type, so prose such as
# "in any workspace" is not a find. A boundary is a character that cannot be in a name, which
# every grep reads the same.
name='A-Za-z0-9_$'
any_type="\\{([^}]*[^}$name])?(any|Function)([^$name]|\$)|\\{[^}]*\\*"
# A JSON.parse result is `any` too, and nothing flags it, so each is cast to the shape the code
# reads, on its own line.
uncast() { grep 'JSON\.parse(' <<< "$1" | grep -vE '@type \{.*\} \*/ \(JSON\.parse\(' || true; }
finds() { grep -E "$any_type" <<< "$1" || uncast "$1"; }

# Each row: expected verdict, then a line of a core. The verdict is data, not a second pattern.
jsdoc_rows=(
  'found|/** @param {any} x */'
  'found|/** @returns {Promise<any>} */'
  'found|/** @param {*} x */'
  'found|/** @type {Record<string, *>} */'
  'found|/** @param {Function} f */'
  'found|  const settings = JSON.parse(text)'
  'clean|/** Whether charter.json names typescript in any workspace. */'
  'clean|/** @param {Company} owner */'
  'clean|/** @param {FunctionLike} f */'
  'clean|/** @param {string} anything, any text */'
  'clean|  const settings = /** @type {{ a?: string }} */ (JSON.parse(text))'
  'clean|  const list = /** @type {{ name: string }[]} */ (JSON.parse(text)).some((m) => m)'
)
for row in "${jsdoc_rows[@]}"; do
  expected="${row%%|*}"
  line="${row#*|}"
  if [ -n "$(finds "$line")" ]; then got=found; else got=clean; fi
  [ "$got" = "$expected" ] || fail "the any search: '$line' expected $expected, got $got"
done

found="$(grep -nE "$any_type" core/lib.mjs || true)"
[ -z "$found" ] || { echo "  ✗ core/lib.mjs writes a type that is any:"; echo "$found"; exit 1; }
found="$(uncast "$(grep -n 'JSON\.parse(' core/lib.mjs || true)")"
[ -z "$found" ] || { echo "  ✗ core/lib.mjs leaves a JSON.parse result uncast:"; echo "$found"; exit 1; }

# ── 3. the shipped declaration agrees with the code ───────────────────────────

regenerate='(cd tests/fixture && npx tsc -p tsconfig.lib.json)'
[ -f core/lib.d.mts ] || fail "core/lib.d.mts does not exist. Write it: $regenerate"

# Line ends aside: a Windows checkout may hold the committed file with CRLF, and tsc writes LF.
same_declaration() {
  local committed=$1 fresh=$2
  cmp -s <(tr -d '\r' < "$committed") <(tr -d '\r' < "$fresh") && return 0
  echo "  ✗ core/lib.d.mts is stale: it is not what core/lib.mjs's JSDoc gives"
  diff <(tr -d '\r' < "$committed") <(tr -d '\r' < "$fresh") | head -10
  echo "  Rewrite it: $regenerate"
  return 1
}

# The comparison itself, on any OS. Each row: the verdict, then what is done to the committed file,
# taken with LF ends, before it is compared with the file as committed. A stale file fails below,
# not here.
transform() {
  case "$1" in
    crlf) awk '{ printf "%s\r\n", $0 }' ;;
    retyped) awk '!done && sub(/: string/, ": number") { done = 1 } 1' ;;
  esac
}
declaration_rows=(
  'same|crlf'
  'stale|retyped'
)
tr -d '\r' < core/lib.d.mts > "$tmp/lf.d.mts"
for row in "${declaration_rows[@]}"; do
  expected="${row%%|*}"
  how="${row#*|}"
  transform "$how" < "$tmp/lf.d.mts" > "$tmp/row.d.mts"
  ! cmp -s "$tmp/lf.d.mts" "$tmp/row.d.mts" || fail "the declaration row '$how' changed nothing"
  got=same
  said="$(same_declaration "$tmp/row.d.mts" core/lib.d.mts)" || got=stale
  [ "$got" = "$expected" ] || fail "the declaration row '$how' expected $expected, got $got"
  [ "$got" = same ] || grep -qF "$regenerate" <<< "$said" ||
    fail "the declaration row '$how' does not name the command that rewrites the file"
done

same_declaration core/lib.d.mts "$tmp/decl/lib.d.mts" || exit 1

# ── 4. the declaration has no any anywhere ────────────────────────────────────

# Without comments, so the word in prose is not a find. This reaches what part 5's probe does
# not: an any inside a returned object or a type argument.
( cd tests/fixture && npx tsc -p tsconfig.lib.json --outDir "$tmp/bare" --removeComments ) >/dev/null
found="$(grep -nE "(^|[^$name])any([^$name]|\$)" "$tmp/bare/lib.d.mts" || true)"
[ -z "$found" ] || { echo "  ✗ core/lib.d.mts declares an any:"; echo "$found"; exit 1; }

# ── 5. a consumer gets the types ──────────────────────────────────────────────

# skipLibCheck is off there: under the stack's, a type the declaration names that does not
# resolve is neither an error nor any to the probe, and takes every argument.
out="$( cd tests/fixture && npx tsc -p tsconfig.core.json 2>&1 )" || {
  echo "  ✗ a TypeScript consumer of charter/core/lib does not compile:"
  echo "$out" | head -30
  exit 1
}

echo "  ✓ core/lib.mjs type-checks and writes no any; its declaration is current, has no any, and"
echo "    gives a consumer its types; ${#jsdoc_rows[@]} any-search rows and ${#declaration_rows[@]} declaration rows hold"
