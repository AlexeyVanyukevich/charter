#!/usr/bin/env bash
# The commits this branch adds to main keep the commit rule. The commit-msg hook judges them, so
# a commit made where no hook was installed is still caught before it reaches main.
set -euo pipefail

root="$PWD"
hook="$root/core/hooks/commit-msg"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
fail() { echo "  ✗ $*"; exit 1; }

# Judges the commits of the repository in $1 that are past main: past origin/main where the clone
# has it, else past the local main. It does not fetch. In a subshell, so it can cd; errexit is off
# where the caller tests the status, so each git call's status is checked here.
judge() (
  cd "$1" || exit 1
  git rev-parse --git-dir >/dev/null || fail "git could not read $1"

  base=''
  for ref in refs/remotes/origin/main refs/heads/main; do
    status=0
    git rev-parse --verify --quiet "$ref" >/dev/null || status=$?
    case $status in
      0) base=$ref; break ;;
      1) ;; # no such ref
      *) fail "git could not read $ref" ;;
    esac
  done

  # git merge-base exits 1 when the two share no commit; any other failure is git's own.
  status=1
  if [ -n "$base" ]; then
    status=0
    from="$(git merge-base "$base" HEAD)" || status=$?
  fi
  if [ "$status" = 1 ]; then
    echo "  - the branch's commits were not checked: there is no main to compare with"
    exit 0
  fi
  [ "$status" = 0 ] || fail "git merge-base $base HEAD failed"

  commits="$(git rev-list "$from..HEAD")" || fail "git rev-list $from..HEAD failed"
  judged=0
  refused=0
  for commit in $commits; do
    git log -1 --no-show-signature --format=%B "$commit" > "$tmp/message" ||
      fail "git could not read the message of $commit"
    if ! reason="$(bash "$hook" "$tmp/message" 2>&1)"; then
      echo "  ✗ $commit"
      sed 's/^/    /' <<< "$reason"
      refused=$((refused + 1))
    fi
    judged=$((judged + 1))
  done

  if [ "$refused" != 0 ]; then
    echo "  ✗ $refused of the $judged commits past $base break the commit rule."
    echo "    Reword each one with git rebase -i $from."
    echo "    If a named commit is already on main, run git fetch origin first: this check does not."
    exit 1
  fi
  echo "  ✓ core/hooks/commit-msg accepts the $judged commits past $base"
)

# ── the judging, on temporary repositories ────────────────────────────────────

# In a subshell: what shuts out the environment and this machine's git config must not reach the
# judging of this checkout, which may need its safe.directory setting.
(
  # An inherited GIT_DIR overrides `git init` and `git -C`, so the commits and refs below could
  # land in a real repository.
  # shellcheck disable=SC2046
  unset $(git rev-parse --local-env-vars)
  export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
  export GIT_AUTHOR_NAME=check GIT_AUTHOR_EMAIL=check@example.com
  export GIT_COMMITTER_NAME=check GIT_COMMITTER_EMAIL=check@example.com

  long="fix: $(printf 'a%.0s' $(seq 68))"
  none='not checked: there is no main to compare with'

  commit() { git -C "$1" commit -q --allow-empty "${@:2}"; }
  head_of() { git -C "$1" rev-parse HEAD; }
  # A repository whose first branch is $2, main unless said, holding one good commit.
  new() {
    git init -q "$1"
    git -C "$1" symbolic-ref HEAD "refs/heads/${2:-main}"
    commit "$1" -m 'chore: start'
  }
  passes() { out="$(judge "$1" 2>&1)" || fail "$2: the judging failed: $out"; }
  refuses() { out="$(judge "$1" 2>&1)" && fail "$2: the judging passed: $out"; return 0; }
  says() { grep -qF -- "$1" <<< "$out" || fail "$2: the judging did not say '$1': $out"; }

  repo="$tmp/bad"
  new "$repo"
  git -C "$repo" checkout -q -b work
  commit "$repo" -m 'fix: add x'
  good="$(head_of "$repo")"
  commit "$repo" -m "$long"
  too_long="$(head_of "$repo")"
  commit "$repo" -m 'fix: add y' -m 'With a body.'
  with_body="$(head_of "$repo")"
  refuses "$repo" 'two bad commits'
  says "$too_long" 'two bad commits'
  says "$with_body" 'two bad commits'
  says '73 characters' 'two bad commits'
  says 'the subject is the whole message' 'two bad commits'
  grep -qF "$good" <<< "$out" && fail "two bad commits: the good one was named: $out"

  repo="$tmp/behind"
  new "$repo"
  commit "$repo" -m "$long"
  git -C "$repo" checkout -q -b work
  commit "$repo" -m 'fix: add x'
  passes "$repo" 'a long subject on main only'
  says ' 1 commits ' 'a long subject on main only'

  repo="$tmp/on-main"
  new "$repo"
  passes "$repo" 'on main, no origin/main'
  says ' 0 commits ' 'on main, no origin/main'
  git -C "$repo" update-ref refs/remotes/origin/main HEAD
  passes "$repo" 'on main, at origin/main'
  says ' 0 commits ' 'on main, at origin/main'

  repo="$tmp/no-main"
  new "$repo" work
  passes "$repo" 'no main at all'
  says "$none" 'no main at all'

  repo="$tmp/unrelated"
  new "$repo"
  git -C "$repo" checkout -q --orphan work
  commit "$repo" -m "$long"
  passes "$repo" 'no commit shared with main'
  says "$none" 'no commit shared with main'

  repo="$tmp/unrelated-origin"
  new "$repo"
  git -C "$repo" checkout -q --orphan other
  commit "$repo" -m 'chore: start again'
  git -C "$repo" update-ref refs/remotes/origin/main HEAD
  git -C "$repo" checkout -q -b work main
  commit "$repo" -m "$long"
  passes "$repo" 'no commit shared with origin/main'
  says "$none" 'no commit shared with origin/main'

  repo="$tmp/origin-ahead"
  new "$repo"
  git -C "$repo" checkout -q -b up
  commit "$repo" -m "$long"
  git -C "$repo" update-ref refs/remotes/origin/main HEAD
  git -C "$repo" checkout -q -b work
  commit "$repo" -m 'fix: add x'
  passes "$repo" 'origin/main ahead of main'
  says ' 1 commits ' 'origin/main ahead of main'

  repo="$tmp/main-ahead"
  new "$repo"
  git -C "$repo" update-ref refs/remotes/origin/main HEAD
  commit "$repo" -m "$long"
  refuses "$repo" 'main ahead of origin/main'
  says "$(head_of "$repo")" 'main ahead of origin/main'
  says 'refs/remotes/origin/main' 'main ahead of origin/main'
  says 'git fetch origin' 'main ahead of origin/main'

  # A git that fails is not a branch with nothing to compare: the check must not pass over it.
  repo="$tmp/broken"
  new "$repo"
  echo 0123456789012345678901234567890123456789 > "$repo/.git/refs/heads/gone"
  mkdir -p "$repo/.git/refs/remotes/origin"
  cp "$repo/.git/refs/heads/gone" "$repo/.git/refs/remotes/origin/main"
  refuses "$repo" 'origin/main at a missing commit'
  grep -qF "$none" <<< "$out" && fail "origin/main at a missing commit: taken for no main: $out"
  says 'fatal' 'origin/main at a missing commit'

  mkdir "$tmp/plain"
  refuses "$tmp/plain" 'not a repository'
  says 'not a git repository' 'not a repository'
)

# ── this branch ───────────────────────────────────────────────────────────────

judge "$root"
