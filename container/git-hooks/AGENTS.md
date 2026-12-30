# Git hooks

Repo-wide rules: `../../AGENTS.md`.

Forced on every repository in the box by `GIT_CONFIG_*` in `Containerfile`.

- `run` is the only script; every other hook name is a symlink to it. Edit `run`; a new hook is a new symlink.
- It dispatches on `$0`, then runs the repository's own hook. The `-ef` check stops it calling itself.
- Outside a repository (`git init` fires `reference-transaction` early), only `pre-push` fails.
- `pre-push` is the only policy: every new commit must have `%G?` = `G`, and a `git log` failure refuses the push. It replays stdin to the repository's hook.
- `reference-transaction` and `post-index-change` fire often; keep the path for hooks other than `pre-push` cheap.

Test from this checkout in a throwaway repo and bare remote, with `GIT_CONFIG_VALUE_0` pointing here. Plain `git` in the box uses `/devbox/git-hooks`.
