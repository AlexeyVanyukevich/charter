# charter

The rules an application is written by, and the tooling configuration that goes with them,
for the projects on this machine. They come in modules: `core` for every project; domains
(`backend`, `frontend`) for principles that hold in any language; stacks (`typescript`, `node`,
`react`, `html`, `vitest`, `playwright`) for a language's tools. Rules load by tier, so a
session reads `core` always and the rest only where it works.

This is never published to the public npm registry. A package called `charter` on the public
registry is an unrelated project and is not this one.

## Starting a project

In a new project's directory, paste this into the first Claude Code session, with the first line
describing the project and `<kit source>` naming where the kit comes from — the private registry
and its URL, or the git repository and its newest tag:

```text
Set this project up with charter. It is <a Node service | a web application | both, in
workspaces><, with tests>.

1. Create package.json if there is none. Install charter as a devDependency from
   <kit source>. If you cannot reach it, stop and ask me; do not install a package named
   charter from the public registry.
2. Read node_modules/charter/README.md and follow it for this project's modules:
   `npx --no charter init <modules>`, the tsconfig, the Prettier key, the ignore files, and a
   ./run frame that calls need_node, need_deps, need_plugins and need_hooks.
3. Run ./run, then show me every file you created or changed.
```

The prompt only installs the kit and hands over to the README that comes with it, so the steps
it follows are always the installed release's.

## Install

From the private registry — the normal way:

```json
"devDependencies": { "charter": "^3.9.0" }
```

with the registry in the consuming project's `.npmrc`:

```
registry=<private registry URL>
```

The package is unscoped, so it cannot be routed by scope the way `@scope:registry=` would
route one. That line redirects the whole project, which is what a registry proxying the public
one upstream is built for.

Over git — the fallback, for a machine that cannot reach the registry:

```json
"devDependencies": { "charter": "github:<owner>/charter#vX.Y.Z" }
```

`<owner>` is the account that holds the repository, and `vX.Y.Z` the newest release tag. No
`.npmrc` is needed for this form, and it installs the same tree at a pinned tag.

**Once the repository is private, git has to sign in to GitHub, and npm does not do it.** npm
fetches this form with git, over HTTPS and then over SSH, so a machine whose SSH key is on an
account with access installs it as it is. Anywhere else, a developer hands git the GitHub CLI's
login, once per machine:

```bash
gh auth login
gh auth setup-git
```

`setup-git` points git at the GitHub CLI for `github.com`; it stores no token of its own.

In GitHub Actions the workflow's own token reads only its own repository. A consumer's workflow
needs a token that can read this one — a fine-grained personal access token with read access
to its contents, kept as a secret — and gives it to git, not npm:

```yaml
- uses: actions/checkout@v5
  with:
    persist-credentials: false
- run: gh auth setup-git
  env:
    GH_TOKEN: ${{ secrets.CHARTER_TOKEN }}
- run: npm ci
  env:
    GH_TOKEN: ${{ secrets.CHARTER_TOKEN }}
```

`GH_TOKEN` is the GitHub CLI's own variable and wins over `GITHUB_TOKEN`, so git gets the
secret while npm keeps the workflow's token for GitHub Packages. **Without
`persist-credentials: false` the install fails:** checkout leaves the workflow's token in the
repository's git config, git sends it ahead of any credential helper, and GitHub answers
"Repository not found".

**On Windows the kit's shell parts need Git Bash,** which Git for Windows installs: `lib.sh` and
a bash `./run` frame that sources it, the commit-msg and pre-commit hooks git runs, and
`release.verify`, which runs the checks in Git for Windows' own bash, as "Cutting a release"
says. `init` does not need it, and neither does a Node `./run` built on `lib.mjs`, below.
`charter release` need not be started from Git Bash. **The session-start hook `init` writes needs
no shell and no bash,** so a session starts with its path rules whichever shell the agent runs
its hooks in. It needs Claude Code 2.1.139 or newer, which added the `args` the hook is written
in; 2.1.138 runs a bare `node`, which fails.

## Modules

| Module | Kind | For | Brings |
| ------ | ---- | --- | ------ |
| `core` | — | every project | five rules, loaded always, and the backlog rule `charter.json` chooses; the `charter-release` skill; the commit-msg hook, and for projects whose workspaces name `typescript` the pre-commit hook; `lib.sh`, and `lib.mjs` with its type declaration; ignore files |
| `backend` | domain | HTTP services | three rules, by path |
| `frontend` | domain | web interfaces | two rules, by path; the `charter-mockup` skill; the `frontend-design` plugin |
| `typescript` | stack | any TypeScript workspace | one rule, by path; the base tsconfig; Prettier; a lint config |
| `node` | stack | Node services | one rule, by path; the NodeNext tsconfig; a lint config |
| `react` | stack | bundled browser applications | two rules, by path; the browser tsconfig; a lint config |
| `html` | stack | hand-written HTML files | an html-validate config and rule; `charter scan` |
| `vitest` | stack | a Vitest suite | a lint config |
| `playwright` | stack | a Playwright suite | one rule, by path; the `playwright` plugin |
| `figma` | stack | screens mocked up in Figma | the `figma` plugin |

