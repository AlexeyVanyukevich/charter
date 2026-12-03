#!/usr/bin/env bash
# The bootstrap the README gives a Node ./run installs the kit before it imports it, on this OS,
# with no shell: npm as the running Node with npm's own npm-cli.js, a token handed to that one
# install when there is one, none when there is not. The bootstrap run here is the README's own
# block, so the README and what is proven cannot drift apart.
set -euo pipefail

fail() { echo "  ✗ $*"; exit 1; }
NODE="$(command -v node)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# The first ```js block under "### The Node `./run` skeleton".
bootstrap="$(awk '/^### The Node `\.\/run` skeleton/ { under = 1 } under && /^```js$/ { inside = 1; next } inside && /^```$/ { exit } inside { print }' README.md)"
[ -n "$bootstrap" ] || fail "the README has no Node bootstrap under 'The Node ./run skeleton'"
grep -q "core/lib.mjs" <<< "$bootstrap" || fail "the README's bootstrap does not test for core/lib.mjs"

# A project that depends on this kit by its path, so the install needs no registry. With
# `reports`, its preinstall prints the Node and the npm script that run the install, as npm hands
# them to its scripts, and which token the install was handed (a stand-in's by name, any other
# only as `another`); npm runs it through a shell, so a row with a narrowed PATH goes without.
# After loading the core, run.mjs prints whether the token is still in its own environment.
project() {
  local dir="$tmp/$1"
  mkdir -p "$dir"
  "$NODE" -e '
    const [dir, kit, reports] = process.argv.slice(1)
    const fs = require("fs")
    fs.writeFileSync(dir + "/package.json", JSON.stringify({
      name: "bootstrapped", version: "0.0.0", private: true,
      ...(reports === "reports" ? { scripts: { preinstall: "node report.cjs" } } : {}),
      dependencies: { charter: "file:" + kit },
    }, null, 2))
    fs.writeFileSync(dir + "/report.cjs", [
      "const t = process.env.GITHUB_TOKEN || \"\"",
      "const token = t === \"\" ? \"none\" : [\"gh-login-token\", \"env-token\"].includes(t) ? t : \"another\"",
      "console.log(\"INSTALLED-BY \" + process.env.npm_node_execpath + \"|\" + process.env.npm_execpath)",
      "console.log(\"INSTALLED-WITH \" + token)",
    ].join("\n") + "\n")
    fs.writeFileSync(dir + "/.npmrc", "audit=false\nfund=false\nupdate-notifier=false\n")
  ' "$dir" "$("$NODE" -p 'process.cwd()')" "${2:-}"
  {
    printf '%s\n' "$bootstrap"
    printf "step('the core is loaded')\n"
    printf "console.log('AFTERWARDS ' + (process.env.GITHUB_TOKEN ? 'a token' : 'no token'))\n"
  } > "$dir/run.mjs"
  echo "$dir"
}

# A GitHub CLI signed in: a stand-in gh that answers `auth token` and logs every call. Node on
# Windows starts gh only as an .exe, so there the stand-in is a copy of this Node named gh.exe,
# which a --require script, through NODE_OPTIONS, turns into gh in a process of that name alone.
gh_bin="$tmp/gh-bin"
mkdir -p "$gh_bin"
export GH_LOG="$tmp/gh.log"
gh_options=""
if [ "$("$NODE" -p process.platform)" = win32 ]; then
  cp "$("$NODE" -p process.execPath)" "$gh_bin/gh.exe"
  cat > "$tmp/gh-stand-in.cjs" <<'EOF'
const { basename } = require('path')
if (/^gh(\.exe)?$/i.test(basename(process.execPath))) {
  const args = [basename(process.argv[1] ?? ''), ...process.argv.slice(2)].join(' ')
  require('fs').appendFileSync(process.env.GH_LOG, args + '\n')
  if (args === 'auth token') console.log('gh-login-token')
  process.exit(args === 'auth token' ? 0 : 1)
}
EOF
  gh_options="--require \"$(cygpath -m "$tmp/gh-stand-in.cjs")\""
else
  cat > "$gh_bin/gh" <<'EOF'
#!/bin/sh
echo "$*" >> "$GH_LOG"
[ "$*" = "auth token" ] && echo gh-login-token
EOF
  chmod +x "$gh_bin/gh"
fi

# What the bootstrap should start: this Node, and the npm that came with it.
expected="$("$NODE" -e '
  const { dirname, join } = require("path")
  const node = dirname(process.execPath)
  const cli = process.platform === "win32"
    ? join(node, "node_modules", "npm", "bin", "npm-cli.js")
    : join(node, "..", "lib", "node_modules", "npm", "bin", "npm-cli.js")
  console.log(process.execPath + "|" + require("fs").realpathSync(cli))
