---
paths:
  - "tests/integration/**"
---
# Database tests

**Integration tests run against a real PostgreSQL, never a mock.** The guarantees that matter —
constraints, row locking, timezone arithmetic — cannot be verified against a mock, and a suite
that mocks them proves only that the mock agrees with itself.

**Each test run makes its own databases and drops them when it ends**: in a container that
Testcontainers starts, or, for a machine that cannot run one, on a PostgreSQL server named by an
environment variable, with an encoding and locale that sort text as the container does.
