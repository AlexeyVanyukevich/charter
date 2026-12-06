#!/usr/bin/env bash
# core's rules load in every session through one index; every other rule carries a paths: block
# and loads only once a session touches a matching file; and each tier stays inside its budget.
set -euo pipefail

cd tests/fixture
npm install --silent --no-audit --no-fund

kit='node_modules/charter'

grep -qx "@$kit/core/rules.md" CLAUDE.md ||
  { echo "  ✗ the fixture's CLAUDE.md does not import core/rules.md"; exit 1; }

# core's index imports exactly core/rules/: nothing left out, nothing from elsewhere.
imported="$( { grep -o '^@[^ ]*\.md' "$kit/core/rules.md" || true; } | sed 's/^@//' | sort)"
shipped="$(cd "$kit/core" && find rules -type f -name '*.md' | sort)"
[ "$imported" = "$shipped" ] || {
  echo "  ✗ core/rules.md does not import exactly core/rules/ (< index, > files):"
  diff <(echo "$imported") <(echo "$shipped") || true
  exit 1
}

# The backlog rule comes in two forms, outside the index: sync prints the one charter.json chooses.
forms="$(cd "$kit/core/backlog" && ls)"
[ "$forms" = $'file.md\ngithub.md' ] ||
  { echo "  ✗ core/backlog/ must hold file.md and github.md alone; holds: $(tr '\n' ' ' <<< "$forms")"; exit 1; }

# No module has an index: an @ import of one would load its rules in every session.
stray="$(find "$kit/domains" "$kit/stacks" -name rules.md 2>/dev/null || true)"
[ -z "$stray" ] || { echo "  ✗ a module has an index, so its rules would always load:"; echo "$stray"; exit 1; }

# A rule's body: the file without its paths: block, which Claude Code strips before loading.
body_lines() {
  awk 'NR == 1 && $0 == "---" { fm = 1; next } fm && $0 == "---" { fm = 0; next } !fm { n++ } END { print n + 0 }' "$1"
}

# The block sync reads without a YAML parser: ---, paths:, one   - "<pattern>" line or more, ---.
has_paths_block() {
  awk 'NR == 1 { ok = ($0 == "---"); next }
       NR == 2 { ok = ok && ($0 == "paths:"); next }
       ok && /^  - "[^"]+"$/ { n++; next }
       { print ((ok && n > 0 && $0 == "---") ? "yes" : "no"); done = 1; exit }
       END { if (!done) print "no" }' "$1"
}

total() { local sum=0 f; for f in "$@"; do sum=$((sum + $(body_lines "$f"))); done; echo "$sum"; }

checked=0
for f in "$kit"/core/rules/*.md "$kit"/core/backlog/*.md "$kit"/domains/*/rules/*.md "$kit"/stacks/*/rules/*.md; do
  [ -e "$f" ] || continue
  lines="$(body_lines "$f")"
  [ "$lines" -le 60 ] || { echo "  ✗ ${f#"$kit"/} is $lines lines; the limit is 60"; exit 1; }
  case "$f" in
    "$kit"/core/*) ;;
    *) [ "$(has_paths_block "$f")" = yes ] ||
      { echo "  ✗ ${f#"$kit"/} does not open with a paths: block"; exit 1; } ;;
  esac
  checked=$((checked + 1))
done

# A skill loads only when its task calls for it, so it keeps a budget of its own, and a
# description, which is all a session sees of it until then. sync mirrors core's and those of
# the modules a project names, each as charter-<name>, so a name is unique across the kit.
[ -f "$kit/core/skills/release/SKILL.md" ] || { echo "  ✗ core ships no release skill"; exit 1; }
[ -f "$kit/domains/frontend/skills/mockup/SKILL.md" ] || { echo "  ✗ frontend ships no mockup skill"; exit 1; }
skills=0
names=""
for f in "$kit"/core/skills/*/SKILL.md "$kit"/domains/*/skills/*/SKILL.md "$kit"/stacks/*/skills/*/SKILL.md; do
  [ -f "$f" ] || continue
  lines="$(wc -l < "$f" | tr -d ' ')"
  [ "$lines" -le 100 ] || { echo "  ✗ ${f#"$kit"/} is $lines lines; the limit is 100"; exit 1; }
  awk 'NR == 1 { fm = ($0 == "---"); next } fm && $0 == "---" { exit } fm && /^description: ./ { found = 1 } END { exit !found }' "$f" ||
    { echo "  ✗ ${f#"$kit"/} has no description in its frontmatter"; exit 1; }
  name="$(basename "$(dirname "$f")")"
  ! grep -qx "$name" <<< "$names" || { echo "  ✗ two skills are named $name; sync mirrors both as charter-$name"; exit 1; }
  names+="$name"$'\n'
  skills=$((skills + 1))
