# charter — the live session is opt-in

Status: **built**, 2026-12-07.

> **This is a decision record, not a description of the system.**
>
> It states what was decided on 2026-12-07, before any of it was built. It is not revised as
> the code moves on.
>
> Read it to learn **why** `./check 40` runs its live session only when asked. For **what** the
> kit provides today, read `README.md`.

## The cost

`checks/40-rules.sh` called `claude -p` 13 times on every `./check`, on the machine's default
model. From 2026-12-03 to 2026-12-06 that was 32 runs inside delivery runs, $34.87 at list price
and up to 47% of one five-hour usage window. None of it showed in the board's Cost tab.

## Decisions

- **Opt-in, not skipped by changed paths and not made cheaper.** The session runs only when
  `CHARTER_SESSION_CHECK=1`. Skipping by changed paths needs a cache or a path map that can go
  stale, and a cheaper session proves less. Everything else `./check 40` asserts runs always.
- **The exact value `1`.** Unset, empty, `0` or anything else skips. A value that merely
  looks set, such as `0`, must not start 13 paid sessions.
- **The release proves it.** `release.verify` is `CHARTER_SESSION_CHECK=1 ./check`, so no release
  ships with unproven rule loading, and the subscription pays once per release, not every round.
- **Asked for and no CLI is a failure.** With the variable `1` and no `claude` on the PATH, the
  check prints a `✗` line and exits 1. A skip there would let a release pass unproven.
- **`CHARTER_SKIP_SESSION_CHECK` is removed.** Two variables for one switch can contradict each
  other; the new one alone decides.
- **The default model and three rounds stay.** CHR-7 decided on no `--model` flag; the endpoint
  and model still come from the environment. The 13 sessions are unchanged.
