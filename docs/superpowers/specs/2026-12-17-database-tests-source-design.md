# charter — where a database test's PostgreSQL comes from

Status: **approved**, 2026-12-17. Task: CHR-29 on the board.

> **This is a decision record, not a description of the system.**
>
> It states what was decided on 2026-12-17, before any of it was built. It is not revised as
> the code moves on.
>
> Read it to learn **why** the backend rule `database-tests.md` allows a second source for its
> real PostgreSQL. For **what** the kit provides today, read `README.md`.

## Problem

`domains/backend/rules/database-tests.md` says integration tests run against a real PostgreSQL
"started by Testcontainers". The tool is in the rule's first, bold sentence, the one a session
reads as the rule; the reason for the rule, that a mock cannot prove constraints, row locking or
timezone arithmetic, follows it.

A project that runs its checks on hosted Windows and macOS CI runners cannot follow it. GitHub
Actions' hosted Windows runners run only Windows containers, and its macOS runners have no
Docker, so Testcontainers cannot start a PostgreSQL there. Those runners can run PostgreSQL
natively.

One consuming project already does. Its CI runs its tests on Ubuntu, Windows and macOS. Its test
helper starts a PostgreSQL container when an environment variable is unset; when the variable
names a PostgreSQL server, the helper creates a database on that server, with a random name,
UTF-8 and the C locale so text sorts as in the container, and drops it at the end. One
workspace's test run makes one such database in its global setup and every integration test file
shares it; another's makes a template database and a copy of it for each file.
CI sets the variable on Windows (the runner's preinstalled PostgreSQL 17) and macOS (PostgreSQL
16, installed by the job). A contributor may set it too, to run the checks without Docker. The
project's contributing guide records this as a departure "on purpose" from the kit's rule.

So the rule, as written, calls a sound practice a violation. A session reading it beside that
helper can take the server path for the thing to remove, and the point the rule exists for, a
real database and never a mock, reads as secondary to a tool choice.

## Options

- **A. Lead with the principle; keep Testcontainers as the default; allow a server named by an
  environment variable, with databases of each test run's own.** The rule says what must hold
  (a real PostgreSQL, databases a test run makes and drops) and names both sources. +4 lines.
- **B. State the principle alone and drop the tool.** "A real PostgreSQL, never a mock", nothing
  on where it comes from. +0 lines. Rejected: the rule loses its default, and with it the
  property the container gave without saying so, that each run starts from an empty database
  and leaves nothing behind. A project free to choose could point its tests at one shared
  database whose state leaks between runs, and the rule would not say that is wrong.
- **C. Move Testcontainers to a stack rule.** Rejected: stacks hold a language's tools, and
  Testcontainers is no more the `node` stack's than PostgreSQL is; it would be a module or a
  rule for one sentence. The second source still needs its words in `backend`, so the backend
  worst case grows by the stack rule's heading as well, at least as much as A.
- **D. Keep the rule and let each project record its departure,** as the consuming project did.
  Rejected: every project that checks on more than one operating system breaks the rule in the
  same way, and each must explain itself to its own agents.
- **A with the server allowed only in CI.** Rejected: the consuming project also lets a
  contributor use a server of their own. What protects a shared server is that each run makes
  and drops its own databases, not where the run happens; a CI-only clause would make that use
  a violation again.
- **A, naming the variable.** Rejected: nothing in the kit reads it, so its name carries no
  load, and each project already names its own.
- **A, requiring the container's major version on the server.** Rejected: the consuming
  project runs 17 on Windows and 16 elsewhere and has seen no failure from it. A requirement
  with no harm behind it spends budget on a guess.

## Decision

Option A. The first bold sentence becomes the principle, with the existing reason under it
unchanged. A second paragraph says each test run makes its own databases and drops them when it
ends, and gives the two sources: a container Testcontainers starts, or, for a machine that
cannot run one, a server named by an environment variable, with an encoding and locale that sort
text as the container does.

**A test run, not a suite.** In the test runner's terms a suite is a `describe` block or a file.
A rule asking for a database per suite would make the consuming project's shared run database a
breach, the misreading this slice exists to remove. The property is the run's: it starts empty
and leaves nothing behind.

**Databases, plural.** The second workspace's run makes a template and a database per file. "Its own
databases" covers one database or several, as long as the run made them and drops them.

**Encoding and locale by purpose.** A native server's default locale is its machine's, and with
it the order `ORDER BY` returns text in, so the same tests could pass in the container and fail
on the server. The rule says what the setting must achieve, sorting as the container does, not
to copy the container's locale name, which may not exist on a Windows server; the consuming
project chose `C` for that reason.

## The wording

Before (`domains/backend/rules/database-tests.md`, body 5 lines):

```markdown
# Database tests

**Integration tests run against a real PostgreSQL, started by Testcontainers.** The guarantees
that matter — constraints, row locking, timezone arithmetic — cannot be verified against a
mock, and a suite that mocks them proves only that the mock agrees with itself.
```

After (body 9 lines; the `paths:` block is unchanged):

```markdown
# Database tests

**Integration tests run against a real PostgreSQL, never a mock.** The guarantees that matter —
constraints, row locking, timezone arithmetic — cannot be verified against a mock, and a suite
that mocks them proves only that the mock agrees with itself.

**Each test run makes its own databases and drops them when it ends**: in a container that
Testcontainers starts, or, for a machine that cannot run one, on a PostgreSQL server named by an
environment variable, with an encoding and locale that sort text as the container does.
```

The "suite" in the reason's last clause stays: it means the tests that mock, whatever their
grouping, and claims nothing about databases.

`README.md`'s rule table, the `database-tests.md` row's "Covers" cell:

- Before: `Integration tests against a real PostgreSQL, started by Testcontainers`
- After: `A real PostgreSQL, never a mock; each test run's own databases, from a container or a named server`

## The budget

`./check 40` on `origin/main` (`d764e49`), 2026-12-17: the always tier 139 of 150, the backend
worst case 218 of 225, the UI worst case 224 of 225.

The rule's body goes from 5 lines to 9, counted with `checks/40-rules.sh`'s own `body_lines`.
The backend worst case becomes 222 of 225. The always tier and the UI worst case do not read
`backend` and stay as they are. The backend tier keeps 3 lines of headroom.

## The build

1. Replace the rule's body with the wording above.
2. Change the README row as above.
3. `./check` passes, and `./check 40` reports a backend workspace at 222.

No check asserts the rule's wording, so no check changes. A consuming project gets the new
wording through `charter sync` once it installs the next release of the kit.

Once it has, the consuming project's contributing guide still says its helper departs from the
rule. That paragraph is the consuming project's to correct, in its own repository.
