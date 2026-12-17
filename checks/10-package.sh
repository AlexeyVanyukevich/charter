#!/usr/bin/env bash
# The package resolves from a consumer and ships exactly what it means to ship.
set -euo pipefail

fixture="tests/fixture"

# `npm pack` is the only honest answer to "what does a consumer get?" — `files` and
# `.npmignore` interact in ways that are easier to check than to reason about.
packed="$(npm pack --dry-run --json 2>/dev/null | node -e '
  const [pkg] = JSON.parse(require("fs").readFileSync(0, "utf8"))
  console.log(pkg.files.map((f) => f.path).sort().join("\n"))
')"

expect_packed() {
  grep -qx "$1" <<< "$packed" || { echo "  ✗ $1 is not in the package"; return 1; }
}

expect_packed 'package.json'
expect_packed 'bin/charter.mjs'
expect_packed 'bin/modules.mjs'
expect_packed 'bin/release.mjs'
expect_packed 'bin/scan.mjs'
expect_packed 'bin/sync.mjs'

# Every file in a module ships. A file left out of `files` still arrives over git, which
# installs the whole repository, and is missing only from the registry tarball — the one
# difference between the two channels that nothing else would catch.
while read -r file; do
  expect_packed "$file"
done < <(find core domains stacks -type f 2>/dev/null | sort)

# A shipped file that still names a 1.x path sends a consumer somewhere that no longer exists.
stale="$(grep -rnE '(dev-kit|charter)/(tsconfig|prettier|rules|sh|ignore)([^a-z]|$)' \
  core domains stacks 2>/dev/null || true)"
[ -z "$stale" ] || { echo "  ✗ shipped files still name 1.x paths:"; echo "$stale"; exit 1; }

# A 2.x path in a shipped file sends a consumer to a directory 3.0 removed.
stale2="$(grep -rnE '(dev-kit|charter)/(common|backend|ui|testing)/' core domains stacks 2>/dev/null || true)"
[ -z "$stale2" ] || { echo "  ✗ shipped files still name 2.x paths:"; echo "$stale2"; exit 1; }

# Only core, domains, stacks and the onboarding executable ship, plus what npm always adds. A 1.x
# directory left in `files` would ship a second, stale copy of a rule.
outside="$(grep -vE '^(bin|core|domains|stacks)/|^package\.json$|^README\.md$' \
  <<< "$packed" || true)"
[ -z "$outside" ] || {
  echo "  ✗ the package ships files outside the modules:"
  echo "$outside"
  exit 1
}

# The fixture's tools are pinned, so ./check changes only with a commit. This runs before the
# install: a range or a stray dependency is named here, not lost in a registry error.
exact_re='^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$'
is_exact() { [[ "$1" =~ $exact_re ]]; }

# Each row: expected verdict, then the specifier. The verdict is data, not a second pattern.
specifier_rows=(
  'rejected|^1.2.3'
  'rejected|~1.2.3'
  'rejected|>=1.2.3'
  'rejected|1.x'
  'rejected|*'
  'rejected|latest'
  'rejected|1.2'
  'rejected|'
  'accepted|1.2.3'
  'accepted|7.0.2009'
  'accepted|1.0.0-rc.1'
)
pin_failed=0
for row in "${specifier_rows[@]}"; do
  expected="${row%%|*}"
  spec="${row#*|}"
  if is_exact "$spec"; then got=accepted; else got=rejected; fi
  [ "$got" = "$expected" ] || {
    echo "  ✗ '$spec' expected $expected, got $got"
    pin_failed=1
  }
done

# The path goes in as an argument, as below.
while IFS=$'\t' read -r kind pkg spec; do
  [ -n "$kind" ] || continue
  if [ "$kind" = dev ]; then
    is_exact "$spec" || { echo "  ✗ $pkg: '$spec' is not an exact version"; pin_failed=1; }
  elif [ "$pkg" != charter ]; then
    echo "  ✗ $pkg: '$spec' under dependencies; only charter belongs there"
    pin_failed=1
  fi
done < <(node -e '
  const m = require(require("path").resolve(process.argv[1]))
  for (const [k, v] of Object.entries(m.devDependencies ?? {})) console.log(["dev", k, v].join("\t"))
  for (const [k, v] of Object.entries(m.dependencies ?? {})) console.log(["dep", k, v].join("\t"))
' "$fixture/package.json")
[ "$pin_failed" = 0 ] || exit 1

# The install links this checkout's own bins, and npm rewrites a bin whose hashbang line ends in
# CRLF, as a Windows checkout's does without .gitattributes: every check run would leave a file
# modified. Each bin is compared before and after, so an edit in progress does not fail it.
bins="$(node -p 'Object.values(require("./package.json").bin).join("\n")')"
before="$(while read -r bin; do cksum "$bin"; done <<< "$bins")"

# A consumer must be able to resolve the package by name. This is what every later module
# rides on, so it is checked once here rather than in each of them.
( cd "$fixture" && npm install --silent --no-audit --no-fund )

# An update past .gitattributes rewrites the bin with LF; git refuses it while the bin has a
# local change, so that is stashed or restored first. A copy git never rewrote, such as one moved
# past it with `git reset`, keeps CRLF. Converted in place, it keeps any edit; git reads it afresh
# only once its index entry is replaced, or `git status` goes on showing it modified.
after="$(while read -r bin; do cksum "$bin"; done <<< "$bins")"
[ "$after" = "$before" ] || {
  echo "  ✗ installing the kit rewrote a bin's line ends; give it LF in .gitattributes. A copy"
  echo "    checked out before that converts, keeping any edit, with:"
  echo "    sed -i 's/\r\$//' <bin> && git rm -q --cached <bin> && git reset -q -- <bin>"
  diff <(echo "$before") <(echo "$after") | sed 's/^/    /'
  exit 1
}
resolved="$( cd "$fixture" && node -e '
  console.log(require.resolve("charter/package.json"))
')"
[ -f "$resolved" ] || { echo "  ✗ the package does not resolve from the fixture"; exit 1; }

# The path goes in as an argument, not into the program: on Windows its backslashes would be
# read as escapes in a string literal.
name="$(node -p "require(process.argv[1]).name" "$resolved")"
[ "$name" = "charter" ] || { echo "  ✗ resolved the wrong package: $name"; exit 1; }

# The kit exists so consumers stop inheriting things. It may never bring a tree with it.
for field in dependencies peerDependencies; do
  count="$(node -p "Object.keys(require(process.argv[1]).$field ?? {}).length" "$resolved")"
  [ "$count" = 0 ] || { echo "  ✗ package.json declares $field"; exit 1; }
done

# A git dependency that has to build breaks on a machine missing a toolchain.
for script in prepare prepublishOnly install postinstall; do
  has="$(node -p "Boolean(require(process.argv[1]).scripts?.$script)" "$resolved")"
  [ "$has" = false ] || { echo "  ✗ package.json declares a $script script"; exit 1; }
done

echo "  ✓ package resolves, ships package.json, brings no dependencies and builds nothing"
