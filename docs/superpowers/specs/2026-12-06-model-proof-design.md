# charter — which model answered the live session

Status: **built**, 2026-12-06.

> **This is a decision record, not a description of the system.**
>
> It states what was decided on 2026-12-06, before any of it was built. It is not revised as
> the code moves on.
>
> Read it to learn **why** `./check 40` names the model of each session and judges it. For
> **what** the kit provides today, read `README.md`.

---

## 1. The gap

Every proof that a session follows the rules comes from Claude Code on a Claude model. Another
model behind Claude Code loads the same files, and nothing measures whether it obeys them.
`./check 40` should let a maintainer point Claude Code at another model and learn.

## 2. Decisions

1. **The environment, not a new variable.** Claude Code already reads `ANTHROPIC_BASE_URL`,
   `ANTHROPIC_AUTH_TOKEN` and `ANTHROPIC_MODEL`. The sessions inherit them; no `--model` flag and
   no variable of the kit's own is added.
2. **The transcript's `message.model` is the evidence.** It is what the endpoint answered with,
   and so what answered, whatever was asked for.
3. **The verdict applies only when both `ANTHROPIC_BASE_URL` and `ANTHROPIC_MODEL` are set, and
   there it compares by exact equality.** On the Anthropic API an alias such as `opus` comes back
   as a dated full id, so an exact match would fail sessions that ran on the model asked for and
   could break `./check` where it passes today. Behind another endpoint the id is the one the
   endpoint reports, so `ANTHROPIC_MODEL` should be that id.
4. **`<synthetic>` is left out.** Claude Code writes it for an entry it made up itself, such as
   an API error, not one a model sent.
5. **A pure module behind a thin driver.** `checks/transcript.mjs` parses and judges and touches
   neither file system nor environment, so recorded rows prove it on every run, even when the
   live session is skipped. `checks/transcript-driver.mjs` reads the file, argv and the
   environment.
6. **The skills session gets `--session-id`.** Without it there is no transcript, hence no model
   to name. It gains a "no transcript" failure and failure lines of its own, which do not name
   the run loop's `$run` and `$at`.
7. **Another coding agent is left out.** It needs a writer in `sync` and is its own task.

## 3. Accessibility

No user interface changes.
