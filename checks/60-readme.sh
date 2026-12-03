#!/usr/bin/env bash
# Every path the README promises a consumer actually exists.
set -euo pipefail

[ -f README.md ] || { echo "  ✗ README.md does not exist"; exit 1; }

# The migration sections name old paths on purpose, so they are the one part not checked. They
# close the README: everything from the first of them down is dropped.
promised="$(sed '/^## Migrating from /,$d' README.md)"

# A 1.x path anywhere else is a dead line handed to whoever copies the example. The loops below
# only see 2.0 shapes, so without this an old specifier would pass unexamined.
stale="$(grep -nE '(dev-kit|charter)/((tsconfig|prettier|rules|sh|ignore)([^a-z]|$)|(common|backend|ui|testing)/)' <<< "$promised" || true)"
[ -z "$stale" ] || { echo "  ✗ the README still shows 1.x paths:"; echo "$stale"; exit 1; }

# The install line moves with every release. A range left behind still installs within its
# major, so nothing else fails until a major release, when it installs the previous one.
version="$(node -p "require('./package.json').version")"
range="$(grep -o '"charter": "\^[0-9][^"]*"' <<< "$promised" | sed 's/.*"\^//; s/"$//')"
[ -n "$range" ] || { echo "  ✗ the README has no ^X.Y.Z install range"; exit 1; }
[ "$range" = "$version" ] ||
  { echo "  ✗ the README installs ^$range; package.json is at $version"; exit 1; }

checked=0

# Filesystem paths — rule imports, the shell library, the ignore files. Each never touches npm's
# resolver, so the only promise is that the file is there: strip node_modules/charter/ and look.
while read -r path; do
  rel="${path#node_modules/charter/}"
  [ -f "$rel" ] || { echo "  ✗ README promises $path; $rel does not exist"; exit 1; }
  checked=$((checked + 1))
done < <(grep -o "node_modules/charter/[^ )\`\"']*" <<< "$promised" | sort -u)

# Specifiers that go through module resolution must be in the exports map: the stacks' configs,
# and the Node form of the preflight a Node ./run imports. A path into node_modules is not one,
# so those are taken out first; a `'` ends one, as JavaScript quotes it.
specifier="charter/\(stacks/\(typescript\|node\|react\)/\(tsconfig\|prettier\)\|core/lib\)[^ )\`\"']*"
promised_specifiers="$(sed 's#node_modules/charter/##g' <<< "$promised")"
while read -r spec; do
  sub="./${spec#charter/}"
  node -e "
    const map = require('./package.json').exports
    if (!map['$sub']) { console.error('  ✗ README promises $spec, absent from exports'); process.exit(1) }
    const target = map['$sub'].replace(/^\.\//, '')
    if (!require('fs').existsSync(target)) {
      console.error('  ✗ exports maps $sub to ' + target + ', which does not exist')
      process.exit(1)
    }
  "
  checked=$((checked + 1))
done < <(grep -o "$specifier" <<< "$promised_specifiers" | sort -u)
grep -q "charter/core/lib" <<< "$promised_specifiers" || { echo "  ✗ the README does not show the charter/core/lib import"; exit 1; }

[ "$checked" -ge 8 ] || { echo "  ✗ only $checked paths checked; the README looks incomplete"; exit 1; }

echo "  ✓ the install range matches $version; $checked promised paths all resolve"
