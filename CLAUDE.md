# charter

The kit follows its own `core` rules.

@core/rules.md

This repository has no `docs/architecture.md`. `README.md` is authoritative for what the kit
does today, and is the document a slice's last task updates. `./check` is the only verification
command.

A code review covers `git merge-base main HEAD` to `HEAD`, never from `HEAD~1`, which drops every
commit of a multi-commit change but the last. This overrides line 28 of `requesting-code-review`.
