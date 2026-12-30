# Repository Guidelines

## Project Overview

A Linux dev box for coding agents (omp under herdr), run on macOS 26 as one Apple `container` VM named `devbox`. The box cannot browse the Mac's disk, and the Touch ID SSH key stays in the Secure Enclave, reached only through the forwarded agent.

See `README.md` for use and `docs/architecture.md` for design and security boundaries.

## Architecture & Data Flow

| Mac | Box | Access |
|---|---|---|
| `<checkout>/container` | `/devbox` | read-only |
| `~/dev/git` | `/work/git` (`repos/`, `worktrees/`, `.trash/`) | read-write |
| volume `devbox-home` | `/home/dev` | survives container replacement |

- Root `justfile` runs on the Mac: builds `Containerfile`, creates the box, runs `bash /devbox/setup.sh "<pubkey>"`.
- `container/justfile` runs in the box (repos and worktrees); the image links `/justfile` to it.
- `container/setup.sh` (safe to re-run) installs herdr and omp, links skills and `rules.md` into `~/.omp/agent/`, copies `herdr-config.toml`, links the plugin, and configures `gh` and SSH signing.
- `container/git-hooks/` is forced on every repo through `GIT_CONFIG_*` in `Containerfile`.
- `container/herdr-plugin/`: the manifest routes all actions, events and panes to `ui.sh <subcommand>`.

**The running box does not use your edits.** `/devbox` comes from a Mac checkout outside `~/dev/git`, never from a clone or worktree under `/work/git`.

## Security Invariants

- The Mac must run nothing the box can write: keep the `_key` check that refuses a checkout under `~/dev/git`.
- Mac recipes depend on `_assert-host`, which refuses to run where `/devbox` exists.
- `pre-push` fails closed: every new commit must have `%G?` = `G`.
- The review diff is untrusted: the reviewer gets only `read,grep,glob`, `review.yml` disables URL fetch, output must match `schema.json`, and `less --` guards file names.
- `setup.sh` must drop its temporary `gh` admin scopes.
- Approve and Reject never commit or block a push.
- The "commit only when asked" rule is advisory and the hook is skippable. Do not document either as enforced.

## Code Conventions & Common Patterns

### Shell

- `#!/usr/bin/env bash`, `set -euo pipefail`, 2-space indent, short names, few comments that say why.
- Exception: `ui.sh` uses `set -uo pipefail` on purpose (interactive loop). Do not add `-e`. UI errors go through `pause`.
- Explain each ShellCheck suppression inline: `# shellcheck disable=SC2016  # reason`.

### Justfiles

- Quote arguments with `{{quote(x)}}`; reject repo names matching `""|.|..|*/*`.
- Private recipes start with `_`. The comment above a recipe is its `just --list` text.
- Recipes that recurse pass `root=` through.
- Removal keeps data: repos move to `/work/git/.trash`; branches are kept.
- Do not run `just --fmt`; the files do not follow it.

### Git hooks

- Every name in `container/git-hooks/` is a symlink to `run`, which dispatches on `$0` and chains to the repo's own hook. A new hook is a new symlink.
- Hooks such as `reference-transaction` fire often; keep the non-`pre-push` path cheap.

### Review panel (`ui.sh`)

- `panel` loops over `diff`, `review` and `findings`; each `screen()` is one fzf run. A new header button needs its word in the list in `screen()` and a `case` arm.
- State: `${TMPDIR:-/tmp}/devbox-{mode,port}-<tab>`, a `mkdir` lock `devbox-panel-<workspace>` (stale after 1 minute), and `<git-dir>/devbox-findings.json` (write a temp file, then `mv`).
- Outside actions write the mode file, then `curl` fzf's `--listen` port.
- Keep `--no-optional-locks` on background git calls so they do not take the agent's index lock.
- Pane commands in the manifest use `$HERDR_PLUGIN_ROOT`.

### Change together

| Change | Also update |
|---|---|
| herdr key or plugin action | `herdr-plugin.toml`, `ui.sh`, `herdr-config.toml`, `help` in `justfile`, README table |
| Panel title | `PANEL` in `ui.sh` must equal the pane `title` in the manifest |
| Worktree path `<root>/<repo>-wt/<branch, / as ->` | `ui.sh`, `wt` in `container/justfile`, `herdr-config.toml` |
| Finding severities | `schema.json`, `container/skills/code-review/SKILL.md` |
| Security limits | README "Limits", architecture "Security boundaries" |
| Files or lifecycle | architecture tables |

### Skills and rules

`container/skills/` and `container/rules.md` are part of the product: they apply to agents in **every** repo in the box. Keep them generic. `code-review/SKILL.md` is also the Review button's prompt, which must not start with `---` there (omp reads it as a flag).

## Development Commands

On the Mac (needs `brew install container just` and a Touch ID `sk-ecdsa` key):

```sh
just setup       # build, create and configure; re-runnable
just refresh     # cached rebuild and replace the box (stops its processes)
just upgrade     # git pull, then rebuild without cache
just herdr       # open the session
just check       # check access
```

| Changed | To apply, once the Mac checkout has it |
|---|---|
| `Containerfile` | `just refresh` |
| `setup.sh`, `herdr-config.toml`, `herdr-plugin.toml` | `just setup` |
| `container/justfile`, `ui.sh`, `git-hooks/`, `skills/`, `rules.md` | live through the mount; reopen panels or agents |

In the box: `just add <url>`, `sync`, `wt <repo> <branch>`, `wt-ls`, `wt-clean <repo>`, `wt-rm <repo> <branch>`, `remove <repo>`, `panel`. Where a repo has its own justfile, use `just -f /devbox/justfile <command>`.

## Runtime & Tooling

- Bash, `just`, TOML. No language runtime or package manager for the project itself.
- Image: `ubuntu:26.04` with apt packages (`git`, `jq`, `fzf`, `git-delta`, `ripgrep`, `gh`, ...). herdr (0.9.5 or later) and omp are installed by `setup.sh`, unpinned.

## Testing & QA

There is no test suite. CI (`.github/workflows/lint.yml`) only runs ShellCheck:

```sh
git ls-files -z -- '*.sh' container/git-hooks/run | xargs -0 shellcheck
```

- The image does not include ShellCheck. If it is missing, say the lint was not run.
- Only tracked files are listed; a new script without `.sh` must be added to the workflow.
- Bash inside justfiles is not linted. Parse check: `bash -n <script>`, `just -f <justfile> --summary`.
- Try recipes against scratch data: `just -f container/justfile root=/tmp/x wt-ls`. Other box recipes also drive the live herdr server.
- Test hooks from your worktree in a throwaway repo and bare remote, pointing `GIT_CONFIG_VALUE_0` at its `container/git-hooks`.
- Never run `setup.sh` or the Mac recipes as a check.

## Commits & PRs

- Conventional Commits, 50/72; scopes in use include `box`, `plugin`, `review`, `hooks`, `skills`, `herdr`, `host`, `image`.
- Signed only; never `--no-verify` or `--no-gpg-sign`. Commit and push only when asked.
- PR descriptions: short, plain, no hard wrapping.
