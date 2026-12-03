#!/usr/bin/env bash
# The config is discovered from the package.json key, and it enforces the house style.
set -euo pipefail

cd tests/fixture
npm install --silent --no-audit --no-fund

# 1. Prettier finds the shared config through the "prettier" key. If it silently fell back to
#    its own defaults this would still "work", so the assertions below are what give it meaning.
npx prettier --check src/unformatted.ts >/dev/null 2>&1 &&
  { echo "  ✗ unformatted.ts passed --check; the config is not being applied"; exit 1; }

formatted="$(npx prettier src/unformatted.ts)"

grep -q "'double quotes'" <<< "$formatted" ||
  { echo "  ✗ singleQuote is not in effect"; exit 1; }
grep -q "^export const greeting = 'double quotes'$" <<< "$formatted" ||
  { echo "  ✗ semi: false is not in effect"; exit 1; }
# printWidth 100 keeps that array on one line; the default 80 would break it across lines.
[ "$(grep -c 'columns' <<< "$formatted")" = 1 ] ||
  { echo "  ✗ printWidth is not 100"; exit 1; }

cd ../..

# 2. The ignore files ship and carry the entries every project needs. They are copied rather
#    than referenced, so this proves availability, not application.
for entry in 'node_modules/' 'dist/' '.env' '.DS_Store'; do
  grep -qx -- "$entry" core/ignore/gitignore ||
    { echo "  ✗ core/ignore/gitignore is missing $entry"; exit 1; }
done
for entry in 'node_modules' 'dist' 'test-results' 'playwright-report'; do
  grep -qx -- "$entry" core/ignore/prettierignore ||
    { echo "  ✗ core/ignore/prettierignore is missing $entry"; exit 1; }
done
for entry in '.claude/rules/charter' '.claude/skills/charter-*'; do
  grep -qxF -- "$entry" core/ignore/prettierignore ||
    { echo "  ✗ core/ignore/prettierignore is missing $entry"; exit 1; }
done

# 3. Applied: the fixture's Prettier, with the shipped file as .prettierignore, skips both
#    mirrors and still checks a skill directory that is not a mirror.
prettier="$PWD/tests/fixture/node_modules/.bin/prettier"
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
cp core/ignore/prettierignore "$scratch/.prettierignore"
for dir in .claude/rules/charter/@root/core .claude/skills/charter-probe; do
  mkdir -p "$scratch/$dir"
done
bad=$'#   unformatted\n\n\n\n*   item\n'
printf '%s' "$bad" > "$scratch/.claude/rules/charter/@root/core/probe.md"
printf '%s' "$bad" > "$scratch/.claude/skills/charter-probe/SKILL.md"
(cd "$scratch" && "$prettier" --check .) >/dev/null 2>&1 ||
  { echo "  ✗ prettier checks a mirrored rules or skills file despite the shipped prettierignore"; exit 1; }
mkdir -p "$scratch/.claude/skills/own"
printf '%s' "$bad" > "$scratch/.claude/skills/own/SKILL.md"
out="$(cd "$scratch" && "$prettier" --check . 2>&1)" &&
  { echo "  ✗ prettier skipped .claude/skills/own; the skills pattern is too wide"; exit 1; }
grep -q '.claude/skills/own/SKILL.md' <<< "$out" ||
  { echo "  ✗ prettier did not name .claude/skills/own/SKILL.md"; exit 1; }

echo "  ✓ prettier config resolves and applies; ignore files ship with core and skip the mirrors"