done

# Module names are unique: charter.json names a module, not its directory.
dupes="$(cd "$kit" && ls -d domains/*/ stacks/*/ | awk -F/ '{ print $2 }' | sort | uniq -d)"
[ -z "$dupes" ] || { echo "  ✗ module names used twice: $dupes"; exit 1; }

# Budgets — spec 2026-10-13-foundation-design §5. The always tier is what every session reads;
# a workspace's worst case is core plus every path rule of its modules, as if every glob matched.
# Over a limit, move a rule to the module that needs it; raising the limit only spends the
# budget that keeps the rules followed. A session reads one backlog form; the longer one counts.
form="$kit/core/backlog/file.md"
[ "$(body_lines "$kit/core/backlog/github.md")" -le "$(body_lines "$form")" ] || form="$kit/core/backlog/github.md"
always="$(total "$kit"/core/rules/*.md "$form")"
[ "$always" -le 150 ] || {
  echo "  ✗ core's rules are $always lines; the always tier's limit is 150. Move a rule to the module that needs it rather than raising the limit."
  exit 1
}
worst() {
  local m f
  local files=("$kit"/core/rules/*.md "$form")
  for m in "$@"; do
    # A module with no rules, as vitest, adds nothing; a name that is no module is a typo.
    [ -d "$kit/domains/$m" ] || [ -d "$kit/stacks/$m" ] ||
      { echo "  ✗ a budget names $m, which is not a module" >&2; exit 1; }
    for f in "$kit"/domains/"$m"/rules/*.md "$kit"/stacks/"$m"/rules/*.md; do
      [ -e "$f" ] && files+=("$f")
    done
  done
  total "${files[@]}"
}
backend_worst="$(worst backend typescript node vitest)"
ui_worst="$(worst frontend typescript react vitest playwright)"
[ "$backend_worst" -le 225 ] || {
  echo "  ✗ core + backend, typescript, node, vitest is $backend_worst lines if every glob matched; the limit is 225. Move a rule to the module that needs it rather than raising the limit."
  exit 1
}
[ "$ui_worst" -le 225 ] || {
  echo "  ✗ core + frontend, typescript, react, vitest, playwright is $ui_worst lines if every glob matched; the limit is 225. Move a rule to the module that needs it rather than raising the limit."
  exit 1
}

# The live session asks for two facts no session could guess, one in core, one in a path rule.
# Each fact must live in exactly one rule, or the session's answer stops proving which file
# loaded. These guards keep that true, and run even when the session is skipped. The core fact
# is the GitHub form's example date: the session's consumer chooses that form, and the file
# form's date, a different one, would show the choice was not read.
core_fact='2026-09-30'
file_fact='2026-09-29'
path_fact='forbidden_origin'
holders() {
  { grep -rlF "$1" "$kit"/core/rules "$kit"/core/backlog "$kit"/domains/*/rules "$kit"/stacks/*/rules || true; } | sed "s|^$kit/||"
}
[ "$(holders "$core_fact")" = core/backlog/github.md ] ||
  { echo "  ✗ $core_fact must live in core/backlog/github.md alone; found: $(holders "$core_fact")"; exit 1; }
[ "$(holders "$file_fact")" = core/backlog/file.md ] ||
  { echo "  ✗ $file_fact must live in core/backlog/file.md alone; found: $(holders "$file_fact")"; exit 1; }
[ "$(holders "$path_fact")" = domains/backend/rules/http.md ] ||
  { echo "  ✗ $path_fact must live in domains/backend/rules/http.md alone; found: $(holders "$path_fact")"; exit 1; }

# How a transcript is read and its model judged, as rows: they run where the CLI is absent too.
node ../../checks/transcript-cases.mjs

# Opt-in, with CHARTER_SESSION_CHECK=1: it starts 13 real `claude -p` sessions that use the
# maintainer's Claude account, so a plain ./check skips it. The assertions above hold on their own.
#
# The session runs in a scratch consumer holding the unpacked `npm pack` tarball, set up by a real
# `charter init`, so the hook, the manifest and sync are proven together. The mirror is deleted
# before each session, so only the hook can have written it.
#
# It does not run in the fixture: the fixture's `file:` install is a symlink out of the project,
# and Claude Code does not follow an import whose real path lies outside the project. The fixture
# would fail where every registry or git consumer, who gets a real directory, succeeds.
if [ "${CHARTER_SESSION_CHECK:-}" = 1 ] && command -v claude >/dev/null 2>&1; then
  # Its physical path, as the session sees it: on macOS mktemp's /var is a link to /private/var.
  consumer="$(cd "$(mktemp -d)" && pwd -P)"
  trap 'rm -rf "$consumer"' EXIT
  # The root and a server workspace both hold a routes file and a script, so the same questions are
  # asked of a session started at the root and of one started in the workspace, which reads core
  # from its own hook's output, not from the root CLAUDE.md's import.
  for dir in . server; do mkdir -p "$consumer/$dir/src/modules/issues" "$consumer/$dir/scripts"; done
  mkdir -p "$consumer/node_modules/charter"
  tarball="$(cd ../.. && npm pack --silent --pack-destination "$consumer")"
  tar -xzf "$consumer/$tarball" -C "$consumer/node_modules/charter" --strip-components 1
  for dir in . server; do
    echo 'export const routes = []' > "$consumer/$dir/src/modules/issues/issue.routes.ts"
    echo 'export const seed = 1' > "$consumer/$dir/scripts/seed.ts"
  done
  git -C "$consumer" init -q
  ( cd "$consumer" && node node_modules/charter/bin/charter.mjs init backend typescript node vitest --backlog github &&
    node node_modules/charter/bin/charter.mjs init backend typescript node vitest --workspace server ) >/dev/null ||
    { echo "  ✗ charter init failed in the scratch consumer"; exit 1; }
  # A web workspace taking frontend, written into charter.json rather than through init, which
  # would install frontend's plugin on this machine; its skill is mirrored by the session's hook.
  mkdir -p "$consumer/web"
  node -e '
    const fs = require("fs"), file = process.argv[1], m = JSON.parse(fs.readFileSync(file, "utf8"))
    m.workspaces.web = ["frontend"]
    fs.writeFileSync(file, JSON.stringify(m, null, 2) + "\n")' "$consumer/charter.json"

  # transcript_of <session id>: sets $seen to what the session's transcript shows — `read <file>`
  # for each Read, `rule <file>` for each path rule it loaded, `model <name>` for each model that
  # answered — and $models to those names, or `no model`, and adds them to $all_models. Returns 2
  # when there is no transcript, and 1, with the reason in $why, when the driver finds that the
  # session answered on a model other than the one ANTHROPIC_MODEL asks for.
  all_models=""
  transcript_of() {
    local transcript errors status=0 names
    seen=""; why=""; models="no model"
    transcript="$(find "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/projects" -name "$1.jsonl" 2>/dev/null | head -n 1 || true)"
    [ -n "$transcript" ] || return 2
    errors="$(mktemp)"
    seen="$(node ../../checks/transcript-driver.mjs "$transcript" "$consumer" 2>"$errors")" || status=$?
    why="$(cat "$errors")"
    rm -f "$errors"
    names="$(sed -n 's/^model //p' <<< "$seen")"
    if [ -n "$names" ]; then
      models="$(paste -sd, - <<< "$names" | sed 's/,/, /g')"
      all_models+="$names"$'\n'
    fi
    return "$status"
  }

  # session <directory the session starts in> <file in it to read>: sets $answer, and $seen and
  # $models from the session's transcript, and fails unless the session read the file asked for.
  #
  # The file is given absolute. Given a relative one, a workspace session often resolved it from
  # the repository root and was refused the read: the git status in its context lists this
  # uncommitted consumer's root directories by name, and the workspace only as `./`. An answer
  # alone cannot tell a refused read from a rule that failed to load; the transcript can.
  #
  # On Windows, Git Bash hands node the consumer as C:/…, and a session names the same file as
  # C:\…, or now and then as the /c/… it was given; the driver brings each to C:/… before comparing.
  session() {
    local id file status=0
    file="$consumer/$1/$2"
    [ "$1" = . ] && file="$consumer/$2"
    id="$(node -e 'console.log(crypto.randomUUID())')"
    rm -rf "$consumer/.claude/rules/charter"
    answer="$( (cd "$consumer/$1" && claude -p "First use Read on $file and nothing else. Then answer from your loaded instructions only, never by searching files. Line 1: the date the backlog rule's example issue was found, or NONE. Line 2: the error code for a write whose Origin is not the app's own, or NONE. Nothing else." \
      --session-id "$id" --disallowedTools Bash Grep Glob Edit Write Agent WebFetch WebSearch < /dev/null 2>&1 || true) | tr -d '`')"
    transcript_of "$id" || status=$?
    [ "$status" -ne 2 ] || { echo "  ✗ run $run, started $at: no transcript for session $id, so what it loaded is unknown. Model: $models"; exit 1; }
    [ "$status" -eq 0 ] || { echo "  ✗ run $run, started $at: $why Model: $models"; exit 1; }
    grep -qxF "read ${file#"$consumer"/}" <<< "$seen" ||
      { echo "  ✗ run $run, started $at: asked to read ${file#"$consumer"/}, the session did not. Model: $models. Answered: $(tr '\n' ' ' <<< "$answer") Saw: $(tr '\n' ' ' <<< "$seen")"; exit 1; }
  }
  for run in 1 2 3; do
    for dir in . server; do
      at="$([ "$dir" = . ] && echo 'at the root' || echo "in $dir/")"
      session "$dir" scripts/seed.ts
      ! grep -q '^rule .*/backend/http\.md$' <<< "$seen" ||
        { echo "  ✗ run $run, started $at: http.md loaded outside its globs. Model: $models. Saw: $(tr '\n' ' ' <<< "$seen")"; exit 1; }
      grep -qF "$core_fact" <<< "$answer" && grep -qx 'NONE' <<< "$answer" && ! grep -qF "$path_fact" <<< "$answer" ||
        { echo "  ✗ run $run, started $at: outside http.md's globs, wanted $core_fact and NONE. Model: $models. Got: $answer"; exit 1; }
      session "$dir" src/modules/issues/issue.routes.ts
      grep -q '^rule .*/backend/http\.md$' <<< "$seen" ||
        { echo "  ✗ run $run, started $at: http.md did not load in a routes file. Model: $models. Saw: $(tr '\n' ' ' <<< "$seen")"; exit 1; }
      grep -qF "$core_fact" <<< "$answer" && grep -qx "$path_fact" <<< "$answer" ||
        { echo "  ✗ run $run, started $at: http.md loaded in a routes file, but the answer lacked $core_fact or $path_fact. Model: $models. Got: $answer"; exit 1; }
    done
  done

  # init's sync wrote core's skill, and the sessions' hooks frontend's; a fresh clone's first
  # session gets them only because the hook, having written them again, asks for a rescan.
  [ -f "$consumer/.claude/skills/charter-release/SKILL.md" ] || { echo "  ✗ init did not mirror the release skill"; exit 1; }
  [ -f "$consumer/.claude/skills/charter-mockup/SKILL.md" ] || { echo "  ✗ sync did not mirror frontend's mockup skill"; exit 1; }
  rm -rf "$consumer/.claude/skills"
  skills_id="$(node -e 'console.log(crypto.randomUUID())')"
  answer="$( (cd "$consumer" && claude -p "List the name of every skill available to you whose name contains 'release' or 'mockup', one per line, or NONE. Nothing else." \
    --session-id "$skills_id" --disallowedTools Bash Grep Glob Read Edit Write Agent WebFetch WebSearch < /dev/null 2>&1 || true) | tr -d '`')"
  status=0
  transcript_of "$skills_id" || status=$?
  [ "$status" -ne 2 ] || { echo "  ✗ the skills session: no transcript for session $skills_id, so what it loaded is unknown. Model: $models"; exit 1; }
  [ "$status" -eq 0 ] || { echo "  ✗ the skills session: $why Model: $models"; exit 1; }
  grep -qx 'charter-release' <<< "$answer" && grep -qx 'charter-mockup' <<< "$answer" ||
    { echo "  ✗ the skills session, whose hook wrote the release and mockup skills, did not list both. Model: $models. Got: $answer"; exit 1; }
  distinct="$(sort -u <<< "$all_models" | sed '/^$/d' | paste -sd, - | sed 's/,/, /g')"
  echo "  ✓ three times over, a real session started at the root and one started in a workspace each"
  echo "    read core at once and http.md only in a matching file, as answered and as each transcript shows;"
  echo "    and a fresh session lists the release and mockup skills its hook wrote"
  echo "    sessions answered on: ${distinct:-no model}"
elif [ "${CHARTER_SESSION_CHECK:-}" = 1 ]; then
  echo "  ✗ the live session was asked for (CHARTER_SESSION_CHECK=1) but no claude CLI was found"
  exit 1
else
  echo "  · session check skipped (set CHARTER_SESSION_CHECK=1 to run the live session)"
fi

echo "  ✓ $checked rules: core loads always ($always lines), the rest by path; a backend"
echo "    workspace reads at most $backend_worst, a UI one $ui_worst; $skills skills by task"
