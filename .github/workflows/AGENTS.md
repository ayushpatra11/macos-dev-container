# CI workflows

Repo-wide rules: `../../AGENTS.md`.

`lint.yml` is the only workflow: ShellCheck on pull requests and pushes to `main`, with `contents: read`.

```sh
git ls-files -z -- '*.sh' container/git-hooks/run | xargs -0 shellcheck
```

- A new shell script without a `.sh` suffix must be added to that command.
- Bash inside the justfiles is not linted.
- Keep permissions read-only.
