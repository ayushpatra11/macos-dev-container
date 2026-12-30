# The box

Repo-wide rules: `../AGENTS.md`.

Mounted read-only at `/devbox` in the box. The running box sees the Mac checkout, not your clone.

| Path | Role |
|---|---|
| `setup.sh` | Configures the box; run by `just setup` with the Mac's public key as `$1` |
| `justfile` | Box commands, also linked as `/justfile` |
| `herdr-config.toml` | Copied over `~/.config/herdr/config.toml` |
| `rules.md` | Linked as `~/.omp/agent/RULES.md`; applies to every repo in the box |
| `git-hooks/`, `herdr-plugin/`, `skills/` | Each has its own `AGENTS.md` |

## setup.sh

- Must stay safe to re-run.
- Admin SSH key scopes are temporary: keep the `EXIT` trap and the final check that no `admin:` scope remains.

## justfile

- Quote arguments with `{{quote(x)}}`; recipes that delete or move a repo reject names matching `""|.|..|*/*`.
- Private recipes start with `_`. The comment above a recipe is its `just --list` text.
- Recipes that call `just` again pass `root=` through.
- Removal keeps data: repos move to `/work/git/.trash`, branches are kept, worktrees with uncommitted changes stay.
- Parse check: `just -f container/justfile --summary`. Try `wt-ls` on scratch data with `root=/tmp/x`; other recipes also drive the live herdr server.
- Do not run `just --fmt`.

## rules.md

Keep it generic. Its pointers to skills must match the names in `skills/`.
