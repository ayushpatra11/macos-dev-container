# herdr plugin

Repo-wide rules: `../../AGENTS.md`.

`herdr-plugin.toml` routes actions, events and panes to `ui.sh <subcommand>`. Buttons are clickable `fzf` headers.

| File | Role |
|---|---|
| `ui.sh` | All behaviour |
| `schema.json` | Review findings |
| `pr-schema.json` | PR title and body |
| `review.yml` | Disables URL fetch for `omp -p` |

## Structure

- `panel` loops over the views `diff`, `findings` and `pr`; each `screen()` is one fzf run. The `review` mode only opens the target menu (`choose_review`) and returns to the last view.
- A new tab goes in `TABS`, a new action in `actions()`. Also give it a color in `bar()` and handle it in the `click` subcommand or the `case "$action"` in `panel`.
- fzf binds call back into `ui.sh <subcommand>` (`rows`, `header`, `click`, `watch`, `show`, ...), so those run in new processes and share state through files.
- **Run Review** runs in the background (`nohup bash ui.sh review`), one per worktree.
- Outside actions write the mode file, then `curl` fzf's `--listen` port.

## State

- `<git-dir>`, per worktree: `devbox-findings.json`, `devbox-comments`, `devbox-pr.json`, `devbox-review.{pid,log}`. Rewrite JSON through a temp file and `mv`.
- `${TMPDIR:-/tmp}`: `devbox-{mode,port,shown,target,pr}-<tab>` and a `mkdir` lock `devbox-panel-<workspace>` (stale after 1 minute).
- A comment lasts only while its branch and file version are unchanged (`version`, `pending`).

## Rules

- `set -uo pipefail` without `-e` is on purpose. Show errors with `pause`.
- Diffs and model output are untrusted: call `omp` through `ask_omp`, filter its output with `CLEAN`, and keep `less --`.
- Index `-1` is the "No open findings" row; guard it.
- What gets approved must be what was shown: keep the `snapshot` and `stamp` checks.
- Background git calls must not take the index lock (`--no-optional-locks`).
- `delta` is optional; keep the fallbacks.
- `PANEL` must equal the pane `title` in the manifest. Pane commands use `$HERDR_PLUGIN_ROOT`.
- A new action or key also changes `../herdr-config.toml`, the `help` recipe in the root `justfile` and the README table.
