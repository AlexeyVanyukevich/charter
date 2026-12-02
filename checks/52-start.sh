#!/usr/bin/env bash
# core/lib.mjs starts every program with no shell: npm and npx as the running Node with npm's
# own script, found on every OS's layout; anything else by the path PATH gives, a Windows .cmd
# through cmd.exe. The datasets are in start-cases.mjs, beside this file.
set -euo pipefail

[ -f core/lib.mjs ] || { echo "  ✗ core/lib.mjs does not exist"; exit 1; }
node checks/start-cases.mjs