')"
real() { "$NODE" -e 'const [a, b] = process.argv[1].split("|"); const fs = require("fs"); console.log(fs.realpathSync(a) + "|" + fs.realpathSync(b))' "$1"; }

# Started directly, not by an npm script: no npm_execpath, so the npm beside this Node.
p="$(project direct reports)"
out="$(cd "$p" && env -u npm_execpath -u GITHUB_TOKEN "$NODE" run.mjs 2>&1)" || fail "the bootstrap failed: $out"
[ -f "$p/node_modules/charter/core/lib.mjs" ] || fail "the bootstrap did not install the kit"
grep -q '→ the core is loaded' <<< "$out" || fail "the bootstrap did not load the core: got '$out'"
by="$(grep -o 'INSTALLED-BY .*' <<< "$out" | sed 's/^INSTALLED-BY //' | tr -d '\r')"
[ -n "$by" ] || fail "the install ran no preinstall: got '$out'"
[ "$(real "$by")" = "$(real "$expected")" ] ||
  fail "the install was run by '$by', not this Node with its own npm-cli.js ('$expected')"

# No token in the environment, the GitHub CLI signed in: its login goes to the install, and is not
# left in ./run's environment afterwards.
p="$(project login reports)"
: > "$GH_LOG"
out="$(cd "$p" && env -u npm_execpath -u GITHUB_TOKEN PATH="$gh_bin:$PATH" NODE_OPTIONS="$gh_options" "$NODE" run.mjs 2>&1)" ||
  fail "the bootstrap with the GitHub CLI signed in failed: $out"
grep -qx 'auth token' "$GH_LOG" || fail "the bootstrap did not ask the GitHub CLI for its login: got '$out'"
grep -q 'INSTALLED-WITH gh-login-token' <<< "$out" || fail "the install was not handed the GitHub CLI's login: got '$out'"
grep -q 'AFTERWARDS no token' <<< "$out" || fail "the GitHub CLI's login stayed in ./run's environment: got '$out'"

# GITHUB_TOKEN in the environment, as in CI: that token goes to the install, and gh is not asked.
p="$(project environment reports)"
: > "$GH_LOG"
out="$(cd "$p" && env -u npm_execpath GITHUB_TOKEN=env-token PATH="$gh_bin:$PATH" NODE_OPTIONS="$gh_options" "$NODE" run.mjs 2>&1)" ||
  fail "the bootstrap with GITHUB_TOKEN set failed: $out"
grep -q 'INSTALLED-WITH env-token' <<< "$out" || fail "the install was not handed GITHUB_TOKEN: got '$out'"
[ -s "$GH_LOG" ] && fail "the bootstrap asked the GitHub CLI with GITHUB_TOKEN set: $(cat "$GH_LOG")"

# No GitHub CLI and no token: a project that asks for none still installs, and nothing stops.
p="$(project nogh)"
# On Windows npm runs the preinstall through cmd.exe, which starts only node.exe: Node's own
# folder holds it and no gh. Elsewhere, a folder with a link to node.
if [ "$("$NODE" -p process.platform)" = win32 ]; then
  nogh="$(dirname "$NODE")"
else
  nogh="$tmp/nogh-bin"
  mkdir -p "$nogh"
  ln -sf "$NODE" "$nogh/node"
fi
{ [ -e "$nogh/gh" ] || [ -e "$nogh/gh.exe" ]; } && fail "the no-gh PATH holds gh, in $nogh"
out="$(cd "$p" && env -u npm_execpath -u GITHUB_TOKEN PATH="$nogh" "$NODE" run.mjs 2>&1)" ||
  fail "the bootstrap with no gh and no token failed: $out"
grep -q '→ the core is loaded' <<< "$out" || fail "the bootstrap with no gh did not load the core: got '$out'"

# Installed already: nothing is run again.
out="$(cd "$p" && env -u npm_execpath "$NODE" run.mjs 2>&1)" || fail "the bootstrap failed with the kit in place"
grep -q 'INSTALLED-BY' <<< "$out" && fail "the bootstrap installed again with the kit in place"

echo "  ✓ the README's bootstrap installs the kit as this Node with its own npm, handing that"
echo "    install alone GITHUB_TOKEN or else the GitHub CLI's login, installs with neither, loads"
echo "    the core, and does nothing more once the kit is there"
