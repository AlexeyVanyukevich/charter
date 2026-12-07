# charter — the UI rule budget

Status: **built**, 2026-12-07.

> **This is a decision record, not a description of the system.**
>
> It states what was decided on 2026-12-07, before any of it was built. It is not revised as
> the code moves on.
>
> Read it to learn **why** two rules moved and the frontend wording was restored. For **what**
> the kit provides today, read `README.md`.

## Problem

A workspace's rule worst case, core plus every path rule of its modules as if every glob
matched, is limited to 225 lines. The UI worst case stood at 225 of 225. The scroll-region
slice added 3 lines to a react rule and passed `./check 40` only by shortening two frontend
paragraphs, `accessibility.md` from 3 lines to 2 and `journeys.md` from 2 lines to 1. No spec
or plan asked for that cut or recorded it.

Counts before the change: the always tier 141 of 150, the backend worst case 220 of 225, the
UI worst case 225 of 225.

## Options

- Raise the UI limit to 240. Rejected: a limit raised each time it is reached is no limit.
- Raise both worst-case limits to 240. Rejected for the same reason, and it loosens the
  backend tier, which has no problem.
- Move A: the sentence on what a UI slice's spec states about accessibility leaves
  `core/rules/documentation.md` for the mockup skill. It applies only to UI slices, and the
  skill loads by task when a slice is designed. Saves 2 lines in every tier.
- Move B: the playwright journeys rule drops its find-by-role sentence, which restates the
  frontend journeys rule's first paragraph. Saves 1 line in the UI tier.
- Move C: the release sentence of `core/rules/commits.md` moves into the release skill. Not
  taken: A and B are enough, and C touches a rule every session reads.

Core `testing.md` was the earlier planned candidate to leave the always tier. It is not taken
here: it applies to every project, so moving it would hide a rule from sessions that need it.

## Decision

Keep the limits at 225. Restore the two frontend paragraphs exactly as they read at
`6fc9175`, which costs 2 lines. Make moves A and B. Move C is not taken.

## Counts after

The always tier is 139, the backend worst case 218, the UI worst case 224.

The UI tier keeps 1 line of headroom. The next UI rule has to make room by a move of its own.
