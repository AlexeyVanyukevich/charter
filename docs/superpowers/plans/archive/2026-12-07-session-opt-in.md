# Plan — the live session is opt-in

Design: `docs/superpowers/specs/2026-12-07-session-opt-in-design.md`.

Files: `checks/40-rules.sh`, `charter.json`, `README.md`.

1. Design document and this plan.
2. `checks/40-rules.sh`: the block's condition tests `"${CHARTER_SESSION_CHECK:-}" = 1`; an
   `elif` outside the block fails when `claude` is missing; the skip line moves to `else`; the
   comment says the session is opt-in.
3. `charter.json`: `release.verify` is `CHARTER_SESSION_CHECK=1 ./check`.
4. `README.md`: Verification, Another model behind Claude Code, Releasing. Archive this plan.
