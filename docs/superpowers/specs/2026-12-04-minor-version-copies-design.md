# charter — `charter release` and a major.minor copy of the version

Status: **built**, 2026-12-04. Task: CHR-12 on the board.

> **This is a decision record, not a description of the system.**
>
> It states what was decided on 2026-12-04, before any of it was built. It is not revised as
> the code moves on.
>
> Read it to learn **why** a cut reports a major.minor copy and never rewrites one. For **what**
> the kit does today, read `README.md`.

## The gap

`charter release` matched only the full `X.Y.Z` from `package.json`: in the refusal of a listed
file that does not hold it, in the bump of the listed files, and in the report of tracked files
that still hold it. A line such as "Version 0.4 holds …" was invisible to all three, so it went
stale at the next minor cut and nobody was told.

## Decision: report, never rewrite

After a cut that changes the major or the minor number, the cut also names every tracked file
that still holds the old major.minor on its own. It changes none of them, and the release
commit holds the same files as before.

A rewrite would be wrong where the text carries another package's version. A consuming
project's line reads "Version 0.3 holds the ten components of core 0.3": the first `0.3` is the
project's, the second is the version of a different package. A replace of `0.3` would change
both. The full `X.Y.Z` is unambiguous in a way major.minor is not, so the rule stays: **a copy
of the version is the full `X.Y.Z`**. A document that carries major.minor writes the full
version and is listed in `release.files`. The report tells the person which files to look at.

A patch cut keeps the major and the minor, so it runs no such search.

## The match rule

The old major.minor stands on its own when it is not preceded by a digit or `.`, and not
followed by a digit, or by `.` and a digit. So `Version 1.2 holds`, `v1.2` and `1.2.` at the end
of a sentence match; `1.2.3`, `11.2`, `1.25` and `0.1.2` do not.

POSIX extended regular expressions have no lookaround, so the edges are explicit branches:
`(^|[^0-9.])1\.2($|[^0-9.]|\.($|[^0-9]))`, built from the old major and minor with the dot
escaped. The search runs through `git grep -l -E`, which behaves the same with the git on macOS
and Linux and under Git Bash. The line-start and line-end branches are what a match at the very
edge of a line needs.

It leaves out the dated records the full-version report already leaves out (`docs/superpowers/`
and `docs/backlog.md`), `package.json` and the lockfiles. It includes the listed files, since
the bump does not reach their major.minor form.

It runs after the tag, like the full-version report, so a failure in it cannot leave a half-made
release. When nothing matches it prints nothing.

## The refusal's hint

A listed file that does not hold the old version keeps its message. Its hint adds that a copy
holds the full `X.Y.Z`, never the major.minor alone, because a listed file holding only
major.minor is the likeliest way to arrive at that refusal.

## Out of scope

Bumping a major.minor copy, other version forms (a major alone, a prerelease suffix), the
consuming projects' own documents, and the earlier release design, which is a dated record.
