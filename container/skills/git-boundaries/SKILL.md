---
name: git-boundaries
description: Never commit or push from this container. Use whenever a task involves git commit, amend, rebase, merge, cherry-pick, revert, tag, push or opening a pull request.
---

# Git boundaries

The signing key in this container is the user's. Only the user commits and pushes with it.

- Never run a command that creates, rewrites or publishes history: `git commit`, `merge`,
  `rebase`, `cherry-pick`, `revert`, `tag`, `pull` or `push`, `omp commit`, or a `gh`
  command or API call that writes to a repository.
- This holds with or without signing. Do not work around it with `--no-gpg-sign`,
  `--no-verify`, another key or the GitHub API.
- Do not change git signing, hook or remote settings.
- If a request needs a commit or push, finish the edits, then give the user the files
  changed, a commit message (see `commit-hygiene`) and the commands to run.
