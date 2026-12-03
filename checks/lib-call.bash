# Sourced by the checks that hold the preflight's shared cases (50-lib.sh, 80-commit-msg.sh).
# Not a check itself: ./check runs checks/*.sh only.
#
# call <form> <function> [args…] runs one function of the kit's preflight in the current
# directory: `bash`, core/lib.sh under `set -e` as a ./run runs it; `node`, core/lib.mjs through
# lib-driver.mjs. After it, each variable CALL_PRINT names is printed with a `|` (an unset one as
# `unset`), and CALL_AFTER prints `after`: the next line of a ./run, so a stop is seen to stop.
# Both forms are started by their full paths, so a case can narrow PATH to what it is about.

lib="$PWD/core/lib.sh"
driver="$PWD/checks/lib-driver.mjs"
NODE="$(command -v node)"
FORMS="bash node"

call() {
  local form=$1
  shift
  if [ "$form" = bash ]; then
    "$BASH" -c '
      set -e
      source "$0"
      "$@"
      if [ -n "${CALL_PRINT:-}" ]; then for v in $CALL_PRINT; do printf "%s|" "${!v-unset}"; done; fi
      if [ -n "${CALL_AFTER:-}" ]; then echo after; fi
    ' "$lib" "$@"
  else
    "$NODE" "$driver" "$@"
  fi
}
