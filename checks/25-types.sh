#!/usr/bin/env bash
# core/lib.mjs carries its types as JSDoc, and is held to the strictness the node stack sells.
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

echo "  ✓ core/lib.mjs type-checks, and writes no any"