`core` needs no naming: every project has it. A workspace takes a domain and its stacks — a
Node service writes `backend`, `typescript`, `node` and `vitest`; a React application writes
`frontend`, `typescript`, `react`, `vitest` and `playwright`, and adds `html` when it keeps
hand-written HTML files, as a component kit's reference markup, and `figma` when its screens
are mocked up in Figma, which needs an account and a login on every machine (see "Onboarding a
project"). **`node` and `react` never share a workspace,** because their import rules
contradict: NodeNext wants a `.js` extension on a relative import, a bundler wants none. `init`
refuses the pair.

## Onboarding a project

Once the kit is installed, one command per workspace records its modules and wires the project:

```bash
npx --no charter init backend typescript node vitest
```

A repository with a server and a web workspace runs it once per directory, at the repository
root:

```bash
npx --no charter init backend typescript node vitest --workspace server
npx --no charter init frontend typescript react vitest playwright --workspace web
```

`init` with no modules is valid and brings `core` alone. It writes the modules into
`charter.json` at the root, which `sync` reads:

```json
{
  "workspaces": {
    "server": ["backend", "typescript", "node", "vitest"],
    "web": ["frontend", "typescript", "react", "vitest", "playwright"]
  }
}
```

and then adds what is missing, changing nothing that is set:

- `@node_modules/charter/core/rules.md` in the root `CLAUDE.md`. A workspace needs no
  `CLAUDE.md` import of its own: rules are scoped by path.
- in `.claude/settings.json`, a `SessionStart` hook that runs `charter sync` — or, on a clone
  where `npm install` has not run yet, fails saying to run it. It is written in Claude Code's
  exec form, `node` with `args`, so it needs no shell, on Windows as elsewhere, but Claude Code
  2.1.139 or newer, as under Install. The shell line an older kit wrote is rewritten where it
  stands, at the root and in a workspace. Then the plugins of the named modules, which are listed in a
  module's `plugins.json`: `frontend` brings `frontend-design`, `playwright` the
  `playwright` plugin, and `figma` Figma's `figma` plugin. A plugin set to `false` stays off.
  Up to 3.2, `react` brought both; `init` turns nothing off, so a workspace onboarded then
  keeps them.
- for `--workspace <dir>`, the same hook and the same plugins in `<dir>/.claude/settings.json`,
  the hook reaching the root's kit through one `..` per level — `../..` for `apps/web`. A
  session started in the workspace reads that file, never the root's. The plugins installed for
  the root serve it.
- in `.claude/settings.json`, and for `--workspace <dir>` in `<dir>/.claude/settings.json`,
  `attribution` with an empty `commit` and `pr`, so that Claude Code adds no attribution to a
  commit or a pull request body. A value already set is kept, and only the missing one of the two
  is added. A file with `includeCoAuthoredBy`, the older setting, is left without it, and `init`
  says so when one of the two is unset.
- `.claude/rules/charter/` in `.gitignore`.

It then runs `sync`, `need_plugins` and `need_hooks`. Running it again adds only what is
missing. In a project with Prettier installed, the JSON it writes is formatted by that Prettier
under the project's config, so the project's own format check passes.

A project onboarded before `init` wrote `attribution` gets it by running
`init --workspace <dir>` for each recorded workspace, which also writes the root file, or plain
`init` for a root-only project.

It refuses to run away from the repository root (where `node_modules/charter` is), on an
unknown module, on a workspace that is missing or outside the repository, on a workspace named
`@root`, on `node` and `react` in one workspace, on a `backlog` or `--backlog` that is neither
`file` nor `github`, on a `--backlog` that contradicts `charter.json`, and on a settings file
whose `attribution` is not an object. What `sync` would
refuse in another workspace already recorded — its directory gone, a module the kit no longer
has — `init` refuses too. Every refusal comes before anything is written.

**Where the backlog lives** is `charter.json`'s `backlog` key. `"file"`, the default, keeps
what is found and not fixed in `docs/backlog.md`; `"github"` raises it as GitHub issues.
`--backlog <file|github>` writes the key when it is absent. `init` will not change a key that is
set: moving a backlog is an edit to `charter.json`, and moving its entries is done by hand. While
the key is absent and the repository's `origin` is on `github.com`, `init` ends by asking, with
the two commands that answer:

```text
? This repository is on GitHub, and its backlog is docs/backlog.md, the default. Choose:
    GitHub issues:   npx --no charter init backend typescript node vitest --backlog github
    keep the file:   npx --no charter init backend typescript node vitest --backlog file
```

Off GitHub the file is the only form that works, and `init` does not ask.

Commit `charter.json`, `CLAUDE.md`, `.gitignore`, and every `.claude/settings.json` it wrote —
the root's and each workspace's. **Never commit `.claude/rules/charter/` or
`.claude/skills/charter-*/`:** they are mirrors that `sync` rebuilds at every session start. Each
skill directory holds a `.gitignore` of `*`, so git ignores it with no line of the project's.

A session started in a recorded workspace reads what one started at the root reads: its own hook
syncs the root's mirror, whose rules load from there too, and prints `core`, which the root
`CLAUDE.md`'s import does not reach from a workspace; its settings turn on its modules' plugins.
The root is still the better place to start: rules are scoped by path, so one root session can
work on every workspace without loading the others' rules. A directory that is not a recorded
workspace, as `server/src`, has no settings of its own: a session started there gets neither
`core`, nor a fresh mirror, nor the plugins.

**A committed plugin is turned on, not downloaded.** Each clone installs it once:
`need_plugins`, in the `./run` frame below, does that; `CHARTER_SKIP_PLUGINS=1` skips it.

**Figma's plugin also needs a login, once per machine,** which nothing can do for the person: in
a session, `/mcp`, select `figma`, Authenticate, and allow access in the browser. Drawing outside
one's own drafts needs a Figma Full seat; Figma calls writing to the canvas a beta, free for
now and to be billed by usage later. A session that cannot run the login — `claude -p`, CI —
has no Figma.

## Rules

Rules load in three tiers:

- **Always** — `core`, through the one import in the root `CLAUDE.md`; in a session started in
  a workspace, through the workspace's sync hook. The backlog rule comes in two forms,
  `core/backlog/file.md` and `core/backlog/github.md`, outside that import: a hook's `sync`
  prints the one `charter.json` chooses, at the root as in a workspace. A rule a hook writes into
  `.claude/rules/` does not load in that hook's session, so the form cannot be mirrored.
- **By path** — every other module's rules. A rule loads once Claude reads a file that matches
  its `paths:`. `charter sync` delivers them.
- **By task** — skills, which load when a session's task calls for one. `core` ships
  `charter-release`, under "Cutting a release" below. `frontend` ships `charter-mockup`: a
  slice that changes what a user sees is mocked up in the project's design tool, from its
  component kit, and approved in the slice's spec — a link and a PNG of each screen — before
  its code is written. The skill also states what a UI slice's spec says about accessibility.

`charter sync` takes no arguments. Its root is the nearest directory holding `charter.json`,
looking upwards from `CLAUDE_PROJECT_DIR`, which a hook sets, or else from the working directory.
By hand it prints nothing on success. Run by the root's hook, it prints the backlog form
`charter.json` chooses, after one line naming where the backlog lives. Run by a workspace's hook,
it prints `core`'s rules, in `core/rules.md`'s order, then that form, after one line naming the
workspace: a hook's output is what the session reads. It reads `charter.json` and writes a
mirror at `.claude/rules/charter/<workspace>/<module>/<rule>.md`, with the root workspace as
`@root`. It prefixes each pattern with the workspace's path — for the workspace `server`,
`src/modules/**` becomes `server/src/modules/**` — and copies the rest of the rule unchanged.
It deletes mirrored files the kit no longer ships. A symlink inside the mirror, or as the mirror,
is removed as a link and never followed. An invalid manifest, an unknown module or a
missing workspace directory is refused before anything is written, with the cause on stderr.

It mirrors the skills of `core` and of every module a workspace names once, at the root, to
`.claude/skills/charter-<name>/`: a session finds skills from where it starts up to the
repository root, so workspaces need no copy. **The `charter-` prefix is the kit's:** `sync`
deletes any `.claude/skills/charter-*` the kit does not ship, or ships for a module no workspace
names, and touches nothing else in `.claude/skills/`. A session does not scan a skills directory
its own hook created, so a hook's run that wrote a skill prints
`{"hookSpecificOutput":{"hookEventName":"SessionStart","reloadSkills":true}}` instead of its usual
output, carrying a workspace's `core` as `additionalContext`. Without it, a fresh clone's first
session has no skill.

| Module | Rule | `paths:` | Covers |
| ------ | ---- | -------- | ------ |
| `core` | `commits.md` | always | Conventional Commits, the subject line as the whole message, no attribution on a pull request body, rebase-only merges, release commits |
| `core` | `documentation.md` | always | `architecture.md` is authoritative; specs and plans are dated records |
| `core` | `writing.md` | always | Refer to projects by role; name something only when the name is load-bearing |
| `core` | `review.md` | always | A session ends by showing everything it changed, and what it decided alone |
| `core` | `backlog/file.md` | always, unless `charter.json` chooses `"github"` | Findings left unfixed go in `docs/backlog.md`, one entry each, deleted by the fix |
| `core` | `backlog/github.md` | always, when `charter.json` chooses `"github"` | Findings left unfixed are raised as GitHub issues, one each, closed by the fix's subject |
| `core` | `testing.md` | always | Tests first, datasets over test bodies, derived facts, where tests live |
| `backend` | `http.md` | `src/*`, `src/modules/**`, `src/shared/**` | The one error shape, its codes, `additionalProperties: false`, 4xx translation |
| `backend` | `layout.md` | `src/**` | `modules/<entities>/` and its four singular files; `shared/`, `db/` |
| `backend` | `database-tests.md` | `tests/integration/**` | A real PostgreSQL, never a mock; each test run's own databases, from a container or a named server |
| `frontend` | `accessibility.md` | `src/**`, `**/*.css`, `**/*.html` | WCAG 2.2 AA; widget behaviour from the platform or a library; state, focus, announcements, page structure |
| `frontend` | `journeys.md` | `tests/ui/**` | Find by role, an axe-core scan of every state, a keyboard-only journey, what review must admit |
| `typescript` | `typescript.md` | `**/*.{ts,tsx,mts,cts}`, `**/tsconfig*.json` | Compiler strictness, no `any` in hand-written code |
| `node` | `typescript.md` | `**/*.{ts,mts,cts}`, `**/tsconfig*.json` | NodeNext's `.js` imports, the `typebox` package, the one accepted `any` |
| `react` | `typescript.md` | `**/*.{ts,tsx}` | Bundler resolution: no extension on relative imports |
| `react` | `widgets.md` | `**/*.tsx` | React Aria — its hooks in a component kit; `jsx-a11y` findings are fixed, not silenced; a scrolling region is a labelled `<section tabIndex={0}>` |
| `playwright` | `journeys.md` | `tests/ui/**` | `@axe-core/playwright`'s `AxeBuilder` |

The `frontend` domain repeats nothing an element-level linter catches, so it holds only beside a
stack that brings one: `react`'s lint config turns on `jsx-a11y` for JSX, and `html` checks
hand-written HTML files.

**`core` must be installed as a real directory** — from the registry or over git, as above.
`npm link` and a `file:` dependency install a symlink, and Claude Code does not follow an
import through a symlink that leads out of the project: the session reads the `core` heading
and none of its rules.

The import is a **filesystem path, not a module specifier**. It never touches npm's resolver,
which is why it appears in no `exports` map and why adding a rule needs no `package.json`
change.

### Other coding agents

The kit's rules reach Claude Code only in full. Some other surfaces read files the kit writes without the rules arriving. Copilot CLI reads the skills in `.claude/skills/charter-*`, but only where `init` or a Claude Code session has run `sync` in that checkout, since `sync` writes those directories as git-ignored mirrors. The deprecated Local harness of Copilot in VS Code reads the path rules in `.claude/rules/charter/` and those skills, under the same condition. The Copilot coding agent and Copilot CLI read the root `CLAUDE.md`, but `@` imports in it are not documented to load the `core` rules. The Copilot harness in agent mode and Copilot CLI read hook config from `.claude/settings.json`, but `CLAUDE_PROJECT_DIR` is not documented, so the hook is not documented to reach them. No other surface in the table reads anything the kit writes.

The table was read from each vendor's own documentation on 2026-12-07, and these tools change often. Every row is documented, not probed: it shows what the vendor says, not what a session in that agent does, so it is not proof of that. A fact the documentation does not state is written "not documented" and counts as not reaching. A hook reaches a surface only when the surface puts a session-start command's output in the session's context, reads `.claude/settings.json` for hook config, and sets `CLAUDE_PROJECT_DIR` for that command. Every page below was read on 2026-12-07.

| Surface | Version | Instruction files read | Follows `@` imports | Path-scoped rules | Session-start output in context | Hook config files | Sets `CLAUDE_PROJECT_DIR` | Skills read from | `core` import reaches | Path rules reach | Hook reaches | Skills reach | Needs a writer | Sources (read 2026-12-07) |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Codex CLI<br>documented, not probed | not stated | `AGENTS.override.md` or `AGENTS.md` in each directory from the project root to the working directory, and in `~/.codex`; extra names from `project_doc_fallback_filenames`. `CLAUDE.md` is not listed. | not documented | none (its "Rules" are command rules in `rules/*.rules`) | yes: plain `stdout` or JSON `additionalContext` from a `SessionStart` hook | `.codex/hooks.json` (trusted project), `~/.codex/hooks.json`, `/etc/codex/hooks.json`, inline `[hooks]` in `config.toml` | not documented | `.agents/skills` from the working directory up to the repository root, `~/.agents/skills`, `/etc/codex/skills` | no | no | no | no | yes | <https://learn.chatgpt.com/docs/agent-configuration/agents-md>, <https://learn.chatgpt.com/docs/hooks>, <https://learn.chatgpt.com/docs/build-skills>, <https://learn.chatgpt.com/docs/agent-configuration/rules> |
| Copilot in VS Code agent mode (Copilot harness)<br>documented, not probed | not stated | `.github/copilot-instructions.md`, `AGENTS.md` (root, working directory, intermediate directories, paths to files it works on), `~/.copilot/copilot-instructions.md`. `CLAUDE.md` is not listed for this harness. | not documented | `.github/instructions/**/*.instructions.md`, frontmatter key `applyTo` | yes, only as JSON `additionalContext` ("Only additionalContext is consumed for sessionStart") | `.github/hooks/*.json`, `.github/copilot/settings.json`, `.github/copilot/settings.local.json`, `~/.copilot/settings.json`, `~/.copilot/hooks/`, `.claude/settings.json`, `.claude/settings.local.json` | not documented | `.github/skills/`, `~/.copilot/skills/`; `.claude/skills/` is not documented for this harness | no | no | not documented | not documented | yes | <https://code.visualstudio.com/docs/agents/reference/custom-instructions-reference>, <https://code.visualstudio.com/docs/agent-customization/hooks>, <https://code.visualstudio.com/docs/agents/reference/agent-skills-reference>, <https://docs.github.com/en/copilot/reference/hooks-reference> |
| Copilot coding agent<br>documented, not probed | not stated | `.github/copilot-instructions.md`; `AGENTS.md` anywhere in the repository; `CLAUDE.md` or `GEMINI.md` in the repository root | not documented | `.github/instructions/**/*.instructions.md`, frontmatter key `applyTo` | yes, only as JSON `additionalContext`; `sessionStart` fires once per job | `.github/hooks/*.json` in the cloned repository; the sandbox does not load `settings.json` | not documented (the documented variables are `GITHUB_COPILOT_API_TOKEN`, `GITHUB_COPILOT_GIT_TOKEN`, `COPILOT_AGENT_PROMPT`, `HOME`) | `.github/skills`, `.claude/skills`, `.agents/skills` in the repository | no (`CLAUDE.md` is read, `@` imports are not documented) | no | no | no (`sync` never commits the mirror and the sandbox does not run the hook, so a clone has no `charter-*` skill) | yes | <https://docs.github.com/en/copilot/reference/custom-instructions-support>, <https://docs.github.com/en/copilot/how-tos/configure-custom-instructions/add-repository-instructions>, <https://docs.github.com/en/copilot/reference/hooks-reference>, <https://docs.github.com/en/copilot/how-tos/use-copilot-agents/cloud-agent/add-skills> |
| Copilot CLI<br>documented, not probed | not stated | `.github/copilot-instructions.md`, `AGENTS.md`, `CLAUDE.md` (also `.claude/CLAUDE.md`), `GEMINI.md`, in the repository root, working directory and intermediate directories; `~/.copilot/copilot-instructions.md`; directories in `COPILOT_CUSTOM_INSTRUCTIONS_DIRS` | yes, in `.github/copilot-instructions.md`, `AGENTS.md` and `CLAUDE.md`: `@` plus a relative path inside the repository; absolute and `~/` paths are not loaded | `.github/instructions/**/*.instructions.md`, frontmatter key `applyTo` | yes, only as JSON `additionalContext` | `.github/hooks/*.json`, `~/.copilot/hooks/*.json`, `.github/copilot/settings.json`, `.github/copilot/settings.local.json`, `~/.copilot/settings.json`, `.claude/settings.json`, `.claude/settings.local.json`, policy files | not documented | `.github/skills`, `.claude/skills`, `.agents/skills`, `~/.copilot/skills`, `~/.agents/skills` | not documented (`@` imports are documented only in the three files named, and the kit's import points at a file that holds further imports) | no | not documented | yes, only where `init` or a Claude Code session has run `sync` in that checkout (the mirror is git-ignored) | yes | <https://docs.github.com/en/copilot/how-tos/copilot-cli/customize-copilot/add-custom-instructions>, <https://docs.github.com/en/copilot/reference/hooks-reference>, <https://docs.github.com/en/copilot/how-tos/copilot-cli/customize-copilot/add-skills> |
| Qwen Code<br>documented, not probed | not stated (`package.json` on `main` reads 0.29.5) | `QWEN.md` in the project root, `~/.qwen/QWEN.md`, `.qwen/QWEN.local.md`; `AGENTS.md`. `CLAUDE.md` is not listed. | yes, in `QWEN.md`: `@path`, relative to the file | `.qwen/rules/**/*.md` and `~/.qwen/rules/`, frontmatter key `paths` | yes: plain `stdout` or `additionalContext` on `SessionStart` | `~/.qwen/settings.json`, `.qwen/settings.json`, the system settings file | yes: `QWEN_PROJECT_DIR`, `CLAUDE_PROJECT_DIR` and `GEMINI_PROJECT_DIR` | `.qwen/skills/`, `.agents/skills/`, `~/.qwen/skills/`, `~/.agents/skills/`; other folders only through the `skills.directories` setting | no | no | no | no | yes | <https://github.com/QwenLM/qwen-code/blob/main/docs/users/features/memory.md>, <https://github.com/QwenLM/qwen-code/blob/main/docs/users/features/rules.md>, <https://github.com/QwenLM/qwen-code/blob/main/docs/users/features/hooks.md>, <https://github.com/QwenLM/qwen-code/blob/main/docs/users/features/skills.md>, <https://github.com/QwenLM/qwen-code/blob/main/docs/users/configuration/settings.md>, <https://github.com/QwenLM/qwen-code/blob/main/package.json> |

Two surfaces are not in the table. Cursor (editor agent and CLI) has no row: on 2026-12-07 every page of `cursor.com/docs` redirected to another vendor's site, so no row could be cited from Cursor's own documentation. The Local harness of Copilot in VS Code, which the same documentation says will be removed in February 2027, reads `CLAUDE.md` (setting `chat.useClaudeMdFile`; `@` imports not documented), `.claude/rules` with the `paths` key, and `.claude/skills/`, and reads `.claude/settings.json` hooks only with `chat.useClaudeHooks`. It is documented, not probed, on <https://code.visualstudio.com/docs/agents/reference/custom-instructions-reference>, <https://code.visualstudio.com/docs/agents/reference/agent-skills-reference> and <https://code.visualstudio.com/docs/agent-customization/hooks>, read 2026-12-07.

## Configuration

### TypeScript

```json
{ "extends": "charter/stacks/node/tsconfig" }
```

`charter/stacks/typescript/tsconfig` carries the strictness: `strict`, `noUncheckedIndexedAccess`,
`exactOptionalPropertyTypes`, `target: ES2023`. `charter/stacks/node/tsconfig` adds NodeNext
resolution and Node types; `charter/stacks/react/tsconfig` adds the DOM lib, bundler resolution and
`jsx: react-jsx`. A workspace that takes neither stack extends `charter/stacks/typescript/tsconfig`
directly.

None of the three sets `outDir`, `rootDir` or `include`. Those describe one project's directory
layout, and a shared base that guesses them is a base every project has to override.

### Prettier

In the consuming project's `package.json`:

```json
{ "prettier": "charter/stacks/typescript/prettier" }
```

`semi: false`, `singleQuote: true`, `printWidth: 100`.

### Commit messages

`need_hooks`, in the `./run` frame below, installs a `commit-msg` hook into the repository's
hooks directory, wherever `core.hooksPath` points. `init` installs it too, because the commit
rule is in `core`. The hook refuses a message that breaks `commits.md` and says which part:

```text
✗ This commit message breaks the commit rule: the subject starts with a capital letter.
```

It enforces the shape (`type(scope)!: subject`, one of the rule's types, a lowercase scope),
the single line with no body or trailer, a subject that does not start with a capital or end
with a period, and the 72-character limit. A message beginning `fixup! `, `squash! ` or
`amend! ` passes, because `git rebase --autosquash` folds it away before it reaches `main`.

The hooks directory holds a short wrapper that calls
`node_modules/charter/core/hooks/commit-msg`, so an upgrade of the kit upgrades the hook.
Until the kit is installed, the wrapper lets the commit through and says on stderr that
nothing was checked. `need_hooks` rewrites a wrapper an older kit wrote, `dev-kit`'s included,
when its content differs. **A project's own `commit-msg` hook is never replaced:** `need_hooks`
says so, and the project calls the kit's script from its own.

The kit's own checkout has no installed copy of itself, so it gets a wrapper of its own, which
calls `core/hooks/commit-msg` of the working tree being committed in. The first Claude Code
session in a clone installs it, through `scripts/install-commit-hook.mjs`; a clone used with
plain git alone gets none. It too leaves a hook it did not write alone. With or without the
hook, `./check` judges the branch's commits: those past `origin/main`, or past the local `main`
in a clone without it. It does not fetch. Reword a refused commit, with `git rebase -i`, before
it reaches `main`.

### Pre-commit hook

In a project whose `charter.json` names `typescript` in any workspace, `need_hooks` installs a
`pre-commit` hook beside `commit-msg`, in the same hooks directory. `init` installs it in the
run that adds `typescript`. The hook refuses a commit whose staged files Prettier rejects, so
unformatted files stop reaching `main` and failing the project's format check.

It judges the staged content, the blob in git's index, not the working-tree copy, of every
staged file that is added, copied, modified or renamed, across the whole repository and in
every workspace. Each file's options are the ones the Prettier CLI resolves for its path,
including the `package.json` `prettier` key and `.editorconfig`. It skips a deleted file, a
symbolic link, a file Prettier infers no parser for, and a file that `.prettierignore` or
`.gitignore` excludes. A file Prettier knows and cannot parse is rejected, as
`prettier --check` rejects it. It starts Prettier once per commit, however many files are staged.

A refusal changes no file and nothing in the index. It prints the rejected paths and the fix:

```text
✗ Commit refused: Prettier rejects these staged files:
  - src/a.ts
  Format them, then stage them again:
    npx prettier --write src/a.ts
    git add src/a.ts
```

Without Prettier in the repository root's `node_modules`, the hook lets the commit through and
says on stderr that formatting was not checked, with `npm install -D prettier`. Until the kit
is installed, the wrapper in the hooks directory lets the commit through and says the staged
files were not checked, with `npm install`.

**A project's own `pre-commit` hook is never replaced:** `need_hooks` says so, and the project
calls the kit's script from its own: `bash node_modules/charter/core/hooks/pre-commit`. When no
workspace names `typescript`, or there is no `charter.json`, `need_hooks` deletes the kit's own
wrapper and says so in one line. A `charter.json` that is not valid JSON stops it.

### Lint

Each stack brings an [oxlint](https://oxc.rs) config. A consuming project installs the
linter, plus `oxlint-tsgolint` at the major version of its TypeScript, which runs the rules
that need type information:

```bash
npm install -D oxlint oxlint-tsgolint@7
```

and writes `.oxlintrc.json` extending one of the stacks `typescript`, `node` or `react`, plus
`vitest` if it has a Vitest suite:

```json
{
  "extends": [
    "./node_modules/charter/stacks/node/oxlint.json",
    "./node_modules/charter/stacks/vitest/oxlint.json"
  ]
}
```

`node` and `react` already extend `typescript`, as their tsconfigs do. A workspace one level down
writes `../node_modules/…`: like the rule imports, these are filesystem paths, relative to the
config file. Run `npx oxlint --deny-warnings` wherever the project runs its other checks; the
kit does not wire it into `./run`.

The configs turn on oxlint's `correctness` and `suspicious` categories, which cover code that
is wrong or probably wrong. They also turn on `no-explicit-any` and two type-aware rules,
`no-misused-promises` and `switch-exhaustiveness-check`. `correctness` already has
`no-floating-promises` and `await-thenable`. Style is Prettier's job, and no style category is
on.

These rules are turned off, or given an option, because they flagged code that was not a bug:

| Rule | Stack | Why |
| ---- | ----- | --- |
| `typescript/no-unsafe-type-assertion` | typescript | Flags every `as` cast |
| `unicorn/no-array-sort`, `no-array-reverse` | typescript | A preference for `toSorted()` |
| `unicorn/consistent-function-scoping` | typescript | Style |
| `import/no-unassigned-import` | typescript | Flags side-effect imports such as a stylesheet |
| `import/no-named-as-default-member` | typescript | Flags the normal use of a CommonJS default export |
| `promise/always-return`, `eslint/no-shadow`, `no-underscore-dangle` | typescript | Style |
| `oxc/no-async-endpoint-handlers` | node | Written for Express; Fastify awaits an async handler |
| `no-explicit-any` under `**/migrations/**` | node | `Kysely<any>`, the node rule's one accepted `any` |
| `react/react-in-jsx-scope` | react | Wrong under `jsx: react-jsx` |
| `jsx-a11y/no-noninteractive-tabindex`, `tags: ["section"]` | react | A scroll region must be a Tab stop (WCAG 2.1.1, axe's `scrollable-region-focusable`) |
| `no-misused-promises`, `checksVoidReturn.attributes: false` | react | An async handler in a JSX attribute is the React idiom |
| `vitest/valid-expect`, `maxArgs: 2` | vitest | Vitest's `expect` takes a message |
| `vitest/no-conditional-expect` | vitest | A dataset runner checks rows differently by design |
| `vitest/require-mock-type-parameters` | vitest | Style |

**Expect a few dozen findings on adoption.** Three consuming projects, linted on 2026-10-13,
had 36, 49 and 78. Most were unnecessary type assertions, which `npx oxlint --fix` removes,
and explicit `any`. The rest, as far as a sample showed, were real bugs: unhandled promises,
a non-exhaustive switch.
A rule a project wants differently goes in its own `.oxlintrc.json` under `rules`, which wins
over the kit's.

### Markup

oxlint does not read `.html` files. The `html` stack checks them with two tools, because each
catches what the other misses: html-validate knows the HTML content model and does not
validate ARIA at all; axe-core validates ARIA and not the content model. A project installs
both, and jsdom for axe-core to run in:

```bash
npm install -D html-validate axe-core jsdom
```

and writes `.htmlvalidate.json`:

```json
{ "root": true, "extends": ["./node_modules/charter/stacks/html/htmlvalidate.json"] }
```

The config extends html-validate's `standard` and `a11y` presets and turns on
`input-missing-label`. It does not take `recommended`, whose style rules contradict Prettier
— `doctype-style` wants `<!DOCTYPE html>`, Prettier writes `<!doctype html>`.

It also loads the stack's own rule, `charter/clickable-control`, from `stacks/html/plugin.mjs`
next to it; the project's config needs nothing more. The rule looks at every element with an
inline `onclick`, `onmousedown` or `onmouseup`, as `jsx-a11y` does in JSX. A native control
passes — `<a href>`, `<button>`, `<input>`, `<select>`, `<textarea>`, `<summary>`, `<option>`.
Any other element is reported when it has no `role`, and when it has one but no `tabindex` of 0
or more, or no `onkeydown` or `onkeyup`. A `role` with a native element, as `button`, is also
reported by html-validate's own `prefer-native-element`. One deliberate case is silenced in the
markup, with `<!-- [html-validate-disable-next charter/clickable-control] -->`. The plugin takes
html-validate from the project, as `charter scan` takes its tools below.

Then, wherever the project runs its other checks:

```bash
npx html-validate <dir>
npx --no charter scan <file or directory…>
```

`charter scan` parses each file with jsdom and runs axe-core on it under the five WCAG tags
the `frontend` journeys rule names. A directory is walked for `*.html`, past `node_modules` and
dot-directories. A file with no `<html` tag is a fragment, and `document-title` and
`html-has-lang`, which judge a whole page, are off for it. Each violation prints as
`<file>: <rule> — <help>`, and any violation exits 1; a clean run prints nothing. axe-core and
jsdom are found the way Node finds any package, from the working directory upwards — never
from beside the kit, which brings no dependencies.

**A static scan is not a browser.** Colour contrast needs layout, so axe-core leaves it
undecided, and a handler a script attaches with `addEventListener` is invisible to every static
check. The journeys' scans and keyboard runs in a real browser cover both.

### The `./run` skeleton

```bash
source node_modules/charter/core/lib.sh
```

Defines `step`, `ok`, `note`, `die`, `load_env_file`, `need_docker`, `need_node`, `need_deps`,
`need_plugins`, `need_hooks`, `need_env` and `with_github_token`, plus the colour variables.
Sourcing is inert: no shell options set, no directory changed, nothing run.

**`./run` is what installs dependencies, so it cannot source out of `node_modules` before the
kit is there.** Keep a short bootstrap *above* the `source` line, and test for the file rather
than the directory: a checkout installed before it took the kit has `node_modules` without it.

```bash
[ -f node_modules/charter/core/lib.sh ] ||
  GITHUB_TOKEN="${GITHUB_TOKEN:-$(gh auth token 2>/dev/null || true)}" npm install
source node_modules/charter/core/lib.sh
```

The token in that line matters only to a project with packages on GitHub Packages, below, and
is the one place its source is restated: `with_github_token` cannot be called before the kit is
installed. Without a token, a project that needs one fails here with npm's `401`. The line
gives git nothing: a private kit installed over git needs git signed in first, as under Install.

`need_node` reads `CHARTER_NODE_MIN`, the floor (default `24`): an older Node warns and the
script continues. `CHARTER_NODE_HINT` replaces the advice printed when Node is not installed at
all. `need_env` returns non-zero when it created `.env`, so a caller can print its own notes
only on the first run.
**Under `set -e` a bare `need_env` therefore ends the script on exactly that run** — call it as
`need_env || note "…"`.

`need_deps` and `need_plugins` both run `node`, so they come after `need_node`, with
`need_hooks` after them:

```bash
need_node
need_deps
need_plugins
need_hooks
```

`need_deps` installs when `node_modules` no longer matches `package-lock.json`, so the first
`./run` after a pull that adds a dependency or a workspace installs it rather than failing on a
missing package. It compares the lockfile with npm's own record of its last install,
`node_modules/.package-lock.json`: the same paths, each with the same `version`, `resolved` and
`link`. The lockfile's root entry, and an optional package npm skipped as built for another
platform, are not differences; nor is any other field of an entry. A missing `node_modules`, or
one npm did not install, reads as an empty record. Without a lockfile it installs only when
`node_modules` is missing, and another package manager's lockfile counts as none. The install
is `npm install`. Over an existing `node_modules` it prints, under its step line, the first
difference and how many there are, as
`node_modules does not match package-lock.json: node_modules/x is not installed (2 differences)`
— or `is installed at a different version or source`, or `is installed and is not in
package-lock.json`; `node_modules/.package-lock.json is missing`; or, for a file that is not
JSON (conflict markers), that it `could not be read`. In the bash form the judgement is
`lib.mjs`'s, asked through `node`; a `node` that cannot run stops it, naming its status. A
`node_modules` that matches prints nothing.

It installs, at project scope, each plugin `.claude/settings.json` turns on and this machine
lacks for the repository, registering the official marketplace first on a machine where Claude
Code has never run. With nothing missing it prints nothing. Without Claude Code — CI — it notes
the skip and returns zero. A listing that fails stops it, naming the `claude` it ran and the cause:
its exit status, no output, or output that is not a JSON list.

With `CHARTER_SKIP_PLUGINS=1` in the environment, both `need_plugins` and `needPlugins`, and so
`charter init`, install nothing and start no `claude`. The note
`CHARTER_SKIP_PLUGINS=1; skipping Claude Code's plugins` is printed only when a plugin is turned
on, and a settings file that is not valid JSON still stops them. Any other value changes nothing.

`need_hooks` installs the commit-msg hook, above, when it is missing, an older kit's, or no
longer executable. It installs the pre-commit hook the same way when `charter.json` names
`typescript` in any workspace, and removes the kit's own wrapper when none does. The two hooks
are decided apart. Outside a git repository, or beside a project's own hook, it changes nothing
and returns zero; with both hooks in place it prints nothing.

The scenarios stay in each project. Only the frame is shared.

### The Node `./run` skeleton

A project whose `./run` is a Node script, the same on Windows, macOS and Ubuntu with no bash,
takes the same preflight from `charter/core/lib`. It imports only Node's own modules, and
importing it does nothing but choose the colours. Every program it starts runs without a shell:
npm and npx as the running Node with npm's own script, anything else by the path `PATH` gives
for it. `./run` is an ES module: the project's `package.json` has `"type": "module"`, or the file
is `run.mjs`.

**The kit installs the dependencies, so it cannot be imported before they are there.** Keep this
bootstrap at the top. It tests for the core's own file, as the bash bootstrap tests for
`lib.sh`; it starts npm as the running Node with npm's `npm-cli.js`, from `npm_execpath` when an
npm script started `./run`, else the npm that came with this Node; and it takes the token from
`GITHUB_TOKEN`, else the GitHub CLI's login, else none. Then it loads the core.

```js
#!/usr/bin/env node
import { spawnSync } from 'node:child_process'
import { existsSync } from 'node:fs'
import { dirname, join } from 'node:path'
import { fileURLToPath } from 'node:url'

process.chdir(dirname(fileURLToPath(import.meta.url)))
if (!existsSync('node_modules/charter/core/lib.mjs')) {
  const node = dirname(process.execPath)
  const npm =
    process.env.npm_execpath ||
    (process.platform === 'win32'
      ? join(node, 'node_modules', 'npm', 'bin', 'npm-cli.js')
      : join(node, '..', 'lib', 'node_modules', 'npm', 'bin', 'npm-cli.js'))
  const login = process.env.GITHUB_TOKEN ? null : spawnSync('gh', ['auth', 'token'], { encoding: 'utf8' })
  const token = process.env.GITHUB_TOKEN || (login?.status === 0 ? login.stdout.trim() : '')
  const install = spawnSync(process.execPath, [npm, 'install'], {
    stdio: 'inherit',
    env: token ? { ...process.env, GITHUB_TOKEN: token } : process.env,
  })
  if (install.status !== 0) process.exit(install.status ?? 1)
}
const { step, ok, note, die, needNode, needDeps, needPlugins, needHooks, startOf } = await import('charter/core/lib')
```

That npm start and that token are the only things the bootstrap restates. Without a token, a
project that needs one fails here with npm's `401`, as with the bash bootstrap.

The functions are `lib.sh`'s in Node's naming: `step`, `ok`, `note`, `die`, `loadEnvFile`,
`needDocker`, `needNode`, `needDeps`, `needPlugins`, `needHooks`, `needEnv` and
`withGithubToken`, plus the colours. They keep `lib.sh`'s contract, and `./check` runs one set of
cases against both forms. Where Node differs:

- `needEnv()` returns `true` when it created `.env`, where `need_env` returns non-zero.
- `withGithubToken(program, args)` takes a program and its arguments.
- Node has no `set -e`: a program a function starts that fails stops the script with `die`,
  naming the command and its status.
- `needNode()` checks the Node the script runs in.

```js
needNode()
needDeps()
needPlugins()
needHooks()
```

`needHooks()` makes the same decisions as `need_hooks` and reads `charter.json` at the repository
root, so a hook either form wrote is in place for the other.

To start a program of its own — npm's long-running scripts above all — a `./run` takes the kit's
decision as data: `startOf(program, args)` gives `{ file, args, viaCmd }`, or `null` when the
program is not on `PATH`, for `spawn` with whatever stdio and process group the caller wants.
`npm` and `npx` come back as the running Node with npm's script; npm not found throws, naming
where it looked. On Windows a `.cmd` (Claude Code installed with npm) comes back through
cmd.exe, with `viaCmd: true`: pass `windowsVerbatimArguments: viaCmd`. Its arguments are escaped
for cmd.exe and for the `.cmd` reading them again, so each arrives as given: `%PATH%`, `&` and
quotes included.

```js
import { spawn } from 'node:child_process'
const server = startOf('npm', ['run', '--workspace', 'server', 'dev'])
spawn(server.file, server.args, { stdio: 'ignore', windowsVerbatimArguments: server.viaCmd })
```

`run(program, args)` runs one on the terminal and returns its status; `ask(program, args)`
returns its status and output, or `null` when it is not on `PATH`. `findProgram(program)` returns
the path `PATH` gives for a program, as those three find it, or `null`.

**The core is typed.** It ships `core/lib.d.mts`, the declaration TypeScript makes of the JSDoc in
`core/lib.mjs`, so a `./run` written in TypeScript under the `node` stack's tsconfig imports
`charter/core/lib` as a JavaScript one does, and gets each function's types with no declaration
of its own. The declaration names Node's own types, such as `SpawnSyncOptions`, so the project
needs `@types/node`, which that tsconfig names. The functions above and the colours are what the
kit supports. The module's other exports (`colours`, `npmScript`, `isPlainPluginId`,
`depsVerdict` and the `Where` type) and the `where` parameter of `findProgram`, `npmScript` and
`startOf` are the kit's own, for its checks, and may change in a minor release.

### Packages from GitHub Packages

GitHub Packages wants a token even to install, public package or not. A project that depends on
one says so in its `.npmrc`, and nowhere else:

```
@owner:registry=https://npm.pkg.github.com
//npm.pkg.github.com/:_authToken=${GITHUB_TOKEN}
```

`need_deps` reads that file: when it mentions `GITHUB_TOKEN`, it installs through
`with_github_token`, and otherwise exactly as before, so a project without such packages never
needs the GitHub CLI. `with_github_token <command…>` runs one command with a token: the
environment's `GITHUB_TOKEN` when there is one, as in GitHub Actions, otherwise the GitHub CLI's
login, which keeps it in the system's credential store. The token is handed to that command
only, never exported into the session.

A developer signs in once per machine:

```bash
gh auth login
gh auth refresh -s read:packages
```

In GitHub Actions the workflow's own `GITHUB_TOKEN` serves, given `permissions: packages: read`
and, on the package, access granted to the consuming repository under "Manage Actions access".

### Ignore files

```bash
cp node_modules/charter/core/ignore/gitignore .gitignore
cp node_modules/charter/core/ignore/prettierignore .prettierignore
```

These are **copied, not referenced** — neither format has an import or extends mechanism. They
are starting points a project appends its own entries to, and they change rarely.

A project that copied `prettierignore` from an older kit adds the two lines
`.claude/rules/charter` and `.claude/skills/charter-*` to its own `.prettierignore` by hand if its copy lacks them,
because `sync` mirrors the kit's rules and skills there and Prettier does not read the skill
directories' own `.gitignore`.

## Cutting a release

A release is what `core`'s commit rule says: one `chore: release X.Y.Z` commit on `main` and the
`vX.Y.Z` tag on it. `charter release` does the mechanical part, and a person can run all of it
without an agent. The `charter-release` skill runs the same commands in a session and drafts the
title and notes. Either way, nothing is committed until the number, the title and the notes are
agreed.

```bash
npx --no charter release                              # gates, commits since the last tag, a proposal
npx --no charter release notes 1.4.0 > /tmp/notes.md  # the notes' skeleton; title form on stderr
npx --no charter release 1.4.0                        # bump, commit, tag — or patch, minor, major
git push origin main v1.4.0
gh release create v1.4.0 --title "v1.4.0 — <what a consumer would notice>" --notes-file /tmp/notes.md
```

The first two write nothing. The third refuses, before writing anything, unless every gate
passes: on `main`; a clean working tree; level with `origin/main` after a fetch, where an `origin`
exists; no plan in `docs/superpowers/plans/` outside `archive/`; a commit since the last tag; and
`release.verify`, when set. It also refuses a version not above the last tag's, a tag that
exists, a `package.json` that does not hold the last tag's version, and a listed file that does
not hold it either. It never pushes.

**The proposal reads commit types only:** a `!` before the colon is major, a `feat` minor,
anything else patch. The project decides, in a "Releasing" section of its own that the skill
reads first.

**Every copy of the version** is `package.json`, its lockfile, through `npm version` with
scripts off, and the files `charter.json` lists:

```json
{
  "workspaces": { ".": ["backend", "typescript", "node", "vitest"] },
  "release": { "verify": "npm test", "files": ["README.md"] }
}
```

Both keys are optional. `verify` runs through bash at the root, its output on stderr. On Windows
that is Git for Windows' own bash, `bin/bash.exe` three levels above `git --exec-path`, from
PowerShell as from Git Bash: System32 comes early on a Windows `PATH`, and where WSL is installed
the `bash.exe` there is WSL's, which runs the checks at `/mnt/c` without the project's `node`.
Where Git has no such file the gate fails, naming the path it looked at, and the release is
refused. A tracked file outside `files` that still holds the old version is listed after the cut,
not changed: a search for a version also finds text that only mentions it. Specs, plans and
`docs/backlog.md` are dated records and are left out of that list.

**A copy of the version is the full `X.Y.Z`.** A document that carries only major.minor, such as
"Version 1.2 holds …", is never bumped: it writes the full version and is listed in `files`.
After a minor or major cut the report also names each tracked file that still holds the old
major.minor on its own (not inside `1.2.3`, `11.2` or `1.25`), listed files included, and
changes none. A patch cut runs no such search.

**The title** is `vX.Y.Z — <what a consumer would notice>`. **The notes** hold, in order:
*What's new* (minor and major only), *Fixes*, *Known gaps* (only when a consumer can hit one),
and *Upgrading* — always, last, and never empty: at its least, the version to move to and that
nothing else changes. Keep the notes file outside the repository; one inside dirties the tree,
and the cut refuses.

**`/charter-release`**, or asking a session for a release, follows these steps. It asks when the
number is in doubt, shows the title and the whole notes, and waits; a person's own text is used
as written. Pushing and creating the GitHub release each wait for their own yes.

No step publishes to a package registry.

## Verification

```bash
./check            # every check, in order
./check 20         # just the one whose name matches
```

`./check` is the only verification command. There is no test framework: each `checks/*.sh` is a
script that runs the real tool. Most prove one module's contract with the tool a consumer would
actually run — `tsc` against the fixture, `prettier` against a deliberately unformatted file —
from `tests/fixture/`, a real consumer project that installs this package by relative path. Some
make temporary repositories or projects of their own, and one judges the commits of the branch
being checked.

The fixture's tools are pinned to exact versions, so the result of `./check` changes only with
a commit, and `./check 10` refuses a range. `npm outdated`, run in `tests/fixture`, shows how
far the pins are behind. A pin moves in a commit of its own, after `./check` passes with the
new version. The fixture's lockfile stays ignored, because its `file:../..` entry would hold
charter's own version. Transitive packages, such as those of `jsdom` and `html-validate`, can
still drift.

`core/lib.d.mts` is generated, never edited by hand. A change to `core/lib.mjs`, or to the
fixture's `typescript` pin, rewrites it in the same commit with
`(cd tests/fixture && npx tsc -p tsconfig.lib.json)`, the command `./check 25` prints when the
two disagree.

The fixture's install links this checkout's own `bin/charter.mjs`, and npm rewrites a linked bin
whose hashbang line ends in CRLF. `.gitattributes` checks the bin out with LF ends on every
platform, so a check run leaves it unmodified, and `./check 10` fails if the install changed a
bin. A checkout made before `.gitattributes` takes the LF bin when it updates past the commit
that added it, which also changed the bin. Git refuses that update while the bin has any local
change, the line-end-only one an install left included: stash it first (`git stash`, update,
`git stash pop`), or, when `git diff --ignore-space-at-eol bin/charter.mjs` shows nothing,
restore it with `git checkout -- bin/charter.mjs`. A copy git never rewrote, such as one moved
past the commit with `git reset`, keeps CRLF; `./check 10` fails on it and prints how to convert
it.

The live session of `./check 40` runs only with `CHARTER_SESSION_CHECK=1`. It starts 13 real
`claude -p` sessions on the maintainer's account and default model, so a plain `./check` skips it
and prints a skip line. `charter release` runs it, through `release.verify`. With the variable set
and no `claude` CLI on the PATH, the check fails.

### Another model behind Claude Code

With `CHARTER_SESSION_CHECK=1`, `./check 40` starts real `claude -p` sessions and names the model that answered each one in its
closing lines. To learn whether another model follows the kit's rules, point Claude Code at an
Anthropic-compatible endpoint and run the check:

```bash
CHARTER_SESSION_CHECK=1 ANTHROPIC_BASE_URL=<endpoint> ANTHROPIC_AUTH_TOKEN=<key> ANTHROPIC_MODEL=<model id> ./check 40
```

`ANTHROPIC_MODEL` should be the model id the endpoint reports, because the match is exact. With
both `ANTHROPIC_BASE_URL` and `ANTHROPIC_MODEL` set, the check fails when a session answered on
another model; with either unset it only names the model. The closing lines name the model in
every case, and so does each `✗` line that judges a session. The rows that read a transcript
(`checks/transcript-cases.mjs`) run even when the live session is skipped.

## Adding a module

Write the check first. It is the only test this repository has, and a module that ships without
one is a promise nobody is keeping.

A rule every project needs goes in `core/rules/`, with its import in `core/rules.md`. Any other
rule goes in a module's `rules/` and opens with the fixed `paths:` block — the form `sync`
reads without a YAML parser:

```markdown
---
paths:
  - "src/**"
---
```

A new module is a directory under `domains/` or `stacks/`, with a name no other module has.
`./check 40` fails until each rule has its place, and holds the budgets: 60 lines a file, 150
for `core`, and 225 for a workspace's worst case — `core` plus every rule of its modules, as if
every glob matched.

A module's skill goes in its `skills/<name>/SKILL.md`, with a `description` in its frontmatter
and at most 100 lines. It costs no rule budget, since it loads only by task. `sync` mirrors it as
`charter-<name>`, so `./check 40` holds its name unique across the kit, `core` included.

## Releasing

The kit is released as "Cutting a release" says, with `node bin/charter.mjs release` where a
consumer writes `npx --no charter release`, or with `/charter-release`. Its `charter.json` sets
`release.verify` to `CHARTER_SESSION_CHECK=1 ./check` and lists `README.md`, so the release commit changes the version in
two places and nothing else: `"version"` in `package.json`, and the `^X.Y.Z` range under Install,
above. The git form names no version; whoever copies it picks the newest tag.

**The README's range moves with every release, patch included.** A consumer copies the install
line as written, and a range left behind installs the previous release without anything failing
for them. `./check 60` fails until the range matches `"version"`.

Pick the number by what a consumer has to do. Reworded rules or a fixed function: patch. A new
rule, module or `lib.sh` function: minor. A path a consumer writes that moves or disappears:
major, with a migration section like the ones below.

## Migrating from 2.x

The package was `dev-kit` until 3.0, and its four sections became modules. Do this by hand:

1. Replace the dependency: `npm uninstall dev-kit`, then `npm install -D charter@^3`.
2. Change each path by the table below, including the `source` line in `./run`. A `./run` still
   pointing at `common/lib.sh` fails loudly, not silently.
3. Delete the 2.x section imports from every `CLAUDE.md`.
4. Run `npx --no charter init <modules> [--workspace <dir>]` for each workspace. It writes
   `charter.json`, the hook and the `.gitignore` line, and rewrites the commit-msg wrapper.
5. On every other clone, after pulling: `npm install`, then `./run` (or `need_hooks`). Until
   then the old 2.x wrapper lets every commit through without checking it.

| 2.x | 3.0 |
| --- | --- |
| `dev-kit/common/tsconfig` | `charter/stacks/typescript/tsconfig` |
| `dev-kit/backend/tsconfig` | `charter/stacks/node/tsconfig` |
| `dev-kit/ui/tsconfig` | `charter/stacks/react/tsconfig` |
| `dev-kit/common/prettier` | `charter/stacks/typescript/prettier` |
| `node_modules/dev-kit/{common,backend,ui,testing}/oxlint.json` | `node_modules/charter/stacks/{typescript,node,react,vitest}/oxlint.json` |
| `node_modules/dev-kit/common/lib.sh` | `node_modules/charter/core/lib.sh` |
| `node_modules/dev-kit/common/ignore/…` | `node_modules/charter/core/ignore/…` |
| `@node_modules/dev-kit/{common,backend,ui,testing}/rules.md` | `@node_modules/charter/core/rules.md` at the root; the rest through `init` |

The `./run` variables are renamed too: `DEVKIT_NODE_MIN` is `CHARTER_NODE_MIN` and
`DEVKIT_NODE_HINT` is `CHARTER_NODE_HINT`.

## Migrating from 1.x

Every path changed in 2.0.0. Replace each 1.x line with its 2.0 counterpart:

| 1.x | 2.0 |
| --- | --- |
| `@node_modules/dev-kit/rules/commits.md`, `documentation.md`, `writing.md`, `review.md`, `backlog.md` | `@node_modules/dev-kit/common/rules.md` |
| `@node_modules/dev-kit/rules/typescript.md` | `common/rules.md`, plus `backend/rules.md` or `ui/rules.md` |
| `@node_modules/dev-kit/rules/http.md`, `layout.md` | `@node_modules/dev-kit/backend/rules.md` |
| `@node_modules/dev-kit/rules/testing.md` | `@node_modules/dev-kit/testing/rules.md`, plus `backend/rules.md` for the PostgreSQL rule |
| `dev-kit/tsconfig/base` | `dev-kit/common/tsconfig` |
| `dev-kit/tsconfig/node` | `dev-kit/backend/tsconfig` |
| `dev-kit/tsconfig/web` | `dev-kit/ui/tsconfig` |
| `dev-kit/prettier` | `dev-kit/common/prettier` |
| `node_modules/dev-kit/sh/lib.sh` | `node_modules/dev-kit/common/lib.sh` — in the bootstrap line too |
| `node_modules/dev-kit/ignore/…` | `node_modules/dev-kit/common/ignore/…` |

A project that imported only some of the 1.x rules now gets the whole section. The rule files
are still files at `<section>/rules/<rule>.md` and can be imported one at a time, but that is
outside the documented contract and nothing checks it.
